import 'dart:convert';

import '../db/sale_repository.dart' show SaleLine;
import '../services/sale_hold_recall.dart';
import '../utils/discount_calculator.dart';

/// Quotation, kisan ka fasal khata, agent aur bill ka in se taalluq. Sab `app_settings` ki rows (`ag:…` = JSON) —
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

/// Kisan (customer) ka ek fasal ka khata: "Gandum — Rabi 2026-27". Har fasal ka maal aur udhaar alag.
class AgKhata {
  const AgKhata({
    required this.id,
    required this.customer,
    required this.name,
    this.address = '',
    this.crop = '',
    this.acres = 0,
    this.dueAt = 0,
    this.closed = false,
    this.createdAt = 0,
    this.deleted = false,
  });

  final String id;
  final String customer;
  final String name;

  /// Zameen kahan hai / note.
  final String address;
  final String crop;
  final double acres;

  /// Adaigi ki tareekh (fasal uthne par), millis; 0 = nahi likhi.
  final int dueAt;

  /// Hisaab khatam — bill par chunne ki list mein nahi aata, record rehta hai.
  final bool closed;
  final int createdAt;
  final bool deleted;

  AgKhata copyWith({
    String? customer, String? name, String? address, String? crop, double? acres, int? dueAt, bool? closed, bool? deleted,
  }) =>
      AgKhata(
        id: id,
        customer: customer ?? this.customer,
        name: name ?? this.name,
        address: address ?? this.address,
        crop: crop ?? this.crop,
        acres: acres ?? this.acres,
        dueAt: dueAt ?? this.dueAt,
        closed: closed ?? this.closed,
        createdAt: createdAt,
        deleted: deleted ?? this.deleted,
      );

  String encode() => jsonEncode({
        'id': id, 'customer': customer, 'name': name, 'address': address, 'crop': crop, 'acres': acres, 'due': dueAt,
        'closed': closed, 'at': createdAt, 'del': deleted,
      });

  static AgKhata? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return AgKhata(
      id: _s(m['id']),
      customer: _s(m['customer']),
      name: _s(m['name']),
      address: _s(m['address']),
      crop: _s(m['crop']),
      acres: _d(m['acres']),
      dueAt: _i(m['due']),
      closed: m['closed'] == true,
      createdAt: _i(m['at']),
      deleted: m['del'] == true,
    );
  }
}

const agCrops = ['Gandum', 'Chawal', 'Kapas', 'Makai', 'Ganna', 'Aloo', 'Sarson', 'Chara', 'Sabzi', 'Bagh'];

/// Season ka naam: October-March = "Rabi 2026-27", April-September = "Kharif 2027".
String agSeason(DateTime d) {
  if (d.month >= 4 && d.month <= 9) return 'Kharif ${d.year}';
  final y = d.month >= 10 ? d.year : d.year - 1;
  return 'Rabi $y-${((y + 1) % 100).toString().padLeft(2, '0')}';
}

/// Field agent / munshi jo gahak bhejta hai.
class AgAgent {
  const AgAgent({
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

  AgAgent copyWith({String? name, String? phone, String? trade, double? percent, bool? deleted}) => AgAgent(
        id: id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        trade: trade ?? this.trade,
        percent: percent ?? this.percent,
        deleted: deleted ?? this.deleted,
      );

  String encode() =>
      jsonEncode({'id': id, 'name': name, 'phone': phone, 'trade': trade, 'pct': percent, 'del': deleted});

  static AgAgent? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return AgAgent(
      id: _s(m['id']),
      name: _s(m['name']),
      phone: _s(m['phone']),
      trade: _s(m['trade']),
      percent: _d(m['pct']),
      deleted: m['del'] == true,
    );
  }
}

const agTrades = ['Field agent', 'Munshi', 'Salesman', 'Drill / tractor', 'Spray man'];

/// Ek sale bill kis fasal khate ka hai aur kis agent ne bheja. Commission % bill ke waqt par jam jata hai.
class AgBillLink {
  const AgBillLink({this.khataId = '', this.agentId = '', this.percent = 0});

  final String khataId;
  final String agentId;
  final double percent;

  bool get isEmpty => khataId.isEmpty && agentId.isEmpty;

  AgBillLink copyWith({String? khataId, String? agentId, double? percent}) =>
      AgBillLink(khataId: khataId ?? this.khataId, agentId: agentId ?? this.agentId, percent: percent ?? this.percent);

