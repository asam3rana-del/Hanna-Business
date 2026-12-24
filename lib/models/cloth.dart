import 'product.dart';

/// Cloth design ki maloomat product ke `searchTag` mein:
/// `cloth|<design>|<color>|<kind>|<brand>|<fabric>|<pieces>|<thanLength>`
/// (search mein design / color / brand / fabric likhne se bhi item mil jata hai). `|` naam mein nahi aa sakta.
///
/// * kind = [ClothKind.suit] (unstitched suit, stock "suit" mein) ya [ClothKind.fabric] (than ka kapra,
///   stock gaz / meter mein — adha gaz bhi bik sakta hai).
/// * pieces = suit ke liye "2 Piece" / "3 Piece" (fabric par khali).
/// * thanLength = fabric ke ek than mein kitne gaz / meter (sirf hisaab ke liye; khali = pata nahi).
class ClothTag {
  ClothTag._();
  static const prefix = 'cloth|';

  static String _clean(String s) => s.replaceAll('|', '/').trim();

  static String build({
    required String design,
    required String color,
    required String kind,
    String brand = '',
    String fabric = '',
    String pieces = '',
    double thanLength = 0,
  }) =>
      [
        'cloth',
        _clean(design),
        _clean(color),
        ClothKind.normalize(kind),
        _clean(brand),
        _clean(fabric),
        _clean(pieces),
        thanLength > 0 ? _num(thanLength) : '',
      ].join('|');

  /// null = cloth tag nahi.
  static ({
    String design,
    String color,
    String kind,
    String brand,
    String fabric,
    String pieces,
    double thanLength,
  })? parse(String tag) {
    if (!tag.startsWith(prefix)) return null;
    final f = tag.split('|');
    if (f.length < 4) return null;
    String at(int i) => i < f.length ? f[i].trim() : '';
    if (at(1).isEmpty) return null;
    return (
      design: at(1),
      color: at(2),
      kind: ClothKind.normalize(at(3)),
      brand: at(4),
      fabric: at(5),
      pieces: at(6),
      thanLength: double.tryParse(at(7)) ?? 0,
    );
  }
}

String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : '$v';

/// Suit (unstitched, ginti mein) ya Fabric (than / gaz-meter mein).
class ClothKind {
  ClothKind._();
  static const suit = 'suit';
  static const fabric = 'fabric';
  static const all = [suit, fabric];

  static String normalize(String k) => k.trim().toLowerCase() == fabric ? fabric : suit;

  static String english(String k) => k == fabric ? 'Than / Gaz' : 'Unstitched Suit';
  static String urdu(String k) => k == fabric ? 'تھان / گز' : 'ان سلا سوٹ';
}

/// Fabric ki naap ki unit. "gaz" (yard) aam, kuch dukaanein meter.
class ClothUnit {
  ClothUnit._();
  static const gaz = 'gaz';
  static const meter = 'meter';
  static const suit = 'suit';
  static const fabricUnits = [gaz, meter];

  static String urdu(String u) => switch (u) {
        gaz => 'گز',
        meter => 'میٹر',
        suit => 'سوٹ',
        _ => u,
      };
}

/// Aam kapre (ek tap mein bhar jayein).
const clothFabrics = [
  'Lawn',
  'Cotton',
  'Khaddar',
  'Linen',
  'Cambric',
  'Wash & Wear',
  'Karandi',
  'Marina',
  'Chiffon',
  'Silk',
  'Velvet',
  'Boski',
  'Latha',
];

const clothPieces = ['2 Piece', '3 Piece', 'Shirt only', 'Gents Suit'];

/// Aam rang (ek tap mein jodein / hatayein): naam angrezi (tag aur bill par), screen par Urdu bhi.
const clothColorPresets = <String, String>{
  'Black': 'کالا',
  'White': 'سفید',
  'Off White': 'آف وائٹ',
  'Cream': 'کریم',
  'Skin': 'سکن',
  'Grey': 'گرے',
  'Navy': 'نیوی',
  'Sky Blue': 'آسمانی',
  'Maroon': 'میرون',
  'Red': 'لال',
  'Pink': 'گلابی',
  'Peach': 'پیچ',
  'Purple': 'جامنی',
  'Green': 'ہرا',
  'Ferozi': 'فیروزی',
  'Mustard': 'سرسوں',
  'Yellow': 'پیلا',
  'Brown': 'براؤن',
  'Multi': 'ملا جلا',
};

