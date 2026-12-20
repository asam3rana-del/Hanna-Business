import 'product.dart';

/// Hanna Mobile POS — har mobile (IMEI) ek alag product hai:
///  * `barcode` = IMEI 1 (Sale screen par IMEI scan = seedha bill mein)
///  * `stock`   = 1 (dukaan mein) ya 0 (bik gaya)
///  * `name`    = "Samsung A15 8/128 Black (IMEI 356938035643809)" (bill / receipt / history par IMEI saath;
///    sirf ASCII taake Bluetooth thermal printer par saaf chhape)
///  * mobile ki baqi maloomat `searchTag` mein ([MobileTag]) — products pehle se cloud sync aur backup mein
///    jate hain, is liye alag table / migration / Firestore rule ki zaroorat nahi.
///
/// Tag ka format (| se juda, khaali jagah = maloom nahi):
/// `mob|<brand>|<model>|<storage>|<color>|<imei2>|<condition>|<pta>|<warrantyDays>|<sellerName>|<sellerCnic>|<sellerPhone>|<notes>`
class MobileTag {
  const MobileTag({
    required this.brand,
    required this.model,
    this.storage = '',
    this.color = '',
    this.imei2 = '',
    this.condition = MobileCondition.fresh,
    this.pta = MobilePta.approved,
    this.warrantyDays = 0,
    this.sellerName = '',
    this.sellerCnic = '',
    this.sellerPhone = '',
    this.notes = '',
  });

  static const prefix = 'mob|';

  final String brand;
  final String model;
  final String storage;
  final String color;
  final String imei2;
  final String condition;
  final String pta;
  final int warrantyDays;
  final String sellerName;
  final String sellerCnic;
  final String sellerPhone;
  final String notes;

  bool get isUsed => condition == MobileCondition.used;

  /// "|" tag ko tor deta — har field se nikal do (aur naye lines bhi).
  static String clean(String s) => s.replaceAll('|', '/').replaceAll('\n', ' ').trim();

  String build() => [
        'mob',
        clean(brand),
        clean(model),
        clean(storage),
        clean(color),
        clean(imei2),
        MobileCondition.normalize(condition),
        MobilePta.normalize(pta),
        warrantyDays < 0 ? '0' : '$warrantyDays',
        clean(sellerName),
        clean(sellerCnic),
        clean(sellerPhone),
        clean(notes),
      ].join('|');

  /// null = mobile ka tag nahi.
  static MobileTag? parse(String tag) {
    if (!tag.startsWith(prefix)) return null;
    final f = tag.split('|');
    String at(int i) => i < f.length ? f[i].trim() : '';
    return MobileTag(
      brand: at(1),
      model: at(2),
      storage: at(3),
      color: at(4),
      imei2: at(5),
      condition: MobileCondition.normalize(at(6)),
      pta: MobilePta.normalize(at(7)),
      warrantyDays: int.tryParse(at(8)) ?? 0,
      sellerName: at(9),
      sellerCnic: at(10),
      sellerPhone: at(11),
      notes: at(12),
    );
  }

  /// "Samsung A15 8/128 Black" (IMEI ke baghair).
  String get title => [brand, model, storage, color].where((e) => e.trim().isNotEmpty).join(' ');
}

class MobileCondition {
  MobileCondition._();
  static const fresh = 'new';
  static const used = 'used';
  static const all = [fresh, used];
  static String normalize(String v) => v.trim().toLowerCase() == used ? used : fresh;
  static String english(String v) => normalize(v) == used ? 'Used' : 'New';
  static String urdu(String v) => normalize(v) == used ? 'استعمال شدہ' : 'نیا';
}

/// PTA status (Pakistan): approved / non-PTA / sirf wifi-patched.
class MobilePta {
  MobilePta._();
  static const approved = 'pta';
  static const non = 'non';
  static const all = [approved, non];
  static String normalize(String v) => v.trim().toLowerCase() == non ? non : approved;
  static String english(String v) => normalize(v) == non ? 'Non-PTA' : 'PTA Approved';
  static String urdu(String v) => normalize(v) == non ? 'نان پی ٹی اے' : 'پی ٹی اے منظور';
}

/// Product ka naam (bill par yahi chhapta hai).
String mobileProductName(MobileTag t, String imei1) {
  final title = t.title.isEmpty ? 'Mobile' : t.title;
  return '$title (IMEI $imei1)';
}

/// IMEI ki jaanch: 15 hindse aur Luhn check-digit sahi. Khaali = theek nahi.
bool isValidImei(String imei) {
  final s = imei.trim();
  if (!RegExp(r'^\d{15}$').hasMatch(s)) return false;
  var sum = 0;
  for (var i = 0; i < 15; i++) {
    var d = s.codeUnitAt(i) - 48;
    if (i.isOdd) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
  }
  return sum % 10 == 0;
}

/// Scanner / copy-paste se aaye IMEI ko saaf karo: sirf hindse ("IMEI: 3569-38..." -> "356938...").
String normalizeImei(String raw) => raw.replaceAll(RegExp(r'[^0-9]'), '');

/// Ek mobile (product + tag).
class MobileUnit {
  const MobileUnit(this.product, this.tag);

  final Product product;
  final MobileTag tag;

  String get imei1 => product.barcode;
  String get imei2 => tag.imei2;
  bool get inStock => product.stock > 0.5;
  String get title => tag.title.isEmpty ? product.name : tag.title;

  static MobileUnit? fromProduct(Product p) {
    final t = MobileTag.parse(p.searchTag);
    return t == null ? null : MobileUnit(p, t);
  }

  bool matches(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return true;
    final digits = normalizeImei(s);
    if (digits.length >= 4 && (imei1.contains(digits) || imei2.contains(digits))) return true;
    final hay = [title, tag.sellerName, tag.sellerPhone, tag.sellerCnic, product.category].join(' ').toLowerCase();
    return s.split(RegExp(r'\s+')).every(hay.contains);
  }
}

/// Mobile Khareed form ka ek mobile.
class MobileDraft {
  const MobileDraft({required this.imei1, required this.tag, required this.cost, required this.salePrice});
  final String imei1;
  final MobileTag tag;
  final double cost;
  final double salePrice;
}

/// 12 -> "12", 2.5 -> "2.5", 0.333333 -> "0.33".
String fmtQty(double v) {
  if ((v - v.roundToDouble()).abs() < 0.001) return v.round().toString();
  final s = v.toStringAsFixed(2);
  return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
}

/// 125000 -> "Rs 125,000".
String fmtRs(num v) {
  final neg = v < 0;
  final s = v.abs().round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '${neg ? '-' : ''}Rs $b';
}
