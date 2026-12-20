import 'product.dart';

/// Khad / spray / beej ki maloomat product ke `searchTag` mein:
/// `ag|<item>|<size>|<company>|<group>|<variety>|<formula>|<use>`
/// (search mein item / size / company / formula / fasal likhne se bhi maal mil jata hai). `|` naam mein nahi aa sakta.
/// Yehi tag cloud sync aur backup mein pehle se jata hai — nayi table / migration nahi.
class AgTag {
  AgTag._();
  static const prefix = 'ag|';

  static String _clean(String s) => s.replaceAll('|', '/').trim();

  static String build({
    required String item,
    String size = '',
    String company = '',
    String group = AgGroup.khad,
    String variety = '',
    String formula = '',
    String use = '',
  }) =>
      [
        'ag', _clean(item), _clean(size), _clean(company), AgGroup.normalize(group), _clean(variety), _clean(formula), _clean(use),
      ].join('|');

  /// null = agri tag nahi.
  static ({String item, String size, String company, String group, String variety, String formula, String use})? parse(
      String tag) {
    if (!tag.startsWith(prefix)) return null;
    final f = tag.split('|');
    String at(int i) => i < f.length ? f[i].trim() : '';
    if (at(1).isEmpty) return null;
    return (
      item: at(1), size: at(2), company: at(3), group: AgGroup.normalize(at(4)), variety: at(5), formula: at(6), use: at(7),
    );
  }
}

/// Dukaan ke bare shobe.
class AgGroup {
  AgGroup._();
  static const khad = 'khad';
  static const insect = 'insect';
  static const weed = 'weed';
  static const fungus = 'fungus';
  static const seed = 'seed';
  static const micro = 'micro';
  static const other = 'other';
  static const all = [khad, insect, weed, fungus, seed, micro, other];

  static String normalize(String g) {
    final t = g.trim().toLowerCase();
    return all.contains(t) ? t : other;
  }

  static bool isSpray(String g) => g == insect || g == weed || g == fungus;

  /// Batch + expiry likhi jati hai (khad aur spray machine par nahi).
  static bool hasBatch(String g) => isSpray(g) || g == seed || g == micro;

  static String english(String g) => switch (g) {
        khad => 'Fertilizer',
        insect => 'Insecticide',
        weed => 'Weedicide',
        fungus => 'Fungicide',
        seed => 'Seed',
        micro => 'Micronutrients',
        _ => 'Machines & Other',
      };

  static String urdu(String g) => switch (g) {
        khad => 'کھاد',
        insect => 'کیڑے مار',
        weed => 'جڑی بوٹی مار',
        fungus => 'پھپھوندی مار',
        seed => 'بیج',
        micro => 'زنک / بوران / گروتھ',
        _ => 'مشین اور دیگر',
      };
}

/// Aam packing — form mein ek tap par. Dukandar apni bhi likh sakta hai.
const _spraySizes = ['100 ml', '200 ml', '250 ml', '400 ml', '500 ml', '800 ml', '1 litre', '100 g', '250 g', '500 g', '1 kg'];
const agSizePresets = <String, List<String>>{
  AgGroup.khad: ['50 kg', '40 kg', '25 kg', '20 kg', '10 kg'],
  AgGroup.insect: _spraySizes,
  AgGroup.weed: _spraySizes,
  AgGroup.fungus: _spraySizes,
  AgGroup.seed: ['1 kg', '2 kg', '5 kg', '10 kg', '20 kg', '25 kg', '40 kg', '50 kg'],
  AgGroup.micro: ['250 ml', '500 ml', '1 litre', '5 litre', '1 kg', '3 kg', '5 kg', '10 kg'],
  AgGroup.other: ['Small', 'Medium', 'Large', '12 litre', '16 litre', '20 litre'],
};

