import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/customer_repository.dart';
import 'package:ah_developer_kiryana_store/db/hardware_repository.dart';
import 'package:ah_developer_kiryana_store/db/hw_records_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/models/hardware.dart';
import 'package:ah_developer_kiryana_store/models/hw_records.dart';
import 'package:ah_developer_kiryana_store/models/party.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/screens/hardware_stock_report_screen.dart' show orderListText;
import 'package:ah_developer_kiryana_store/services/sale_hold_recall.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/utils/bill_text.dart';
import 'package:ah_developer_kiryana_store/utils/quote_slip.dart';
import 'package:ah_developer_kiryana_store/utils/sale_cart.dart';

/// Hardware module asli DB par: size / unit / teen rate, company rate update, quotation, site, mistri.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  final hw = HardwareRepository.instance;
  final rec = HwRecordsRepository.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('hanna_hw_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(dir.path);
    Session.username = 'hw-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await dir.delete(recursive: true);
  });

  const wire = HwItemDraft(
    item: 'Copper Wire',
    company: 'Pakistan Cables',
    group: HwGroup.electric,
    unit: HwUnit.meter,
    pack: 'coil',
    packQty: 90,
    reorder: 45,
    sizes: [
      HwSizeDraft(size: '7/0.029', cost: 80, retail: 100, wholesale: 95, contractor: 90, opening: 180),
      HwSizeDraft(size: '3/0.029', cost: 40, retail: 50, wholesale: 47, opening: 30),
    ],
  );

  Future<HwItem> wireItem() async {
    await hw.create(wire);
    return (await hw.items()).single;
  }

  SaleLine line(HwVariant v, double qty, {String? unit, double? rate}) {
    final u = unit ?? v.unit;
    final r = rate ?? v.product.fromPrimaryUnitRate(v.product.salePrice, u);
    return SaleLine(
        itemName: v.product.name, barcode: v.product.barcode, qty: qty, unit: u, unitPrice: r,
        cost: v.costPerUnit * v.product.toSmallestUnits(qty, u), amount: qty * r, mainUnit: v.product.unit,
        secondaryUnit: v.product.secondaryUnit, secondaryUnitQty: v.product.secondaryUnitQty);
  }

  Future<String> sell(List<SaleLine> lines, {String customer = '', double paid = 0}) => SaleRepository.instance.saveSale(
        lines: lines,
        customerName: customer,
        discountInput: 0,
        paidInput: paid,
        saleType: 'retail',
        saleDateMillis: DateTime.now().millisecondsSinceEpoch,
        overrideCreditLimit: true,
      );

  Future<double> count(String sql) async =>
      ((await (await AppDatabase.instance.database).rawQuery(sql)).first.values.first as num? ?? 0).toDouble();

  test('size ki tarteeb aur list', () {
    expect((['2"', '1/2"', '1-1/4"', '3/4"', '1"']..sort(compareHwSizes)), ['1/2"', '3/4"', '1"', '1-1/4"', '2"']);
    expect((['Drum', 'Quarter', 'Gallon']..sort(compareHwSizes)), ['Quarter', 'Gallon', 'Drum']);
    expect((['7/0.044', '3/0.029', '7/0.029']..sort(compareHwSizes)), ['3/0.029', '7/0.029', '7/0.044']);
    expect(parseHwList('1/2", 3/4" ,1/2",, 1"'), ['1/2"', '3/4"', '1"']);
    expect(hwName('Dadex Pipe', company: 'Dadex', size: '1"'), 'Dadex Pipe 1"');
  });

  test('coil / meter: rate, stock, default unit, aadha meter, dobara banane par sirf naya size', () async {
    final a = await wireItem();
    expect(a.title, 'Pakistan Cables Copper Wire');
    expect([for (final v in a.variants) v.size], ['3/0.029', '7/0.029']);
    final v = a.variants.last;
    expect(v.product.unit, 'coil');
    expect(v.product.salePrice, 9000); // 100 x 90
    expect(v.retail, 100);
    expect(v.contractor, 90);
    expect(v.stockLabel(), '2 coil');
    expect(defaultUnitFor(v.product), 'meter');
    expect(v.product.isValidSmallestQty(7.5), isTrue);
    expect(a.variants.first.isLow, isTrue); // 30 <= 45
    expect(v.isLow, isFalse);
    expect(a.variants.map((x) => x.product.barcode).toSet().length, 2);

    expect(await hw.create(const HwItemDraft(
        item: 'copper wire', company: 'pakistan cables', unit: HwUnit.meter,
        sizes: [HwSizeDraft(size: '7/0.029', retail: 1, opening: 999), HwSizeDraft(size: '7/0.044', retail: 200)])), 1);
    final b = (await hw.items()).single;
    expect(b.variants.length, 3);
    expect(b.variants.firstWhere((x) => x.size == '7/0.029').stock, 180);
    await expectLater(
        hw.create(const HwItemDraft(item: 'Copper Wire', company: 'Pakistan Cables', unit: 'kg', sizes: [HwSizeDraft(size: 'x', retail: 1)])),
        throwsStateError);
  });

  test('coil aur meter dono mein sale: stock aur best seller ek hi unit mein', () async {
    final v = (await wireItem()).variants.last;
    await sell([line(v, 1, unit: 'coil'), line(v, 7.5)], paid: 9750);
    final now = (await hw.items()).single.variants.last;
    expect(now.stock, 82.5);
    final s = (await hw.sales()).single;
    expect(s.qty, 97.5);
    expect(s.amount, 9750);
  });

  test('paint: shade x dabba; feet aur sqft fractional; sirf admin', () async {
    await hw.create(const HwItemDraft(item: 'Weather Shield', company: 'ICI', group: HwGroup.paint, sizes: [
      HwSizeDraft(shade: 'White', size: 'Gallon', retail: 4000),
      HwSizeDraft(shade: 'White', size: 'Quarter', retail: 1100),
      HwSizeDraft(shade: 'Sky', size: 'Gallon', retail: 4200),
    ]));
    final a = (await hw.items()).single;
    expect([for (final v in a.variants) v.label], ['Sky • Gallon', 'White • Quarter', 'White • Gallon']);
    expect(a.variants.last.product.name, 'ICI Weather Shield White Gallon');
    expect(const Product(barcode: 'x', name: 'x', unit: 'feet').isFractionalUnit(), isTrue);
    expect(const Product(barcode: 'x', name: 'x', unit: 'pcs').isFractionalUnit(), isFalse);
    Session.role = 'cashier';
    await expectLater(hw.create(wire), throwsStateError);
  });

  test('company rate: %, gol karna, cost alag, sasti cheez, nuqsan ki warning', () async {
    final a = await wireItem();
    await hw.create(const HwItemDraft(item: 'Pech', sizes: [HwSizeDraft(size: '1"', cost: 1.5, retail: 2)]));
    final wires = a.variants;
    var rows = planHwRates(wires, value: 7, percent: true,
        kinds: {HwRateKind.retail, HwRateKind.wholesale, HwRateKind.contractor});
    expect(rows.length, 2);
    expect(await hw.applyRates(rows), 2);
    final v = (await hw.items()).firstWhere((i) => i.item == 'Copper Wire').variants.last;
    expect(v.retail, closeTo(107, 1e-6));
    expect(v.wholesale, closeTo(102, 1e-6)); // 101.65 -> 102
    expect(v.contractor, closeTo(96, 1e-6));
    expect(v.costPerUnit, 80);
    expect(v.product.ratesAt, greaterThan(0));
    expect(v.stock, 180);
    // 3/0.029 ka thekedar rate set nahi tha — 0 hi rahe.
    expect((await hw.items()).firstWhere((i) => i.item == 'Copper Wire').variants.first.contractor, 0);

    final pech = (await hw.items()).firstWhere((i) => i.item == 'Pech').variants;
    rows = planHwRates(pech, value: 10, percent: true, kinds: {HwRateKind.retail});
    expect(rows.single.newPer(HwRateKind.retail), closeTo(2.2, 1e-9));
    rows = planHwRates(pech, value: -1, percent: false, kinds: {HwRateKind.retail});
    expect(rows.single.belowCost, isTrue);
    expect(planHwRates(pech, value: 0, percent: true, kinds: {HwRateKind.retail}), isEmpty);
  });

  test('naam badalna: barcode aur stock wahi, takrao mana', () async {
    final a = await wireItem();
    await hw.create(const HwItemDraft(item: 'Bulb', sizes: [HwSizeDraft(retail: 5)]));
    await hw.rename(a, item: 'Cable', company: 'PCL', group: HwGroup.electric);
    final b = (await hw.items()).firstWhere((i) => i.item == 'Cable');
    expect(b.variants.last.product.name, 'PCL Cable 7/0.029');
    expect(b.variants.last.product.barcode, a.variants.last.product.barcode);
    expect(b.variants.last.stock, 180);
    await expectLater(hw.rename(b, item: 'Bulb', group: HwGroup.electric), throwsStateError);
  });

  test('quotation: kuch nahi badalta, sale par number lag jata hai, sync mein jati hai', () async {
    final v = (await wireItem()).variants.last;
    final q = await rec.addQuote((id, now) => HwQuote(
          id: id,
          createdAt: now,
          draft: HeldSaleDraft(
              customerName: 'Ali', isWholesale: false, isShopkeeper: true, isCash: false, discountText: '50', lines: [line(v, 10)]),
          validDays: 3,
        ));
    expect(await count('SELECT COUNT(*) FROM sales'), 0);
    expect((await hw.items()).single.variants.last.stock, 180);
    final back = (await rec.quotes()).single;
    expect(back.totals.total, 950);
    expect(back.draft.isShopkeeper, isTrue);
    expect(back.lines.single.qty, 10);
    expect(back.expired(DateTime.now()), isFalse);
    expect(back.expired(DateTime.now().add(const Duration(days: 4))), isTrue);
    expect(quoteText(back, shopName: 'Dukaan'), allOf(contains('Total: Rs 950'), contains(q.number)));
    expect(await count("SELECT COUNT(*) FROM sync_queue WHERE entityType='app_setting' AND entityId LIKE '%hw:quote:%'"), greaterThan(0));
    await rec.markSold(q.id, 'INV-1');
    expect((await rec.quotes()).single.invoice, 'INV-1');
    await rec.deleteQuote(q);
    expect(await rec.quotes(), isEmpty);
  });

  test('site: alag hisaab, wasooli purane bill pehle, zyada raqam advance, wapsi', () async {
    final v = (await wireItem()).variants.last;
    await CustomerRepository.instance.insert(Customer(name: 'Ali Builders'));
    final dha = await rec.addSite(customer: 'Ali Builders', name: 'DHA');
    final johar = await rec.addSite(customer: 'Ali Builders', name: 'Johar Town');
    await expectLater(rec.addSite(customer: 'ali builders', name: 'dha'), throwsStateError);

    final i1 = await sell([line(v, 10)], customer: 'Ali Builders'); // 1000
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final i2 = await sell([line(v, 20)], customer: 'Ali Builders', paid: 500); // 2000
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final i3 = await sell([line(v, 5)], customer: 'Ali Builders'); // 500
    await rec.setLink(i1, HwBillLink(siteId: dha.id));
    await rec.setLink(i2, HwBillLink(siteId: dha.id));
    await rec.setLink(i3, HwBillLink(siteId: johar.id));

    Future<HwSiteSummary> sum(HwSite s) async => (await rec.siteSummaries()).firstWhere((x) => x.site.id == s.id);
    var d = await sum(dha);
    expect([d.total, d.paid, d.due], [3000, 500, 2500]);
    expect((await sum(johar)).due, 500);

    await rec.receiveForSite(d, 1200);
    d = await sum(dha);
    expect(d.bills.firstWhere((b) => b.invoice == i1).due, 0);
    expect(d.bills.firstWhere((b) => b.invoice == i2).due, 1300);
    expect((await sum(johar)).due, 500); // doosri site nahi chheri
    expect(await count("SELECT balance FROM customers WHERE name='Ali Builders'"), 1800);

    await rec.receiveForSite(d, 1500); // 1300 + 200 advance
    expect((await sum(dha)).due, 0);
    expect(await count("SELECT balance FROM customers WHERE name='Ali Builders'"), 300);

    await SaleRepository.instance.returnSale(i3);
    expect((await sum(johar)).bills, isEmpty);
    await expectLater(rec.deleteSite(dha), throwsStateError);
    await rec.deleteSite(johar);
    expect((await rec.sites()).map((s) => s.name), ['DHA']);
    expect(await rec.siteNameOf(i1), 'DHA');
    await rec.saveSite(dha.copyWith(closed: true));
    expect(await rec.openSitesOf('Ali Builders'), isEmpty);
  });

  test('mistri: commission, adaigi kharche aur cash mein, undo dono hata de', () async {
    final v = (await wireItem()).variants.last;
    final m = await rec.addMistri(name: 'Rafiq', trade: 'Plumber', percent: 5);
    final inv = await sell([line(v, 20)], paid: 2000);
    await rec.setLink(inv, HwBillLink(mistriId: m.id, percent: 5));
    await rec.saveMistri(m.copyWith(percent: 10)); // purane bill ka % nahi badalta
    Future<HwMistriSummary> s() async => (await rec.mistriSummaries()).firstWhere((x) => x.mistri.id == m.id);
    expect((await s()).earned, 100);
    await rec.payMistri(m, 60);
    expect((await s()).balance, 40);
    expect(await count("SELECT SUM(amount) FROM expenses WHERE category='Mistri Commission'"), 60);
    expect(await count("SELECT COUNT(*) FROM cash_transactions WHERE type='OUT' AND amount=60"), 1);
    await rec.undoMistriPayment((await s()).payments.single);
    expect((await s()).balance, 100);
    expect(await count('SELECT COUNT(*) FROM expenses'), 0);
    expect(await count("SELECT COUNT(*) FROM cash_transactions WHERE type='OUT' AND amount=60"), 0);
    // Mitaya hua mistri: hisaab baqi ho to nazar aata rahe, bill par chunne mein nahi.
    await rec.saveMistri(m.copyWith(deleted: true));
    expect((await s()).balance, 100);
    expect(await rec.mistris(), isEmpty);
    Session.role = 'cashier';
    await expectLater(rec.payMistri(m, 10), throwsStateError);
  });

  test('hold: site aur mistri saath; bina in ke purani shakal', () {
    const d = HeldSaleDraft(customerName: 'A', isWholesale: true, isCash: true, discountText: '', lines: [], siteId: 's', mistriPercent: 2.5, mistriId: 'm');
    final b = decodeHold(encodeHold(d));
    expect([b.siteId, b.mistriId, b.mistriPercent, b.isWholesale], ['s', 'm', 2.5, true]);
    expect(decodeHold('A\u0001Retail\u0001CASH\u0001').siteId, '');
  });

  test('bill par site, mangwane ki list, sariya wazan', () async {
    String bill(String site) => buildSaleBillText(shopName: 'X', invoice: '1', date: DateTime(2026), customer: 'Ali',
        site: site, lines: const [], subtotal: 0, discount: 0, total: 0, paid: 0);
    expect(bill('DHA'), contains('Site: DHA'));
    expect(bill(''), isNot(contains('Site')));
    await wireItem();
    expect(orderListText(await hw.items()), allOf(contains('*Pakistan Cables*'), contains('Copper Wire 3/0.029  (30 meter left)')));
    // 4 sutar (12.7 mm) 40 feet: 12.7^2 / 162 x 12.192 m = 12.14 kg
    expect(sariyaKg(mm: sutarToMm(4), feet: 40), closeTo(12.14, 0.01));
    expect(sariyaKg(mm: 0, feet: 40), 0);
  });
}
