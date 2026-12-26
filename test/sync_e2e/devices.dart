import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/backup/backup_helper.dart';
import 'package:ah_developer_kiryana_store/backup/backup_password_store.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/db/payment_repository.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/branch_config_store.dart';
import 'package:ah_developer_kiryana_store/sync/clock_check.dart';
import 'package:ah_developer_kiryana_store/sync/device_tag.dart';
import 'package:ah_developer_kiryana_store/sync/sync_repository.dart';

import 'memory_cloud.dart';

/// Dec 26 (production assessment, khatra 1): DO devices ek hi dukaan — asli repositories, asli sync
/// (push -> pull -> apply), sirf cloud memory mein. Har manzar ke baad dono devices ka hisaab BARABAR hona
/// chahiye: customer balance, stock, payments (koi dohri nahi), sales, galla.
class Device {
  Device(this.name, this.dir);
  final String name;
  final String dir;
  Map<String, Object> prefs = {};
}

late MemoryCloud cloud;
late Device a, b;
Device? _active;

Future<void> use(Device d) async {
  if (identical(_active, d)) return;
  final cur = _active;
  if (cur != null) {
    final p = await SharedPreferences.getInstance();
    cur.prefs = {for (final k in p.getKeys()) k: p.get(k)!};
  }
  await AppDatabase.instance.close();
  await databaseFactory.setDatabasesPath(d.dir);
  SharedPreferences.setMockInitialValues(d.prefs.isEmpty ? {DeviceTag.prefsKey: d.name, BranchConfigStore.keyBranchId: 'test-branch'} : d.prefs);
  await DeviceTag.init();
  await BranchConfigStore.init();
  _active = d;
}

Future<void> sync(Device d) async {
  await use(d);
  final r = await SyncRepository.syncNow();
  expect(r.error, isNull, reason: '${d.name} sync: ${r.error}');
}

/// Dono devices ko do dafa sync (A, B, A, B) — sab kuch dono taraf pohanch jaye.
Future<void> syncAll() async {
  for (var i = 0; i < 2; i++) {
    await sync(a);
    await sync(b);
  }
}

Future<Map<String, Object?>> snapshot(Device d) async {
  await use(d);
  final db = await AppDatabase.instance.database;
  Future<List<String>> rows(String sql) async => [for (final r in await db.rawQuery(sql)) r.values.join('|')];
  return {
    'customers': await rows('SELECT name, ROUND(balance, 2), ROUND(openingBalance, 2) FROM customers ORDER BY name'),
    'stock': await rows('SELECT barcode, ROUND(stock, 3) FROM products ORDER BY barcode'),
    'payments': await rows('SELECT reference, ROUND(amount, 2) FROM payments ORDER BY reference'),
    'sales': await rows("SELECT invoice, ROUND(total, 2), ROUND(paid, 2), status FROM sales ORDER BY invoice"),
    'cash': await rows("SELECT type, ROUND(SUM(amount), 2) FROM cash_transactions GROUP BY type ORDER BY type"),
  };
}

Future<void> expectSame(String why) async {
  final sa = await snapshot(a);
  final sb = await snapshot(b);
  for (final k in sa.keys) {
    expect(sb[k], sa[k], reason: '$why — "$k" dono devices par alag');
  }
}

Future<int> customerId(String name) async {
  final db = await AppDatabase.instance.database;
  return (await db.query('customers', where: 'name = ?', whereArgs: [name])).single['id'] as int;
}

Future<double> balanceOf(String name) async {
  final db = await AppDatabase.instance.database;
  return ((await db.query('customers', where: 'name = ?', whereArgs: [name])).single['balance'] as num).toDouble();
}

Future<double> stockOf(String code) async {
  final db = await AppDatabase.instance.database;
  return ((await db.query('products', where: 'barcode = ?', whereArgs: [code])).single['stock'] as num).toDouble();
}

Future<String> sell(String customer, String code, double qty, {double? paid}) async {
  const price = 100.0, cost = 80.0;
  final total = qty * price;
  return SaleRepository.instance.saveSale(
    lines: [SaleLine(itemName: 'Item $code', barcode: code, qty: qty, unit: 'pcs', unitPrice: price, cost: qty * cost, amount: total)],
    customerName: customer,
    discountInput: 0,
    paidInput: paid ?? total,
    saleType: 'retail',
    saleDateMillis: DateTime.now().millisecondsSinceEpoch,
    overrideCreditLimit: true,
  );
}

Future<void> receive(String customer, double amount) async {
  await PaymentRepository.instance.save(
    isCustomer: true,
    partyId: await customerId(customer),
    partyName: customer,
    amount: amount,
    method: 'cash',
    note: '',
    dateMillis: DateTime.now().millisecondsSinceEpoch,
  );
}

/// [d] par backup, phir [after] (backup ke baad ka kaam) + sync, phir wahi purana backup restore + sync.
Future<void> restoreOld(Device d, Future<void> Function() after) async {
  await use(d);
  final backup = await BackupHelper.backupNow();
  expect(backup, isNotNull, reason: '${BackupHelper.lastError}');
  await after();
  await syncAll();
  await use(d);
  expect(await BackupHelper.restore(backup!, pass: await BackupPasswordStore.peek()), isTrue, reason: '${BackupHelper.lastError}');
  await syncAll();
}

/// Har test file ke `main` mein: do khali devices ek dukaan (cheeni 100, Bilal opening 500) ke saath sync shuda.
void setUpTwoDevices() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  const secureChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final secure = <String, String>{};

  setUp(() async {
    final files = await Directory.systemTemp.createTemp('two_dev_files_');
    secure.clear();
    messenger.setMockMethodCallHandler(pathChannel, (call) async => files.path);
    messenger.setMockMethodCallHandler(secureChannel, (call) async {
      final args = (call.arguments as Map?)?.cast<String, Object?>() ?? const {};
      final key = args['key'] as String?;
      switch (call.method) {
        case 'read':
          return secure[key];
        case 'write':
          secure[key!] = args['value'] as String;
          return null;
        case 'delete':
          secure.remove(key);
          return null;
        case 'containsKey':
          return secure.containsKey(key);
        case 'readAll':
          return Map<String, String>.from(secure);
      }
      return null;
    });
    ClockCheck.serverNow = () async => null;
    ClockCheck.resetForTest();
    cloud = MemoryCloud();
    final root = await Directory.systemTemp.createTemp('two_dev_');
    a = Device('AAAA', '${root.path}/a');
    b = Device('BBBB', '${root.path}/b');
    await Directory(a.dir).create();
    await Directory(b.dir).create();
    _active = null;
    SyncRepository.backend = cloud;
    SyncRepository.isCloudReady = () async => true;
    SyncRepository.afterApply = null;
    SyncRepository.openDb = () => AppDatabase.instance.database;
    Session.username = 'malik';
    Session.role = 'admin';
    // Device A par dukaan ka maal + customer; dono devices sync.
    await use(a);
    await ProductRepository.instance.upsert(
        Product(barcode: 'cheeni', name: 'Item cheeni', category: 'General', unit: 'pcs', cost: 80, salePrice: 100, stock: 100, openingStock: 100),
        isNew: true);
    expect(await PartyRepository.instance.addCustomer(name: 'Bilal', phone: '', creditLimit: 0, openingBalance: 500), SavePartyResult.success);
    await syncAll();
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(pathChannel, null);
    messenger.setMockMethodCallHandler(secureChannel, null);
    await AppDatabase.instance.close();
    Session.role = 'cashier';
  });
}
