import 'dart:convert';

import '../utils/medical_expiry.dart' show isBizItem;
import 'product.dart';

/// Cola / bottle agency (distribution): route, dukaanein, order, gaari ka load, scheme, chiller, company claim — PURE.
/// Har record `app_settings` ki ek row (`bt:<qism>:<id>` = JSON), is liye cloud sync aur backup pehle se chalte hain.
/// Delete = `del: true` (tombstone), taake doosre device par bhi hat jaye.

double _d(Object? v) => v is num && v.isFinite ? v.toDouble() : (double.tryParse('$v') ?? 0.0);
int _i(Object? v) => v is num && v.isFinite ? v.toInt() : (int.tryParse('$v') ?? 0);
String _s(Object? v) => v is String ? v : '';

Map<String, Object?>? _map(String raw) {
  try {
    final o = jsonDecode(raw);
    return o is Map ? o.cast<String, Object?>() : null;
  } catch (_) {
    return null;
  }
}

Map<String, double> _qtys(Object? v) => {
      if (v is Map)
        for (final e in v.entries)
          if (_d(e.value) > 0) '${e.key}': _d(e.value),
    };

const _eps = 1e-6;

/// Product ke `searchTag` mein: `bt|Next Cola|Cola|1.5 L`.
class BtTag {
  BtTag._();
  static const prefix = 'bt|';
  static String _clean(String s) => s.replaceAll('|', '/').trim();

  static String build({required String brand, String flavour = '', String size = ''}) =>
      ['bt', _clean(brand), _clean(flavour), _clean(size)].join('|');

  static ({String brand, String flavour, String size})? parse(String tag) {
    if (!tag.startsWith(prefix)) return null;
    final f = tag.split('|');
    String at(int i) => i < f.length ? f[i].trim() : '';
    return (brand: at(1), flavour: at(2), size: at(3));
  }
}

const btPack = 'pack';
const btBottle = 'bottle';

/// Ek bikne wali cheez: maslan "Next Cola 1.5 L", 1 pack = 6 bottle.
class BtItem {
  const BtItem(this.product, this.brand, this.flavour, this.size);
  final Product product;
  final String brand, flavour, size;

  /// Aam form se bana item (juice, chips) bhi: company = brand, category = size. Doosre karobar ka maal nahi.
  static BtItem? of(Product p) {
    final t = BtTag.parse(p.searchTag);
    if (t != null) return BtItem(p, t.brand, t.flavour, t.size);
    return isBizItem(p.searchTag) ? null : BtItem(p, p.company, '', p.category);
  }

  String get code => product.barcode;
  double get perPack => product.smallestUnitFactor();
}

/// "1.5 L" -> 1500, "250 ml" -> 250 (choti bottle pehle dikhane ke liye). Samajh na aaye to bohat bara.
double btSizeMl(String size) {
  final m = RegExp(r'(\d+(?:\.\d+)?)\s*(ml|l|ltr|liter|litre)?', caseSensitive: false).firstMatch(size);
  if (m == null) return 1e9;
  final n = double.parse(m[1]!);
  final u = (m[2] ?? '').toLowerCase();
  return u == 'ml' || (u.isEmpty && n >= 20) ? n : n * 1000;
}

int compareBtItems(BtItem a, BtItem b) {
  final s = btSizeMl(a.size).compareTo(btSizeMl(b.size));
  if (s != 0) return s;
  return a.product.name.toLowerCase().compareTo(b.product.name.toLowerCase());
}

String btNum(double v) {
  if ((v - v.roundToDouble()).abs() < _eps) return v.round().toString();
  return v.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// (poore pack, khuli bottle).
(int, double) btSplit(double smallest, double perPack) {
  if (perPack <= 1) return (smallest.round(), 0);
  final n = (smallest / perPack + _eps).floor();
  final rest = smallest - n * perPack;
  return (n, rest < _eps ? 0 : rest);
}

/// "12 + 3" = 12 pack aur 3 bottle; sirf pack ho to "12". Minus bhi.
String btQty(double smallest, double perPack) {
  if (smallest < 0) return '-${btQty(-smallest, perPack)}';
  final (n, r) = btSplit(smallest, perPack);
  if (r == 0) return '$n';
  return n == 0 ? '0 + ${btNum(r)}' : '$n + ${btNum(r)}';
}

// ------------------------------------------------------------------ route / dukaan

class BtRoute {
  const BtRoute({required this.id, required this.name, this.days = const [], this.salesman = '', this.deleted = false});
  final String id, name;

  /// 1 = Peer (Monday) ... 7 = Itwaar.
  final List<int> days;
  final String salesman;
  final bool deleted;

  String encode() => jsonEncode({'id': id, 'name': name, 'days': days, 'man': salesman, 'del': deleted});
  static BtRoute? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return BtRoute(
      id: _s(m['id']),
      name: _s(m['name']),
      days: [
        if (m['days'] case final List l)
          for (final x in l)
            if (_i(x) >= 1 && _i(x) <= 7) _i(x),
      ],
      salesman: _s(m['man']),
      deleted: m['del'] == true,
    );
  }
}

