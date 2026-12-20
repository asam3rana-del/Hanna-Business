import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/ag_lots_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/customer_repository.dart';
import 'package:ah_developer_kiryana_store/db/agri_repository.dart';
import 'package:ah_developer_kiryana_store/db/ag_records_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/purchase_history_repository.dart';
import 'package:ah_developer_kiryana_store/db/purchase_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_adjustment_repository.dart';
import 'package:ah_developer_kiryana_store/models/ag_lots.dart';
import 'package:ah_developer_kiryana_store/models/agri.dart';
import 'package:ah_developer_kiryana_store/models/ag_records.dart';
import 'package:ah_developer_kiryana_store/models/party.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/screens/agri_stock_report_screen.dart' show orderListText;
import 'package:ah_developer_kiryana_store/services/sale_hold_recall.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/services/slip_pdf_service.dart';
import 'package:ah_developer_kiryana_store/utils/bill_doc.dart';
import 'package:ah_developer_kiryana_store/utils/expiry.dart';
import 'package:ah_developer_kiryana_store/utils/ag_quote_slip.dart';
import 'package:ah_developer_kiryana_store/utils/receipt_lines.dart';
import 'package:ah_developer_kiryana_store/utils/slip_pdf_data.dart';
import 'package:ah_developer_kiryana_store/utils/sale_cart.dart';

