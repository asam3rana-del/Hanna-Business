import 'product.dart';

/// Hardware item ki maloomat product ke `searchTag` mein:
/// `hw|<item>|<size>|<company>|<group>|<shade>`
/// (search mein item / size / company / shade likhne se bhi maal mil jata hai). `|` naam mein nahi aa sakta.
/// Yehi tag cloud sync aur backup mein pehle se jata hai — nayi table / migration nahi.
class HwTag {
  HwTag._();
  static const prefix = 'hw|';

  static String _clean(String s) => s.replaceAll('|', '/').trim();

  static String build({
    required String item,
    String size = '',
    String company = '',
    String group = HwGroup.hardware,
    String shade = '',
  }) =>
      ['hw', _clean(item), _clean(size), _clean(company), HwGroup.normalize(group), _clean(shade)].join('|');

  /// null = hardware tag nahi.
  static ({String item, String size, String company, String group, String shade})? parse(String tag) {
    if (!tag.startsWith(prefix)) return null;
    final f = tag.split('|');
    String at(int i) => i < f.length ? f[i].trim() : '';
    if (at(1).isEmpty) return null;
    return (item: at(1), size: at(2), company: at(3), group: HwGroup.normalize(at(4)), shade: at(5));
  }
}

/// Dukaan ke bare shobe.
class HwGroup {
  HwGroup._();
  static const hardware = 'hardware';
  static const sanitary = 'sanitary';
  static const electric = 'electric';
  static const paint = 'paint';
  static const building = 'building';
  static const tools = 'tools';
  static const all = [hardware, sanitary, electric, paint, building, tools];

  static String normalize(String g) {
    final t = g.trim().toLowerCase();
    return all.contains(t) ? t : hardware;
  }

  static String english(String g) => switch (g) {
        sanitary => 'Sanitary & Pipe',
        electric => 'Electric',
        paint => 'Paint',
        building => 'Cement & Sariya',
        tools => 'Tools',
        _ => 'Hardware',
      };

  static String urdu(String g) => switch (g) {
        sanitary => 'سینیٹری اور پائپ',
        electric => 'بجلی',
        paint => 'پینٹ',
        building => 'سیمنٹ اور سریا',
        tools => 'اوزار',
        _ => 'ہارڈویئر',
      };
}

/// Aam companies — form mein ek tap par. Dukandar apni bhi likh sakta hai.
const hwSizePresets = <String, List<String>>{
  HwGroup.hardware: ['1"', '1.5"', '2"', '2.5"', '3"', '4"', '6 mm', '8 mm', '10 mm', '12 mm'],
  HwGroup.sanitary: ['1/2"', '3/4"', '1"', '1-1/4"', '1-1/2"', '2"', '3"', '4"', '6"'],
  HwGroup.electric: ['1/0.044', '3/0.029', '7/0.029', '7/0.036', '7/0.044', '2.5 mm', '4 mm', '6 mm'],
  HwGroup.paint: ['Quarter', 'Half', 'Gallon', 'Drum'],
  HwGroup.building: ['2 sutar', '3 sutar', '4 sutar', '5 sutar', '6 sutar', '8 sutar'],
  HwGroup.tools: ['Small', 'Medium', 'Large', '6"', '8"', '10"', '12"'],
};

/// Bikne wali (sab se chhoti) unit.
class HwUnit {
  HwUnit._();
  static const pcs = 'pcs';
  static const kg = 'kg';
  static const feet = 'feet';
  static const meter = 'meter';
  static const bag = 'bag';
  static const set = 'set';
  static const sqft = 'sqft';
  static const cft = 'cft';
  static const litre = 'litre';
  static const base = [pcs, kg, feet, meter, bag, set, sqft, cft, litre];

  /// Bara packing: "1 coil = 90 meter", "1 length = 13 feet", "1 box = 144 pcs".
  static const packs = ['coil', 'length', 'box', 'dozen', 'carton', 'bundle', 'sheet', 'ton'];

  /// Is pack ki aam miqdar is unit mein (0 = khud likhein).
  static double usualQty(String pack, String unit) => switch ((pack, unit)) {
        ('coil', meter) => 90,
        ('coil', feet) => 300,
        ('length', feet) => 13,
        ('length', meter) => 4,
        ('dozen', pcs) => 12,
        ('dozen', set) => 12,
        ('box', pcs) => 144,
        ('ton', kg) => 1000,
        ('ton', bag) => 20,
        _ => 0,
      };