/// Bikne wali (sab se chhoti) unit.
class AgUnit {
  AgUnit._();
  static const bottle = 'bottle';
  static const packet = 'packet';
  static const bag = 'bag';
  static const kg = 'kg';
  static const litre = 'litre';
  static const pcs = 'pcs';
  static const base = [bag, bottle, packet, kg, litre, pcs];

  /// Bara packing: "1 bag = 50 kg", "1 carton = 12 bottle".
  static const packs = [bag, 'carton', 'box', 'drum', 'ton'];

  /// Is pack ki aam miqdar is unit mein (0 = khud likhein).
  static double usualQty(String pack, String unit) => switch ((pack, unit)) {
        (bag, kg) => 50,
        ('ton', kg) => 1000,
        ('ton', bag) => 20,
        _ => 0,
      };

  static String urdu(String u) => switch (u) {
        bottle => 'بوتل',
        packet => 'پیکٹ',
        bag => 'بوری',
        kg => 'کلو',
        litre => 'لیٹر',
        pcs => 'عدد',
        'carton' => 'کارٹن',
        'box' => 'ڈبہ',
        'drum' => 'ڈرم',
        'ton' => 'ٹن',
        _ => u,
      };
}

/// "50 kg" -> 50, "25 Kg" -> 25; kilo na ho to null (bori ka wazan size se khud).
double? agKgOf(String size) {
  final m = RegExp(r'^(\d+(?:\.\d+)?)\s*(kg|kilo|کلو)$', caseSensitive: false).firstMatch(size.trim());
  return m == null ? null : double.parse(m[1]!);
}

/// Comma se alag list ("1/2", 3/4", 1""); khali aur dohre hat jate hain.
List<String> parseAgList(String input) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in input.split(RegExp(r'[,،\n]'))) {
    final c = raw.trim().replaceAll('|', '/');
    if (c.isNotEmpty && seen.add(c.toLowerCase())) out.add(c);
  }
  return out;
}

/// Bill / search par naam: "Engro Urea 50 kg", "Bayer Confidor 250 ml", "Gandum Beej Akbar 2019 50 kg".
String agName(String item, {String size = '', String company = '', String variety = ''}) {
  final i = item.trim();
  final c = company.trim();
  final title = c.isEmpty || i.toLowerCase().startsWith(c.toLowerCase()) ? i : '$c $i';
  return [title, if (variety.trim().isNotEmpty) variety.trim(), if (size.trim().isNotEmpty) size.trim()].join(' ');
}

String agItemKey(String item, String company) => '${company.trim().toLowerCase()}::${item.trim().toLowerCase()}';

String agSizeKey(String size, String variety) => '${variety.trim().toLowerCase()}::${size.trim().toLowerCase()}';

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

/// Ek item ka ek size / variety (apna barcode, apna rate, apna stock).
class AgVariant {
  const AgVariant({
    required this.product,
    required this.item,
    this.size = '',
    this.company = '',
    this.group = AgGroup.khad,
    this.variety = '',
    this.formula = '',
    this.use = '',
  });

  final Product product;
  final String item;
  final String size;
  final String company;
  final String group;
  final String variety;

  /// Asal jaz / grade: "Imidacloprid 25% WP", "18-46-0".
  final String formula;

  /// Kis fasal / keere ke liye.
  final String use;

  String get itemKey => agItemKey(item, company);
  String get sizeKey => agSizeKey(size, variety);

  /// "3/4"" ya "White • Gallon"; dono khali = ''.
  String get label => [if (variety.isNotEmpty) variety, if (size.isNotEmpty) size].join(' • ');

  bool get hasPack => product.secondaryUnit.trim().isNotEmpty && product.secondaryUnitQty > 0;

  /// Sab se chhoti unit (kg / bottle); stock isi mein hai.
  String get unit => product.smallestUnitName();

