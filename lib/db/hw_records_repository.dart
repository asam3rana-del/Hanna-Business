import 'package:sqflite/sqflite.dart';

import '../models/hw_records.dart';
import '../models/misc_entities.dart';
import '../services/session.dart';
import '../sync/device_tag.dart';
import '../sync/sync_queue_helper.dart';
import 'app_database.dart';
import 'cash_repository.dart' show CashCategories;
import 'expense_repository.dart';
import 'payment_repository.dart';

/// Quotation, sites, mistri commission ka data layer. Rows: `app_settings` key `hw:<qism>:<id>`.
class HwRecordsRepository {
  HwRecordsRepository._();
  static final HwRecordsRepository instance = HwRecordsRepository._();

  static const _p = SyncQueueHelper.hwKeyPrefix; // 'hw:'
  static const _site = '${_p}site:';
  static const _mistri = '${_p}mistri:';
  static const _bill = '${_p}bill:';
  static const _pay = '${_p}mpay:';
  static const _quote = '${_p}quote:';

  static int _last = 0;

  /// Device + waqt — do devices par kabhi nahi takrata.
  static String _newId() {
    var t = DateTime.now().millisecondsSinceEpoch;
    if (t <= _last) t = _last + 1;
    _last = t;
    return '${DeviceTag.current}-$t';
  }

