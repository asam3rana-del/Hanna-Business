import '../services/business_type.dart';
import '../utils/loc.dart';

/// "Article x rang x size" wala maal: jootay aur garments ka EK hi engine (models/shoe.dart, db/shoe_repository.dart,
/// screens/shoe_*). Farq sirf yahan: tag, barcode ka harf, unit, sizes, qismen aur alfaz.
/// Har qism ka apna tag hai, is liye karobar badalne par jootay aur kapre aapas mein nahi milte.
class SizedKind {
  const SizedKind._({
    required this.tag,
    required this.letter,
    required this.unit,
    required this.genders,
    required this.categories,
    required this.sizePresets,
    required this.sizeHint,
    required this.brandHint,
    required this.articleHint,
    this.isGarments = false,
  });

  /// Product ke searchTag ka pehla lafz.
  final String tag;

  /// Barcode ka pehla harf (`S7F3A00012`, `G7F3A00012`).
  final String letter;
  final String unit;

  /// Kis ke liye: angrezi (tag mein) -> Urdu.
  final Map<String, String> genders;
  final List<String> categories;

  /// Aam size runs (ek tap mein bhar jayein).
  final Map<String, String> sizePresets;
  final String sizeHint, brandHint, articleHint;
  final bool isGarments;

  String get prefix => '$tag|';

  static SizedKind get current => Business.current == Business.garments ? garments : shoe;

  /// Screen par size: joota `#8`, garments `XL`.
  String sizeLabel(String size) => isGarments ? size : '#$size';

  static const shoe = SizedKind._(
    tag: 'shoe',
    letter: 'S',
    unit: 'pair',
    genders: {'Gents': 'جینٹس', 'Ladies': 'لیڈیز', 'Kids': 'بچے', 'Unisex': 'سب کے لیے'},
    categories: ['Joggers', 'Formal', 'Casual', 'Sandal', 'Chappal', 'Sneakers', 'School', 'Peshawari', 'Khussa', 'Slippers'],
    sizePresets: {
      'Gents 6–11': '6,7,8,9,10,11',
      'Gents 39–44': '39,40,41,42,43,44',
      'Ladies 3–8': '3,4,5,6,7,8',
      'Ladies 36–41': '36,37,38,39,40,41',
      'Kids 1–5': '1,2,3,4,5',
      'Kids 8–13': '8,9,10,11,12,13',
      'Kids 11–13': '11,12,13',
      'Kids 22–39': '22-39',
      'Kids 26–35': '26,27,28,29,30,31,32,33,34,35',
    },
    sizeHint: '6-11   or   39-44   or   6, 6.5, 7',
    brandHint: 'Bata, Servis…',
    articleHint: 'e.g. 821 Oxford',
  );

  static const garments = SizedKind._(
    tag: 'grm',
    letter: 'G',
    unit: 'pcs',
    genders: {
      'Gents': 'جینٹس',
      'Ladies': 'لیڈیز',
      'Boys': 'لڑکے',
      'Girls': 'لڑکیاں',
      'Baby': 'چھوٹے بچے',
      'Unisex': 'سب کے لیے',
    },
    categories: [
      'T-Shirt', 'Polo', 'Shirt', 'Jeans', 'Pant', 'Trouser', 'Shalwar Kameez', 'Kurta', 'Kurti', 'Waistcoat', 'Frock',
      'Abaya', 'Hoodie', 'Jacket', 'Sweater', 'Tracksuit', 'Night Suit', 'School Uniform', 'Undergarments', 'Socks',
    ],
    sizePresets: {
      'S–XL': 'S,M,L,XL',
      'S–3XL': 'S,M,L,XL,XXL,3XL',
      'XS–5XL': 'XS,S,M,L,XL,XXL,3XL,4XL,5XL',
      'Waist 28–38': '28,30,32,34,36,38',
      'Waist 30–44': '30,32,34,36,38,40,42,44',
      'Collar 14–17.5': '14,14.5,15,15.5,16,16.5,17,17.5',
      'Kids 16–26': '16,18,20,22,24,26',
      'Kids 28–40': '28,30,32,34,36,38,40',
      'Kids 1–8 years': '1-2Y,2-3Y,3-4Y,4-5Y,5-6Y,6-7Y,7-8Y',
      'Kids 8–14 years': '8-9Y,9-10Y,10-11Y,11-12Y,12-13Y,13-14Y',
      'Baby months': '0-3M,3-6M,6-9M,9-12M,12-18M,18-24M',
      'Free size': 'FREE',
    },
    sizeHint: 'S-XXL   or   30, 32, 34   or   2-3Y, 3-4Y',
    brandHint: 'Outfitters, local…',
    articleHint: 'e.g. 102 Polo',
    isGarments: true,
  );