/// Colors: comma se alag ("Red, Sky Blue"), pehla harf bara, dohra nahi.
List<String> parseColors(String input) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in input.split(',')) {
    var c = raw.trim().replaceAll('|', '/');
    if (c.isEmpty) continue;
    c = c[0].toUpperCase() + c.substring(1);
    if (seen.add(c.toLowerCase())) out.add(c);
  }
  return out;
}

/// Product ka naam (bill / search par): "Gul Ahmed 1024 Maroon". Color na ho to "Gul Ahmed 1024".
String clothVariantName(String design, String color, {String brand = ''}) {
  final d = design.trim();
  final b = brand.trim();
  final title = b.isEmpty || d.toLowerCase().startsWith(b.toLowerCase()) ? d : '$b $d';
  return [title, if (color.trim().isNotEmpty) color.trim()].join(' ');
}

String clothArticleKey(String design, String brand) => '${brand.trim().toLowerCase()}::${design.trim().toLowerCase()}';

/// Ek design ka ek rang (apna barcode, apna stock).
class ClothVariant {
  const ClothVariant({
    required this.product,
    required this.design,
    required this.color,
    required this.kind,
    this.brand = '',
    this.fabric = '',
    this.pieces = '',
    this.thanLength = 0,
  });

  final Product product;
  final String design;
  final String color;
  final String kind;
  final String brand;
  final String fabric;
  final String pieces;
  final double thanLength;

  String get articleKey => clothArticleKey(design, brand);
  bool get isFabric => kind == ClothKind.fabric;
  double get stock => product.stock;

  /// Suit: "suit"; fabric: product ki unit (gaz / meter).
  String get unit => isFabric ? (product.unit.trim().isEmpty ? ClothUnit.gaz : product.unit.trim()) : ClothUnit.suit;

  bool get isOut => stock <= 0;
  bool get isLow => stock > 0 && product.reorderLevel > 0 && stock <= product.reorderLevel;

  static ClothVariant? fromProduct(Product p) {
    final t = ClothTag.parse(p.searchTag);
    if (t == null) return null;
    return ClothVariant(
      product: p,
      design: t.design,
      color: t.color,
      kind: t.kind,
      brand: t.brand,
      fabric: t.fabric,
      pieces: t.pieces,
      thanLength: t.thanLength,
    );
  }
}

/// Stock ko than + gaz mein ("3 than 12.5 gaz"). [thanLength] 0 ho to sirf gaz.
String thanBreakdown(double qty, double thanLength, String unit) {
  final u = unit;
  if (thanLength <= 0 || qty < thanLength) return '${fmtQty(qty)} $u';
  final thans = (qty / thanLength).floor();
  final rest = qty - thans * thanLength;
  return rest.abs() < 0.001 ? '$thans than' : '$thans than ${fmtQty(rest)} $u';
}

/// 12 -> "12", 2.5 -> "2.5", 0.333333 -> "0.33".
String fmtQty(double v) {
  if ((v - v.roundToDouble()).abs() < 0.001) return v.round().toString();
  final s = v.toStringAsFixed(2);
  return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
}

/// Ek design (maslan "Gul Ahmed 1024") ke saare rang.
class ClothArticle {
  ClothArticle(this.variants)
      : assert(variants.isNotEmpty),
        key = variants.first.articleKey;

  final List<ClothVariant> variants;
  final String key;

  ClothVariant get _f => variants.first;
  String get design => _f.design;
  String get brand => _f.brand;
  String get kind => _f.kind;
  String get fabric => _f.fabric;
  String get pieces => _f.pieces;
  double get thanLength => _f.thanLength;
  String get unit => _f.unit;
  bool get isFabric => _f.isFabric;
  String get category => _f.product.category;

  String get title => clothVariantName(design, '', brand: brand);

  /// "Lawn • 3 Piece" / "Cotton • gaz".
  String get subtitle => [
        if (fabric.isNotEmpty) fabric,
        if (!isFabric && pieces.isNotEmpty) pieces,
        if (isFabric && thanLength > 0) '1 than = ${fmtQty(thanLength)} $unit',
      ].join('  •  ');