  String encode() => jsonEncode({'khata': khataId, 'agent': agentId, 'pct': percent});

  static AgBillLink? decode(String raw) {
    final m = _map(raw);
    if (m == null) return null;
    return AgBillLink(khataId: _s(m['khata']), agentId: _s(m['agent']), percent: _d(m['pct']));
  }
}

/// Agent ko di gayi commission (kharche mein bhi likhi jati hai: [expenseRef]).
class AgAgentPayment {
  const AgAgentPayment({
    required this.id,
    required this.agentId,
    required this.amount,
    required this.at,
    this.method = 'cash',
    this.note = '',
    this.expenseRef = '',
    this.deleted = false,
  });

  final String id;
  final String agentId;
  final double amount;
  final int at;
  final String method;
  final String note;
  final String expenseRef;
  final bool deleted;

  String encode({bool? deleted}) => jsonEncode({
        'id': id, 'agent': agentId, 'amount': amount, 'at': at, 'method': method, 'note': note, 'exp': expenseRef,
        'del': deleted ?? this.deleted,
      });

  static AgAgentPayment? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return AgAgentPayment(
      id: _s(m['id']),
      agentId: _s(m['agent']),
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
class AgQuote {
  const AgQuote({
    required this.id,
    required this.createdAt,
    required this.draft,
    this.phone = '',
    this.khataId = '',
    this.agentId = '',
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
  final String khataId;
  final String agentId;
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

  AgQuote copyWith({String? invoice, bool? deleted}) => AgQuote(
        id: id,
        createdAt: createdAt,
        draft: draft,
        phone: phone,
        khataId: khataId,
        agentId: agentId,
        percent: percent,
        note: note,
        validDays: validDays,
        invoice: invoice ?? this.invoice,
        deleted: deleted ?? this.deleted,
      );

  String encode() => jsonEncode({
        'id': id, 'at': createdAt, 'draft': encodeHold(draft), 'phone': phone, 'khata': khataId, 'agent': agentId,
        'pct': percent, 'note': note, 'valid': validDays, 'invoice': invoice, 'del': deleted,
      });

  static AgQuote? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty) return null;
    return AgQuote(
      id: _s(m['id']),
      createdAt: _i(m['at']),
      draft: decodeHold(_s(m['draft'])),
      phone: _s(m['phone']),
      khataId: _s(m['khata']),
      agentId: _s(m['agent']),
      percent: _d(m['pct']),
      note: _s(m['note']),
      validDays: _i(m['valid']),
      invoice: _s(m['invoice']),
      deleted: m['del'] == true,
    );
  }
}

/// Khata / agent ke hisaab mein ek bill.
class AgBill {
  const AgBill({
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
  final AgBillLink link;

  double get due => total - paid > 0.009 ? total - paid : 0;
  double get commission => (total * link.percent / 100).roundToDouble();
}

class AgKhataSummary {
  const AgKhataSummary(this.khata, this.bills);
  final AgKhata khata;

  /// Naye pehle.
  final List<AgBill> bills;

  double get total => bills.fold(0.0, (s, b) => s + b.total);
  double get paid => bills.fold(0.0, (s, b) => s + b.paid);
  double get due => bills.fold(0.0, (s, b) => s + b.due);

  /// Adaigi ki tareekh guzar gayi aur paisa baqi hai.
  bool overdue(DateTime now) =>
      due > 0.5 && khata.dueAt > 0 && khata.dueAt < DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;

  /// Fi acre kharcha (0 = zameen nahi likhi).
  double get perAcre => khata.acres > 0 ? total / khata.acres : 0;

  /// Customer ka naam baad mein badla ho to bill se naya naam.
  String get customer => bills.isNotEmpty && bills.first.customer.isNotEmpty ? bills.first.customer : khata.customer;
}

class AgAgentSummary {
  const AgAgentSummary(this.agent, this.bills, this.payments);
  final AgAgent agent;
  final List<AgBill> bills;
  final List<AgAgentPayment> payments;

  double get sales => bills.fold(0.0, (s, b) => s + b.total);
  double get earned => bills.fold(0.0, (s, b) => s + b.commission);
  double get paid => payments.fold(0.0, (s, p) => s + p.amount);

  /// Musbat = agent ko dena hai.
  double get balance => earned - paid;
}