/// Dukaan (customer) kis route par hai. [key] = customer ki cloud id: naam badalne par bhi wahi rehti hai.
class BtShop {
  const BtShop({required this.key, this.name = '', this.routeId = '', this.seq = 0, this.area = ''});

  /// [name]: backup naye phone par restore ho to id badal sakti hai, tab dukaan naam se milti hai.
  final String key, name, routeId, area;
  final int seq;

  String encode() => jsonEncode({'key': key, 'name': name, 'route': routeId, 'seq': seq, 'area': area});
  static BtShop? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['key']).isEmpty) return null;
    return BtShop(key: _s(m['key']), name: _s(m['name']), routeId: _s(m['route']), seq: _i(m['seq']), area: _s(m['area']));
  }
}

// ------------------------------------------------------------------ scheme

/// "[buy] pack par [free] muft".
class BtScheme {
  const BtScheme({
    required this.id,
    required this.name,
    this.match = matchAll,
    required this.buy,
    required this.free,
    this.freeUnit = btPack,
    this.freeCode = '',
    this.from = 0,
    this.to = 0,
    this.byCompany = true,
    this.active = true,
    this.deleted = false,
  });

  static const matchAll = 'all';
  static String matchSize(String size) => 'size:${size.trim().toLowerCase()}';
  static String matchItem(String code) => 'item:$code';

  final String id, name;

  /// `all` | `size:1.5 l` | `item:<barcode>`.
  final String match;
  final double buy, free;
  final String freeUnit;

  /// Muft maal kaunsa; '' = wahi jo khareeda.
  final String freeCode;

  /// Tareekh (din ki shuruaat, millis); 0 = had nahi. [to] ka din shamil hai.
  final int from, to;

  /// Muft maal ki laagat company degi (claim mein jurti hai).
  final bool byCompany;
  final bool active, deleted;

  bool running(DateTime now) {
    if (!active || deleted || buy <= 0 || free <= 0) return false;
    final day = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
    return (from == 0 || day >= from) && (to == 0 || day <= to);
  }

  /// 0 = nahi lagti; bara adad = zyada khaas (item > size > sab).
  int rank(BtItem i) {
    if (match == matchAll) return 1;
    if (match == matchSize(i.size)) return 2;
    return match == matchItem(i.code) ? 3 : 0;
  }

  BtScheme copyWith({bool? active, bool? deleted}) => BtScheme(
      id: id, name: name, match: match, buy: buy, free: free, freeUnit: freeUnit, freeCode: freeCode, from: from, to: to,
      byCompany: byCompany, active: active ?? this.active, deleted: deleted ?? this.deleted);

  String encode() => jsonEncode({
        'id': id, 'name': name, 'match': match, 'buy': buy, 'free': free, 'unit': freeUnit, 'code': freeCode, 'from': from,
        'to': to, 'co': byCompany, 'on': active, 'del': deleted,
      });
  static BtScheme? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return BtScheme(
      id: _s(m['id']),
      name: _s(m['name']),
      match: _s(m['match']).isEmpty ? matchAll : _s(m['match']),
      buy: _d(m['buy']),
      free: _d(m['free']),
      freeUnit: _s(m['unit']) == btBottle ? btBottle : btPack,
      freeCode: _s(m['code']),
      from: _i(m['from']),
      to: _i(m['to']),
      byCompany: m['co'] != false,
      active: m['on'] != false,
      deleted: m['del'] == true,
    );
  }
}

class BtFree {
  const BtFree(this.item, this.qty, this.claim);
  final BtItem item;

  /// Sab se chhoti unit (bottle).
  final double qty;

  /// Is mein se kitna company degi.
  final double claim;
}

