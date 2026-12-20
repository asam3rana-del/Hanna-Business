import 'product.dart';

/// Shoe article ki maloomat product ke `searchTag` mein:
/// `shoe|<article>|<color>|<size>|<gender>|<brand>` — aur purane stock par Sale lagi ho to aakhir mein
/// `|clr=<asal rate>` (Sale khatam karne par wahi rate wapas).
/// (search mein article / color / brand likhne se bhi item mil jata hai). `|` naam mein nahi aa sakta.
class ShoeTag {
  ShoeTag._();
  static const prefix = 'shoe|';

  static String _clean(String s) => s.replaceAll('|', '/').trim();

  static String build({
    required String article,
    required String color,
    required String size,
    String gender = '',
    String brand = '',
    double regularPrice = 0,
  }) =>
      [
        prefix.substring(0, 4),
        _clean(article),
        _clean(color),
        _clean(size),
        _clean(gender),
        _clean(brand),
        if (regularPrice > 0) 'clr=${_num(regularPrice)}',
      ].join('|');

  static String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// null = shoe tag nahi.
  static ({String article, String color, String size, String gender, String brand, double regularPrice})? parse(String tag) {
    if (!tag.startsWith(prefix)) return null;
    final f = tag.split('|');
    if (f.length < 4) return null;
    String at(int i) => i < f.length ? f[i].trim() : '';
    if (at(1).isEmpty || at(3).isEmpty) return null;
    final clr = at(6);
    final regular = clr.startsWith('clr=') ? (double.tryParse(clr.substring(4)) ?? 0.0) : 0.0;
    return (article: at(1), color: at(2), size: at(3), gender: at(4), brand: at(5), regularPrice: regular);
  }
}

/// Gents / Ladies / Kids / Unisex (tag mein angrezi lafz, screen par dono zabanein).
class ShoeGender {
  ShoeGender._();
  static const gents = 'Gents';
  static const ladies = 'Ladies';
  static const kids = 'Kids';
  static const unisex = 'Unisex';
  static const all = [gents, ladies, kids, unisex];

  static String urdu(String g) => switch (g) {
        gents => 'جینٹس',
        ladies => 'لیڈیز',
        kids => 'بچے',
        unisex => 'سب کے لیے',
        _ => g,
      };
}

/// Aam size runs (ek tap mein bhar jayein).
const shoeSizePresets = <String, String>{
  'Gents 6–11': '6,7,8,9,10,11',
  'Gents 39–44': '39,40,41,42,43,44',
  'Ladies 3–8': '3,4,5,6,7,8',
  'Ladies 36–41': '36,37,38,39,40,41',
  'Kids 1–5': '1,2,3,4,5',
  'Kids 8–13': '8,9,10,11,12,13',
  'Kids 11–13': '11,12,13',
  'Kids 22–39': '22-39',
  'Kids 26–35': '26,27,28,29,30,31,32,33,34,35',
};

/// Aam rang (ek tap mein jodein / hatayein) — naam angrezi (tag aur bill par), screen par Urdu bhi.
const shoeColorPresets = <String, String>{
  'Black': 'کالا',
  'Brown': 'براؤن',
  'Tan': 'ٹین',
  'Maroon': 'میرون',
  'White': 'سفید',
  'Blue': 'نیلا',
  'Navy': 'نیوی',
  'Grey': 'گرے',
  'Beige': 'بیج',
  'Camel': 'کیمل',
  'Mustard': 'سرسوں',
  'Red': 'لال',
  'Pink': 'گلابی',
  'Green': 'ہرا',
  'Golden': 'سنہرا',
  'Silver': 'چاندی',
  'Multi': 'ملا جلا',
};