  List<String> get colors {
    final seen = <String>{};
    return [for (final v in variants) if (seen.add(v.color)) v.color]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  ClothVariant? cell(String color) {
    for (final v in variants) {
      if (v.color == color) return v;
    }
    return null;
  }

  /// Kul stock (suits ginti, ya gaz / meter).
  double get totalStock => variants.fold(0.0, (a, v) => a + (v.stock > 0 ? v.stock : 0));

  /// Cost par maal ki qeemat.
  double get stockValue => variants.fold(0.0, (a, v) => a + (v.stock > 0 ? v.stock * v.product.cost : 0));

  /// Khatam rang.
  List<ClothVariant> get outOfStock => [for (final v in variants) if (v.isOut) v];

  /// Kam bache (reorder level tak, magar khatam nahi).
  List<ClothVariant> get low => [for (final v in variants) if (v.isLow) v];

  double get salePrice => _mode([for (final v in variants) v.product.salePrice]);
  double get cost => _mode([for (final v in variants) v.product.cost]);
  bool get priceVaries => {for (final v in variants) v.product.salePrice}.length > 1;

  static double _mode(List<double> xs) {
    if (xs.isEmpty) return 0;
    final count = <double, int>{};
    for (final x in xs) {
      count[x] = (count[x] ?? 0) + 1;
    }
    return count.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// "24 suits" / "3 than 12 gaz".
  String stockLabel() => isFabric ? thanBreakdown(totalStock, thanLength, unit) : '${fmtQty(totalStock)} suit';

  /// Search: design, brand, kapra, category, rang mein.
  bool matches(String q) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return true;
    final hay = [title, fabric, pieces, category, ClothKind.english(kind), ...colors].join(' ').toLowerCase();
    return t.split(RegExp(r'\s+')).every(hay.contains);
  }
}

/// Variants ko designs mein jama karta hai, naam ki tarteeb se.
List<ClothArticle> groupClothArticles(List<ClothVariant> all) {
  final map = <String, List<ClothVariant>>{};
  for (final v in all) {
    (map[v.articleKey] ??= []).add(v);
  }
  final list = [for (final l in map.values) ClothArticle(l)];
  list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  return list;
}

/// Kapre (fabric type) ke hisaab se kul stock: suits alag, gaz / meter alag.
class FabricTotal {
  FabricTotal(this.fabric);
  final String fabric;
  double suits = 0;
  double gaz = 0;
  double meter = 0;
  double value = 0;
  int designs = 0;
}

List<FabricTotal> totalsByFabric(List<ClothArticle> articles) {
  final m = <String, FabricTotal>{};
  for (final a in articles) {
    final key = a.fabric.isEmpty ? 'Other' : a.fabric;
    final t = m.putIfAbsent(key, () => FabricTotal(key));
    t.designs++;
    t.value += a.stockValue;
    if (!a.isFabric) {
      t.suits += a.totalStock;
    } else if (a.unit == ClothUnit.meter) {
      t.meter += a.totalStock;
    } else {
      t.gaz += a.totalStock;
    }
  }
  final list = m.values.toList()..sort((a, b) => b.value.compareTo(a.value));
  return list;
}

/// Naye design ka form data.
class ClothArticleDraft {
  const ClothArticleDraft({
    required this.design,
    required this.colors,
    this.kind = ClothKind.suit,
    this.brand = '',
    this.fabric = '',
    this.pieces = '',
    this.unit = ClothUnit.gaz,
    this.thanLength = 0,
    this.category = '',
    this.cost = 0,
    this.salePrice = 0,
    this.wholesalePrice = 0,
    this.reorderLevel = 1,
  });

  final String design;
  final String kind;
  final String brand;
  final String fabric;
  final String pieces;

  /// Sirf fabric: gaz / meter.
  final String unit;
  final double thanLength;
  final String category;
  final List<String> colors;

  /// Suit: fi suit; fabric: fi gaz / meter.
  final double cost;
  final double salePrice;
  final double wholesalePrice;
  final double reorderLevel;

  bool get isFabric => kind == ClothKind.fabric;
  String get productUnit => isFabric ? unit : ClothUnit.suit;
  String get key => clothArticleKey(design, brand);
}