/// Bill ke har item par chalti schemes. Sab se khaas scheme (item > size > sab) lagti hai; us darje ki kai slab hon
/// (25+3 aur 10+1) to bari slab pehle, bache hue pack par chhoti. Khuli bottle scheme mein nahi ginti.
List<BtFree> btFreeFor(Map<String, double> cart, Map<String, BtItem> items, Iterable<BtScheme> schemes, DateTime now) {
  final out = <String, (double, double)>{};
  for (final e in cart.entries) {
    final item = items[e.key];
    if (item == null || e.value <= 0) continue;
    final run = [for (final s in schemes) if (s.running(now) && s.rank(item) > 0) s];
    if (run.isEmpty) continue;
    final best = run.map((s) => s.rank(item)).reduce((a, b) => a > b ? a : b);
    final slabs = [for (final s in run) if (s.rank(item) == best) s]..sort((a, b) => b.buy.compareTo(a.buy));
    var packs = btSplit(e.value, item.perPack).$1.toDouble();
    for (final s in slabs) {
      final times = (packs / s.buy + _eps).floor();
      if (times <= 0) continue;
      packs -= times * s.buy;
      final give = s.freeCode.isEmpty ? item : items[s.freeCode];
      if (give == null) continue;
      final q = times * s.free * (s.freeUnit == btPack ? give.perPack : 1);
      final (a, b) = out[give.code] ?? (0, 0);
      out[give.code] = (a + q, b + (s.byCompany ? q : 0));
    }
  }
  return [for (final e in out.entries) BtFree(items[e.key]!, e.value.$1, e.value.$2)];
}

// ------------------------------------------------------------------ order / bill

class BtLine {
  const BtLine(this.code, this.name, this.qty, this.rate);
  final String code, name;

  /// Bottle (sab se chhoti unit).
  final double qty;

  /// Fi pack rate.
  final double rate;

  List<Object> toJson() => [code, name, qty, rate];
  static BtLine? of(Object? v) =>
      v is List && v.length >= 4 && _d(v[2]) > 0 ? BtLine('${v[0]}', '${v[1]}', _d(v[2]), _d(v[3])) : null;
}

class BtOrder {
  const BtOrder({
    required this.id,
    required this.at,
    required this.by,
    this.shopKey = '',
    required this.shop,
    this.routeId = '',
    required this.lines,
    this.discount = 0,
    this.day = 0,
    this.note = '',
    this.invoice = '',
    this.cancelled = false,
    this.okBills = const [],
  });

  final String id, by, shopKey, shop, routeId, note, invoice;
  final int at;
  final List<BtLine> lines;
  final double discount;

  /// Kis din pohanchana hai (din ki shuruaat).
  final int day;
  final bool cancelled;

  /// Office ne dekh kar kaha: is order ke ye sab bill sahi hain (do dafa maal gaya) — in par dobara warning nahi.
  final List<String> okBills;

  bool get open => invoice.isEmpty && !cancelled;

  BtOrder copyWith({String? invoice, bool? cancelled, List<String>? okBills}) => BtOrder(
      id: id, at: at, by: by, shopKey: shopKey, shop: shop, routeId: routeId, lines: lines, discount: discount, day: day,
      note: note, invoice: invoice ?? this.invoice, cancelled: cancelled ?? this.cancelled, okBills: okBills ?? this.okBills);

  String encode() => jsonEncode({
        'id': id, 'at': at, 'by': by, 'key': shopKey, 'shop': shop, 'route': routeId, 'disc': discount, 'day': day, 'note': note,
        'inv': invoice, 'del': cancelled, if (okBills.isNotEmpty) 'ok': okBills, 'lines': [for (final l in lines) l.toJson()],
      });
  static BtOrder? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return BtOrder(
      id: _s(m['id']),
      at: _i(m['at']),
      by: _s(m['by']),
      shopKey: _s(m['key']),
      shop: _s(m['shop']),
      routeId: _s(m['route']),
      discount: _d(m['disc']),
      day: _i(m['day']),
      note: _s(m['note']),
      invoice: _s(m['inv']),
      cancelled: m['del'] == true,
      okBills: [if (m['ok'] case final List l) for (final x in l) _s(x)],
      lines: [
        if (m['lines'] case final List l)
          for (final x in l)
            if (BtLine.of(x) case final v?) v,
      ],
    );
  }
}