/// "6-11", "39 - 44", "6,7,8", "6.5, 7" sab samajhta hai. Tarteeb: chhota pehle, dohra nahi.
List<String> parseSizes(String input) {
  final out = <String>[];
  final normalized = input.replaceAll(RegExp(r'\s*[-–]\s*'), '-');
  for (final raw in normalized.split(RegExp(r'[,\s]+'))) {
    final part = raw.trim();
    if (part.isEmpty) continue;
    final m = RegExp(r'^(\d+)-(\d+)$').firstMatch(part);
    if (m != null) {
      var a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
      if (a > b) (a, b) = (b, a);
      if (b - a <= 40) {
        for (var i = a; i <= b; i++) {
          out.add('$i');
        }
        continue;
      }
    }
    out.add(part.replaceAll('|', '/'));
  }
  final seen = <String>{};
  final uniq = [for (final s in out) if (seen.add(s.toLowerCase())) s];
  uniq.sort(compareSizes);
  return uniq;
}

/// Colors: comma se alag ("Black, Brown"), pehla harf bara, dohra nahi. Khali = ek "—" color nahi; khali list.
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

/// Size tarteeb: number ho to number ki tarah (6 < 6.5 < 10), warna harfon se.
int compareSizes(String a, String b) {
  final x = double.tryParse(a), y = double.tryParse(b);
  if (x != null && y != null) return x.compareTo(y);
  if (x != null) return -1;
  if (y != null) return 1;
  return a.toLowerCase().compareTo(b.toLowerCase());
}

/// Product ka naam (bill / search par): "Bata 821 Black #8". Color na ho to "Bata 821 #8".
String shoeVariantName(String article, String color, String size) =>
    [article.trim(), if (color.trim().isNotEmpty) color.trim(), '#${size.trim()}'].join(' ');

class ShoeVariant {
  const ShoeVariant({
    required this.product,
    required this.article,
    required this.color,
    required this.size,
    this.gender = '',
    this.brand = '',
    this.regularPrice = 0,
  });

  final Product product;
  final String article;
  final String color;
  final String size;
  final String gender;
  final String brand;

  /// Sale (purana stock) lagi ho to asal rate; 0 = Sale nahi.
  final double regularPrice;

  bool get onSale => regularPrice > 0;

  /// Asal (bina Sale) rate.
  double get normalPrice => onSale ? regularPrice : product.salePrice;

  /// Tag dobara banana (naam / brand badalne par) — Sale ka asal rate saath rahe.
  String retag({String? article, String? gender, String? brand}) => ShoeTag.build(
      article: article ?? this.article,
      color: color,
      size: size,
      gender: gender ?? this.gender,
      brand: brand ?? this.brand,
      regularPrice: regularPrice);

  /// Article ki pehchan (brand + article, chhote harf).
  String get articleKey => shoeArticleKey(article, brand);

  double get stock => product.stock;

  static ShoeVariant? fromProduct(Product p) {
    final t = ShoeTag.parse(p.searchTag);
    if (t == null) return null;
    return ShoeVariant(
        product: p,
        article: t.article,
        color: t.color,
        size: t.size,
        gender: t.gender,
        brand: t.brand,
        regularPrice: t.regularPrice);
  }
}

String shoeArticleKey(String article, String brand) => '${_norm(brand)}::${_norm(article)}';

/// Chhote/bare harf aur faltu spaces ka farq khatam ("821  Oxford" = "821 oxford").
String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Rang x size khane ki pehchan ('Black|8'), harfon ke farq ke baghair.
String shoeCellKey(String color, String size) => '${_norm(color)}|${_norm(size)}';

/// Ek article (maslan "Bata 821") ke saare color x size.
class ShoeArticle {
  ShoeArticle(this.variants)
      : assert(variants.isNotEmpty),
        key = variants.first.articleKey;

  final List<ShoeVariant> variants;
  final String key;

  ShoeVariant get _f => variants.first;
  String get article => _f.article;
  String get brand => _f.brand;
  String get gender => _f.gender;
  String get category => _f.product.category;

  String get title => brand.isEmpty ? article : '$brand $article';

  List<String> get sizes {
    final s = {for (final v in variants) v.size}.toList()..sort(compareSizes);
    return s;
  }

