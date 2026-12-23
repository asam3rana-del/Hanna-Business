import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/agri_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/menu_repository.dart';
import 'package:ah_developer_kiryana_store/models/mobile.dart';
import 'package:ah_developer_kiryana_store/db/wallet_repository.dart';
import 'package:ah_developer_kiryana_store/db/mobile_repository.dart';
import 'package:ah_developer_kiryana_store/db/cloth_repository.dart';
import 'package:ah_developer_kiryana_store/db/hardware_repository.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/shoe_repository.dart';
import 'package:ah_developer_kiryana_store/models/cloth.dart';
import 'package:ah_developer_kiryana_store/models/agri.dart';
import 'package:ah_developer_kiryana_store/models/hardware.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/models/shoe.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Beech mein ghalti (light jana, app band, disk bhari): kuch bhi adhoora na bache. Ghalti asal database mein
/// TRIGGER se dali jati hai aur har table pehle / baad mein lafz ba lafz milai jati hai.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('atomic_')).path);
    Session.username = 'malik';
    Session.role = 'admin';
    Business.notifier.value = Business.footwear;
  });

  tearDown(() {
    Session.username = null;
    Session.role = 'cashier';
    Business.notifier.value = '';
  });

  Future<Map<String, String>> snapshot() async {
    final db = await AppDatabase.instance.database;
    final tables = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name");
    return {for (final t in tables) '${t['name']}': '${await db.rawQuery('SELECT * FROM "${t['name']}" ORDER BY rowid')}'};
  }

  Future<void> failOn(String when) async => (await AppDatabase.instance.database)
      .execute("CREATE TEMP TRIGGER boom BEFORE INSERT ON $when BEGIN SELECT RAISE(ABORT, 'boom'); END");
  Future<void> heal() async => (await AppDatabase.instance.database).execute('DROP TRIGGER boom');

  Future<String> sell(Product p, double qty, {String customer = '', double? paid}) => SaleRepository.instance.saveSale(
        lines: [SaleLine(itemName: p.name, barcode: p.barcode, qty: qty, unit: p.unit, unitPrice: p.salePrice, cost: p.cost * qty, amount: p.salePrice * qty)],
        customerName: customer,
        discountInput: 0,
        paidInput: paid ?? p.salePrice * qty,
        saleType: 'retail',
        saleDateMillis: DateTime.now().millisecondsSinceEpoch,
      );

  group('shoe', () {
  final repo = ShoeRepository.instance;
  const draft = ShoeArticleDraft(article: '102', brand: 'Local', category: 'Casual', colors: ['Black', 'Navy'], sizes: ['8', '9'], cost: 700, salePrice: 1200);
  const opening = <String, double>{'Black|8': 10, 'Black|9': 10};

  test('naya article: beech mein ruk jaye to ek bhi size nahi banta', () async {
    final before = await snapshot();
    await failOn("products WHEN NEW.searchTag LIKE '%Navy%'");
    await expectLater(repo.createArticle(draft, opening: opening), throwsA(isA<DatabaseException>()));
    expect(await snapshot(), before);
    await heal();
    expect(await repo.createArticle(draft, opening: opening), draft.colors.length * draft.sizes.length);
  });

  test('rate, naam aur sale: aadhe size badal kar ruk jaye to sab pehle jaise', () async {
    await repo.createArticle(draft, opening: opening);
    final a = (await repo.articles()).single;
    final before = await snapshot();
    await failOn("products WHEN NEW.searchTag LIKE '%Navy%'");
    await expectLater(repo.updatePrices(a, salePrice: 1500), throwsA(isA<DatabaseException>()));
    await expectLater(repo.startSale(a, percent: 20), throwsA(isA<DatabaseException>()));
    await expectLater(repo.updateArticleInfo(a, article: 'Naya'), throwsA(isA<DatabaseException>()));
    expect(await snapshot(), before);
    await heal();
    expect(await repo.updatePrices(a, salePrice: 1500), 4);
  });

  test('exchange: naya bill na ban sake to wapsi bhi nahi hoti (naqad, udhaar, poora aur adhoora)', () async {
    await repo.createArticle(draft, opening: opening);
    final v = (await repo.articles()).single.variants;
    for (final (customer, qty, back) in const [('', 1.0, 1.0), ('Ali', 3.0, 2.0), ('Ali', 1.0, 1.0)]) {
      final inv = await sell(v[0].product, qty, customer: customer, paid: customer.isEmpty ? null : 100);
      final db = await AppDatabase.instance.database;
      final item = (await db.query('sale_items', where: 'invoice=?', whereArgs: [inv])).single['id'] as int;
      final before = await snapshot();
      await failOn('sale_items');
      await expectLater(repo.exchange(invoice: inv, saleItemId: item, newItem: v[1].product, qty: back), throwsA(isA<DatabaseException>()));
      expect(await snapshot(), before, reason: 'customer=$customer qty=$qty');
      await heal();
      final r = await repo.exchange(invoice: inv, saleItemId: item, newItem: v[1].product, qty: back);
      expect(r.newInvoice, isNotNull);
      expect((await db.query('sale_items', where: 'invoice=?', whereArgs: [r.newInvoice])).single['qty'], back);
    }
  });

  test('exchange do dafa dab jaye: doosri dafa rad, stock ek hi dafa badalta hai', () async {
    await repo.createArticle(draft, opening: opening);
    final v = (await repo.articles()).single.variants;
    final inv = await sell(v[0].product, 1);
    final db = await AppDatabase.instance.database;
    final item = (await db.query('sale_items', where: 'invoice=?', whereArgs: [inv])).single['id'] as int;
    Future<Object?> go() async {
      try {
        return await repo.exchange(invoice: inv, saleItemId: item, newItem: v[1].product);
      } catch (e) {
        return e;
      }
    }

    final out = await Future.wait([go(), go()]);
    expect(out.whereType<ArgumentError>().length, 1);
    expect((await ProductRepository.instance.find(v[0].product.barcode))!.stock, 10);
    expect((await ProductRepository.instance.find(v[1].product.barcode))!.stock, 9);
  });
  });

  test('naye item ka barcode pehle se ho to purana item nahi mitta (shoe)', () async {
    const p = Product(barcode: 'B1', name: 'Purana', salePrice: 10, stock: 5);
    await ProductRepository.instance.upsert(p, isNew: true);
    await expectLater(ProductRepository.instance.upsert(const Product(barcode: 'B1', name: 'Naya'), isNew: true), throwsStateError);
    expect((await ProductRepository.instance.find('B1'))!.name, 'Purana');
  });

  group('cloth', () {
  final repo = ClothRepository.instance;
  const draft = ClothArticleDraft(design: 'WW 990', brand: 'Gul', colors: ['Black', 'Navy'], cost: 3200, salePrice: 4500);
  const opening = <String, double>{'Black': 10, 'Navy': 10};

  test('naya article: beech mein ruk jaye to ek bhi size nahi banta', () async {
    final before = await snapshot();
    await failOn("products WHEN NEW.searchTag LIKE '%Navy%'");
    await expectLater(repo.createArticle(draft, opening: opening), throwsA(isA<DatabaseException>()));
    expect(await snapshot(), before);
    await heal();
    expect(await repo.createArticle(draft, opening: opening), draft.colors.length);
  });

  test('exchange: naya bill na ban sake to wapsi bhi nahi hoti (naqad, udhaar, poora aur adhoora)', () async {
    await repo.createArticle(draft, opening: opening);
    final v = (await repo.articles()).single.variants;
    for (final (customer, qty, back) in const [('', 1.0, 1.0), ('Ali', 3.0, 2.0), ('Ali', 1.0, 1.0)]) {
      final inv = await sell(v[0].product, qty, customer: customer, paid: customer.isEmpty ? null : 100);
      final db = await AppDatabase.instance.database;
      final item = (await db.query('sale_items', where: 'invoice=?', whereArgs: [inv])).single['id'] as int;
      final before = await snapshot();
      await failOn('sale_items');
      await expectLater(repo.exchange(invoice: inv, saleItemId: item, newItem: v[1].product, qty: back), throwsA(isA<DatabaseException>()));
      expect(await snapshot(), before, reason: 'customer=$customer qty=$qty');
      await heal();
      final r = await repo.exchange(invoice: inv, saleItemId: item, newItem: v[1].product, qty: back);
      expect(r.newInvoice, isNotNull);
      expect((await db.query('sale_items', where: 'invoice=?', whereArgs: [r.newInvoice])).single['qty'], back);
    }
  });

  test('exchange do dafa dab jaye: doosri dafa rad, stock ek hi dafa badalta hai', () async {
    await repo.createArticle(draft, opening: opening);
    final v = (await repo.articles()).single.variants;
    final inv = await sell(v[0].product, 1);
    final db = await AppDatabase.instance.database;
    final item = (await db.query('sale_items', where: 'invoice=?', whereArgs: [inv])).single['id'] as int;
    Future<Object?> go() async {
      try {
        return await repo.exchange(invoice: inv, saleItemId: item, newItem: v[1].product);
      } catch (e) {
        return e;
      }
    }

    final out = await Future.wait([go(), go()]);
    expect(out.whereType<ArgumentError>().length, 1);
    expect((await ProductRepository.instance.find(v[0].product.barcode))!.stock, 10);
    expect((await ProductRepository.instance.find(v[1].product.barcode))!.stock, 9);
  });
  });

  test('naye item ka barcode pehle se ho to purana item nahi mitta (cloth)', () async {
    const p = Product(barcode: 'B1', name: 'Purana', salePrice: 10, stock: 5);
    await ProductRepository.instance.upsert(p, isNew: true);
    await expectLater(ProductRepository.instance.upsert(const Product(barcode: 'B1', name: 'Naya'), isNew: true), throwsStateError);
    expect((await ProductRepository.instance.find('B1'))!.name, 'Purana');
  });

  test('khad / spray: doosre size ka batch mehfooz na ho to pehla size bhi nahi banta', () async {
    Business.notifier.value = Business.agri;
    const d = AgItemDraft(item: 'Confidor', group: AgGroup.insect, sizes: [
      AgSizeDraft(size: '100 ml', cost: 300, retail: 400, opening: 5, batch: 'B1', expiry: '2099-01-01'),
      AgSizeDraft(size: '250 ml', cost: 700, retail: 900, opening: 10, batch: 'B2', expiry: '2099-01-01'),
    ]);
    final before = await snapshot();
    await failOn("app_settings WHEN NEW.value LIKE '%B2%'");
    await expectLater(AgriRepository.instance.create(d), throwsA(isA<DatabaseException>()));
    expect(await snapshot(), before);
    await heal();
    expect(await AgriRepository.instance.create(d), 2);
  });

  test('hardware: naya item aur naam badalna adhoora nahi hota', () async {
    Business.notifier.value = Business.hardware;
    final hw = HardwareRepository.instance;
    const d = HwItemDraft(item: 'Pipe', sizes: [HwSizeDraft(size: '1', retail: 10, opening: 5), HwSizeDraft(size: '2', retail: 20, opening: 5)]);
    final empty = await snapshot();
    await failOn('products WHEN NEW.salePrice = 20');
    await expectLater(hw.create(d), throwsA(isA<DatabaseException>()));
    expect(await snapshot(), empty);
    await heal();
    expect(await hw.create(d), 2);
    final before = await snapshot();
    await failOn('products WHEN NEW.salePrice = 20');
    await expectLater(hw.rename((await hw.items()).single, item: 'Naya', group: HwGroup.sanitary), throwsA(isA<DatabaseException>()));
    expect(await snapshot(), before);
  });

  test('mobile khareed: bill na ban sake to mobile bhi stock list mein nahi aata; wallet aur commission ek saath', () async {
    Business.notifier.value = Business.mobile;
    final m = MobileDraft(tag: const MobileTag(brand: 'Samsung', model: 'A15'), imei1: '356938035643809', cost: 30000, salePrice: 35000);
    final before = await snapshot();
    await failOn('purchase_items');
    await expectLater(MobileRepository.instance.buy(mobiles: [m], supplierName: 'Ali', amountPaid: 1000), throwsA(isA<DatabaseException>()));
    expect(await snapshot(), before);
    await heal();
    await MobileRepository.instance.buy(mobiles: [m], supplierName: 'Ali', amountPaid: 1000);
    expect((await MobileRepository.instance.units()).single.inStock, isTrue);

    final cash = await snapshot();
    await failOn("cash_transactions WHEN NEW.reason LIKE 'Income:%'");
    Future<void> send() => WalletRepository.instance.record(service: WalletService.jazzcash, action: WalletAction.send, amount: 5000, commission: 50);
    await expectLater(send(), throwsA(isA<DatabaseException>()));
    expect(await snapshot(), cash);
    await heal();
    await send();
    expect((await WalletRepository.instance.day(DateTime.now())).entries.length, 2);
  });

  test('menu item: aakhri qadam ruk jaye to item adhoora nahi banta', () async {
    Business.notifier.value = Business.foodMilk;
    Future<String> save() => MenuRepository.instance.save(name: 'Biryani', section: MenuSection.milk, unit: 'plate', price: 300, halfPrice: 160);
    final before = await snapshot();
    await failOn('fm_menu');
    await expectLater(save(), throwsA(isA<DatabaseException>()));
    expect(await snapshot(), before);
    await heal();
    expect(await save(), isNotEmpty);
  });
}
