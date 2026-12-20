import 'dart:convert';

import '../db/sale_repository.dart' show SaleLine;
import '../services/sale_hold_recall.dart';
import '../utils/discount_calculator.dart';

/// Quotation, thekedar ki site, mistri aur bill ka in se taalluq. Sab `app_settings` ki rows (`hw:…` = JSON) —
/// cloud sync aur backup pehle se chalte hain, nayi table / migration nahi. Delete = `del: true` (tombstone),
/// taake doosre device par bhi hat jaye.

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

/// Thekedar (customer) ki ek site: "DHA Phase 5 — Ali Villa".
class HwSite {
  const HwSite({
    required this.id,
    required this.customer,
    required this.name,
    this.address = '',
    this.closed = false,
    this.createdAt = 0,
    this.deleted = false,
  });

  final String id;
  final String customer;
  final String name;
  final String address;

  /// Kaam khatam — bill par chunne ki list mein nahi aati, hisaab rehta hai.
  final bool closed;
  final int createdAt;
  final bool deleted;

  HwSite copyWith({String? customer, String? name, String? address, bool? closed, bool? deleted}) => HwSite(
        id: id,
        customer: customer ?? this.customer,
        name: name ?? this.name,
        address: address ?? this.address,
        closed: closed ?? this.closed,
        createdAt: createdAt,
        deleted: deleted ?? this.deleted,
      );

  String encode() => jsonEncode({
        'id': id, 'customer': customer, 'name': name, 'address': address, 'closed': closed, 'at': createdAt, 'del': deleted,
      });

  static HwSite? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return HwSite(
      id: _s(m['id']),
      customer: _s(m['customer']),
      name: _s(m['name']),
      address: _s(m['address']),
      closed: m['closed'] == true,
      createdAt: _i(m['at']),
      deleted: m['del'] == true,
    );
  }
}

/// Mistri / plumber / electrician jo gahak lata hai.
class HwMistri {
  const HwMistri({
    required this.id,
    required this.name,
    this.phone = '',
    this.trade = '',
    this.percent = 0,
    this.deleted = false,
  });

  final String id;
  final String name;
  final String phone;
  final String trade;

  /// Aam commission % (bill par badli ja sakti hai).
  final double percent;
  final bool deleted;

  HwMistri copyWith({String? name, String? phone, String? trade, double? percent, bool? deleted}) => HwMistri(
        id: id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        trade: trade ?? this.trade,
        percent: percent ?? this.percent,
        deleted: deleted ?? this.deleted,
      );

  String encode() =>
      jsonEncode({'id': id, 'name': name, 'phone': phone, 'trade': trade, 'pct': percent, 'del': deleted});

  static HwMistri? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return HwMistri(
      id: _s(m['id']),
      name: _s(m['name']),
      phone: _s(m['phone']),
      trade: _s(m['trade']),
      percent: _d(m['pct']),
      deleted: m['del'] == true,
    );
  }
}

const hwTrades = ['Mistri', 'Plumber', 'Electrician', 'Painter', 'Carpenter', 'Welder'];

/// Ek sale bill kis site ka hai aur kis mistri ne bheja. Commission % bill ke waqt par jam jata hai.
class HwBillLink {
  const HwBillLink({this.siteId = '', this.mistriId = '', this.percent = 0});

  final String siteId;
  final String mistriId;
  final double percent;

  bool get isEmpty => siteId.isEmpty && mistriId.isEmpty;

  HwBillLink copyWith({String? siteId, String? mistriId, double? percent}) =>
      HwBillLink(siteId: siteId ?? this.siteId, mistriId: mistriId ?? this.mistriId, percent: percent ?? this.percent);

  String encode() => jsonEncode({'site': siteId, 'mistri': mistriId, 'pct': percent});

  static HwBillLink? decode(String raw) {
    final m = _map(raw);
    if (m == null) return null;
    return HwBillLink(siteId: _s(m['site']), mistriId: _s(m['mistri']), percent: _d(m['pct']));
  }
}

/// Mistri ko di gayi commission (kharche mein bhi likhi jati hai: [expenseRef]).
class HwMistriPayment {
  const HwMistriPayment({
    required this.id,
    required this.mistriId,
    required this.amount,
    required this.at,
    this.method = 'cash',
    this.note = '',
    this.expenseRef = '',
    this.deleted = false,
  });

  final String id;
  final String mistriId;
  final double amount;
  final int at;
  final String method;
  final String note;
  final String expenseRef;
  final bool deleted;

  String encode({bool? deleted}) => jsonEncode({
        'id': id, 'mistri': mistriId, 'amount': amount, 'at': at, 'method': method, 'note': note, 'exp': expenseRef,
        'del': deleted ?? this.deleted,
      });