/// Ek bill kis route, gaari aur salesman ka hai.
class BtBillLink {
  const BtBillLink({this.routeId = '', this.loadId = '', this.by = '', this.shopKey = '', this.orderId = '', this.claim = const {}});
  final String routeId, loadId, by, shopKey;

  /// Kis order ka bill hai. Do phone net ke baghair ek hi order ka bill banayein to yahi se pakra jata hai.
  final String orderId;

  /// barcode -> muft bottle jin ki laagat company degi.
  final Map<String, double> claim;

  String encode() => jsonEncode(
      {'route': routeId, 'load': loadId, 'by': by, 'key': shopKey, if (orderId.isNotEmpty) 'order': orderId, 'claim': claim});
  static BtBillLink? decode(String raw) {
    final m = _map(raw);
    if (m == null) return null;
    return BtBillLink(
        routeId: _s(m['route']), loadId: _s(m['load']), by: _s(m['by']), shopKey: _s(m['key']), orderId: _s(m['order']),
        claim: _qtys(m['claim']));
  }
}

// ------------------------------------------------------------------ gaari

/// Subah gaari par charha maal. Stock tab hi kam hota hai jab bill banta hai; "gaari par" = load - bika.
class BtLoad {
  const BtLoad({
    required this.id,
    required this.at,
    required this.salesman,
    this.vehicle = '',
    this.routeId = '',
    this.lines = const {},
    this.note = '',
    this.closedAt = 0,
    this.closedBy = '',
    this.back = const {},
    this.short = const {},
    this.cut = const {},
    this.chargeGoods = false,
    this.cashGiven = 0,
    this.cashShort = 0,
    this.soldAtClose = 0,
    this.deleted = false,
  });

  final String id, salesman, vehicle, routeId, note, closedBy;
  final int at, closedAt;

  /// barcode -> bottle.
  final Map<String, double> lines, back, short;

  /// [short] mein se jitna asal mein stock se nikala (dobara kholne par wahi wapas).
  final Map<String, double> cut;

  /// Kam nikli bottlein salesman ke zimme (warna nuqsan).
  final bool chargeGoods;
  final double cashGiven;

  /// Musbat = salesman ne kam diya, manfi = zyada diya.
  final double cashShort;

  /// Band karte waqt kitni bottlein bik chuki thin — baad mein (sync se) aur bill aaye to pata chale.
  final double soldAtClose;
  final bool deleted;

  bool get closed => closedAt > 0;

  BtLoad copyWith({
    String? vehicle, String? routeId, Map<String, double>? lines, String? note, int? closedAt, String? closedBy,
    Map<String, double>? back, Map<String, double>? short, Map<String, double>? cut, bool? chargeGoods, double? cashGiven, double? cashShort,
    double? soldAtClose, bool? deleted,
  }) =>
      BtLoad(
        id: id, at: at, salesman: salesman,
        vehicle: vehicle ?? this.vehicle, routeId: routeId ?? this.routeId, lines: lines ?? this.lines, note: note ?? this.note,
        closedAt: closedAt ?? this.closedAt, closedBy: closedBy ?? this.closedBy, back: back ?? this.back,
        short: short ?? this.short, cut: cut ?? this.cut, chargeGoods: chargeGoods ?? this.chargeGoods, cashGiven: cashGiven ?? this.cashGiven,
        cashShort: cashShort ?? this.cashShort, soldAtClose: soldAtClose ?? this.soldAtClose, deleted: deleted ?? this.deleted,
      );

  String encode() => jsonEncode({
        'id': id, 'at': at, 'man': salesman, 'car': vehicle, 'route': routeId, 'lines': lines, 'note': note, 'end': closedAt,
        'endBy': closedBy, 'back': back, 'short': short, 'cut': cut, 'chg': chargeGoods, 'cash': cashGiven, 'cshort': cashShort,
        'sold': soldAtClose, 'del': deleted,
      });
  static BtLoad? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return BtLoad(
      id: _s(m['id']), at: _i(m['at']), salesman: _s(m['man']), vehicle: _s(m['car']), routeId: _s(m['route']),
      lines: _qtys(m['lines']), note: _s(m['note']), closedAt: _i(m['end']), closedBy: _s(m['endBy']), back: _qtys(m['back']),
      short: _qtys(m['short']), cut: _qtys(m['cut']), chargeGoods: m['chg'] == true, cashGiven: _d(m['cash']), cashShort: _d(m['cshort']),
      soldAtClose: _d(m['sold']), deleted: m['del'] == true,
    );
  }
}

