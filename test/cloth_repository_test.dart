import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/cloth_repository.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/models/cloth.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Cloth module ka asli DB par test: design banana, barcode, rate, naam badalna, gaz sale, exchange, best sellers.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  final repo = ClothRepository.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('hanna_cloth_repo_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    Session.username = 'cloth-test-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await tempDir.delete(recursive: true);
  });

  const suit = ClothArticleDraft(
    design: '1024',
    brand: 'Gul Ahmed',
    fabric: 'Lawn',
    pieces: '3 Piece',
    colors: ['Maroon', 'Black', 'White'],
    cost: 3200,
    salePrice: 4500,
    reorderLevel: 1,
  );

  const than = ClothArticleDraft(
    design: 'WW 990',
    kind: ClothKind.fabric,
    fabric: 'Wash & Wear',
    unit: ClothUnit.gaz,
    thanLength: 40,
    colors: ['White', 'Cream'],
    cost: 300,
    salePrice: 450,
    reorderLevel: 5,
  );

  Future<double> stockOf(ClothArticle a, String color) async =>
      (await ProductRepository.instance.find(a.cell(color)!.product.barcode))!.stock;

  test('suit design: har rang ek item, unique barcode, opening, dobara banane par sirf naye rang', () async {
    final made = await repo.createArticle(suit, opening: {'Maroon': 4, 'Black': 2});
    expect(made, 3);
    var a = (await repo.articles()).single;
    expect(a.title, 'Gul Ahmed 1024');
    expect(a.colors, ['Black', 'Maroon', 'White']);
    expect(a.totalStock, 6);
    expect(a.cell('Maroon')!.product.name, 'Gul Ahmed 1024 Maroon');
    expect(a.cell('Maroon')!.product.unit, 'suit');
    expect(a.cell('Maroon')!.product.category, 'Lawn');
    final codes = a.variants.map((v) => v.product.barcode).toSet();
    expect(codes.length, 3);
    expect(codes.every((c) => c.startsWith('C') && c.length == 10), isTrue);

    // Dobara (chhote harf mein bhi): sirf "Sky Blue" naya, purane rangon ka stock nahi chhera.
    final more = await repo.createArticle(
        const ClothArticleDraft(design: '1024', brand: 'gul ahmed', colors: ['maroon', 'Sky Blue'], salePrice: 4500),
        opening: {'maroon': 99, 'Sky Blue': 1});
    expect(more, 1);
    a = (await repo.articles()).single;
    expect(a.variants.length, 4);
    expect(await stockOf(a, 'Maroon'), 4);
    expect(await stockOf(a, 'Sky Blue'), 1);
    expect(a.variants.map((v) => v.product.barcode).toSet().length, 4);
    expect(await repo.existing('1024', 'GUL AHMED'), isNotNull);
    expect(await repo.existing('1025', 'Gul Ahmed'), isNull);
  });

  test('suit aur than ek hi design naam par nahi mil sakte', () async {
    await repo.createArticle(suit);
    await expectLater(
      repo.createArticle(const ClothArticleDraft(
          design: '1024', brand: 'Gul Ahmed', kind: ClothKind.fabric, colors: ['Red'], salePrice: 400)),
      throwsStateError,
    );
  });

  test('than: gaz mein stock, adha gaz bikta hai, than + gaz hisaab', () async {
    await repo.createArticle(than, opening: {'White': 92.5});
    var a = (await repo.articles()).single;
    expect(a.isFabric, isTrue);
    final white = a.cell('White')!.product;
    expect(white.unit, 'gaz');
    expect(white.isValidSmallestQty(2.5), isTrue);
    expect(a.stockLabel(), '2 than 12.5 gaz');

    await SaleRepository.instance.saveSale(
      lines: [
        SaleLine(itemName: white.name, barcode: white.barcode, qty: 2.5, unit: 'gaz', unitPrice: 450, cost: 300, amount: 1125),
      ],
      customerName: '',
      discountInput: 0,
      paidInput: 1125,
      saleType: 'retail',
      saleDateMillis: DateTime.now().millisecondsSinceEpoch,
    );
    a = (await repo.articles()).single;
    expect(await stockOf(a, 'White'), 90);
    final sold = await repo.sales();
    expect(sold.single.qty, 2.5);
    expect(sold.single.amount, 1125);
  });

  test('saare rangon ka rate ek saath', () async {
    await repo.createArticle(suit);
    final a = (await repo.articles()).single;
    expect(await repo.updatePrices(a, cost: 3300, salePrice: 4800), 3);
    final b = (await repo.articles()).single;
    expect(b.variants.every((v) => v.product.salePrice == 4800 && v.product.cost == 3300), isTrue);
    expect(b.priceVaries, isFalse);
  });

  test('naam / brand / kapra badalna: har rang ka naam + tag, barcode aur stock wahi; takrao par error', () async {
    await repo.createArticle(suit, opening: {'Black': 3});
    await repo.createArticle(than);
    var a = (await repo.article(clothArticleKey('1024', 'Gul Ahmed')))!;
    final code = a.cell('Black')!.product.barcode;

    await repo.updateArticleInfo(a, design: '1024 Summer', brand: 'Gul Ahmed', fabric: 'Cotton', pieces: '2 Piece');
    a = (await repo.article(clothArticleKey('1024 Summer', 'Gul Ahmed')))!;
    expect(a.variants.length, 3);
    expect(a.fabric, 'Cotton');
    expect(a.pieces, '2 Piece');
    expect(a.category, 'Cotton');
    expect(a.cell('Black')!.product.barcode, code);
    expect(a.cell('Black')!.product.name, 'Gul Ahmed 1024 Summer Black');
    expect(await stockOf(a, 'Black'), 3);
    expect(await repo.article(clothArticleKey('1024', 'Gul Ahmed')), isNull);

    await expectLater(repo.updateArticleInfo(a, design: 'WW 990'), throwsStateError);
  });

  test('exchange 2 suit: nayi line ki laagat poori (ek ki nahi)', () async {
    await repo.createArticle(suit, opening: {'Maroon': 3, 'Black': 3});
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

  test('exchange: purana rang stock mein wapas, naya nikla, nayi bill, farq sahi', () async {
    await repo.createArticle(suit, opening: {'Maroon': 2, 'Black': 2});
    var a = (await repo.articles()).single;
    final maroon = a.cell('Maroon')!.product;
    final black = a.cell('Black')!.product;

    final inv = await SaleRepository.instance.saveSale(
      lines: [
        SaleLine(itemName: maroon.name, barcode: maroon.barcode, qty: 1, unit: 'suit', unitPrice: 4500, cost: 3200, amount: 4500),
      ],
      customerName: '',
      discountInput: 0,
      paidInput: 4500,
      saleType: 'retail',
      saleDateMillis: DateTime.now().millisecondsSinceEpoch,
    );
    expect(await stockOf(a, 'Maroon'), 1);
    expect((await repo.recentClothSales()).map((s) => s.invoice), contains(inv));

    final db = await AppDatabase.instance.database;
    final item = (await db.query('sale_items', where: 'invoice=?', whereArgs: [inv])).single;
    final r = await repo.exchange(invoice: inv, saleItemId: item['id'] as int, newItem: black, newPrice: 4700);

    expect(r.newInvoice, isNotNull);
    expect(r.returnedTotal, 4500);
    expect(r.newTotal, 4700);
    expect(r.difference, 200);
    expect(r.onCredit, isFalse);
    a = (await repo.articles()).single;
    expect(await stockOf(a, 'Maroon'), 2);
    expect(await stockOf(a, 'Black'), 1);

    // Best sellers: wapas hui bill nahi, nayi bill ka Black.
    final sold = await repo.sales();
    expect(sold.map((x) => x.variant.color), ['Black']);
    expect(sold.single.qty, 1);
  });

  test('exchange ka rate: discount wale bill par usi design ka doosra rang = farq 0; size-wise sale discount ke baad', () async {
    await repo.createArticle(suit, opening: {'Maroon': 3, 'Black': 3});
    final a = (await repo.articles()).single;
    final from = a.cell('Maroon')!.product, to = a.cell('Black')!.product;
    final gross = from.salePrice * 2;
    final inv = await SaleRepository.instance.saveSale(
        lines: [SaleLine(itemName: from.name, barcode: from.barcode, qty: 2, unit: from.unit, unitPrice: from.salePrice, cost: from.cost * 2, amount: gross)],
        customerName: '', discountInput: 400, paidInput: gross - 400, saleType: 'retail', saleDateMillis: DateTime.now().millisecondsSinceEpoch);
    expect((await repo.sales()).single.amount, gross - 400);
    final id = (await (await AppDatabase.instance.database).query('sale_items', where: 'invoice=?', whereArgs: [inv])).single['id'] as int;
    final r = await repo.exchange(invoice: inv, saleItemId: id, newItem: to);
    expect([r.newTotal, r.difference], [gross - 400, 0]);
  });

  test('exchange sirf Admin', () async {
    await repo.createArticle(suit, opening: {'Black': 1});
    final a = (await repo.articles()).single;
    Session.role = 'cashier';
    await expectLater(
      repo.exchange(invoice: 'X', saleItemId: 1, newItem: a.variants.first.product),
      throwsStateError,
    );
  });
}