  static String urdu(String u) => switch (u) {
        pcs => 'عدد',
        kg => 'کلو',
        feet => 'فٹ',
        meter => 'میٹر',
        bag => 'بوری',
        set => 'سیٹ',
        sqft => 'مربع فٹ',
        cft => 'مکعب فٹ',
        litre => 'لیٹر',
        'coil' => 'کوائل',
        'length' => 'لمبائی',
        'box' => 'ڈبہ',
        'dozen' => 'درجن',
        'carton' => 'کارٹن',
        'bundle' => 'بنڈل',
        'sheet' => 'شیٹ',
        'ton' => 'ٹن',
        _ => u,
      };
}

/// Comma se alag list ("1/2", 3/4", 1""); khali aur dohre hat jate hain.
List<String> parseHwList(String input) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in input.split(RegExp(r'[,،\n]'))) {
    final c = raw.trim().replaceAll('|', '/');
    if (c.isNotEmpty && seen.add(c.toLowerCase())) out.add(c);
  }
  return out;
}

/// Bill / search par naam: "Dadex PVC Pipe 3/4"", "ICI Weather Shield White Gallon".
String hwName(String item, {String size = '', String company = '', String shade = ''}) {
  final i = item.trim();
  final c = company.trim();
  final title = c.isEmpty || i.toLowerCase().startsWith(c.toLowerCase()) ? i : '$c $i';
  return [title, if (shade.trim().isNotEmpty) shade.trim(), if (size.trim().isNotEmpty) size.trim()].join(' ');
}

String hwItemKey(String item, String company) => '${company.trim().toLowerCase()}::${item.trim().toLowerCase()}';

String hwSizeKey(String size, String shade) => '${shade.trim().toLowerCase()}::${size.trim().toLowerCase()}';

/// 12 -> "12", 2.5 -> "2.5", 0.333333 -> "0.33".
String fmtQty(double v) {
  if ((v - v.roundToDouble()).abs() < 0.001) return v.round().toString();
  final s = v.toStringAsFixed(2);
  return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
}

/// Raqam comma ke saath: 27500 -> "27,500", 38.5 -> "38.5".
String fmtRs(double v) {
  final t = fmtQty(v).split('.');
  final whole = t[0].replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => ',');
  return t.length > 1 ? '$whole.${t[1]}' : whole;
}

/// Ek item ka ek size / shade (apna barcode, apna rate, apna stock).
class HwVariant {
  const HwVariant({
    required this.product,
    required this.item,
    this.size = '',
    this.company = '',
    this.group = HwGroup.hardware,
    this.shade = '',
  });

  final Product product;
  final String item;
  final String size;
  final String company;
  final String group;
  final String shade;

  String get itemKey => hwItemKey(item, company);
  String get sizeKey => hwSizeKey(size, shade);

  /// "3/4"" ya "White • Gallon"; dono khali = ''.
  String get label => [if (shade.isNotEmpty) shade, if (size.isNotEmpty) size].join(' • ');

  bool get hasPack => product.secondaryUnit.trim().isNotEmpty && product.secondaryUnitQty > 0;

  /// Bikne wali unit (feet / kg / pcs); stock isi mein hai.
  String get unit => product.smallestUnitName();

  /// Rate bikne wali unit par.
  double per(double primaryRate) => product.fromPrimaryUnitRate(primaryRate, unit);
  double get retail => per(product.salePrice);
  double get wholesale => per(product.wholesalePrice);
  double get contractor => per(product.shopkeeperPrice);
  double get costPerUnit => per(product.cost);

  double get stock => product.stock;
  double get stockValue => stock > 0 ? stock * costPerUnit : 0;

  /// Reorder level bhi stock ki tarah sab se chhoti (bikne wali) unit mein — Low Stock report jaisa.
  bool get isOut => stock <= 0.0001;
  bool get isLow => !isOut && product.reorderLevel > 0 && stock <= product.reorderLevel;

  String stockLabel() => product.formatStockBreakdown();

  static HwVariant? fromProduct(Product p) {
    final t = HwTag.parse(p.searchTag);
    if (t == null) return null;
    return HwVariant(product: p, item: t.item, size: t.size, company: t.company, group: t.group, shade: t.shade);
  }
}

