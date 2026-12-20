import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/agri_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/mobile_repository.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/db/purchase_repository.dart';
import 'package:ah_developer_kiryana_store/models/agri.dart';
import 'package:ah_developer_kiryana_store/models/mobile.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/screens/sale_screen.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Sale screen se asal bill: pharmacy (batch + parchi), expired maal par rok, agri, mobile (IMEI).
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  Future<void> wait(WidgetTester t, [int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<T> db<T>(WidgetTester t, Future<T> Function(Database d) f) async =>
      (await t.runAsync(() async => f(await AppDatabase.instance.database))) as T;

  Future<int> count(WidgetTester t, String table) =>
      db(t, (d) async => (await d.query(table)).length);

  Future<void> start(WidgetTester t, String business, String role) async {
    t.view.physicalSize = const Size(900, 3200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      await AppDatabase.instance.close();
      await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('flow_')).path);
      Session.username = 'malik';
      Session.role = 'admin';
      await Business.save(business);
    });
    addTearDown(() {
      Business.notifier.value = '';
      Session.role = 'cashier';
      Session.username = null;
    });
  }

  Future<void> medicine(WidgetTester t, {required String expiry, String schedule = ''}) => t.runAsync(() async {
        await ProductRepository.instance
            .upsert(Product(barcode: 'M1', name: 'Panadol', unit: 'box', cost: 400, salePrice: 480, company: 'GSK', drugSchedule: schedule));
        await PurchaseRepository.instance.savePurchase(
          supplierName: 'Medico',
          amountPaid: 4000,
          purchaseDateMillis: DateTime.now().millisecondsSinceEpoch,
          lines: [PurchaseLine(itemName: 'Panadol', barcode: 'M1', qty: 10, unit: 'box', rate: 400, amount: 4000, batchNo: 'P22', expiry: expiry)],
        );
      });

  Future<void> open(WidgetTester t, String barcode) async {
    await t.pumpWidget(MaterialApp(home: SaleScreen(initialBarcode: barcode)));
    await wait(t, 20);
  }

  Future<void> addAndSave(WidgetTester t) async {
    await t.tap(find.textContaining('Add to Bill'));
    await wait(t);
    final fields = find.byType(TextField);
    if (find.textContaining('BILLED ITEMS').evaluate().isNotEmpty) await t.enterText(fields.last, '99999'); // Paid: nakad
    await wait(t, 3);
    await t.tap(find.text('SAVE SALE'));
    await wait(t, 20);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  }

  final good = '${DateTime.now().year + 2}-06';

  testWidgets('pharmacy: Schedule B dawai — parchi ke baghair bill nahi; batch aur register dono likhe jate hain', (t) async {
    await start(t, Business.pharmacy, 'admin');
    await medicine(t, expiry: good, schedule: 'B');
    await open(t, 'M1');
    await addAndSave(t);
    expect(find.text('℞ Prescription details'), findsOneWidget);
    expect(await count(t, 'sales'), 0);
    await t.enterText(find.widgetWithText(TextField, 'Patient name *'), 'Ali');
    await t.enterText(find.widgetWithText(TextField, 'Doctor name *'), 'Dr Khan');
    await t.tap(find.widgetWithText(FilledButton, 'Save'));
    await wait(t, 25);
    expect(await count(t, 'sales'), 1);
    final b = (await db(t, (d) => d.query('sale_batches'))).single;
    expect([b['batchNo'], b['expiry']], ['P22', good]);
    final rx = (await db(t, (d) => d.query('rx_records'))).single;
    expect([rx['patientName'], rx['serialNo']], ['Ali', 1]);
    expect(rx['lineDetails'], contains('P22'));
    await close(t);
  });

  testWidgets('pharmacy: sirf expired stock — cashier nahi bech sakta', (t) async {
    await start(t, Business.pharmacy, 'admin');
    await medicine(t, expiry: '2020-01');
    Session.role = 'cashier';
    await open(t, 'M1');
    await addAndSave(t);
    expect(await count(t, 'sales'), 0);
    await close(t);
  });

  testWidgets('agri: expired spray nahi bikta, theek wala bikta hai', (t) async {
    await start(t, Business.agri, 'admin');
    Future<String> make(String item, String expiry) async => (await t.runAsync(() async {
          await AgriRepository.instance.create(AgItemDraft(
              item: item,
              group: AgGroup.insect,
              sizes: [AgSizeDraft(size: '250 ml', cost: 700, retail: 900, opening: 5, batch: 'B1', expiry: expiry)]));
          return (await AgriRepository.instance.items()).firstWhere((x) => x.item == item).variants.single.product.barcode;
        }))!;
    await open(t, await make('Purana', '2020-01-31'));
    await addAndSave(t);
    expect(await count(t, 'sales'), 0);
    await close(t);
    await open(t, await make('Naya', '$good-30'));
    await addAndSave(t);
    expect(await count(t, 'sales'), 1);
    await close(t);
  });

  testWidgets('mobile: IMEI se bika, stock 0', (t) async {
    await start(t, Business.mobile, 'admin');
    await t.runAsync(() => MobileRepository.instance.buy(
        mobiles: [MobileDraft(imei1: '490154203237518', cost: 45000, salePrice: 50000, tag: const MobileTag(brand: 'Samsung', model: 'A15'))],
        supplierName: 'Dealer',
        amountPaid: 45000));
    await open(t, '490154203237518');
    await addAndSave(t);
    final s = (await db(t, (d) => d.query('sales'))).single;
    expect(s['total'], 50000);
    expect(await t.runAsync(() async => (await MobileRepository.instance.units(inStockOnly: true)).length), 0);
    await close(t);
  });
}
