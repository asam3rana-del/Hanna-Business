import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/models/shoe.dart';
import 'package:ah_developer_kiryana_store/models/sized_kind.dart';
import 'package:flutter_test/flutter_test.dart';

Product _p(String code, String article, String color, String size,
        {double stock = 0, double reorder = 1, double sale = 2500, double cost = 1800, String gender = 'Gents', String brand = 'Bata'}) =>
    Product(
      barcode: code,
      name: shoeVariantName(article, color, size),
      stock: stock,
      reorderLevel: reorder,
      salePrice: sale,
      cost: cost,
      searchTag: ShoeTag.build(article: article, color: color, size: size, gender: gender, brand: brand),
    );

void main() {
  group('ShoeTag', () {
    test('build + parse round trip', () {
      final t = ShoeTag.build(article: '821 Oxford', color: 'Black', size: '8', gender: 'Gents', brand: 'Bata');
      expect(t, 'shoe|821 Oxford|Black|8|Gents|Bata');
      final r = ShoeTag.parse(t)!;
      expect(r.article, '821 Oxford');
      expect(r.color, 'Black');
      expect(r.size, '8');
      expect(r.gender, 'Gents');
      expect(r.brand, 'Bata');
    });

    test('Sale (purana stock) ka asal rate tag mein, purane tag par 0', () {
      final t = ShoeTag.build(article: '821', color: 'Black', size: '8', gender: 'Gents', brand: 'Bata', regularPrice: 2500);
      expect(t, 'shoe|821|Black|8|Gents|Bata|clr=2500');
      expect(ShoeTag.parse(t)!.regularPrice, 2500);
      expect(ShoeTag.parse('shoe|821|Black|8|Gents|Bata')!.regularPrice, 0);
    });

    test('pipe in a field cannot break the tag', () {
      final t = ShoeTag.build(article: 'A|B', color: 'Red', size: '7');
      expect(ShoeTag.parse(t)!.article, 'A/B');
    });

    test('non-shoe tags are ignored', () {
      expect(ShoeTag.parse(''), isNull);
      expect(ShoeTag.parse('Aloo Bukhara'), isNull);
      expect(ShoeTag.parse('shoe|'), isNull);
      expect(ShoeTag.parse('shoe|X||'), isNull); // size khali
    });

    test('search still finds the item by article / color / brand', () {
      final p = _p('S1', '821', 'Brown', '9');
      expect(p.matchesQuery('821 brown 9'), isTrue);
      expect(p.matchesQuery('bata'), isTrue);
    });
  });

  group('sizes & colors', () {
    test('parseSizes ranges, lists, half sizes, order, duplicates', () {
      expect(parseSizes('6-11'), ['6', '7', '8', '9', '10', '11']);
      expect(parseSizes('39 – 41'), ['39', '40', '41']);
      expect(parseSizes('7, 6.5, 6, 7'), ['6', '6.5', '7']);
      expect(parseSizes('10 9 8'), ['8', '9', '10']);
      expect(parseSizes('S, M, 8'), ['8', 'M', 'S']);
      expect(parseSizes(''), isEmpty);
      // Bachon ke size presets
      for (final v in SizedKind.shoe.sizePresets.values) {
        expect(parseSizes(v), isNotEmpty);
      }
      expect(parseSizes(SizedKind.shoe.sizePresets['Kids 1–5']!), ['1', '2', '3', '4', '5']);
      expect(parseSizes(SizedKind.shoe.sizePresets['Kids 11–13']!), ['11', '12', '13']);
      expect(parseSizes(SizedKind.shoe.sizePresets['Kids 22–39']!).length, 18);
    });

    test('parseColors trims, capitalises, de-duplicates', () {
      expect(parseColors(' black, Brown ,BLACK,, tan'), ['Black', 'Brown', 'Tan']);
      expect(parseColors(''), isEmpty);
    });

    test('variant name', () {
      expect(shoeVariantName('821', 'Black', '8'), '821 Black #8');
      expect(shoeVariantName('821', '', '8'), '821 #8');
    });
  });

  group('articles', () {
    final variants = [
      for (final p in [
        _p('S1', '821', 'Black', '7', stock: 3),
        _p('S2', '821', 'Black', '8', stock: 0),
        _p('S3', '821', 'Brown', '7', stock: 1),
        _p('S4', '821', 'Brown', '8', stock: 5, sale: 2700),
        _p('S5', 'Kito', '', '36', stock: 2, gender: 'Ladies', brand: ''),
        Product(barcode: 'X', name: 'Polish', stock: 9),
      ])
        if (ShoeVariant.fromProduct(p) case final v?) v,
    ];

    test('only tagged products become variants', () {
      expect(variants.length, 5);
    });

    test('grouping, matrix cells and totals', () {
      final list = groupArticles(variants);
      expect(list.map((a) => a.title), ['Bata 821', 'Kito']);
      final a = list.first;
      expect(a.sizes, ['7', '8']);
      expect(a.colors, ['Black', 'Brown']);
      expect(a.cell('Brown', '8')!.product.barcode, 'S4');
      expect(a.cell('Red', '8'), isNull);
      expect(a.totalPairs, 9);
      expect(a.stockValue, 9 * 1800);
      expect(a.outOfStock.map((v) => v.product.barcode), ['S2']);
      expect(a.low.map((v) => v.product.barcode), ['S3']); // 1 <= reorder 1
      expect(a.salePrice, 2500);
      expect(a.priceVaries, isTrue);
      expect(a.matches('821 brown'), isTrue);
      expect(a.matches('ladies'), isFalse);
    });

    test('pairs by size, with gender filter', () {
      expect(pairsBySize(variants), {'7': 4.0, '8': 5.0, '36': 2.0});
      expect(pairsBySize(variants, gender: 'Ladies'), {'36': 2.0});
    });
  });
}