class BtBillRow {
  const BtBillRow(this.invoice, this.shop, this.total, this.paid, this.at, this.link);
  final String invoice, shop;
  final double total, paid;
  final int at;
  final BtBillLink link;
}

/// Ek hi order ke ek se zyada zinda bill (pehla = sab se pehle bana).
class BtDouble {
  const BtDouble(this.order, this.bills);
  final BtOrder order;
  final List<BtBillRow> bills;

  /// Jo raqam faltu lagi ho sakti hai: pehle bill ke ilawa sab.
  double get extra => bills.skip(1).fold(0.0, (a, b) => a + b.total);
}

/// Gaari ka zinda hisaab (bill, wasooli aur kharche se nikla; kahin save nahi).
class BtLoadView {
  const BtLoadView({
    required this.load,
    required this.sold,
    required this.bills,
    required this.saleCash,
    required this.saleBank,
    required this.gotCash,
    required this.gotBank,
    required this.spent,
    required this.items,
  });

  final BtLoad load;

  /// barcode -> bika + muft (bottle).
  final Map<String, double> sold;
  final List<BtBillRow> bills;
  final double saleCash, saleBank, gotCash, gotBank, spent;
  final Map<String, BtItem> items;

  double get sale => bills.fold(0.0, (a, b) => a + b.total);
  double get credit => sale - saleCash - saleBank;

  /// Salesman ke paas itna naqad hona chahiye.
  double get cashDue => saleCash + gotCash - spent;
  double get soldTotal => sold.values.fold(0.0, (a, b) => a + b);

  Set<String> get codes => {...load.lines.keys, ...sold.keys};

  /// Gaari par itna bacha hona chahiye (manfi = load se zyada bika).
  double left(String code) => (load.lines[code] ?? 0) - (sold[code] ?? 0);

  double packs(Map<String, double> m) =>
      m.entries.fold(0.0, (a, e) => a + e.value / (items[e.key]?.perPack ?? 1));

  /// Band hone ke baad bhi is gaari par bill aaya (doosre phone ka der se sync).
  bool get changedAfterClose => load.closed && (soldTotal - load.soldAtClose).abs() > _eps;
}

// ------------------------------------------------------------------ salesman ka khata

/// Gaari band karte waqt kami, aur us ki wapsi. Musbat = salesman ne dena hai.
class BtDue {
  const BtDue({required this.id, required this.salesman, required this.at, this.loadId = '', this.cash = 0, this.goods = 0,
      this.note = '', this.deleted = false});
  final String id, salesman, loadId, note;
  final int at;
  final double cash, goods;
  final bool deleted;
  double get total => cash + goods;

  String encode({bool? deleted}) => jsonEncode({
        'id': id, 'man': salesman, 'at': at, 'load': loadId, 'cash': cash, 'goods': goods, 'note': note,
        'del': deleted ?? this.deleted,
      });
  static BtDue? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return BtDue(id: _s(m['id']), salesman: _s(m['man']), at: _i(m['at']), loadId: _s(m['load']), cash: _d(m['cash']),
        goods: _d(m['goods']), note: _s(m['note']), deleted: m['del'] == true);
  }
}

/// Gaari ki wasooli ([ref] = payment ka reference) ya raste ka kharcha ([ref] = expense ka cash reference).
class BtTrip {
  const BtTrip({required this.id, required this.loadId, required this.kind, required this.ref, required this.at,
      this.by = '', this.label = '', this.shopKey = '', this.deleted = false});
  static const receipt = 'rcv', expense = 'exp';
  final String id, loadId, kind, ref, by, label, shopKey;
  final int at;
  final bool deleted;

  String encode({bool? deleted}) => jsonEncode({
        'id': id, 'load': loadId, 'kind': kind, 'ref': ref, 'at': at, 'by': by, 'label': label, 'key': shopKey,
        'del': deleted ?? this.deleted,
      });
  static BtTrip? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return BtTrip(id: _s(m['id']), loadId: _s(m['load']), kind: _s(m['kind']), ref: _s(m['ref']), at: _i(m['at']),
        by: _s(m['by']), label: _s(m['label']), shopKey: _s(m['key']), deleted: m['del'] == true);
  }
}

// ------------------------------------------------------------------ chiller / claim

class BtChiller {
  const BtChiller({required this.id, required this.model, this.serial = '', this.shopKey = '', this.shop = '', this.givenAt = 0,
      this.note = '', this.deleted = false});
  final String id, model, serial, shopKey, shop, note;
  final int givenAt;
  final bool deleted;

