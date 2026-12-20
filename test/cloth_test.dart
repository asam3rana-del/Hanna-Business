import 'package:ah_developer_kiryana_store/models/cloth.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

Product _suit(String code, String design, String color,
        {double stock = 0, double reorder = 1, double sale = 4500, double cost = 3200, String brand = 'Gul Ahmed'}) =>
    Product(
      barcode: code,
      name: clothVariantName(design, color, brand: brand),
      stock: stock,
      reorderLevel: reorder,
      salePrice: sale,
      cost: cost,
      unit: ClothUnit.suit,
      searchTag: ClothTag.build(design: design, color: color, kind: ClothKind.suit, brand: brand, fabric: 'Lawn', pieces: '3 Piece'),
    );

Product _than(String code, String design, String color, {double stock = 0, double reorder = 5, String unit = 'gaz'}) => Product(
      barcode: code,
      name: clothVariantName(design, color),
      stock: stock,
      reorderLevel: reorder,
      salePrice: 450,
      cost: 300,
      unit: unit,
      searchTag: ClothTag.build(design: design, color: color, kind: ClothKind.fabric, fabric: 'Wash & Wear', thanLength: 40),
    );

void main() {
  group('ClothTag', () {
    test('build + parse round trip', () {
      final t = ClothTag.build(
          design: '1024 Summer', color: 'Maroon', kind: ClothKind.suit, brand: 'Gul Ahmed', fabric: 'Lawn', pieces: '3 Piece');
      expect(t, 'cloth|1024 Summer|Maroon|suit|Gul Ahmed|Lawn|3 Piece|');
      final r = ClothTag.parse(t)!;
      expect(r.design, '1024 Summer');
      expect(r.color, 'Maroon');
      expect(r.kind, ClothKind.suit);
      expect(r.brand, 'Gul Ahmed');
      expect(r.fabric, 'Lawn');
      expect(r.pieces, '3 Piece');
      expect(r.thanLength, 0);
    });

    test('fabric with than length', () {
      final r = ClothTag.parse(ClothTag.build(design: 'WW 990', color: '', kind: 'fabric', thanLength: 37.5))!;
      expect(r.kind, ClothKind.fabric);
      expect(r.thanLength, 37.5);
      expect(r.color, '');
    });

    test('pipe in a field cannot break the tag', () {
      final t = ClothTag.build(design: 'A|B', color: 'Red', kind: ClothKind.suit);
      expect(ClothTag.parse(t)!.design, 'A/B');
    });

    test('non-cloth tags are ignored', () {
      expect(ClothTag.parse(''), isNull);
      expect(ClothTag.parse('shoe|821|Black|8'), isNull);
      expect(ClothTag.parse('cloth|'), isNull);
    });

    test('search still finds the item by design / color / brand / fabric', () {
      final p = _suit('C1', '1024', 'Sky Blue');
      expect(p.matchesQuery('1024 sky'), isTrue);
      expect(p.matchesQuery('gul ahmed'), isTrue);
      expect(p.matchesQuery('lawn'), isTrue);
    });
  });

  group('names & units', () {
    test('variant name does not repeat brand', () {
      expect(clothVariantName('1024', 'Maroon', brand: 'Gul Ahmed'), 'Gul Ahmed 1024 Maroon');
      expect(clothVariantName('Gul Ahmed 1024', 'Maroon', brand: 'Gul Ahmed'), 'Gul Ahmed 1024 Maroon');
      expect(clothVariantName('Latha 40', ''), 'Latha 40');
    });

    test('gaz / meter are fractional, suit is not', () {
      expect(_than('F1', 'X', 'White').isValidSmallestQty(2.5), isTrue);
      expect(_than('F2', 'X', 'White', unit: 'meter').isValidSmallestQty(1.25), isTrue);
      expect(_suit('S1', 'X', 'Red').isValidSmallestQty(1.5), isFalse);
    });

    test('than breakdown', () {
      expect(thanBreakdown(92.5, 40, 'gaz'), '2 than 12.5 gaz');
      expect(thanBreakdown(80, 40, 'gaz'), '2 than');
      expect(thanBreakdown(12, 40, 'gaz'), '12 gaz');
      expect(thanBreakdown(12, 0, 'meter'), '12 meter');
      expect(fmtQty(0.333333), '0.33');
      expect(fmtQty(2.5), '2.5');
    });

    test('parseColors trims, capitalises, de-duplicates', () {
      expect(parseColors(' maroon, Sky blue ,MAROON,, white'), ['Maroon', 'Sky blue', 'White']);
    });
  });

  group('articles', () {
    final vs = [
      for (final p in [
        _suit('C1', '1024', 'Maroon', stock: 6),
        _suit('C2', '1024', 'Black', stock: 0),
        _suit('C3', '1024', 'White', stock: 1),
        _than('C4', 'WW 990', 'White', stock: 92.5),
        _than('C5', 'WW 990', 'Cream', stock: 3),
        _suit('C6', '1024', 'Maroon', stock: 2, brand: 'Sapphire'), // doosra brand = alag design
      ])
        ClothVariant.fromProduct(p)!,
    ];

    test('grouping, stock, finished and low colors', () {
      final list = groupClothArticles(vs);
      expect(list.length, 3);
      final ga = list.firstWhere((a) => a.brand == 'Gul Ahmed');
      expect(ga.title, 'Gul Ahmed 1024');
      expect(ga.colors, ['Black', 'Maroon', 'White']);
      expect(ga.totalStock, 7);
      expect(ga.outOfStock.map((v) => v.color), ['Black']);
      expect(ga.low.map((v) => v.color), ['White']);
      expect(ga.stockValue, 7 * 3200);
      expect(ga.stockLabel(), '7 suit');
      final ww = list.firstWhere((a) => a.isFabric);
      expect(ww.totalStock, 95.5);
      expect(ww.low.map((v) => v.color), ['Cream']);
      expect(ww.stockLabel(), '2 than 15.5 gaz');
      expect(ww.matches('wash white'), isTrue);
    });

    test('totals by fabric', () {
      final t = totalsByFabric(groupClothArticles(vs));
      final lawn = t.firstWhere((x) => x.fabric == 'Lawn');
      expect(lawn.suits, 9);
      expect(lawn.designs, 2);
      final ww = t.firstWhere((x) => x.fabric == 'Wash & Wear');
      expect(ww.gaz, 95.5);
      expect(ww.suits, 0);
    });
  });
}