  /// Dukandar ka rate jis unit par hai: bori wala maal bori par, baqi bikne wali unit par.
  String get rateUnit => hasPack && product.defaultUnitIndex == 0 ? product.unit : unit;
  double get stockInRateUnit => hasPack && rateUnit != unit ? stock / product.secondaryUnitQty : stock;

  double per(double primaryRate) => product.fromPrimaryUnitRate(primaryRate, rateUnit);
  double get retail => per(product.salePrice);
  double get wholesale => per(product.wholesalePrice);
  double get fasal => per(product.shopkeeperPrice);

  /// Udhaar ka rate likha na ho to nakad wala.
  double get fasalOrCash => fasal > 0 ? fasal : retail;
  double get costPerUnit => per(product.cost);

  double get stock => product.stock;
  double get stockValue => stock > 0 ? stock * product.fromPrimaryUnitRate(product.cost, unit) : 0;

  /// Reorder level bhi stock ki tarah sab se chhoti (bikne wali) unit mein — Low Stock report jaisa.
  bool get isOut => stock <= 0.0001;
  bool get isLow => !isOut && product.reorderLevel > 0 && stock <= product.reorderLevel;

  String stockLabel() => product.formatStockBreakdown();

  static AgVariant? fromProduct(Product p) {
    final t = AgTag.parse(p.searchTag);
    if (t == null) return null;
    return AgVariant(product: p, item: t.item, size: t.size, company: t.company, group: t.group, variety: t.variety,
        formula: t.formula, use: t.use);
  }
}

/// Packing ko naap ki tarteeb: "250 ml" < "1 litre", "500 g" < "1 kg". Adad na ho to null.
double? agSizeNumber(String s) {
  final m = RegExp(r'^(\d+(?:\.\d+)?)\s*([a-zA-Z]*)').firstMatch(s.trim());
  if (m == null) return null;
  final big = const {'kg', 'kilo', 'l', 'ltr', 'liter', 'litre'}.contains(m[2]!.toLowerCase());
  return double.parse(m[1]!) * (big ? 1000 : 1);
}

const _wordOrder = ['small', 'medium', 'large'];

int compareAgSizes(String a, String b) {
  final i = _wordOrder.indexOf(a.trim().toLowerCase()), j = _wordOrder.indexOf(b.trim().toLowerCase());
  if (i >= 0 && j >= 0) return i.compareTo(j);
  final x = agSizeNumber(a), y = agSizeNumber(b);
  if (x != null && y != null && x != y) return x.compareTo(y);
  if (x != null && y == null) return -1;
  if (x == null && y != null) return 1;
  return a.toLowerCase().compareTo(b.toLowerCase());
}

/// Ek item (maslan "Bayer Confidor") ke saare size / variety.
class AgItem {
  AgItem(List<AgVariant> list)
      : assert(list.isNotEmpty),
        key = list.first.itemKey,
        variants = [...list]..sort((a, b) {
            final s = a.variety.toLowerCase().compareTo(b.variety.toLowerCase());
            return s != 0 ? s : compareAgSizes(a.size, b.size);
          });

  final String key;
  final List<AgVariant> variants;

  AgVariant get _f => variants.first;
  String get item => _f.item;
  String get company => _f.company;
  String get group => _f.group;
  String get unit => _f.unit;
  String get rateUnit => _f.rateUnit;
  String get formula => _f.formula;
  String get use => _f.use;
  String get title => agName(item, company: company);

  List<AgVariant> get outOfStock => [for (final v in variants) if (v.isOut) v];
  List<AgVariant> get low => [for (final v in variants) if (v.isLow) v];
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
    final hay = [title, AgGroup.english(group), formula, use, for (final v in variants) v.label].join(' ').toLowerCase();
    return t.split(RegExp(r'\s+')).every(hay.contains);
  }
}

/// "Imidacloprid 25% WP" aur "imidacloprid 25 wp" ek hi formula.
String agFormulaKey(String f) => f.toLowerCase().replaceAll(RegExp(r'[^a-z0-9.]+'), '');

