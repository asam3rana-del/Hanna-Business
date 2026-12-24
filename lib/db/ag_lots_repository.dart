import 'package:sqflite/sqflite.dart';

import '../models/ag_lots.dart';
import '../models/agency.dart' show BtTag;
import '../models/agri.dart';
import '../models/product.dart';
import '../services/business_type.dart';
import '../sync/device_tag.dart';
import '../sync/sync_queue_helper.dart';
import '../utils/expiry.dart';
import 'app_database.dart';

/// Expiry report ki ek line: batch wala maal, ya item par seedhi lagi expiry ([lot] null).
class AgExpiryRow {
  const AgExpiryRow(this.product, this.lot, this.left, this.expiry, this.daysLeft);
  final Product product;
  final AgLot? lot;
  final double left;
  final DateTime expiry;
  final int daysLeft;
}

/// Batch / expiry ka data layer (hisaab `models/ag_lots.dart` mein).
class AgLotsRepository {
  AgLotsRepository._();
  static final AgLotsRepository instance = AgLotsRepository._();

  static const _lot = '${SyncQueueHelper.agKeyPrefix}lot:';
  static const _use = '${SyncQueueHelper.agKeyPrefix}use:';

  static int _last = 0;
  static String _newId() {
    var t = DateTime.now().millisecondsSinceEpoch;
    if (t <= _last) t = _last + 1;
    _last = t;
    return '${DeviceTag.current}-$t';
  }