  List<String> get colors {
    final seen = <String>{};
    return [for (final v in variants) if (seen.add(v.color)) v.color]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  ShoeVariant? cell(String color, String size) {
    for (final v in variants) {
      if (v.color == color && v.size == size) return v;
    }
    return null;
  }

  double get totalPairs => variants.fold(0.0, (a, v) => a + (v.stock > 0 ? v.stock : 0));

  /// Cost par maal ki qeemat (pair ka cost x pairs).
  double get stockValue => variants.fold(0.0, (a, v) => a + (v.stock > 0 ? v.stock * v.product.cost : 0));

  /// Khatam sizes (stock 0 ya kam).
  List<ShoeVariant> get outOfStock => [for (final v in variants) if (v.stock <= 0) v];

  /// Kam bache (reorder level tak, magar khatam nahi).
  List<ShoeVariant> get low => [
        for (final v in variants)
          if (v.stock > 0 && v.product.reorderLevel > 0 && v.stock <= v.product.reorderLevel) v,
      ];

  /// Sab se aam sale rate (sizes ke rate alag ho sakte hain).
  double get salePrice => _mode([for (final v in variants) v.product.salePrice]);
  double get cost => _mode([for (final v in variants) v.product.cost]);

  bool get priceVaries => {for (final v in variants) v.product.salePrice}.length > 1;

  /// Purane stock par Sale lagi hai (kisi bhi size par).
  bool get onSale => variants.any((v) => v.onSale);

  /// Asal rate (Sale se pehle).
  double get normalPrice => _mode([for (final v in variants) v.normalPrice]);

  /// Sale ka discount % (asal rate ke muqable), 0 = Sale nahi.
  int get salePercent {
    if (!onSale) return 0;
    final n = normalPrice;
    return n <= 0 ? 0 : (((n - salePrice) / n) * 100).round();
  }

  static double _mode(List<double> xs) {
    if (xs.isEmpty) return 0;
    final count = <double, int>{};
    for (final x in xs) {
      count[x] = (count[x] ?? 0) + 1;
    }
    return count.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// Search: article, brand, category, color ya size mein.
  bool matches(String q) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return true;
    final hay = [title, category, gender, if (onSale) 'sale', ...colors, ...sizes].join(' ').toLowerCase();
    return t.split(RegExp(r'\s+')).every(hay.contains);
  }
}

/// Variants ko articles mein jama karta hai, naam ki tarteeb se.
List<ShoeArticle> groupArticles(List<ShoeVariant> all) {
  final map = <String, List<ShoeVariant>>{};
  for (final v in all) {
    (map[v.articleKey] ??= []).add(v);
  }
  final list = [for (final l in map.values) ShoeArticle(l)];
  list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  return list;
}

/// Size-wise kul pairs (sab articles) — kaunsa size zyada / kam para hai.
Map<String, double> pairsBySize(List<ShoeVariant> all, {String gender = ''}) {
  final m = <String, double>{};
  for (final v in all) {
    if (gender.isNotEmpty && v.gender != gender) continue;
    m[v.size] = (m[v.size] ?? 0) + (v.stock > 0 ? v.stock : 0);
  }
  final keys = m.keys.toList()..sort(compareSizes);
  return {for (final k in keys) k: m[k]!};
}

/// Naye article ka form data.
class ShoeArticleDraft {
  const ShoeArticleDraft({
    required this.article,
    required this.colors,
    required this.sizes,
    this.brand = '',
    this.gender = ShoeGender.gents,
    this.category = '',
    this.cost = 0,
    this.salePrice = 0,
    this.wholesalePrice = 0,
    this.reorderLevel = 1,
  });

  final String article;
  final String brand;
  final String gender;
  final String category;
  final List<String> colors;
  final List<String> sizes;
  final double cost;
  final double salePrice;
  final double wholesalePrice;
  final double reorderLevel;

  String get key => shoeArticleKey(article, brand);
}
