import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/shoe_repository.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/models/shoe.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Shoe module ka asli DB par test: article banana, barcode, rate, naam badalna, size exchange, best sellers.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  final repo = ShoeRepository.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('hanna_shoe_repo_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    Session.username = 'shoe-test-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await tempDir.delete(recursive: true);
  });

  const draft = ShoeArticleDraft(
    article: '821',
    brand: 'Bata',
    gender: ShoeGender.gents,
    category: 'Formal',
    colors: ['Black', 'Brown'],
    sizes: ['7', '8', '9'],
    cost: 1800,
    salePrice: 2500,
    reorderLevel: 1,
  );

  Future<double> stockOf(ShoeArticle a, String color, String size) async =>
      (await ProductRepository.instance.find(a.cell(color, size)!.product.barcode))!.stock;

  test('article: har color x size ek item, unique barcode, opening stock, dobara banane par sirf naye', () async {
    final made = await repo.createArticle(draft, opening: {'Black|8': 3, 'Brown|9': 2});
    expect(made, 6);
    var a = (await repo.articles()).single;
    expect(a.title, 'Bata 821');
    expect(a.sizes, ['7', '8', '9']);
    expect(a.colors, ['Black', 'Brown']);
    expect(a.totalPairs, 5);
    expect(a.cell('Black', '8')!.product.name, '821 Black #8');
    expect(a.cell('Black', '8')!.product.unit, 'pair');
    final codes = a.variants.map((v) => v.product.barcode).toSet();
    expect(codes.length, 6);
    expect(codes.every((c) => c.startsWith('S') && c.length == 10), isTrue);

    // Dobara: 10 size naya, purane 6 waise hi (stock nahi chhera).
    final more = await repo.createArticle(
        ShoeArticleDraft(article: '821', brand: 'bata', colors: const ['Black', 'Brown'], sizes: const ['8', '10'], salePrice: 2500),
        opening: {'Black|8': 99, 'Black|10': 1});
    expect(more, 2);
    a = (await repo.articles()).single;
    expect(a.variants.length, 8);
    expect(await stockOf(a, 'Black', '8'), 3);
    expect(await stockOf(a, 'Black', '10'), 1);
    expect(a.variants.map((v) => v.product.barcode).toSet().length, 8);
    expect(await repo.existing('821', 'BATA'), isNotNull);
    expect(await repo.existing('822', 'Bata'), isNull);
  });

  test('sirf jore wale sizes bante hain; dobara ek size par baqi duplicate nahi', () async {
    // 39-44 likha, khareed sirf 40 aur 42 ki.
    const d = ShoeArticleDraft(
        article: '505', colors: ['Black'], sizes: ['39', '40', '41', '42', '43', '44'], salePrice: 3000);
    final made = await repo.createArticle(d, opening: {'Black|40': 2, 'Black|42': 1}, only: {'Black|40', 'Black|42'});
    expect(made, 2);
    var a = (await repo.articles()).single;
    expect(a.sizes, ['40', '42']);

    // Dobara "New Article" se wahi naam, brand ke saath aur rang chhote harfon mein: sirf 43 naya.
    final dup = await repo.existing('505', 'Servis');
    expect(dup, isNotNull);
    final more = await repo.createArticle(
        ShoeArticleDraft(article: dup!.article, brand: dup.brand, colors: const ['black'], sizes: const ['40', '42', '43'], salePrice: 3000),
        opening: {'black|43': 1},
        only: {'black|43'});
    expect(more, 1);
    a = (await repo.articles()).single;
    expect(a.sizes, ['40', '42', '43']);
    expect(a.variants.length, 3);
    expect(await stockOf(a, 'Black', '40'), 2);

    // Purchase grid ka "+ Size": sirf naya size, purane nahi.
    expect(await repo.addCells(a, sizes: ['40', '44']), 1);
    a = (await repo.articles()).single;
    expect(a.sizes, ['40', '42', '43', '44']);
    expect(a.variants.map((v) => v.product.barcode).toSet().length, 4);
  });

  test('khali faltu sizes hatana: stock / history wale nahi chhere', () async {
    await repo.createArticle(const ShoeArticleDraft(article: '606', colors: [''], sizes: ['39', '40', '41', '42'], salePrice: 2000),
        opening: {'|40': 2});
    var a = (await repo.articles()).single;
    final empty = await repo.unusedEmptySizes(a);
    expect(empty.map((v) => v.size).toList()..sort(), ['39', '41', '42']);
    // Sync baqi ho to delete ruk jata hai (cloud ka hisaab) — test mein sab synced maan lo.
    await (await AppDatabase.instance.database).update('sync_queue', {'syncedAt': 1});
    final (removed, blocked) = await repo.removeUnusedEmptySizes(a);
    expect((removed, blocked), (3, 0));
    a = (await repo.articles()).single;
    expect(a.sizes, ['40']);
    expect(await stockOf(a, '', '40'), 2);
  });

  test('existing: same naam ke do mukhtalif brand hon to andaza nahi', () async {
    await repo.createArticle(const ShoeArticleDraft(article: '77', brand: 'Bata', colors: [''], sizes: ['8'], salePrice: 1));
    await repo.createArticle(const ShoeArticleDraft(article: '77', brand: 'Servis', colors: [''], sizes: ['8'], salePrice: 1));
    expect(await repo.existing('77', ''), isNull);
    expect((await repo.existing('77', 'servis'))!.brand, 'Servis');
    expect(shoeArticleKey(' 821   Oxford ', 'Bata'), shoeArticleKey('821 oxford', 'BATA'));
  });

  test('article ki qism categories mein bhi jati hai (dohri nahi)', () async {
    await repo.createArticle(const ShoeArticleDraft(article: 'J1', category: 'Joggers', colors: [''], sizes: ['8'], salePrice: 1));
    await repo.createArticle(const ShoeArticleDraft(article: 'J2', category: 'joggers', colors: [''], sizes: ['8'], salePrice: 1));
    final cats = await repo.categories();
    expect(cats.where((c) => c.toLowerCase() == 'joggers').length, 1);
  });

  test('saare sizes ka rate ek saath', () async {
    await repo.createArticle(draft);
    final a = (await repo.articles()).single;
    expect(await repo.updatePrices(a, cost: 1900, salePrice: 2700), 6);
    final b = (await repo.articles()).single;
    expect(b.variants.every((v) => v.product.salePrice == 2700 && v.product.cost == 1900), isTrue);
    expect(b.priceVaries, isFalse);
  });

  test('naam / brand / qism badalna: har size ka naam + tag, barcode wahi; takrao par error', () async {
    await repo.createArticle(draft, opening: {'Black|8': 4});
    await repo.createArticle(const ShoeArticleDraft(article: 'Kito', colors: [''], sizes: ['36'], salePrice: 900));
    var a = (await repo.article(shoeArticleKey('821', 'Bata')))!;
    final code = a.cell('Black', '8')!.product.barcode;

    await repo.updateArticleInfo(a, article: '821 Oxford', brand: 'Bata', gender: ShoeGender.gents, category: 'Office');
    a = (await repo.article(shoeArticleKey('821 Oxford', 'Bata')))!;
    expect(a.variants.length, 6);
    expect(a.category, 'Office');
    expect(a.cell('Black', '8')!.product.barcode, code);
    expect(a.cell('Black', '8')!.product.name, '821 Oxford Black #8');
    expect(await stockOf(a, 'Black', '8'), 4);
    expect(await repo.article(shoeArticleKey('821', 'Bata')), isNull);

    await expectLater(repo.updateArticleInfo(a, article: 'Kito'), throwsStateError);
  });

  test('size exchange: purana size stock mein wapas, naya nikla, nayi bill, farq sahi', () async {
    await repo.createArticle(draft, opening: {'Black|8': 2, 'Black|9': 2});
    var a = (await repo.articles()).single;
    final eight = a.cell('Black', '8')!.product;
    final nine = a.cell('Black', '9')!.product;

    final inv = await SaleRepository.instance.saveSale(
      lines: [
        SaleLine(itemName: eight.name, barcode: eight.barcode, qty: 1, unit: 'pair', unitPrice: 2500, cost: 1800, amount: 2500),
      ],
      customerName: '',
      discountInput: 0,
      paidInput: 2500,
      saleType: 'retail',
      saleDateMillis: DateTime.now().millisecondsSinceEpoch,
    );
    expect(await stockOf(a, 'Black', '8'), 1);
    expect((await repo.recentShoeSales()).map((s) => s.invoice), contains(inv));

    final db = await AppDatabase.instance.database;
    final item = (await db.query('sale_items', where: 'invoice=?', whereArgs: [inv])).single;
    final r = await repo.exchange(invoice: inv, saleItemId: item['id'] as int, newItem: nine, newPrice: 2600);

    expect(r.newInvoice, isNotNull);
    expect(r.returnedTotal, 2500);
    expect(r.newTotal, 2600);
    expect(r.difference, 100);
    expect(r.onCredit, isFalse);
    a = (await repo.articles()).single;
    expect(await stockOf(a, 'Black', '8'), 2);
    expect(await stockOf(a, 'Black', '9'), 1);

    // Best sellers: wapas hui bill nahi, nayi bill ka #9.
    final sold = await repo.sales();
    expect(sold.map((x) => x.variant.size), ['9']);
    expect(sold.single.pairs, 1);
  });

  test('exchange 2 jore: nayi line ki laagat poori (ek ki nahi)', () async {
    await repo.createArticle(draft, opening: {'Black|8': 3, 'Black|9': 3});
    final a = (await repo.articles()).single;
    final from = a.variants[0].product, to = a.variants[1].product;
    final inv = await SaleRepository.instance.saveSale(
      lines: [
        SaleLine(itemName: from.name, barcode: from.barcode, qty: 2, unit: from.unit, unitPrice: from.salePrice, cost: from.cost * 2, amount: from.salePrice * 2),
      ],
      customerName: '',
      discountInput: 0,
      paidInput: from.salePrice * 2,
      saleType: 'retail',
      saleDateMillis: DateTime.now().millisecondsSinceEpoch,
    );
    final db = await AppDatabase.instance.database;
    final item = (await db.query('sale_items', where: 'invoice=?', whereArgs: [inv])).single;
    final r = await repo.exchange(invoice: inv, saleItemId: item['id'] as int, newItem: to, qty: 2);
    final line = (await db.query('sale_items', where: 'invoice=?', whereArgs: [r.newInvoice])).single;
    expect(to.cost, greaterThan(0));
    expect([line['qty'], line['cost']], [2, to.cost * 2]);
  });

  test('exchange sirf Admin', () async {
    await repo.createArticle(draft, opening: {'Black|8': 1});
    final a = (await repo.articles()).single;
    Session.role = 'cashier';
    await expectLater(
      repo.exchange(invoice: 'X', saleItemId: 1, newItem: a.variants.first.product),
      throwsStateError,
    );
  });

  test('purane stock par Sale: rate kam, asal yaad, End Sale par wapas; munafa Sale wali bikri alag', () async {
    await repo.createArticle(draft, opening: {'Black|8': 3, 'Black|9': 3});
    var a = (await repo.articles()).single;
    expect(a.onSale, isFalse);

    // Normal rate par ek pair
    final nine = a.cell('Black', '9')!.product;
    await SaleRepository.instance.saveSale(
      lines: [SaleLine(itemName: nine.name, barcode: nine.barcode, qty: 1, unit: 'pair', unitPrice: 2500, cost: 1800, amount: 2500)],
      customerName: '',
      discountInput: 0,
      paidInput: 2500,
      saleType: 'retail',
      saleDateMillis: DateTime.now().millisecondsSinceEpoch,
    );

    expect(await repo.startSale(a, percent: 20), 6);
    a = (await repo.articles()).single;
    expect(a.onSale, isTrue);
    expect(a.salePrice, 2000);
    expect(a.normalPrice, 2500);
    expect(a.salePercent, 20);

    // Sale rate par ek pair (2000)
    final eight = a.cell('Black', '8')!.product;
    await SaleRepository.instance.saveSale(
      lines: [SaleLine(itemName: eight.name, barcode: eight.barcode, qty: 1, unit: 'pair', unitPrice: 2000, cost: 1800, amount: 2000)],
      customerName: '',
      discountInput: 0,
      paidInput: 2000,
      saleType: 'retail',
      saleDateMillis: DateTime.now().millisecondsSinceEpoch,
    );

    final n = DateTime.now();
    final pr = (await repo.profit(from: DateTime(n.year, n.month, n.day), to: n.add(const Duration(days: 1)))).single;
    expect(pr.pairs, 2);
    expect(pr.revenue, 4500);
    expect(pr.cost, 3600);
    expect(pr.profit, 900);
    expect(pr.salePairs, 1);
    expect(pr.saleProfit, 200);
    expect(pr.normalProfit, 700);

    // Naam badalne par bhi Sale yaad
    await repo.updateArticleInfo(a, article: '821', brand: 'Bata', gender: ShoeGender.gents, category: 'Formal');
    a = (await repo.articles()).single;
    expect(a.onSale, isTrue);

    expect(await repo.endSale(a), 6);
    a = (await repo.articles()).single;
    expect(a.onSale, isFalse);
    expect(a.salePrice, 2500);
  });

  test('purana stock: stock hai magar muddat se nahi bika', () async {
    await repo.createArticle(draft, opening: {'Black|8': 2, 'Brown|7': 1});
    // Kabhi nahi bika + kabhi khareeda nahi (sirf opening) => purana
    final old = await repo.oldStock(days: 90);
    expect(old.map((x) => x.variant.size).toSet(), {'8', '7'});
    expect(old.every((x) => x.lastSold == null), isTrue);
    // Aaj bika => purana nahi
    final a = (await repo.articles()).single;
    final eight = a.cell('Black', '8')!.product;
    await SaleRepository.instance.saveSale(
      lines: [SaleLine(itemName: eight.name, barcode: eight.barcode, qty: 1, unit: 'pair', unitPrice: 2500, cost: 1800, amount: 2500)],
      customerName: '',
      discountInput: 0,
      paidInput: 2500,
      saleType: 'retail',
      saleDateMillis: DateTime.now().millisecondsSinceEpoch,
    );
    final old2 = await repo.oldStock(days: 90);
    expect(old2.map((x) => x.variant.size), ['7']);
  });

  test('exchange ka rate: usi article ka doosra size = jo diya tha wohi; wholesale bill = wholesale rate', () async {
    await repo.createArticle(const ShoeArticleDraft(article: '821', brand: 'Bata', colors: ['Black', 'Brown'], sizes: ['7', '8', '9'], cost: 1800, salePrice: 2500, wholesalePrice: 2000),
        opening: {'Black|8': 5, 'Black|9': 5, 'Brown|7': 5});
    await repo.createArticle(const ShoeArticleDraft(article: 'Doosra', colors: ['Red'], sizes: ['8'], cost: 900, salePrice: 1700, wholesalePrice: 1300),
        opening: {'Red|8': 5});
    final all = await repo.articles();
    final a = all.firstWhere((x) => x.article != 'Doosra');
    final eight = a.cell('Black', '8')!.product, nine = a.cell('Black', '9')!.product;
    final other = all.firstWhere((x) => x.article == 'Doosra').cell('Red', '8')!.product;
    final db = await AppDatabase.instance.database;
    Future<ShoeExchangeResult> go(double rate, double discount, String type, Product to) async {
      final inv = await SaleRepository.instance.saveSale(
          lines: [SaleLine(itemName: eight.name, barcode: eight.barcode, qty: 1, unit: eight.unit, unitPrice: rate, cost: eight.cost, amount: rate)],
          customerName: '', discountInput: discount, paidInput: rate - discount, saleType: type, saleDateMillis: DateTime.now().millisecondsSinceEpoch);
      final id = (await db.query('sale_items', where: 'invoice=?', whereArgs: [inv])).single['id'] as int;
      return repo.exchange(invoice: inv, saleItemId: id, newItem: to);
    }

    final size = await go(eight.salePrice, 300, 'retail', nine); // bill par Rs 300 discount tha
    expect([size.newTotal, size.difference], [eight.salePrice - 300, 0]);
    final whole = await go(2000, 0, 'wholesale', other);
    expect([whole.newTotal, whole.difference], [1300, -700]);
    expect((await db.query('sales', where: 'invoice=?', whereArgs: [whole.newInvoice])).single['saleType'], 'wholesale');
    expect((await go(eight.salePrice, 0, 'retail', other)).newTotal, 1700);
  });

  test('article delete ho jaye to bhi uski purani bikri munafe mein rehti hai', () async {
    await repo.createArticle(draft, opening: {'Black|8': 5});
    final p = (await repo.articles()).single.cell('Black', '8')!.product;
    await SaleRepository.instance.saveSale(
        lines: [SaleLine(itemName: p.name, barcode: p.barcode, qty: 1, unit: p.unit, unitPrice: 2500, cost: 1800, amount: 2500)],
        customerName: '', discountInput: 0, paidInput: 2500, saleType: 'retail', saleDateMillis: DateTime.now().millisecondsSinceEpoch);
    await (await AppDatabase.instance.database).delete('products');
    final n = DateTime.now();
    final r = await repo.profit(from: DateTime(n.year, n.month, n.day), to: n.add(const Duration(days: 1)));
    expect([r.single.title, r.single.profit], ['Deleted articles', 700]);
  });
}