/// Size ko naap ki tarteeb dene ke liye adad: 1/2" = 0.5, 1-1/4" = 1.25, "6 mm" = 6, "Gallon" = null.
double? hwSizeNumber(String s) {
  final t = s.trim();
  final mixed = RegExp(r'^(\d+)[\s-]+(\d+)/(\d+)(?!\.)').firstMatch(t);
  if (mixed != null) {
    final d = double.parse(mixed[3]!);
    return d == 0 ? null : double.parse(mixed[1]!) + double.parse(mixed[2]!) / d;
  }
  // "7/0.029" (taar: 7 tor, 0.029 motai) taqseem nahi — tor x motai ka raqba.
  final wire = RegExp(r'^(\d+)/(0\.\d+)').firstMatch(t);
  if (wire != null) {
    final w = double.parse(wire[2]!);
    return double.parse(wire[1]!) * w * w * 1000;
  }
  final frac = RegExp(r'^(\d+)/(\d+)').firstMatch(t);
  if (frac != null) {
    final d = double.parse(frac[2]!);
    return d == 0 ? null : double.parse(frac[1]!) / d;
  }
  final n = RegExp(r'^(\d+(?:\.\d+)?)').firstMatch(t);
  return n == null ? null : double.parse(n[1]!);
}

const _paintOrder = ['quarter', 'half', 'gallon', 'drum'];
const _wordOrder = ['small', 'medium', 'large'];

int compareHwSizes(String a, String b) {
  for (final order in const [_paintOrder, _wordOrder]) {
    final x = order.indexOf(a.trim().toLowerCase()), y = order.indexOf(b.trim().toLowerCase());
    if (x >= 0 && y >= 0) return x.compareTo(y);
  }
  final x = hwSizeNumber(a), y = hwSizeNumber(b);
  if (x != null && y != null && x != y) return x.compareTo(y);
  if (x != null && y == null) return -1;
  if (x == null && y != null) return 1;
  return a.toLowerCase().compareTo(b.toLowerCase());
}

/// Ek item (maslan "Dadex PVC Pipe") ke saare size / shade.
class HwItem {
  HwItem(List<HwVariant> list)
      : assert(list.isNotEmpty),
        key = list.first.itemKey,
        variants = [...list]..sort((a, b) {
            final s = a.shade.toLowerCase().compareTo(b.shade.toLowerCase());
            return s != 0 ? s : compareHwSizes(a.size, b.size);
          });

  final String key;
  final List<HwVariant> variants;

  HwVariant get _f => variants.first;
  String get item => _f.item;
  String get company => _f.company;
  String get group => _f.group;
  String get unit => _f.unit;
  String get title => hwName(item, company: company);

  List<HwVariant> get outOfStock => [for (final v in variants) if (v.isOut) v];
  List<HwVariant> get low => [for (final v in variants) if (v.isLow) v];
  bool get needsOrder => outOfStock.isNotEmpty || low.isNotEmpty;

  double get totalStock => variants.fold(0.0, (a, v) => a + (v.stock > 0 ? v.stock : 0));
  double get stockValue => variants.fold(0.0, (a, v) => a + v.stockValue);

  /// "Rs 85" ya "Rs 85 - 320" (bikne wali unit par).
  String rateRange() {
    final r = [for (final v in variants) if (v.retail > 0) v.retail]..sort();
    if (r.isEmpty) return '-';
    return r.first == r.last ? 'Rs ${fmtRs(r.first)}' : 'Rs ${fmtRs(r.first)} - ${fmtRs(r.last)}';
  }

  bool matches(String q) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return true;
    final hay = [title, HwGroup.english(group), for (final v in variants) v.label].join(' ').toLowerCase();
    return t.split(RegExp(r'\s+')).every(hay.contains);
  }
}

List<HwItem> groupHwItems(Iterable<HwVariant> all) {
  final map = <String, List<HwVariant>>{};
  for (final v in all) {
    (map[v.itemKey] ??= []).add(v);
  }
  return [for (final l in map.values) HwItem(l)]
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
}

/// Form ki ek line: ek size / shade. Saare rate aur opening BIKNE WALI unit par.
class HwSizeDraft {
  const HwSizeDraft({
    this.size = '',
    this.shade = '',
    this.cost = 0,
    this.retail = 0,
    this.wholesale = 0,
    this.contractor = 0,
    this.opening = 0,
    this.packQty = 0,
  });

  final String size;
  final String shade;
  final double cost;
  final double retail;
  final double wholesale;
  final double contractor;
  final double opening;

  /// Is size ka pack (0 = item wala aam pack).
  final double packQty;

  String get key => hwSizeKey(size, shade);
}

class HwItemDraft {
  const HwItemDraft({
    required this.item,
    required this.sizes,
    this.company = '',
    this.group = HwGroup.hardware,
    this.unit = HwUnit.pcs,
    this.pack = '',
    this.packQty = 0,
    this.reorder = 0,
  });

  final String item;
  final String company;
  final String group;

  /// Bikne wali unit.
  final String unit;

  /// Bara pack ('' = nahi) aur us mein kitne [unit].
  final String pack;
  final double packQty;