  /// Kisi dukaan par rakha hai (warna godown mein).
  bool get out => shopKey.isNotEmpty;

  BtChiller copyWith({String? shopKey, String? shop, int? givenAt, String? note, bool? deleted}) => BtChiller(
      id: id, model: model, serial: serial, shopKey: shopKey ?? this.shopKey, shop: shop ?? this.shop,
      givenAt: givenAt ?? this.givenAt, note: note ?? this.note, deleted: deleted ?? this.deleted);

  String encode() => jsonEncode({
        'id': id, 'model': model, 'serial': serial, 'key': shopKey, 'shop': shop, 'at': givenAt, 'note': note, 'del': deleted,
      });
  static BtChiller? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return BtChiller(id: _s(m['id']), model: _s(m['model']), serial: _s(m['serial']), shopKey: _s(m['key']), shop: _s(m['shop']),
        givenAt: _i(m['at']), note: _s(m['note']), deleted: m['del'] == true);
  }
}

class BtClaim {
  const BtClaim({required this.id, required this.kind, required this.amount, required this.at, this.note = '', this.got = 0,
      this.gotAt = 0, this.how = '', this.deleted = false});
  static const scheme = 'scheme', breakage = 'breakage', expiry = 'expiry', other = 'other';
  static const kinds = [scheme, breakage, expiry, other];
  final String id, kind, note, how;
  final double amount, got;
  final int at, gotAt;
  final bool deleted;
  bool get pending => gotAt == 0;

  BtClaim copyWith({double? got, int? gotAt, String? how, bool? deleted}) => BtClaim(
      id: id, kind: kind, amount: amount, at: at, note: note, got: got ?? this.got, gotAt: gotAt ?? this.gotAt,
      how: how ?? this.how, deleted: deleted ?? this.deleted);

  String encode() => jsonEncode({
        'id': id, 'kind': kind, 'amount': amount, 'at': at, 'note': note, 'got': got, 'gotAt': gotAt, 'how': how, 'del': deleted,
      });
  static BtClaim? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return BtClaim(id: _s(m['id']), kind: kinds.contains(m['kind']) ? _s(m['kind']) : other, amount: _d(m['amount']),
        at: _i(m['at']), note: _s(m['note']), got: _d(m['got']), gotAt: _i(m['gotAt']), how: _s(m['how']), deleted: m['del'] == true);
  }
}

// ------------------------------------------------------------------ salesman

/// Salesman (app ka login zaroori nahi). [deleted] = list se hataya; purane bill aur hisaab par asar nahi.
class BtMan {
  const BtMan({required this.id, required this.name, this.phone = '', this.deleted = false});
  final String id, name, phone;
  final bool deleted;

  String encode() => jsonEncode({'id': id, 'name': name, 'phone': phone, 'del': deleted});
  static BtMan? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty || _s(m['name']).trim().isEmpty) return null;
    return BtMan(id: _s(m['id']), name: _s(m['name']), phone: _s(m['phone']), deleted: m['del'] == true);
  }
}

// ------------------------------------------------------------------ salesman ki had

/// Salesman (cashier login) kya kar sakta hai. Malik / manager par koi had nahi. `bt:limits:main`, sab devices par sync.
class BtLimits {
  const BtLimits({this.rate = false, this.discountPct = 0, this.maxDue = 20000, this.overVan = false});

  /// Rate kam kar sakta hai (phir bhi laagat se kam nahi).
  final bool rate;

  /// Bill par ziada se ziada discount (%).
  final double discountPct;

  /// Ek dukan ka kul baqaya itna tak (0 = koi had nahi). Dukan ki apni limit likhi ho to wahi chalti hai.
  final double maxDue;

  /// Gaari par likhe maal se zyada bech sakta hai.
  final bool overVan;

  String encode() => jsonEncode({'rate': rate, 'disc': discountPct, 'due': maxDue, 'over': overVan});
  static BtLimits? decode(String raw) {
    final m = _map(raw);
    if (m == null) return null;
    final due = m['due'];
    return BtLimits(rate: m['rate'] == true, discountPct: _d(m['disc']).clamp(0, 100).toDouble(),
        maxDue: due is num && due.isFinite && due >= 0 ? due.toDouble() : 20000, overVan: m['over'] == true);
  }
}