  Future<void> _put(String key, String value) async {
    await AppDatabase.instance.atomic((txn) async {
      await txn.insert('app_settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
      await SyncQueueHelper.enqueueAppSetting(txn, key, value);
    });
  }

  Future<List<AgLot>> _lots() async {
    final db = await AppDatabase.instance.executor;
    final rows = await db.query('app_settings', where: 'key LIKE ?', whereArgs: ['$_lot%']);
    return [
      for (final r in rows)
        if (AgLot.decode((r['value'] as String?) ?? '') case final l? when !l.deleted) l,
    ];
  }

  Future<void> add({
    required String barcode,
    required double qty,
    String batch = '',
    String expiry = '',
    String purchase = '',
  }) =>
      save(AgLot(
        id: _newId(),
        barcode: barcode,
        qty: qty,
        batch: batch.trim(),
        expiry: expiry.trim(),
        purchase: purchase,
        at: DateTime.now().millisecondsSinceEpoch,
      ));

  Future<void> save(AgLot l) async {
    if (!l.deleted) {
      if (!l.qty.isFinite || l.qty <= 0) throw ArgumentError('Miqdar likhein');
      if (l.batch.isEmpty && l.expiry.isEmpty) throw ArgumentError('Batch number ya expiry likhein');
      if (l.expiry.isNotEmpty && parseExpiry(l.expiry) == null) throw ArgumentError('Expiry ki tareekh theek nahi');
    }
    await _put('$_lot${l.id}', l.encode());
  }

  Future<List<AgLot>> ofPurchase(String billNo) async =>
      [for (final l in await _lots()) if (l.purchase == billNo) l];

  /// Kharidari ka bill mita diya gaya.
  Future<void> deleteForPurchase(String billNo) async {
    for (final l in await ofPurchase(billNo)) {
      await save(l.copyWith(deleted: true));
    }
  }

  /// barcode -> batch war bacha hua maal. [exceptInvoice] (bill edit): us bill ka maal abhi nahi bika mana jaye.
  Future<Map<String, AgLotStock>> stock({String? exceptInvoice}) async {
    final lots = await _lots();
    if (lots.isEmpty) return const {};
    final db = await AppDatabase.instance.executor;
    final products = {for (final r in await db.query('products')) '${r['barcode']}': Product.fromMap(r)};
    final live = <String, double>{};
    // Sirf wo bill jin par batch likha hai — baqi bikri bina batch wale maal se.
    final items = await db.rawQuery(
      'SELECT si.invoice, si.barcode, si.qty, si.unit, s.status FROM sale_items si JOIN sales s ON s.invoice = si.invoice '
      "JOIN app_settings a ON a.key = '$_use' || si.invoice",
    );
    final back = <String, double>{};
    for (final r in items) {
      final p = products['${r['barcode']}'];
      if (p == null || r['status'] == 'returned') continue;
      final unit = ((r['unit'] as String?) ?? '').trim();
      final q = p.toSmallestUnits(((r['qty'] as num?) ?? 0).toDouble(), unit.isEmpty ? p.unit : unit);
      if (r['invoice'] == exceptInvoice) continue;
      final k = '${r['invoice']}\u0000${r['barcode']}';
      live[k] = (live[k] ?? 0) + q;
    }
    if (exceptInvoice != null) {
      for (final r in await db.query('sale_items', where: 'invoice = ?', whereArgs: [exceptInvoice])) {
        final p = products['${r['barcode']}'];
        if (p == null) continue;
        final unit = ((r['unit'] as String?) ?? '').trim();
        back[p.barcode] = (back[p.barcode] ?? 0) +
            p.toSmallestUnits(((r['qty'] as num?) ?? 0).toDouble(), unit.isEmpty ? p.unit : unit);
      }
    }
    final uses = <String, Map<String, List<AgPick>>>{
      for (final r in await db.query('app_settings', where: 'key LIKE ?', whereArgs: ['$_use%']))
        '${r['key']}'.substring(_use.length): decodeUse((r['value'] as String?) ?? ''),
    };
    final sold = soldPerLot(uses, (i, b) => live['$i\u0000$b'] ?? 0);
    final by = <String, List<AgLot>>{};
    for (final l in lots) {
      (by[l.barcode] ??= []).add(l);
    }
    return {
      for (final e in by.entries)
        if (products[e.key] case final p?) e.key: lotStock(e.value, sold, p.stock + (back[e.key] ?? 0)),
    };
  }

  /// Bill save hone ke BAAD: har item ka batch likho (pehle expire hone wala pehle). Bill edit ho to dobara.
  Future<void> allocate(String invoice) async {
    final db = await AppDatabase.instance.executor;
    final s = await stock(exceptInvoice: invoice);
    final old = await _useOf(invoice);
    if (s.isEmpty && old.isEmpty) return;
    final now = DateTime.now();
    final need = <String, double>{};
    for (final r in await db.query('sale_items', where: 'invoice = ?', whereArgs: [invoice])) {
      final code = '${r['barcode']}';
      if (!s.containsKey(code)) continue;
      final pr = await db.query('products', where: 'barcode = ?', whereArgs: [code], limit: 1);
      if (pr.isEmpty) continue;
      final p = Product.fromMap(pr.first);
      final unit = ((r['unit'] as String?) ?? '').trim();
      need[code] = (need[code] ?? 0) +
          p.toSmallestUnits(((r['qty'] as num?) ?? 0).toDouble(), unit.isEmpty ? p.unit : unit);
    }
    final use = <String, List<AgPick>>{};
    for (final e in need.entries) {
      final picks = pickLots(s[e.key]!, e.value, now, prefer: {for (final p in old[e.key] ?? const <AgPick>[]) p.lotId});
      if (picks.isNotEmpty) use[e.key] = picks;
    }
    if (use.isEmpty && old.isEmpty) return;
    await _put('$_use$invoice', encodeUse(use));
  }

  Future<Map<String, List<AgPick>>> _useOf(String invoice) async {
    final db = await AppDatabase.instance.executor;
    final r = await db.query('app_settings', where: 'key = ?', whereArgs: ['$_use$invoice'], limit: 1);
    return r.isEmpty ? const {} : decodeUse((r.first['value'] as String?) ?? '');
  }

  /// Bill par chhapne wali lines: "Confidor 250 ml: Batch AB12, Exp 03/2027".
  Future<List<String>> billNotes(String invoice) async {
    final use = await _useOf(invoice);
    if (use.isEmpty) return const [];
    final db = await AppDatabase.instance.executor;
    // Mitaya hua batch bhi: purane bill par wahi likha rahe jo diya gaya tha.
    final lots = {
      for (final r in await db.query('app_settings', where: 'key LIKE ?', whereArgs: ['$_lot%']))
        if (AgLot.decode((r['value'] as String?) ?? '') case final l?) l.id: l,
    };
    final out = <String>[];
    final seen = <String>{};
    for (final r in await db.query('sale_items', where: 'invoice = ?', whereArgs: [invoice], orderBy: 'id ASC')) {
      final code = '${r['barcode']}';
      if (!seen.add(code)) continue;
      final labels = {for (final p in use[code] ?? const <AgPick>[]) lots[p.lotId]?.label ?? ''}..remove('');
      if (labels.isNotEmpty) out.add('${r['product']}: ${labels.join(' + ')}');
    }
    return out;
  }

  /// [needSmallest] (barcode -> miqdar) mein expire maal to nahi ja raha? null = theek, warna wajah.
  /// Expire hua maal kisi soorat nahi bikta; tareekh ghalat likhi ho to batch theek karein.
  Future<({Product product, double usable})?> expiredBlock(Map<String, double> needSmallest) async {
    if (needSmallest.isEmpty) return null;
    final now = DateTime.now();
    final s = await stock();
    final db = await AppDatabase.instance.executor;
    for (final e in needSmallest.entries) {
      if (e.value <= 1e-6) continue;
      final r = await db.query('products', where: 'barcode = ?', whereArgs: [e.key], limit: 1);
      if (r.isEmpty) continue;
      final p = Product.fromMap(r.first);
      final l = s[e.key];
      if (l != null && (l.rows.isNotEmpty)) {
        final bad = l.expiredQty(now);
        if (bad <= 1e-6) continue;
        final usable = l.rows.fold(0.0, (a, x) => a + (x.lot.expired(now) ? 0 : x.left)) + l.loose;
        if (e.value > usable + 1e-6) return (product: p, usable: usable);
      } else if (parseExpiry(p.expiry) case final x? when p.stock > 0 && daysUntilExpiry(x, now: now) < 0) {
        return (product: p, usable: 0.0);
      }
    }
    return null;
  }

  /// Expire ho chuka ya [warnDays] mein hone wala maal (batch war), sab se pehle wala upar.
  Future<List<AgExpiryRow>> expiring({int? warnDays, DateTime? now}) async {
    warnDays ??= agExpiryWarnDays;
    final db = await AppDatabase.instance.executor;
    final s = await stock();
    final out = <AgExpiryRow>[];
    for (final r in await db.query('products', where: 'stock > 0')) {
      final p = Product.fromMap(r);
      final rows = s[p.barcode]?.rows ?? const <({AgLot lot, double left})>[];
      if (rows.isEmpty) {
        final e = parseExpiry(p.expiry);
        if (e == null) continue;
        final d = daysUntilExpiry(e, now: now);
        if (d <= warnDays) out.add(AgExpiryRow(p, null, p.stock, e, d));
        continue;
      }
      for (final x in rows) {
        final e = x.lot.expiryDate;
        if (e == null) continue;
        final d = daysUntilExpiry(e, now: now);
        if (d <= warnDays) out.add(AgExpiryRow(p, x.lot, x.left, e, d));
      }
    }
    return out..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
  }
}

/// Spray / beej: 90 din pehle khabar, taake company ko wapsi ka waqt mile. Bottle ki muddat hi chand mahine hoti hai: 30.
int get agExpiryWarnDays => Business.isAgency ? 30 : 90;

/// Is maal par batch poochna chahiye?
bool needsBatch(Product p) => p.searchTag.startsWith(BtTag.prefix) || switch (AgTag.parse(p.searchTag)) {
      final t? => AgGroup.hasBatch(t.group),
      _ => false,
    };
