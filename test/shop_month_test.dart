import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/balance_sheet_repository.dart';
import 'package:ah_developer_kiryana_store/db/dashboard_board_repository.dart';
import 'package:ah_developer_kiryana_store/db/expense_repository.dart';
import 'package:ah_developer_kiryana_store/db/monthly_repository.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/db/payment_repository.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/db/purchase_repository.dart';
import 'package:ah_developer_kiryana_store/db/reports_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/shoe_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_adjustment_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_audit_repository.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/models/shoe.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';

/// Poori dukaan ka hisaab: retail / wholesale / adhoori adaigi / udhaar khareed / supplier ko adaigi / adhoori aur
/// poori wapsi / size exchange / damage / kharcha — bharam (random) tarteeb se. Test apna alag khata rakhta hai aur
/// har qadam ke baad app ke har figure se milata hai: har size ka stock, stock ledger, cash, customer, supplier,
/// aur munafa chaar jagah (Reports, article-wise, Dashboard, Balance Sheet) ek hi.
class _Line {
  _Line(this.code, this.qty, this.amount, this.cost);
  final String code;
  double qty, amount, cost;
}

class _Bill {
  _Bill(this.inv, this.customer, this.total, this.paid, this.lines);
  final String inv;
  final String customer;
  double total, paid;
  final List<_Line> lines;
  bool returned = false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('month_')).path);
    Session.username = 'malik';
    Session.role = 'admin';
    Business.notifier.value = Business.footwear;
  });
  tearDown(() {
    Session.username = null;
    Session.role = 'cashier';
    Business.notifier.value = '';
  });

  for (final seed in [1, 2, 3, 4, 5, 6]) {
    test('dukaan ka poora hisaab har qadam par barabar (tarteeb $seed)', () async {
      final rnd = Random(seed);
      final repo = ShoeRepository.instance;
      await repo.createArticle(
          const ShoeArticleDraft(article: '102', colors: ['Black', 'Navy'], sizes: ['8', '9', '10'], cost: 700, salePrice: 1200, wholesalePrice: 950),
          opening: {for (final c in ['Black', 'Navy']) for (final s in ['8', '9', '10']) '$c|$s': 20});
      await repo.createArticle(const ShoeArticleDraft(article: '555', colors: ['White'], sizes: ['8', '9'], cost: 400, salePrice: 850, wholesalePrice: 600),
          opening: {'White|8': 15, 'White|9': 15});

      final stock = <String, double>{}, cost = <String, double>{};
      for (final v in await repo.variants()) {
        stock[v.product.barcode] = v.stock;
        cost[v.product.barcode] = v.product.cost;
      }
      expect(stock.length, 8, reason: 'har rang / size ka apna barcode');
      final openingValue = stock.keys.fold(0.0, (a, b) => a + stock[b]! * cost[b]!);
      var cash = 0.0, supplier = 0.0, spent = 0.0, other = openingValue;
      final loose = <String, double>{}; // bill se na juri hui adaigi
      final bills = <_Bill>[];
      final codes = stock.keys.toList();
      Future<Product> product(String b) async => (await ProductRepository.instance.find(b))!;
      Future<int> partyId(String table, String name) async =>
          (await (await AppDatabase.instance.database).query(table, where: 'name=?', whereArgs: [name])).single['id'] as int;
      final now = DateTime.now().millisecondsSinceEpoch;

      Future<void> check(String step) async {
        final db = await AppDatabase.instance.database;
        Matcher near(double x) => closeTo(x, 0.02);
        final active = bills.where((b) => !b.returned).toList();
        final revenue = active.fold(0.0, (a, b) => a + b.total);
        final cogs = active.fold(0.0, (a, b) => a + b.lines.fold(0.0, (x, l) => x + l.cost));
        final pieces = active.fold(0.0, (a, b) => a + b.lines.fold(0.0, (x, l) => x + l.qty));
        for (final v in await repo.variants()) {
          expect(v.stock, near(stock[v.product.barcode]!), reason: '$step: stock ${v.product.name}');
          expect(v.product.cost, near(cost[v.product.barcode]!), reason: '$step: laagat ${v.product.name}');
        }
        expect((await StockAuditRepository.instance.load()).mismatches, isEmpty, reason: '$step: stock ledger');
        // Munafa: chaar jagah ek hi
        final r = await ReportsRepository.instance.load(const ReportRange(0, 9999999999999));
        expect(r.pl.revenue, near(revenue), reason: '$step: sale');
        expect(r.pl.cogs, near(cogs), reason: '$step: laagat');
        expect(r.pl.netProfit, near(revenue - cogs - spent), reason: '$step: net munafa');
        final today = DateTime.now();
        final from = DateTime(today.year, today.month, today.day);
        final art = await repo.profit(from: from, to: from.add(const Duration(days: 1)));
        expect(art.fold(0.0, (a, x) => a + x.revenue), near(revenue), reason: '$step: article-wise sale');
        expect(art.fold(0.0, (a, x) => a + x.profit), near(revenue - cogs), reason: '$step: article-wise munafa');
        final best = await repo.sales();
        expect(best.fold(0.0, (a, x) => a + x.pairs), near(pieces), reason: '$step: size-wise pieces');
        expect(best.fold(0.0, (a, x) => a + x.amount), near(revenue), reason: '$step: size-wise sale');
        final d = await DashboardBoardRepository.instance.load(DashPeriod.today);
        expect([d.now.sale, d.now.pieces, d.now.bills.toDouble()], [near(revenue), near(pieces), near(active.length.toDouble())], reason: '$step: dashboard');
        expect(d.now.profit, near(revenue - cogs - spent), reason: '$step: dashboard munafa');
        final m = await MonthlyRepository.instance.load();
        expect(m.sales.fold(0.0, (a, x) => a + x.total), near(revenue), reason: '$step: monthly');
        // Khate
        final live = await PartyRepository.instance.liveCustomerBalances();
        var receivable = 0.0;
        for (final c in await db.query('customers')) {
          final name = c['name'] as String;
          final due = active.where((b) => b.customer == name).fold(0.0, (a, b) => a + b.total - b.paid) - (loose[name] ?? 0);
          receivable += due;
          expect((c['balance'] as num).toDouble(), near(due), reason: '$step: $name ka khata');
          expect(live[c['id']] ?? 0, near(due), reason: '$step: $name ka live khata');
        }
        final b = (await BalanceSheetRepository.instance.load()).figures;
        expect(b.cashInHand, near(cash), reason: '$step: cash');
        expect(b.receivables - b.advanceFromCustomers, near(receivable), reason: '$step: lene hain');
        expect(b.payables - b.advancePaidToSuppliers, near(supplier), reason: '$step: dene hain');
        expect(b.stockValue, near(codes.fold(0.0, (a, x) => a + stock[x]! * cost[x]!)), reason: '$step: stock ki maliyat');
        expect(b.netProfit, near(revenue - cogs - spent), reason: '$step: balance sheet munafa');
        expect(b.openingAndOther, near(other), reason: '$step: balance sheet barabar');
      }

      double round(double x) => x.roundToDouble();
      void back(_Bill bill, _Line l, double q) {
        // Wapas aaya maal aaj ki ausat laagat par gina jata hai; bikri ki laagat se farq "other" mein.
        stock[l.code] = stock[l.code]! + q;
        other += q * cost[l.code]! - l.cost * q / l.qty;
      }

      void giveBack(_Bill bill, Map<_Line, double> want) {
        final sum = bill.lines.fold(0.0, (a, l) => a + l.amount);
        if (bill.lines.every((l) => (want[l] ?? 0) >= l.qty)) {
          for (final l in bill.lines) {
            back(bill, l, l.qty);
          }
          cash -= bill.paid;
          bill.returned = true;
          return;
        }
        final value = want.entries.fold(0.0, (a, e) => a + e.key.amount * e.value / e.key.qty) * bill.total / sum;
        final total = bill.total - value, paid = min(bill.paid, total);
        cash -= bill.paid - paid;
        bill.total = total;
        bill.paid = paid;
        for (final e in want.entries.toList()) {
          back(bill, e.key, e.value);
          final keep = 1 - e.value / e.key.qty;
          e.key.amount *= keep;
          e.key.cost *= keep;
          e.key.qty -= e.value;
        }
        bill.lines.removeWhere((l) => l.qty < 0.001);
      }

      Future<Map<String, int>> ids(_Bill b) async => {
            for (final r in await (await AppDatabase.instance.database).query('sale_items', where: 'invoice=?', whereArgs: [b.inv]))
              '${r['barcode']}': r['id'] as int
          };

      await check('shuru');
      for (var step = 0; step < 60; step++) {
        final what = rnd.nextInt(100);
        var name = '';
        if (what < 40) {
          // sale: retail / wholesale, discount, poori / adhoori adaigi
          final wholesale = rnd.nextBool(), customer = rnd.nextInt(3) == 0 ? '' : ['Ali', 'Bilal'][rnd.nextInt(2)];
          final picked = ([...codes]..shuffle(rnd)).where((c) => stock[c]! >= 3).take(1 + rnd.nextInt(3)).toList();
          if (picked.isEmpty) continue;
          final lines = <SaleLine>[], mine = <_Line>[];
          for (final c in picked) {
            final p = await product(c);
            final q = 1.0 + rnd.nextInt(3), rate = wholesale ? p.wholesalePrice : p.salePrice;
            lines.add(SaleLine(itemName: p.name, barcode: c, qty: q, unit: p.unit, unitPrice: rate, cost: p.cost * q, amount: rate * q));
            mine.add(_Line(c, q, rate * q, p.cost * q));
            stock[c] = stock[c]! - q;
          }
          final sum = mine.fold(0.0, (a, l) => a + l.amount), disc = rnd.nextBool() ? 0.0 : 50.0 * (1 + rnd.nextInt(3));
          final total = sum - disc, paid = customer.isEmpty ? total : round(total * [0, 0.4, 1][rnd.nextInt(3)]);
          final inv = await SaleRepository.instance.saveSale(
              lines: lines, customerName: customer, discountInput: disc, paidInput: paid, saleType: wholesale ? 'wholesale' : 'retail', saleDateMillis: DateTime.now().millisecondsSinceEpoch, overrideCreditLimit: true);
          bills.add(_Bill(inv, customer, total, paid, mine));
          cash += paid;
          name = 'sale';
        } else if (what < 52) {
          // khareed: naye rate par, kuch udhaar
          final c = codes[rnd.nextInt(codes.length)], q = 6.0 + rnd.nextInt(10), rate = 380.0 + 10 * rnd.nextInt(40), total = q * rate;
          final paid = rnd.nextBool() ? 0.0 : round(total / 2);
          final p = await product(c);
          await PurchaseRepository.instance.savePurchase(
              supplierName: 'Azam Market', amountPaid: paid, purchaseDateMillis: now, lines: [PurchaseLine(itemName: p.name, barcode: c, qty: q, unit: p.unit, rate: rate, amount: total)]);
          cost[c] = (stock[c]! * cost[c]! + total) / (stock[c]! + q);
          stock[c] = stock[c]! + q;
          cash -= paid;
          supplier += total - paid;
          name = 'purchase';
        } else if (what < 58 && supplier > 0) {
          await PaymentRepository.instance.save(
              isCustomer: false, partyId: await partyId('suppliers', 'Azam Market'), partyName: 'Azam Market', amount: 500, method: 'Cash', note: '', dateMillis: now);
          cash -= 500;
          supplier -= 500;
          name = 'supplier payment';
        } else if (what < 66) {
          // customer ki adaigi: bill ke khilaf ya seedha khate mein
          final open = bills.where((b) => !b.returned && b.customer.isNotEmpty && b.total - b.paid > 100).toList();
          if (open.isEmpty) continue;
          final b = open[rnd.nextInt(open.length)], linked = rnd.nextBool();
          await PaymentRepository.instance.save(
              isCustomer: true, partyId: await partyId('customers', b.customer), partyName: b.customer, amount: 100, method: 'Cash', note: '', dateMillis: now, billRef: linked ? b.inv : '');
          cash += 100;
          linked ? b.paid += 100 : loose[b.customer] = (loose[b.customer] ?? 0) + 100;
          name = 'customer payment linked=$linked';
        } else if (what < 90) {
          final open = bills.where((b) => !b.returned).toList();
          if (open.isEmpty) continue;
          final b = open[rnd.nextInt(open.length)], id = await ids(b);
          if (what < 72) {
            await SaleRepository.instance.returnSale(b.inv);
            giveBack(b, {for (final l in b.lines) l: l.qty});
            name = 'poori wapsi';
          } else if (what < 80) {
            final l = b.lines[rnd.nextInt(b.lines.length)];
            await SaleRepository.instance.returnSaleItems(b.inv, {id[l.code]!: 1});
            giveBack(b, {l: 1});
            name = 'adhoori wapsi';
          } else {
            final l = b.lines[rnd.nextInt(b.lines.length)];
            final n = codes.where((c) => c != l.code && stock[c]! >= 1).toList();
            final p = await product(n[rnd.nextInt(n.length)]);
            final credit = b.customer.isNotEmpty && b.paid < b.total - 0.5;
            final res = await repo.exchange(invoice: b.inv, saleItemId: id[l.code]!, newItem: p);
            giveBack(b, {l: 1});
            stock[p.barcode] = stock[p.barcode]! - 1;
            bills.add(_Bill(res.newInvoice, b.customer, res.newTotal, credit ? 0 : res.newTotal, [_Line(p.barcode, 1, res.newTotal, p.cost)]));
            cash += credit ? 0 : res.newTotal;
            name = 'exchange';
          }
        } else if (what < 95) {
          final c = codes[rnd.nextInt(codes.length)];
          if (stock[c]! < 1) continue;
          await StockAdjustmentRepository.instance.save(c, AdjustmentKind.damage, 1);
          stock[c] = stock[c]! - 1;
          other -= cost[c]!;
          name = 'damage';
        } else {
          await ExpenseRepository.instance.save(amount: 150, category: 'Chai', method: 'cash');
          cash -= 150;
          spent += 150;
          name = 'kharcha';
        }
        await check('tarteeb $seed qadam $step $name');
      }
    });
  }
}