/// Isi formule ki doosri companies, jin ka maal mojood ho wo pehle.
List<AgItem> sameFormula(AgItem a, Iterable<AgItem> all) {
  final k = agFormulaKey(a.formula);
  if (k.isEmpty) return const [];
  return [for (final x in all) if (x.key != a.key && agFormulaKey(x.formula) == k) x]
    ..sort((x, y) => (y.totalStock > 0 ? 1 : 0).compareTo(x.totalStock > 0 ? 1 : 0));
}

List<AgItem> groupAgItems(Iterable<AgVariant> all) {
  final map = <String, List<AgVariant>>{};
  for (final v in all) {
    (map[v.itemKey] ??= []).add(v);
  }
  return [for (final l in map.values) AgItem(l)]
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
}

/// Form ki ek line: ek size / variety. Rate aur opening [AgItemDraft.rateUnit] par.
class AgSizeDraft {
  const AgSizeDraft({
    this.size = '',
    this.variety = '',
    this.cost = 0,
    this.retail = 0,
    this.wholesale = 0,
    this.fasal = 0,
    this.opening = 0,
    this.packQty = 0,
    this.batch = '',
    this.expiry = '',
  });

  final String size;
  final String variety;
  final double cost;
  final double retail;
  final double wholesale;
  final double fasal;
  final double opening;

  /// Is size ka pack (0 = item wala aam pack).
  final double packQty;

  /// Opening maal ka batch aur expiry (`yyyy-MM-dd`); khali = nahi.
  final String batch;
  final String expiry;

  String get key => agSizeKey(size, variety);
}

class AgItemDraft {
  const AgItemDraft({
    required this.item,
    required this.sizes,
    this.company = '',
    this.group = AgGroup.khad,
    this.unit = AgUnit.bottle,
    this.pack = '',
    this.packQty = 0,
    this.reorder = 0,
    this.ratePerPack = false,
    this.formula = '',
    this.use = '',
  });

  final String item;
  final String company;
  final String group;

  /// Bikne wali unit.
  final String unit;

  /// Bara pack ('' = nahi) aur us mein kitne [unit].
  final String pack;
  final double packQty;

  /// Rate, opening aur warning bare pack par (Urea: bori ka rate, stock boriyon mein). Khula kilo phir bhi bik sakta hai.
  final bool ratePerPack;
  final String formula;
  final String use;

  /// Kam hone ki warning, [rateUnit] mein.
  final double reorder;
  final List<AgSizeDraft> sizes;

  String get key => agItemKey(item, company);
  bool get _byPack => ratePerPack && pack.trim().isNotEmpty;
  String get rateUnit => _byPack ? pack.trim() : unit;

  Product toProduct(AgSizeDraft s, String barcode) {
    final q = s.packQty > 0 ? s.packQty : packQty;
    final packed = pack.trim().isNotEmpty && q > 0;
    final byPack = packed && _byPack;
    final f = packed && !byPack ? q : 1.0; // rate -> primary unit
    final g = byPack ? q : 1.0; // miqdar -> sab se chhoti unit
    return Product(
      barcode: barcode,
      name: agName(item, size: s.size, company: company, variety: s.variety),
      category: AgGroup.english(group),
      unit: packed ? pack.trim() : unit,
      secondaryUnit: packed ? unit : '',
      secondaryUnitQty: packed ? q : 0,
      cost: s.cost * f,
      salePrice: s.retail * f,
      wholesalePrice: s.wholesale * f,
      shopkeeperPrice: s.fasal * f,
      stock: s.opening * g,
      openingStock: s.opening * g,
      reorderLevel: reorder * g,
      // Sale usi unit se shuru ho jis par rate hai (bori ya bottle).
      defaultUnitIndex: packed && !byPack ? 1 : 0,
      quickSaleDefaultUnitIndex: packed && !byPack ? 1 : 0,
      searchTag: AgTag.build(item: item, size: s.size, company: company, group: group, variety: s.variety,
          formula: formula, use: use),
    );
  }
}