  static Future<void> _put(DatabaseExecutor txn, String key, String value) async {
    await txn.insert('app_settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
    await SyncQueueHelper.enqueueAppSetting(txn, key, value);
  }

  Future<void> _save(String key, String value) async {
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) => _put(txn, key, value));
  }

  Future<List<T>> _all<T>(String prefix, T? Function(String) decode) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('app_settings', where: 'key LIKE ?', whereArgs: ['$prefix%']);
    return [
      for (final r in rows)
        if (decode((r['value'] as String?) ?? '') case final v?) v,
    ];
  }

  static bool _same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

  // ------------------------------------------------------------------ sites

  Future<List<HwSite>> sites({bool withDeleted = false}) async {
    final l = (await _all(_site, HwSite.decode)).where((s) => withDeleted || !s.deleted).toList();
    return l..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<HwSite> addSite({required String customer, required String name, String address = ''}) async {
    if (customer.trim().isEmpty) throw ArgumentError('Pehle thekedar / customer chunein');
    if (name.trim().isEmpty) throw ArgumentError('Site ka naam likhein');
    final dup = (await sites()).any((s) => _same(s.customer, customer) && _same(s.name, name));
    if (dup) throw StateError('"${name.trim()}" naam ki site is thekedar ki pehle se hai');
    final s = HwSite(
      id: _newId(),
      customer: customer.trim(),
      name: name.trim(),
      address: address.trim(),
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _save('$_site${s.id}', s.encode());
    return s;
  }

  Future<void> saveSite(HwSite s) => _save('$_site${s.id}', s.encode());

  /// Sirf wo site jis par koi bill nahi (warna hisaab gum); bill ho to "kaam khatam" karein.
  Future<void> deleteSite(HwSite s) async {
    if ((await _bills()).any((b) => b.link.siteId == s.id)) {
      throw StateError('Is site par bill hain — mitane ke bajaye "Kaam khatam" karein');
    }
    await saveSite(s.copyWith(deleted: true));
  }

  Future<List<HwSiteSummary>> siteSummaries() async {
    final bills = await _bills();
    return [
      for (final s in await sites()) HwSiteSummary(s, [for (final b in bills) if (b.link.siteId == s.id) b]),
    ];
  }

  /// Is customer ki khuli sites (naam badla ho to bhi bill ke zariye mil jati hain).
  Future<List<HwSite>> openSitesOf(String customer) async => [
        for (final s in await siteSummaries())
          if (!s.site.closed && (_same(s.customer, customer) || _same(s.site.customer, customer))) s.site,
      ];

  /// Site ki wasooli: us ke bills par, purane pehle. Bills se zyada raqam customer ke aam khate mein (advance).
  Future<void> receiveForSite(HwSiteSummary s, double amount, {String method = 'Cash', String note = ''}) async {
    if (!amount.isFinite || amount <= 0) throw ArgumentError('Raqam likhein');
    final fresh = (await siteSummaries()).where((x) => x.site.id == s.site.id).firstOrNull ?? s;
    final id = fresh.bills.map((b) => b.customerId).whereType<int>().firstOrNull;
    if (id == null) throw StateError('Is site par kisi customer ka bill nahi');
    var left = amount;
    final shares = <MapEntry<String, double>>[];
    for (final b in fresh.bills.reversed) {
      if (left <= 0.009) break;
      if (b.due <= 0.009 || b.customerId != id) continue;
      final x = left < b.due ? left : b.due;
      shares.add(MapEntry(b.invoice, x));
      left -= x;
    }
    await PaymentRepository.instance.saveAllocated(
      isCustomer: true,
      partyId: id,
      partyName: fresh.customer,
      shares: shares,
      generalAmount: left > 0.009 ? left : 0,
      method: method,
      note: ['Site: ${fresh.site.name}', if (note.trim().isNotEmpty) note.trim()].join(' | '),
      dateMillis: DateTime.now().millisecondsSinceEpoch,
    );
  }

  // ------------------------------------------------------------------ bill <-> site / mistri

  Future<HwBillLink> linkOf(String invoice) async {
    final db = await AppDatabase.instance.database;
    final r = await db.query('app_settings', where: 'key = ?', whereArgs: ['$_bill$invoice'], limit: 1);
    return (r.isEmpty ? null : HwBillLink.decode((r.first['value'] as String?) ?? '')) ?? const HwBillLink();
  }

  Future<void> setLink(String invoice, HwBillLink link) async {
    final old = await linkOf(invoice);
    if (old.encode() == link.encode()) return; // khali -> khali: kuch likhne ki zaroorat nahi
    await _save('$_bill$invoice', link.encode());
  }

  /// Bill par chhapne ke liye site ka naam ('' = nahi).
  Future<String> siteNameOf(String invoice) async {
    final l = await linkOf(invoice);
    if (l.siteId.isEmpty) return '';
    return (await sites(withDeleted: true)).where((s) => s.id == l.siteId).firstOrNull?.name ?? '';
  }

  /// Jin bills ka site / mistri likha hai (poori wapas ya mitai hui bill nahi), naye pehle.
  Future<List<HwBill>> _bills() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
      'SELECT s.invoice, s.total, s.paid, s.createdAt, s.customerId, c.name AS cname, a.value AS link '
      'FROM app_settings a JOIN sales s ON s.invoice = substr(a.key, ${_bill.length + 1}) '
      'LEFT JOIN customers c ON c.id = s.customerId '
      "WHERE a.key LIKE '$_bill%' AND s.status != 'returned' ORDER BY s.createdAt DESC, s.invoice DESC",
    );
    return [
      for (final r in rows)
        if (HwBillLink.decode((r['link'] as String?) ?? '') case final l? when !l.isEmpty)
          HwBill(
            invoice: r['invoice'] as String,
            customer: (r['cname'] as String?) ?? '',
            customerId: (r['customerId'] as num?)?.toInt(),
            total: ((r['total'] as num?) ?? 0).toDouble(),
            paid: ((r['paid'] as num?) ?? 0).toDouble(),
            createdAt: ((r['createdAt'] as num?) ?? 0).toInt(),
            link: l,
          ),
    ];
  }

  // ------------------------------------------------------------------ mistri

  Future<List<HwMistri>> mistris({bool withDeleted = false}) async {
    final l = (await _all(_mistri, HwMistri.decode)).where((m) => withDeleted || !m.deleted).toList();
    return l..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<HwMistri> addMistri({required String name, String phone = '', String trade = '', double percent = 0}) async {
    final m = HwMistri(id: _newId(), name: name.trim(), phone: phone.trim(), trade: trade, percent: percent);
    await saveMistri(m);
    return m;
  }

  Future<void> saveMistri(HwMistri m) async {
    if (m.name.trim().isEmpty) throw ArgumentError('Mistri ka naam likhein');
    if (!m.percent.isFinite || m.percent < 0 || m.percent > 100) throw ArgumentError('Commission 0 se 100% ke beech likhein');
    if (!m.deleted && (await mistris()).any((x) => x.id != m.id && _same(x.name, m.name) && _same(x.phone, m.phone))) {
      throw StateError('"${m.name.trim()}" pehle se list mein hai');
    }
    await _save('$_mistri${m.id}', m.encode());
  }

  Future<List<HwMistriSummary>> mistriSummaries() async {
    final bills = await _bills();
    final pays = (await _all(_pay, HwMistriPayment.decode)).where((p) => !p.deleted).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final out = <HwMistriSummary>[];
    for (final m in await mistris(withDeleted: true)) {
      final s = HwMistriSummary(m, [for (final b in bills) if (b.link.mistriId == m.id) b],
          [for (final p in pays) if (p.mistriId == m.id) p]);
      // Mitaya hua mistri tab tak dikhta hai jab tak us ka hisaab baqi ho.
      if (!m.deleted || s.balance.abs() > 0.5) out.add(s);
    }
    return out;
  }

  void _money() {
    if (!Session.isAdminOrManager) throw StateError('Commission sirf Admin ya Manager de sakta hai');
  }

  /// Commission di: kharcha (Mistri Commission) + cash / bank OUT + mistri ke khate mein — ek transaction.
  Future<void> payMistri(HwMistri m, double amount, {String method = 'cash', String note = ''}) async {
    _money();
    if (!amount.isFinite || amount <= 0) throw ArgumentError('Raqam likhein');
    if (method != 'cash' && method != 'bank') throw ArgumentError('method must be cash or bank');
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final expId = await ExpenseRepository.insertExpenseWithCash(
        txn,
        category: CashCategories.mistriCommission,
        description: [m.name, if (note.trim().isNotEmpty) note.trim()].join(' | '),
        amount: amount,
        method: method,
        now: now,
      );
      final pay = HwMistriPayment(
        id: _newId(),
        mistriId: m.id,
        amount: amount,
        at: now,
        method: method,
        note: note.trim(),
        expenseRef: expenseCashReference(expId),
      );
      await _put(txn, '$_pay${pay.id}', pay.encode());
    });
  }

  /// Ghalti se likhi commission wapas: kharcha aur cash entry bhi hat jati hai.
  Future<void> undoMistriPayment(HwMistriPayment p) async {
    _money();
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      for (final r in await txn.query('expenses', where: 'category = ?', whereArgs: [CashCategories.mistriCommission])) {
        if (SyncQueueHelper.expenseEntityId(r) == p.expenseRef) {
          await ExpenseRepository.deleteInTxn(txn, Expense.fromMap(r));
          break;
        }
      }
      await _put(txn, '$_pay${p.id}', p.encode(deleted: true));
    });
  }

  // ------------------------------------------------------------------ quotation

  Future<List<HwQuote>> quotes() async {
    final l = (await _all(_quote, HwQuote.decode)).where((q) => !q.deleted).toList();
    return l..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// [make] ko naya id aur waqt milta hai.
  Future<HwQuote> addQuote(HwQuote Function(String id, int now) make) async {
    final q = make(_newId(), DateTime.now().millisecondsSinceEpoch);
    if (q.lines.isEmpty) throw ArgumentError('Quotation mein kam az kam ek item chahiye');
    await _save('$_quote${q.id}', q.encode());
    return q;
  }

  Future<void> deleteQuote(HwQuote q) => _save('$_quote${q.id}', q.copyWith(deleted: true).encode());

  /// Is quotation ka bill ban gaya.
  Future<void> markSold(String quoteId, String invoice) async {
    final q = (await quotes()).where((x) => x.id == quoteId).firstOrNull;
    if (q != null) await _save('$_quote$quoteId', q.copyWith(invoice: invoice).encode());
  }
}