  static HwMistriPayment? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return HwMistriPayment(
      id: _s(m['id']),
      mistriId: _s(m['mistri']),
      amount: _d(m['amount']),
      at: _i(m['at']),
      method: _s(m['method']).isEmpty ? 'cash' : _s(m['method']),
      note: _s(m['note']),
      expenseRef: _s(m['exp']),
      deleted: m['del'] == true,
    );
  }
}

/// Quotation / estimate: stock, khata, cash aur reports par koi asar nahi. "Sale banao" par wahi items aur rate.
class HwQuote {
  const HwQuote({
    required this.id,
    required this.createdAt,
    required this.draft,
    this.phone = '',
    this.siteId = '',
    this.mistriId = '',
    this.percent = 0,
    this.note = '',
    this.validDays = 7,
    this.invoice = '',
    this.deleted = false,
  });

  final String id;
  final int createdAt;
  final HeldSaleDraft draft;
  final String phone;
  final String siteId;
  final String mistriId;
  final double percent;
  final String note;

  /// Kitne din rate qaim (0 = likha nahi jata).
  final int validDays;

  /// Bill ban gaya ho to us ka number.
  final String invoice;
  final bool deleted;

  bool get sold => invoice.isNotEmpty;
  String get customer => draft.customerName;
  List<SaleLine> get lines => draft.lines;

  /// `Q-261218-1105` — parhne mein aasaan.
  String get number {
    final t = DateTime.fromMillisecondsSinceEpoch(createdAt);
    String p(int v) => v.toString().padLeft(2, '0');
    return 'Q-${p(t.year % 100)}${p(t.month)}${p(t.day)}-${p(t.hour)}${p(t.minute)}';
  }

  /// Aakhri din jis tak rate qaim (din ke aakhir tak); null = had nahi.
  DateTime? get validTill {
    if (validDays <= 0) return null;
    final t = DateTime.fromMillisecondsSinceEpoch(createdAt);
    return DateTime(t.year, t.month, t.day + validDays);
  }

  bool expired(DateTime now) {
    final v = validTill;
    return v != null && now.isAfter(DateTime(v.year, v.month, v.day, 23, 59, 59));
  }

  BillTotals get totals => DiscountCalculator.compute(
      lines.fold(0.0, (s, l) => s + l.amount), double.tryParse(draft.discountText.trim()) ?? 0.0, 0);

  HwQuote copyWith({String? invoice, bool? deleted}) => HwQuote(
        id: id,
        createdAt: createdAt,
        draft: draft,
        phone: phone,
        siteId: siteId,
        mistriId: mistriId,
        percent: percent,
        note: note,
        validDays: validDays,
        invoice: invoice ?? this.invoice,
        deleted: deleted ?? this.deleted,
      );

  String encode() => jsonEncode({
        'id': id, 'at': createdAt, 'draft': encodeHold(draft), 'phone': phone, 'site': siteId, 'mistri': mistriId,
        'pct': percent, 'note': note, 'valid': validDays, 'invoice': invoice, 'del': deleted,
      });

  static HwQuote? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return HwQuote(
      id: _s(m['id']),
      createdAt: _i(m['at']),
      draft: decodeHold(_s(m['draft'])),
      phone: _s(m['phone']),
      siteId: _s(m['site']),
      mistriId: _s(m['mistri']),
      percent: _d(m['pct']),
      note: _s(m['note']),
      validDays: _i(m['valid']),
      invoice: _s(m['invoice']),
      deleted: m['del'] == true,
    );
  }
}

/// Site / mistri ke hisaab mein ek bill.
class HwBill {
  const HwBill({
    required this.invoice,
    required this.customer,
    required this.customerId,
    required this.total,
    required this.paid,
    required this.createdAt,
    required this.link,
  });

  final String invoice;
  final String customer;
  final int? customerId;
  final double total;
  final double paid;
  final int createdAt;
  final HwBillLink link;

  double get due => total - paid > 0.009 ? total - paid : 0;
  double get commission => (total * link.percent / 100).roundToDouble();
}

class HwSiteSummary {
  const HwSiteSummary(this.site, this.bills);
  final HwSite site;

  /// Naye pehle.
  final List<HwBill> bills;

  double get total => bills.fold(0.0, (s, b) => s + b.total);
  double get paid => bills.fold(0.0, (s, b) => s + b.paid);
  double get due => bills.fold(0.0, (s, b) => s + b.due);

  /// Customer ka naam baad mein badla ho to bill se naya naam.
  String get customer => bills.isNotEmpty && bills.first.customer.isNotEmpty ? bills.first.customer : site.customer;
}

class HwMistriSummary {
  const HwMistriSummary(this.mistri, this.bills, this.payments);
  final HwMistri mistri;
  final List<HwBill> bills;
  final List<HwMistriPayment> payments;

  double get sales => bills.fold(0.0, (s, b) => s + b.total);
  double get earned => bills.fold(0.0, (s, b) => s + b.commission);
  double get paid => payments.fold(0.0, (s, p) => s + p.amount);

  /// Musbat = mistri ko dena hai.
  double get balance => earned - paid;
}