// ------------------------------------------------------------------ Company ka rate update

enum AgRateKind { cost, retail, wholesale, fasal }

/// Ek item ke naye rate — PRIMARY unit par (DB jaisa); null = nahi badla.
class AgRateRow {
  const AgRateRow(this.variant, this.newRates);
  final AgVariant variant;
  final Map<AgRateKind, double> newRates;

  static double oldRate(Product p, AgRateKind k) => switch (k) {
        AgRateKind.cost => p.cost,
        AgRateKind.retail => p.salePrice,
        AgRateKind.wholesale => p.wholesalePrice,
        AgRateKind.fasal => p.shopkeeperPrice,
      };

  double oldPer(AgRateKind k) => variant.per(oldRate(variant.product, k));
  double newPer(AgRateKind k) => variant.per(newRates[k] ?? oldRate(variant.product, k));

  /// Naya sale rate (koi bhi) naye cost se kam => nuqsan.
  bool get belowCost {
    final c = newRates[AgRateKind.cost] ?? variant.product.cost;
    if (c <= 0) return false;
    for (final k in const [AgRateKind.retail, AgRateKind.wholesale, AgRateKind.fasal]) {
      final r = newRates[k] ?? oldRate(variant.product, k);
      if (r > 0 && r < c - 0.005) return true;
    }
    return false;
  }
}

/// [value] % ya Rs (bikne wali unit par) barhao (+) ya ghatao (-). [step] = bikne wali unit ka rate is ke
/// nazdeek tak gol (0 = paise tak). Jo rate pehle se 0 hai wo 0 hi rehta hai. Sirf plan — kuch save nahi.
List<AgRateRow> planAgRates(
  Iterable<AgVariant> variants, {
  required double value,
  required bool percent,
  required Set<AgRateKind> kinds,
  double step = 1,
}) {
  if (value == 0 || !value.isFinite || kinds.isEmpty || (percent && value <= -100)) return const [];
  final out = <AgRateRow>[];
  for (final v in variants) {
    final next = <AgRateKind, double>{};
    for (final k in kinds) {
      final old = v.per(AgRateRow.oldRate(v.product, k));
      if (old <= 0) continue;
      var r = percent ? old * (1 + value / 100) : old + value;
      // Cost gol nahi hoti (munafe ka hisaab durust rahe). Sasti cheez (pech Rs 2) par bara gol karna tabdeeli
      // hi kha jata hai, is liye wahan 10 paise tak.
      final st = k == AgRateKind.cost || step <= 0 ? 0.01 : (old < step * 10 ? 0.1 : step);
      r = double.parse(((r / st).roundToDouble() * st).toStringAsFixed(2));
      if (r <= 0 || (r - old).abs() < 0.0001) continue;
      next[k] = v.product.toPrimaryUnitRate(r, v.rateUnit);
    }
    if (next.isNotEmpty) out.add(AgRateRow(v, next));
  }
  return out;
}

// ------------------------------------------------------------------ Acre ka hisaab

/// Zameen ke paimane (Punjab): 1 acre = 8 kanal = 160 marla, 1 murabba = 25 acre.
const agLandUnits = <String, double>{'acre': 1, 'kanal': 1 / 8, 'marla': 1 / 160, 'murabba': 25};

/// [land] zameen par [perAcre] (kg / ml / g) ke hisaab se kul miqdar aur [pack] ke kitne dane (poore, oopar ki taraf).
({double total, int packs}) acreNeed({required double acres, required double perAcre, double pack = 0}) {
  if (!acres.isFinite || !perAcre.isFinite || acres <= 0 || perAcre <= 0) return (total: 0, packs: 0);
  final t = acres * perAcre;
  return (total: t, packs: pack > 0 ? (t / pack - 1e-6).ceil() : 0);
}