/// Agri module asli DB par: bori / kilo, teen rate, batch + expiry, fasal khata, quotation, agent.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  final lots = AgLotsRepository.instance;
  final hw = AgriRepository.instance;
  final rec = AgRecordsRepository.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('hanna_ag_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(dir.path);
    Session.username = 'hw-admin';
    Session.role = 'admin';
    Business.notifier.value = Business.agri;
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await dir.delete(recursive: true);
  });

  const urea = AgItemDraft(
    item: 'Urea',
    company: 'Engro',
    unit: AgUnit.kg,
    pack: AgUnit.bag,
    packQty: 50,
    ratePerPack: true,
    reorder: 5,
    formula: '46-0-0',
    sizes: [AgSizeDraft(size: '50 kg', cost: 4000, retail: 4433, wholesale: 4300, fasal: 4900, opening: 10)],
  );

  String day(int d) => formatExpiryForStorage(DateTime.now().add(Duration(days: d)));

  Future<AgVariant> bag() async {
    await hw.create(urea);
    return (await hw.items()).firstWhere((i) => i.item == 'Urea').variants.single;
  }

  /// 20 botal, batch B1 (jald expire 10) aur B2 (10).
  Future<AgVariant> spray() async {
    await hw.create(AgItemDraft(
        item: 'Confidor', company: 'Bayer', group: AgGroup.insect, formula: 'Imidacloprid 25% WP', use: 'Kapas',
        sizes: [AgSizeDraft(size: '250 ml', cost: 700, retail: 900, fasal: 1000, opening: 10, batch: 'B2', expiry: day(400))]));
    final v = (await hw.items()).firstWhere((i) => i.item == 'Confidor').variants.single;
    await StockAdjustmentRepository.instance.save(v.product.barcode, AdjustmentKind.correctionAdd, 10);
    await lots.add(barcode: v.product.barcode, qty: 10, batch: 'B1', expiry: day(40));
    return (await hw.items()).firstWhere((i) => i.item == 'Confidor').variants.single;
  }

  Future<Map<String, double>> left(AgVariant v) async =>
      {for (final r in (await lots.stock())[v.product.barcode]!.rows) r.lot.batch: r.left};

  SaleLine line(AgVariant v, double qty, {String? unit, double? rate}) {
    final u = unit ?? v.rateUnit;
    final r = rate ?? v.product.fromPrimaryUnitRate(v.product.salePrice, u);
    final n = v.product.toSmallestUnits(qty, u);
    return SaleLine(
        itemName: v.product.name, barcode: v.product.barcode, qty: qty, unit: u, unitPrice: r,
        cost: n * v.product.fromPrimaryUnitRate(v.product.cost, v.unit), amount: qty * r, mainUnit: v.product.unit,
        secondaryUnit: v.product.secondaryUnit, secondaryUnitQty: v.product.secondaryUnitQty);
  }

  Future<String> sell(List<SaleLine> lines, {String customer = '', double paid = 0, String? edit}) async {
    final i = await SaleRepository.instance.saveSale(
      lines: lines,
      customerName: customer,
      discountInput: 0,
      paidInput: paid,
      saleType: 'retail',
      saleDateMillis: DateTime.now().millisecondsSinceEpoch,
      overrideCreditLimit: true,
      editInvoice: edit,
    );
    await lots.allocate(i);
    return i;
  }

  Future<double> count(String sql) async =>
      ((await (await AppDatabase.instance.database).rawQuery(sql)).first.values.first as num? ?? 0).toDouble();

  test('packing ki tarteeb, naam, formula, season, acre', () {
    expect((['1 litre', '250 ml', '100 ml']..sort(compareAgSizes)), ['100 ml', '250 ml', '1 litre']);
    expect((['1 kg', '500 g', '50 kg']..sort(compareAgSizes)), ['500 g', '1 kg', '50 kg']);
    expect(parseAgList('250 ml, 500 ml ,250 ML,, 1 litre'), ['250 ml', '500 ml', '1 litre']);
    expect(agKgOf('25 Kg'), 25);
    expect(agKgOf('250 ml'), null);
    expect(agFormulaKey('Imidacloprid 25% WP'), agFormulaKey('imidacloprid 25 wp'));
    expect(agSeason(DateTime(2026, 12, 19)), 'Rabi 2026-27');
    expect(agSeason(DateTime(2027, 2)), 'Rabi 2026-27');
    expect(agSeason(DateTime(2027, 5)), 'Kharif 2027');
    expect(acreNeed(acres: 5, perAcre: 75, pack: 50), (total: 375.0, packs: 8));
    expect(acreNeed(acres: 2, perAcre: 250, pack: 250), (total: 500.0, packs: 2));
    expect(acreNeed(acres: 4 * agLandUnits['kanal']!, perAcre: 100).total, 50);
    expect(acreNeed(acres: 0, perAcre: 5, pack: 1).packs, 0);
  });

  test('khad: rate bori par bilkul wahi, khula kilo bhi bikta hai', () async {
    final v = await bag();
    expect(v.product.name, 'Engro Urea 50 kg');
    expect(v.product.salePrice, 4433); // 50 se taqseem ho kar paise na bigrein
    expect([v.retail, v.wholesale, v.fasal, v.costPerUnit], [4433, 4300, 4900, 4000]);
    expect(v.rateUnit, 'bag');
    expect(v.stock, 500);
    expect(v.stockInRateUnit, 10);
    expect(v.stockValue, closeTo(40000, 0.01));
    expect(v.product.reorderLevel, 250);
    expect(defaultUnitFor(v.product), 'bag');
    await sell([line(v, 2), line(v, 12.5, unit: 'kg')], paid: 20000);
    final n = (await hw.items()).single.variants.single;
    expect(n.stock, 387.5);
    final s = (await hw.sales()).single;
    expect(s.qty, 112.5);
  });

  test('beej: kism x packing; formula se talash aur doosri company', () async {
    await hw.create(const AgItemDraft(item: 'Gandum Beej', group: AgGroup.seed, unit: AgUnit.bag, sizes: [
      AgSizeDraft(variety: 'Dilkash', size: '50 kg', retail: 7000),
      AgSizeDraft(variety: 'Akbar', size: '50 kg', retail: 6800),
    ]));
    final g = (await hw.items()).single;
    expect([for (final v in g.variants) v.product.name], ['Gandum Beej Akbar 50 kg', 'Gandum Beej Dilkash 50 kg']);
    await spray();
    await hw.create(const AgItemDraft(item: 'Imidor', company: 'Local', group: AgGroup.insect, formula: 'imidacloprid 25 wp',
        sizes: [AgSizeDraft(size: '250 ml', retail: 600)]));
    final all = await hw.items();
    final c = all.firstWhere((i) => i.item == 'Confidor');
    expect(sameFormula(c, all).map((i) => i.item), ['Imidor']);
    expect(c.matches('imidacloprid kapas'), isTrue);
    await hw.rename(c, item: 'Confidor Max', company: 'Bayer', group: AgGroup.insect, use: 'Aam');
    final r = (await hw.items()).firstWhere((i) => i.item == 'Confidor Max');
    expect([r.formula, r.use, r.variants.single.product.name], ['Imidacloprid 25% WP', 'Aam', 'Bayer Confidor Max 250 ml']);
    Session.role = 'cashier';
    await expectLater(hw.create(urea), throwsStateError);
  });

  test('company rate: bori par %, gol karna, nuqsan ki warning', () async {
    final v = await bag();
    var rows = planAgRates([v], value: 5, percent: true, kinds: {AgRateKind.retail, AgRateKind.fasal}, step: 10);
    expect(rows.single.newPer(AgRateKind.retail), 4650); // 4654.65
    expect(await hw.applyRates(rows), 1);
    final n = (await hw.items()).single.variants.single;
    expect([n.retail, n.fasal, n.wholesale, n.stock], [4650, 5150, 4300, 500]);
    rows = planAgRates([n], value: -800, percent: false, kinds: {AgRateKind.retail});
    expect(rows.single.belowCost, isTrue);
  });

  test('batch: pehle expire hone wala pehle, bill par likha, wapsi aur edit durust', () async {
    final v = await spray();
    expect(await left(v), {'B1': 10, 'B2': 10});
    final i = await sell([line(v, 12)], paid: 10800);
    expect(await left(v), {'B2': 8});
    final note = (await lots.billNotes(i)).single;
    expect(note, allOf(startsWith('Bayer Confidor 250 ml: Batch B1, Exp '), contains(' + Batch B2, Exp ')));

    // 4 wapas => aakhri (B2) batch mein
    final id = (await (await AppDatabase.instance.database).query('sale_items')).first['id'] as int;
    await SaleRepository.instance.returnSaleItems(i, {id: 4});
    expect(await left(v), {'B1': 2, 'B2': 10});
    // edit: 12 -> 5, wahi batch
    final j = await sell([line(v, 3)], paid: 2700);
    expect(await left(v), {'B2': 9}); // B1 ke 2 + B2 ka 1
    await sell([line(v, 1)], paid: 900, edit: j);
    expect(await left(v), {'B1': 1, 'B2': 10});
    await SaleRepository.instance.returnSale(i);
    await SaleRepository.instance.deleteSale(j);
    expect(await left(v), {'B1': 10, 'B2': 10});
    expect(await count("SELECT COUNT(*) FROM sync_queue WHERE entityType='app_setting' AND entityId LIKE '%ag:use:%'"), greaterThan(0));
  });

  test('expire maal nahi bikta; nikalne par stock aur batch dono kam', () async {
    final v = await spray();
    final code = v.product.barcode;
    final b1 = (await lots.stock())[code]!.rows.first.lot;
    final old = await sell([line(v, 4)], paid: 3600); // expire hone se pehle B1 se 4 bike
    await lots.save(b1.copyWith(expiry: day(-3)));
    final bad = await lots.expiredBlock({code: 11});
    expect(bad!.usable, 10);
    expect(await lots.expiredBlock({code: 10}), null);
    await sell([line(v, 3)], paid: 2700);
    expect(await left(v), {'B1': 6, 'B2': 7});
    // purana bill edit: batch B1 hi rahe, chahe ab expire hai
    await sell([line(v, 4, rate: 890)], paid: 3560, edit: old);
    expect(await left(v), {'B1': 6, 'B2': 7});

    final r = (await lots.expiring()).single;
    expect([r.lot!.batch, r.left, r.daysLeft], ['B1', 6, -3]);
    await StockAdjustmentRepository.instance.save(code, AdjustmentKind.damage, r.left);
    expect(await left(v), {'B2': 7}); // batch ki row chhere baghair bhi pehle wahi kam
    expect(await lots.expiredBlock({code: 7}), null);
  });

  test('item par seedhi expiry (bina batch) bhi rokti hai', () async {
    final v = await bag();
    final db = await AppDatabase.instance.database;
    await db.update('products', {'expiry': day(-1)});
    expect((await lots.expiredBlock({v.product.barcode: 1}))!.usable, 0);
    expect((await lots.expiring()).single.lot, null);
    await db.update('products', {'expiry': day(0)});
    expect(await lots.expiredBlock({v.product.barcode: 1}), null);
  });

  test('kharidari ka batch bill ke saath mit jata hai; ghalat tareekh mana', () async {
    final v = await spray();
    final bill = await PurchaseRepository.instance.savePurchase(
      supplierName: 'Bayer Dealer',
      lines: [PurchaseLine(barcode: v.product.barcode, itemName: v.product.name, qty: 24, unit: v.unit, rate: 700, amount: 16800)],
      amountPaid: 0,
      purchaseDateMillis: DateTime.now().millisecondsSinceEpoch,
    );
    await lots.add(barcode: v.product.barcode, qty: 24, batch: 'N9', expiry: day(700), purchase: bill);
    expect(await left(v), {'B1': 10, 'B2': 10, 'N9': 24});
    await PurchaseHistoryRepository.instance.deletePurchase(bill);
    expect(await left(v), {'B1': 10, 'B2': 10});
    await expectLater(lots.add(barcode: 'x', qty: 1), throwsArgumentError);
    await expectLater(lots.add(barcode: 'x', qty: 1, expiry: '31/02/2027'), throwsArgumentError);
    expect(needsBatch(v.product), isTrue);
    expect(needsBatch((await bag()).product), isFalse);
  });

  test('batch ka hisaab (pure): stock kam ho to pehle expire wala kate, zyada ho to bina batch', () {
    const a = AgLot(id: 'a', barcode: 'x', qty: 5, expiry: '2027-01-01'), b = AgLot(id: 'b', barcode: 'x', qty: 5, expiry: '2028-01-01');
    const c = AgLot(id: 'c', barcode: 'x', qty: 5, batch: 'Z');
    expect([for (final r in lotStock([c, b, a], const {}, 15).rows) r.lot.id], ['a', 'b', 'c']);
    expect([for (final r in lotStock([b, a], const {}, 7).rows) (r.lot.id, r.left)], [('a', 2), ('b', 5)]);
    expect(lotStock([a], const {}, 9).loose, 4);
    expect(lotStock([a], const {'a': 5}, 0).rows, isEmpty);
    expect(lotStock([a], const {}, -3).rows, isEmpty);
    expect(decodeUse('kharab'), isEmpty);
    expect(AgLot.decode(a.encode())!.expiry, '2027-01-01');
  });

  test('quotation: kuch nahi badalta, sale par number lag jata hai, sync mein jati hai', () async {
    final v = await bag();
    final q = await rec.addQuote((id, now) => AgQuote(
          id: id,
          createdAt: now,
          draft: HeldSaleDraft(
              customerName: 'Ali', isWholesale: false, isShopkeeper: true, isCash: false, discountText: '50', lines: [line(v, 10, unit: 'kg', rate: 100)]),
          validDays: 3,
        ));
    expect(await count('SELECT COUNT(*) FROM sales'), 0);
    expect((await hw.items()).single.variants.single.stock, 500);
    final back = (await rec.quotes()).single;
    expect(back.totals.total, 950);
    expect(back.draft.isShopkeeper, isTrue);
    expect(back.lines.single.qty, 10);
    expect(back.expired(DateTime.now()), isFalse);
    expect(back.expired(DateTime.now().add(const Duration(days: 4))), isTrue);
    expect(agQuoteText(back, shopName: 'Dukaan'), allOf(contains('Total: Rs 950'), contains(q.number)));
    expect(await count("SELECT COUNT(*) FROM sync_queue WHERE entityType='app_setting' AND entityId LIKE '%ag:quote:%'"), greaterThan(0));
    await rec.markSold(q.id, 'INV-1');
    expect((await rec.quotes()).single.invoice, 'INV-1');
    await rec.deleteQuote(q);
    expect(await rec.quotes(), isEmpty);
  });

  test('khata: alag hisaab, wasooli purane bill pehle, zyada raqam advance, wapsi', () async {
    final v = await bag();
    await CustomerRepository.instance.insert(Customer(name: 'Haji Akram'));
    final dha = await rec.addKhata(customer: 'Haji Akram', name: 'Gandum');
    final johar = await rec.addKhata(customer: 'Haji Akram', name: 'Aloo');
    await expectLater(rec.addKhata(customer: 'haji akram', name: 'gandum'), throwsStateError);

    final i1 = await sell([line(v, 10, unit: 'kg', rate: 100)], customer: 'Haji Akram'); // 1000
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final i2 = await sell([line(v, 20, unit: 'kg', rate: 100)], customer: 'Haji Akram', paid: 500); // 2000
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final i3 = await sell([line(v, 5, unit: 'kg', rate: 100)], customer: 'Haji Akram'); // 500
    await rec.setLink(i1, AgBillLink(khataId: dha.id));
    await rec.setLink(i2, AgBillLink(khataId: dha.id));
    await rec.setLink(i3, AgBillLink(khataId: johar.id));

    Future<AgKhataSummary> sum(AgKhata s) async => (await rec.khataSummaries()).firstWhere((x) => x.khata.id == s.id);
    var d = await sum(dha);
    expect([d.total, d.paid, d.due], [3000, 500, 2500]);
    expect((await sum(johar)).due, 500);

    await rec.receiveForKhata(d, 1200);
    d = await sum(dha);
    expect(d.bills.firstWhere((b) => b.invoice == i1).due, 0);
    expect(d.bills.firstWhere((b) => b.invoice == i2).due, 1300);
    expect((await sum(johar)).due, 500); // doosri khata nahi chheri
    expect(await count("SELECT balance FROM customers WHERE name='Haji Akram'"), 1800);

    await rec.receiveForKhata(d, 1500); // 1300 + 200 advance
    expect((await sum(dha)).due, 0);
    expect(await count("SELECT balance FROM customers WHERE name='Haji Akram'"), 300);

    await SaleRepository.instance.returnSale(i3);
    expect((await sum(johar)).bills, isEmpty);
    await expectLater(rec.deleteKhata(dha), throwsStateError);
    await rec.deleteKhata(johar);
    expect((await rec.khatas()).map((s) => s.name), ['Gandum']);
    expect(await rec.khataNameOf(i1), 'Gandum');
    await rec.saveKhata(dha.copyWith(closed: true));
    expect(await rec.openKhatasOf('Haji Akram'), isEmpty);
  });

  test('agent: commission, adaigi kharche aur cash mein, undo dono hata de', () async {
    final v = await bag();
    final m = await rec.addAgent(name: 'Rafiq', trade: 'Munshi', percent: 5);
    final inv = await sell([line(v, 20, unit: 'kg', rate: 100)], paid: 2000);
    await rec.setLink(inv, AgBillLink(agentId: m.id, percent: 5));
    await rec.saveAgent(m.copyWith(percent: 10)); // purane bill ka % nahi badalta
    Future<AgAgentSummary> s() async => (await rec.agentSummaries()).firstWhere((x) => x.agent.id == m.id);
    expect((await s()).earned, 100);
    await rec.payAgent(m, 60);
    expect((await s()).balance, 40);
    expect(await count("SELECT SUM(amount) FROM expenses WHERE category='Agent Commission'"), 60);
    expect(await count("SELECT COUNT(*) FROM cash_transactions WHERE type='OUT' AND amount=60"), 1);
    await rec.undoAgentPayment((await s()).payments.single);
    expect((await s()).balance, 100);
    expect(await count('SELECT COUNT(*) FROM expenses'), 0);
    expect(await count("SELECT COUNT(*) FROM cash_transactions WHERE type='OUT' AND amount=60"), 0);
    // Mitaya hua agent: hisaab baqi ho to nazar aata rahe, bill par chunne mein nahi.
    await rec.saveAgent(m.copyWith(deleted: true));
    expect((await s()).balance, 100);
    expect(await rec.agents(), isEmpty);
    Session.role = 'cashier';
    await expectLater(rec.payAgent(m, 10), throwsStateError);
  });

  test('hold: khata aur agent saath; bina in ke purani shakal', () {
    const d = HeldSaleDraft(customerName: 'A', isWholesale: true, isCash: true, discountText: '', lines: [], siteId: 's', mistriPercent: 2.5, mistriId: 'm');
    final b = decodeHold(encodeHold(d));
    expect([b.siteId, b.mistriId, b.mistriPercent, b.isWholesale], ['s', 'm', 2.5, true]);
    expect(decodeHold('A\u0001Retail\u0001CASH\u0001').siteId, '');
  });

  test('fasal khata: acre, tareekh, fi acre kharcha', () async {
    final v = await bag();
    await CustomerRepository.instance.insert(Customer(name: 'Haji Akram'));
    final k = await rec.addKhata(customer: 'Haji Akram', name: 'Gandum Rabi 2026-27', crop: 'Gandum', acres: 5,
        dueAt: DateTime(2027, 5, 1).millisecondsSinceEpoch);
    final i = await sell([line(v, 10, rate: 4900)], customer: 'Haji Akram');
    await rec.setLink(i, AgBillLink(khataId: k.id));
    final s = (await rec.khataSummaries()).single;
    expect([s.khata.crop, s.khata.acres, s.perAcre, s.due], ['Gandum', 5, 9800, 49000]);
    expect(s.overdue(DateTime(2027, 5, 1, 20)), isFalse);
    expect(s.overdue(DateTime(2027, 5, 2)), isTrue);
    await rec.receiveForKhata(s, 49000);
    expect((await rec.khataSummaries()).single.overdue(DateTime(2028)), isFalse);
  });

  test('bill par fasal khata, batch, licence — text, thermal aur PDF', () async {
    const note = 'Bayer Confidor 250 ml: Batch B1, Exp 03/2027';
    final d = BillDoc(isPurchase: false, ref: 'INV-1', date: DateTime(2026, 12, 19), subtotal: 900, discount: 0, total: 900,
        paid: 0, partyName: 'Akram', khata: 'Gandum', notes: const [note, 'Dealer Licence: 123'],
        items: const [BillItem(name: 'Bayer Confidor 250 ml', qty: 1, unit: 'bottle', rate: 900, amount: 900)]);
    expect(d.toText(), allOf(contains('Fasal Khata: Gandum'), contains(note), contains('Dealer Licence: 123')));
    expect(receiptFooter(d).whereType<RlLeft>().map((l) => l.text), contains(note));
    final data = billDocSlipData(d);
    expect(data.blocks.last.hasTable, isTrue);
    expect(data.blocks.last.rows.first, [note]);
    expect((await SlipPdfService.build(data)).length, greaterThan(1000));
    await bag();
    await sell([line((await hw.items()).single.variants.single, 6)], paid: 30000);
    expect(orderListText(await hw.items()), allOf(contains('*Engro*'), contains('Urea 50 kg')));
  });
}