  /// Mushtarka screens ka matn: jootay ke alfaz mein likha hai ("pairs / جوڑے"), garments mein "pieces / پیس".
  static String t(String english, String urdu) =>
      current.isGarments ? Loc.t(_garmentEn(english), _garmentUr(urdu)) : Loc.t(english, urdu);

  static String _garmentEn(String s) => s
      .replaceAll(RegExp(r'\bpairs\b'), 'pieces')
      .replaceAll(RegExp(r'\bPairs\b'), 'Pieces')
      .replaceAll(RegExp(r'\bPAIRS\b'), 'PIECES')
      .replaceAll(RegExp(r'\bpair\b'), 'piece')
      .replaceAll(RegExp(r'\bpr\b'), 'pcs')
      .replaceAll('Shoe Articles', 'Garment Articles')
      .replaceAll(RegExp(r'\bshoe\b'), 'garment');

  static String _garmentUr(String s) => s
      .replaceAll(RegExp('جوڑوں|جوڑے|جوڑا'), 'پیس')
      .replaceAll('جوتوں', 'گارمنٹس')
      .replaceAll('Shoe Articles', 'Garment Articles');
}

const _letters = ['XXS', 'XS', 'S', 'M', 'L', 'XL', 'XXL', '3XL', '4XL', '5XL', '6XL', '7XL', '8XL'];
const _alias = {'2XS': 'XXS', '2XL': 'XXL', 'XXXL': '3XL', 'XXXXL': '4XL', 'XXXXXL': '5XL', 'SMALL': 'S', 'MEDIUM': 'M', 'LARGE': 'L'};

/// Garments ka likha hua size -> asal size: "xl" = XL, "2xl" = XXL, "S-XL" = S, M, L, XL. Baqi bare harfon mein.
List<String> garmentSizes(String part) {
  String one(String s) => _alias[s.toUpperCase()] ?? s.toUpperCase();
  final ends = part.split('-');
  if (ends.length == 2) {
    var a = _letters.indexOf(one(ends[0])), b = _letters.indexOf(one(ends[1]));
    if (a >= 0 && b >= 0) {
      if (a > b) (a, b) = (b, a);
      return _letters.sublist(a, b + 1);
    }
  }
  return [one(part)];
}

/// Garments ki tarteeb: number, phir XS..8XL, phir mahine (0-3M), phir saal (2-3Y), phir baqi.
int compareGarmentSizes(String a, String b) {
  (int, double) rank(String s) {
    final n = double.tryParse(s);
    if (n != null) return (0, n);
    final i = _letters.indexOf(s.toUpperCase());
    if (i >= 0) return (1, i.toDouble());
    final m = RegExp(r'^(\d+)(?:-\d+)?([MY])$').firstMatch(s.toUpperCase());
    if (m != null) return (m.group(2) == 'M' ? 2 : 3, double.parse(m.group(1)!));
    return (4, 0);
  }

  final x = rank(a), y = rank(b);
  if (x.$1 != y.$1) return x.$1.compareTo(y.$1);
  final c = x.$2.compareTo(y.$2);
  return c != 0 ? c : a.toLowerCase().compareTo(b.toLowerCase());
}
