import 'dart:io';

import 'package:ah_developer_kiryana_store/db/ag_lots_repository.dart';
import 'package:ah_developer_kiryana_store/db/agency_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/payment_repository.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/db/purchase_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/supplier_repository.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/models/agency.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';
import 'package:ah_developer_kiryana_store/utils/expiry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Cola agency asli DB par: scheme, order -> bill, gaari ka load / hisaab, wasooli, kami, claim, report.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory dir;
  final repo = AgencyRepository.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('bt_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(dir.path);
    Session.username = 'malik';
    Session.displayName = 'Malik';
    Session.role = 'admin';
    Business.notifier.value = Business.agency;
  });
  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.displayName = '';
    Session.role = 'cashier';
    Business.notifier.value = '';
    await dir.delete(recursive: true);
  });

  /// 1.5 L: 6 bottle, laagat 600, shop 720 (bottle 120). 500 ml: 12 bottle, 480 / 600. Har ek 100 pack.
  Future<(BtItem, BtItem)> goods() async {
    expect(
        await repo.createItems(brand: 'Next', flavours: ['Cola'], sizes: const [
          BtSizeDraft(size: '1.5 L', perPack: 6, cost: 600, rate: 720, opening: 100),
          BtSizeDraft(size: '500 ml', perPack: 12, cost: 480, rate: 600, opening: 100),
        ]),
        2);
    final l = await repo.items();
    expect(l.map((i) => i.product.name), ['Next Cola 500 ml', 'Next Cola 1.5 L']);
    return (l[1], l[0]);
  }

  Future<double> stock(BtItem i) async => (await ProductRepository.instance.find(i.code))!.stock;
  Future<double> book() async {
    final db = await AppDatabase.instance.database;
    final r = await db.rawQuery("SELECT SUM(CASE type WHEN 'IN' THEN amount ELSE -amount END) AS t FROM cash_transactions WHERE method = 'cash'");
    return ((r.first['t'] as num?) ?? 0).toDouble();
  }

  Future<double> due(String shop) async => (await repo.shops()).firstWhere((s) => s.name == shop).due;

  Future<String> bill(String shop, Map<BtItem, double> packs, {double? paid, String load = '', String order = '', List<BtFree>? free, double discount = 0}) async {
    final lines = [for (final e in packs.entries) BtLine(e.key.code, e.key.product.name, e.value * e.key.perPack, e.key.product.salePrice)];
    final f = free ?? btFreeFor({for (final l in lines) l.code: l.qty}, await repo.itemMap(), await repo.schemes(), DateTime.now());
    final total = packs.entries.fold(0.0, (a, e) => a + e.value * e.key.product.salePrice) - discount;
    return repo.saveBill(shop: shop, loadId: load, orderId: order, lines: lines, free: f, paid: paid ?? total, discount: discount);
  }

  test('item: dobara likhne par duplicate nahi, qty ka matn, size ki tarteeb', () async {
    await goods();
    expect(await repo.createItems(brand: 'next', flavours: ['cola', 'Orange'], sizes: const [BtSizeDraft(size: '1.5 L', perPack: 6)]), 1);
    await expectLater(repo.createItems(brand: 'X', flavours: [], sizes: const [BtSizeDraft(size: '1 L', perPack: 0)]), throwsArgumentError);
    expect([btQty(75, 6), btQty(72, 6), btQty(3, 6), btQty(-9, 6), btQty(0, 6)], ['12 + 3', '12', '0 + 3', '-1 + 3', '0']);
    expect([btSizeMl('250ml'), btSizeMl('1.5 L'), btSizeMl('2.25 ltr')], [250, 1500, 2250]);
  });

  test('scheme: slab, khaas scheme pehle, khuli bottle nahi ginti, tareekh', () {
    Product p(String c, String s, double n) => Product(barcode: c, name: c, unit: btPack, secondaryUnit: btBottle, secondaryUnitQty: n, searchTag: BtTag.build(brand: 'N', flavour: c, size: s));
    final items = {for (final x in [p('a', '1.5 L', 6), p('b', '500 ml', 12)]) x.barcode: BtItem.of(x)!};
    final now = DateTime(2026, 12, 25, 10);
    BtScheme s(String m, double b, double f, {String unit = btPack, int to = 0, String code = '', bool co = true}) =>
        BtScheme(id: '$m$b', name: '', match: m, buy: b, free: f, freeUnit: unit, to: to, freeCode: code, byCompany: co);
    Map<String, double> run(Map<String, double> cart, List<BtScheme> l) => {for (final f in btFreeFor(cart, items, l, now)) f.item.code: f.qty};
    final all = s(BtScheme.matchAll, 10, 1);
    expect(run({'a': 25 * 6}, [all]), {'a': 12.0}); // 25 pack -> 2 pack
    expect(run({'a': 59}, [all]), isEmpty); // 9 pack + 5 bottle
    expect(run({'a': 35 * 6}, [all, s(BtScheme.matchAll, 25, 3)]), {'a': 24.0}); // 3 + 1
    expect(run({'a': 60, 'b': 120}, [all, s(BtScheme.matchSize('1.5 L'), 5, 2, unit: btBottle)]), {'a': 4.0, 'b': 12.0});
    expect(run({'a': 60}, [all, s(BtScheme.matchItem('a'), 10, 1, code: 'b')]), {'b': 12.0});
    expect(run({'a': 60}, [s(BtScheme.matchAll, 10, 1, to: DateTime(2026, 12, 24).millisecondsSinceEpoch)]), isEmpty);
    expect(run({'a': 60}, [s(BtScheme.matchAll, 10, 1, to: DateTime(2026, 12, 25).millisecondsSinceEpoch)]), {'a': 6.0});
    expect(btFreeFor({'a': 60}, items, [s(BtScheme.matchAll, 10, 1, co: false)], now).single.claim, 0);
  });

  test('bill: muft maal stock se nikalta hai, raqam mein nahi; laagat munafe mein', () async {
    final (big, _) = await goods();
    await repo.saveScheme(BtScheme(id: 's', name: '', buy: 10, free: 1));
    final inv = await bill('Ali Store', {big: 20}, paid: 10000);
    expect(await stock(big), (100 - 22) * 6);
    expect(await due('Ali Store'), 4400);
    final r = await repo.report(0, 1 << 52);
    expect([r.total.packs, r.total.freePacks, r.total.sale, r.total.cost, r.total.credit], [20, 2, 14400, 22 * 600, 4400]);
    expect(await repo.unclaimedScheme(), 1200);
    expect(SyncQueueHelper.isSyncedAppSettingKey('bt:bill:$inv'), isTrue);
    // Bill wapas => claim aur report se bhi nikal gaya.
    await SaleRepository.instance.returnSale(inv);
    expect(await repo.unclaimedScheme(), 0);
    expect((await repo.report(0, 1 << 52)).total.sale, 0);
    expect(await stock(big), 600);
  });

  test('khuli bottle: 2 pack + 3 bottle ka rate aur stock', () async {
    final (big, _) = await goods();
    await repo.saveBill(shop: '', lines: [BtLine(big.code, 'x', 15, 720)], free: const [], paid: 1800);
    expect(await stock(big), 585);
    expect((await repo.report(0, 1 << 52)).total.sale, 1800);
  });

  test('order: bill ek hi dafa, maal ki list mein muft bhi', () async {
    final (big, small) = await goods();
    await repo.saveScheme(BtScheme(id: 's', name: '', match: BtScheme.matchSize('1.5 L'), buy: 10, free: 1));
    final shop = await repo.addShop(name: 'Bismillah', phone: '0300');
    final o = await repo.saveOrder(shop: shop.name, shopKey: shop.key, lines: [BtLine(big.code, 'a', 60, 700), BtLine(small.code, 'b', 24, 600)]);
    expect(await stock(big), 600); // order se stock nahi hilta
    expect(await repo.needFor([o]), {big.code: 66.0, small.code: 24.0});
    expect((await repo.visitsToday())[shop.key], BtVisit.order);
    await bill('Bismillah', {big: 10}, order: o.id);
    expect(await repo.orders(), isEmpty);
    expect((await repo.visitsToday())[shop.key], BtVisit.bill);
    await expectLater(bill('Bismillah', {big: 10}, order: o.id), throwsStateError);
    await expectLater(repo.cancelOrder(o), throwsStateError);
    expect(await stock(big), 534); // doosri koshish se kuch nahi hila
  });

  test('gaari: load, bill, wasooli, kharcha; shaam ko kami salesman ke zimme; dobara kholna sab wapas', () async {
    final (big, small) = await goods();
    await bill('Purana Shop', {small: 5}, paid: 0); // purana udhaar 3000
    final route = await repo.saveRoute(name: 'Adda', days: [1, 4], salesman: 'Bilal');
    final l = await repo.saveLoad(salesman: 'Bilal', routeId: route.id, lines: {big.code: 240, small.code: 120});
    expect(await stock(big), 600);
    expect((await repo.onVans())[big.code], 240);
    await expectLater(repo.saveLoad(salesman: 'bilal', lines: {big.code: 6}), throwsStateError); // ek waqt ek gaari

    await bill('Dukaan A', {big: 10}, load: l.id); // 7200 naqad
    await bill('Dukaan B', {big: 5, small: 2}, paid: 1000, load: l.id); // 4800, 1000 naqad
    final old = (await repo.shops()).firstWhere((s) => s.name == 'Purana Shop');
    await repo.receive(old, 2000, loadId: l.id);
    await repo.receive(old, 500, method: 'bank', loadId: l.id);
    await repo.spend(l.id, category: 'Diesel / Petrol', amount: 700);
    expect(await due('Purana Shop'), 500);

    var v = await repo.view((await repo.load(l.id))!);
    expect([v.sale, v.saleCash, v.gotCash, v.gotBank, v.spent, v.cashDue, v.credit], [12000, 8200, 2000, 500, 700, 9500, 3800]);
    expect([v.left(big.code), v.left(small.code)], [150, 96]);
    final before = await book();

    // 1.5 L ka 1 pack + 2 bottle kam, cash 300 kam.
    final done = await repo.closeLoad(l.id, back: {big.code: 142, small.code: 96}, cashGiven: 9200, chargeGoods: true);
    expect(done.short, {big.code: 8.0});
    expect(await stock(big), 600 - 90 - 8);
    expect(await book(), before - 300);
    final d = (await repo.dues()).single;
    expect([d.salesman, d.cash, d.goods], ['Bilal', 300, 960]); // 8 x 120
    expect(await repo.onVans(), isEmpty);
    await expectLater(bill('Dukaan A', {big: 1}, load: l.id), throwsStateError); // band gaari
    await expectLater(repo.closeLoad(l.id, back: {}, cashGiven: 0), throwsStateError);

    await repo.reopenLoad(l.id);
    expect(await stock(big), 510);
    expect(await book(), before);
    expect(await repo.dues(), isEmpty);
    v = await repo.view((await repo.load(l.id))!);
    expect([v.load.closed, v.cashDue], [false, 9500]);

    await repo.closeLoad(l.id, back: {big.code: 142, small.code: 96}, cashGiven: 9200, chargeGoods: true);
    await expectLater(repo.recover('Bilal', 5000), throwsStateError);
    await repo.recover('bilal', 1000);
    expect((await repo.dues()).fold(0.0, (a, x) => a + x.cash), 0);
    expect((await repo.dues()).fold(0.0, (a, x) => a + x.goods), 260);
    // Munafa: kami / wapsi income nahi gini jati.
    final db = await AppDatabase.instance.database;
    expect(await db.query('cash_transactions', where: "reason LIKE 'Income:%'"), isEmpty);
  });

  test('gaari: godown se zyada, bikne se kam load; bina bill wali hi mit sakti hai; payment mite to hisaab theek', () async {
    final (big, _) = await goods();
    final db = await AppDatabase.instance.database;
    await db.insert('app_settings', {'key': 'allow_short_stock_sale', 'value': '0'});
    await expectLater(repo.saveLoad(salesman: 'Ali', lines: {big.code: 606}), throwsStateError);
    final a = await repo.saveLoad(salesman: 'Ali', lines: {big.code: 400});
    await expectLater(repo.saveLoad(salesman: 'Umar', lines: {big.code: 300}), throwsStateError); // sirf 200 godown mein
    await bill('Shop', {big: 10}, paid: 0, load: a.id);
    await expectLater(repo.saveLoad(id: a.id, salesman: 'Ali', lines: {big.code: 54}), throwsStateError);
    await repo.saveLoad(id: a.id, salesman: 'Ali', lines: {big.code: 600}); // 540 stock + 60 bika
    await expectLater(repo.deleteLoad(a), throwsStateError);
    final s = (await repo.shops()).firstWhere((s) => s.name == 'Shop');
    await repo.receive(s, 8000, loadId: a.id); // 7200 bill + 800 advance
    expect(await due('Shop'), -800);
    expect((await repo.view((await repo.load(a.id))!)).gotCash, 8000);
    final pays = await PaymentRepository.instance.report();
    await PaymentRepository.instance.delete(payment: pays.firstWhere((p) => p.payment.amount == 800).payment, isCustomer: true);
    expect((await repo.view((await repo.load(a.id))!)).gotCash, 7200);
  });

  test('salesman (cashier): bill aur wasooli kar sakta hai, load / scheme / hisaab band nahi', () async {
    final (big, _) = await goods();
    final l = await repo.saveLoad(salesman: 'Bilal', lines: {big.code: 60});
    Session.role = 'cashier';
    Session.username = 'bilal';
    Session.displayName = 'Bilal';
    await bill('Shop', {big: 2}, load: l.id);
    expect((await repo.openLoadOf(AgencyRepository.me()))!.id, l.id);
    for (final f in [
      () => repo.closeLoad(l.id, back: {}, cashGiven: 0),
      () => repo.saveLoad(salesman: 'Bilal', lines: {big.code: 6}),
      () => repo.saveScheme(const BtScheme(id: 'x', name: '', buy: 1, free: 1)),
      () => repo.addShop(name: 'N', opening: 500),
      () => repo.reopenLoad(l.id),
    ]) {
      await expectLater(f(), throwsStateError);
    }
    expect((await repo.report(0, 1 << 52)).bySalesman.single.name, 'Bilal');
  });

  test('claim: scheme ka claim ek dafa, company khate se katta hai', () async {
    final (big, _) = await goods();
    await repo.saveScheme(BtScheme(id: 's', name: '', buy: 10, free: 1));
    await bill('Shop', {big: 10});
    await PartyRepository.instance.addSupplier(name: 'Next Cola', phone: '', openingBalance: 50000);
    await repo.addClaim(kind: BtClaim.scheme, amount: await repo.unclaimedScheme());
    expect(await repo.unclaimedScheme(), 0);
    final c = (await repo.claims()).single;
    final cash = await book();
    final s = (await SupplierRepository.instance.listAll()).single;
    await repo.receiveClaim(c, 600, supplierId: s.id, supplier: s.name);
    expect(await book(), cash); // cash nahi aaya, khata kam hua
    expect(await PartyRepository.instance.closingBalance(isCustomer: false, partyId: s.id!), 49400);
    await expectLater(repo.receiveClaim(c, 600), throwsStateError);
    await expectLater(repo.deleteClaim((await repo.claims()).single), throwsStateError);
  });

  test('expiry: pehle purana maal nikla mana jata hai, expire nahi bikta', () async {
    final (big, small) = await goods();
    String day(int d) => formatExpiryForStorage(DateTime.now().add(Duration(days: d)));
    expect(needsBatch(big.product), isTrue);
    final lots = AgLotsRepository.instance;
    await lots.add(barcode: big.code, qty: 300, expiry: day(10));
    await lots.add(barcode: big.code, qty: 300, expiry: day(80));
    await bill('Shop', {big: 40}); // 240 bottle purane batch se
    expect((await lots.expiring()).single.left, 60);
    // 500 ml: 40 pack expire ho chuke, 60 theek.
    await lots.add(barcode: small.code, qty: 480, expiry: day(-5));
    await lots.add(barcode: small.code, qty: 720, expiry: day(80));
    await expectLater(bill('Shop', {small: 61}), throwsStateError);
    await bill('Shop', {small: 60});
  });

  test('route / chiller: naam badalne par dukaan route par rehti hai', () async {
    await goods();
    final r = await repo.saveRoute(name: 'Bhikhi');
    await expectLater(repo.saveRoute(name: 'bhikhi '), throwsStateError);
    await repo.addShop(name: 'A', routeId: r.id);
    await repo.addShop(name: 'B', routeId: r.id);
    var l = await repo.shops(routeId: r.id);
    await repo.reorder([l[1], l[0]]);
    l = await repo.shops(routeId: r.id);
    expect(l.map((s) => s.name), ['B', 'A']);
    await PartyRepository.instance.updateCustomer(l.first.customer.copyWith(name: 'B Naya'));
    expect((await repo.shops(routeId: r.id)).first.name, 'B Naya');
    final c = BtChiller(id: 'c1', model: '1 door', serial: 'S1', shopKey: l.first.key, shop: 'B', givenAt: 1);
    await repo.saveChiller(c);
    await expectLater(repo.saveChiller(const BtChiller(id: 'c2', model: 'x', serial: 's1')), throwsStateError);
    await expectLater(repo.saveChiller(c.copyWith(deleted: true)), throwsStateError);
    await repo.deleteRoute(r);
    expect((await repo.shops(routeId: '')).length, 2);
  });

  test('purchase: Next Cola se maal aaya to stock pack mein barhta hai', () async {
    final (big, _) = await goods();
    await PurchaseRepository.instance.savePurchase(supplierName: 'Next Cola', amountPaid: 0, purchaseDateMillis: DateTime.now().millisecondsSinceEpoch,
        lines: [PurchaseLine(itemName: big.product.name, barcode: big.code, qty: 50, unit: btPack, rate: 600, amount: 30000)]);
    expect(await stock(big), 900);
  });
}