  /// Kam hone ki warning, bikne wali unit mein.
  final double reorder;
  final List<HwSizeDraft> sizes;

  String get key => hwItemKey(item, company);

  Product toProduct(HwSizeDraft s, String barcode) {
    final q = s.packQty > 0 ? s.packQty : packQty;
    final packed = pack.trim().isNotEmpty && q > 0;
    final f = packed ? q : 1.0;
    return Product(
      barcode: barcode,
      name: hwName(item, size: s.size, company: company, shade: s.shade),
      category: HwGroup.english(group),
      unit: packed ? pack.trim() : unit,
      secondaryUnit: packed ? unit : '',
      secondaryUnitQty: packed ? q : 0,
      cost: s.cost * f,
      salePrice: s.retail * f,
      wholesalePrice: s.wholesale * f,
      shopkeeperPrice: s.contractor * f,
      stock: s.opening,
      openingStock: s.opening,
      reorderLevel: reorder,
      // Sale hamesha bikne wali unit se shuru ho (feet / pcs), pack se nahi.
      defaultUnitIndex: packed ? 1 : 0,
      quickSaleDefaultUnitIndex: packed ? 1 : 0,
      searchTag: HwTag.build(item: item, size: s.size, company: company, group: group, shade: s.shade),
    );
  }
}

// ------------------------------------------------------------------ Company ka rate update

enum HwRateKind { cost, retail, wholesale, contractor }

/// Ek item ke naye rate — PRIMARY unit par (DB jaisa); null = nahi badla.
class HwRateRow {
  const HwRateRow(this.variant, this.newRates);
  final HwVariant variant;
  final Map<HwRateKind, double> newRates;

  static double oldRate(Product p, HwRateKind k) => switch (k) {
        HwRateKind.cost => p.cost,
        HwRateKind.retail => p.salePrice,
        HwRateKind.wholesale => p.wholesalePrice,
        HwRateKind.contractor => p.shopkeeperPrice,
      };

  double oldPer(HwRateKind k) => variant.per(oldRate(variant.product, k));
  double newPer(HwRateKind k) => variant.per(newRates[k] ?? oldRate(variant.product, k));

  /// Naya sale rate (koi bhi) naye cost se kam => nuqsan.
  bool get belowCost {
    final c = newRates[HwRateKind.cost] ?? variant.product.cost;
    if (c <= 0) return false;
    for (final k in const [HwRateKind.retail, HwRateKind.wholesale, HwRateKind.contractor]) {
      final r = newRates[k] ?? oldRate(variant.product, k);
      if (r > 0 && r < c - 0.005) return true;
    }
    return false;
  }
}

/// [value] % ya Rs (bikne wali unit par) barhao (+) ya ghatao (-). [step] = bikne wali unit ka rate is ke
/// nazdeek tak gol (0 = paise tak). Jo rate pehle se 0 hai wo 0 hi rehta hai. Sirf plan — kuch save nahi.
List<HwRateRow> planHwRates(
  Iterable<HwVariant> variants, {
  required double value,
  required bool percent,
  required Set<HwRateKind> kinds,
  double step = 1,
}) {
  if (value == 0 || !value.isFinite || kinds.isEmpty || (percent && value <= -100)) return const [];
  final out = <HwRateRow>[];
  for (final v in variants) {
    final next = <HwRateKind, double>{};
    for (final k in kinds) {
      final old = v.per(HwRateRow.oldRate(v.product, k));
      if (old <= 0) continue;
      var r = percent ? old * (1 + value / 100) : old + value;
      // Cost gol nahi hoti (munafe ka hisaab durust rahe). Sasti cheez (pech Rs 2) par bara gol karna tabdeeli
      // hi kha jata hai, is liye wahan 10 paise tak.
      final st = k == HwRateKind.cost || step <= 0 ? 0.01 : (old < step * 10 ? 0.1 : step);
      r = double.parse(((r / st).roundToDouble() * st).toStringAsFixed(2));
      if (r <= 0 || (r - old).abs() < 0.0001) continue;
      next[k] = v.product.toPrimaryUnitRate(r, v.unit);
    }
    if (next.isNotEmpty) out.add(HwRateRow(v, next));
  }
  return out;
}

// ------------------------------------------------------------------ Sariya ka wazan

/// Gol sariya: kg = qutar(mm)^2 x lambai(m) / 162. 1 sutar = 1/8" = 3.175 mm.
double sariyaKg({required double mm, required double feet}) =>
    mm <= 0 || feet <= 0 ? 0 : mm * mm / 162.0 * feet * 0.3048;

double sutarToMm(double sutar) => sutar * 3.175;
