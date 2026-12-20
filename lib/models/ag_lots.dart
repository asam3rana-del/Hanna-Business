import 'dart:convert';

import '../utils/expiry.dart';

/// Batch (lot) aur us ki expiry — PURE. Rows `app_settings` mein: `ag:lot:<id>` (aaya hua maal) aur
/// `ag:use:<invoice>` (is bill par kaunsa batch gaya). Bacha hua maal hamesha in se aur bill ki mojooda miqdar se
/// nikalta hai, alag adad kahin save nahi — is liye wapsi, bill edit aur do phone par bhi hisaab nahi bigarta.

const _eps = 1e-6;

double _d(Object? v) => v is num && v.isFinite ? v.toDouble() : 0.0;
String _s(Object? v) => v is String ? v : '';

Map<String, Object?>? _map(String raw) {
  try {
    final o = jsonDecode(raw);
    return o is Map ? o.cast<String, Object?>() : null;
  } catch (_) {
    return null;
  }
}

class AgLot {
  const AgLot({
    required this.id,
    required this.barcode,
    required this.qty,
    this.batch = '',
    this.expiry = '',
    this.purchase = '',
    this.at = 0,
    this.deleted = false,
  });

  final String id;
  final String barcode;

  /// Jitna aaya, sab se chhoti unit mein.
  final double qty;
  final String batch;

  /// `yyyy-MM-dd`; '' = nahi likhi.
  final String expiry;

  /// Kharidari ka bill number ('' = opening / haath se).
  final String purchase;
  final int at;
  final bool deleted;

  DateTime? get expiryDate => parseExpiry(expiry);
  bool expired(DateTime now) {
    final e = expiryDate;
    return e != null && daysUntilExpiry(e, now: now) < 0;
  }

  /// Bill par: "Batch AB12, Exp 03/2027".
  String get label {
    final e = expiryDate;
    return [
      if (batch.isNotEmpty) 'Batch $batch',
      if (e != null) 'Exp ${e.month.toString().padLeft(2, '0')}/${e.year}',
    ].join(', ');
  }

  AgLot copyWith({double? qty, String? batch, String? expiry, bool? deleted}) => AgLot(
        id: id,
        barcode: barcode,
        qty: qty ?? this.qty,
        batch: batch ?? this.batch,
        expiry: expiry ?? this.expiry,
        purchase: purchase,
        at: at,
        deleted: deleted ?? this.deleted,
      );

  String encode() => jsonEncode({
        'id': id, 'code': barcode, 'qty': qty, 'batch': batch, 'exp': expiry, 'buy': purchase, 'at': at, 'del': deleted,
      });

  static AgLot? decode(String raw) {
    final m = _map(raw);
    if (m == null || _s(m['id']).isEmpty || _s(m['code']).isEmpty) return null;
    return AgLot(
      id: _s(m['id']),
      barcode: _s(m['code']),
      qty: _d(m['qty']),
      batch: _s(m['batch']),
      expiry: _s(m['exp']),
      purchase: _s(m['buy']),
      at: _d(m['at']).toInt(),
      deleted: m['del'] == true,
    );
  }
}

/// Ek bill ke ek item mein kis batch se kitna (sab se chhoti unit).
typedef AgPick = ({String lotId, double qty});

String encodeUse(Map<String, List<AgPick>> use) => jsonEncode({
      for (final e in use.entries) e.key: [for (final p in e.value) [p.lotId, p.qty]],
    });

Map<String, List<AgPick>> decodeUse(String raw) {
  final out = <String, List<AgPick>>{};
  for (final e in (_map(raw) ?? const <String, Object?>{}).entries) {
    final l = e.value;
    if (l is! List) continue;
    out[e.key] = [
      for (final x in l)
        if (x is List && x.length == 2 && x[0] is String && _d(x[1]) > 0) (lotId: x[0] as String, qty: _d(x[1])),
    ];
  }
  return out;
}

/// Ek item ka batch war bacha hua maal.
class AgLotStock {
  const AgLotStock(this.rows, this.loose);

  /// (batch, bacha hua) — pehle expire hone wala pehle, bina expiry aakhir mein. Sirf jin mein maal baqi hai.
  final List<({AgLot lot, double left})> rows;

  /// Stock ka wo hissa jis ka batch likha hi nahi.
  final double loose;

  double expiredQty(DateTime now) => rows.fold(0.0, (a, r) => a + (r.lot.expired(now) ? r.left : 0));
}

int compareLots(AgLot a, AgLot b) {
  final x = a.expiryDate, y = b.expiryDate;
  if (x != null && y != null && x != y) return x.compareTo(y);
  if (x != null && y == null) return -1;
  if (x == null && y != null) return 1;
  return a.at != b.at ? a.at.compareTo(b.at) : a.id.compareTo(b.id);
}

/// Har batch se kitna bik chuka. [liveQty] = bill par abhi kitna maal hai (wapsi ke baad; bill mita / wapas = 0).
/// Thora wapas aaye to aakhri likhe batch ka maal pehle wapas mana jata hai.
Map<String, double> soldPerLot(
  Map<String, Map<String, List<AgPick>>> uses,
  double Function(String invoice, String barcode) liveQty,
) {
  final out = <String, double>{};
  uses.forEach((invoice, use) {
    use.forEach((barcode, picks) {
      var live = liveQty(invoice, barcode);
      for (final p in picks) {
        final q = p.qty < live ? p.qty : live;
        if (q <= _eps) break;
        out[p.lotId] = (out[p.lotId] ?? 0) + q;
        live -= q;
      }
    });
  });
  return out;
}

/// [stock] = item ka asal stock. Batches ka jor is se zyada ho (zaya, supplier ko wapas, ginti mein kam) to
/// farq sab se pehle expire hone wale batch se kam hota hai.
AgLotStock lotStock(Iterable<AgLot> lots, Map<String, double> sold, double stock) {
  final rows = [
    for (final l in lots)
      if (!l.deleted && l.qty - (sold[l.id] ?? 0) > _eps) (lot: l, left: l.qty - (sold[l.id] ?? 0)),
  ]..sort((a, b) => compareLots(a.lot, b.lot));
  final total = rows.fold(0.0, (a, r) => a + r.left);
  var extra = total - (stock > 0 ? stock : 0);
  if (extra <= _eps) return AgLotStock(rows, -extra > _eps ? -extra : 0);
  final out = <({AgLot lot, double left})>[];
  for (final r in rows) {
    final cut = extra < r.left ? extra : r.left;
    extra -= cut;
    if (r.left - cut > _eps) out.add((lot: r.lot, left: r.left - cut));
  }
  return AgLotStock(out, 0);
}

/// Bill ke liye batch chuno: expire hua kabhi nahi, baqi mein pehle expire hone wala pehle.
/// [prefer] = bill edit ho to jo batch pehle likhe thay wahi pehle (chahe ab expire ho
/// gaye hon — maal to us waqt diya ja chuka).
List<AgPick> pickLots(AgLotStock s, double qty, DateTime now, {Set<String> prefer = const {}}) {
  final out = <AgPick>[];
  var need = qty;
  final usable = [for (final r in s.rows) if (!r.lot.expired(now) || prefer.contains(r.lot.id)) r];
  for (final r in [
    for (final r in usable) if (prefer.contains(r.lot.id)) r,
    for (final r in usable) if (!prefer.contains(r.lot.id)) r,
  ]) {
    if (need <= _eps) break;
    final q = need < r.left ? need : r.left;
    out.add((lotId: r.lot.id, qty: q));
    need -= q;
  }
  return out;
}
