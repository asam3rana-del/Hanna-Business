import 'package:sqflite/sqflite.dart';

import '../models/ag_records.dart';
import '../models/misc_entities.dart';
import '../services/session.dart';
import '../sync/device_tag.dart';
import '../sync/sync_queue_helper.dart';
import 'app_database.dart';
import 'cash_repository.dart' show CashCategories;
import 'expense_repository.dart';
import 'payment_repository.dart';

/// Quotation, khatas, agent commission ka data layer. Rows: `app_settings` key `ag:<qism>:<id>`.
class AgRecordsRepository {
  AgRecordsRepository._();
  static final AgRecordsRepository instance = AgRecordsRepository._();

  static const _p = SyncQueueHelper.agKeyPrefix; // 'ag:'
  static const _khata = '${_p}khata:';
  static const _agent = '${_p}agent:';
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

  // ------------------------------------------------------------------ khatas

  Future<List<AgKhata>> khatas({bool withDeleted = false}) async {
    final l = (await _all(_khata, AgKhata.decode)).where((s) => withDeleted || !s.deleted).toList();
    return l..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<AgKhata> addKhata({required String customer, required String name, String address = '', String crop = '', double acres = 0, int dueAt = 0}) async {
    if (customer.trim().isEmpty) throw ArgumentError('Pehle kisan / customer chunein');
    if (name.trim().isEmpty) throw ArgumentError('Fasal khate ka naam likhein');
    final dup = (await khatas()).any((s) => _same(s.customer, customer) && _same(s.name, name));
    if (dup) throw StateError('"${name.trim()}" naam ka khata is kisan ka pehle se hai');
    final s = AgKhata(
      id: _newId(),
      customer: customer.trim(),
      name: name.trim(),
      address: address.trim(),
      crop: crop,
      acres: acres,
      dueAt: dueAt,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _save('$_khata${s.id}', s.encode());
    return s;
  }

  Future<void> saveKhata(AgKhata s) => _save('$_khata${s.id}', s.encode());

  /// Sirf wo khata jis par koi bill nahi (warna hisaab gum); bill ho to "hisaab khatam" karein.
  Future<void> deleteKhata(AgKhata s) async {
    if ((await _bills()).any((b) => b.link.khataId == s.id)) {
      throw StateError('Is khate par bill hain — mitane ke bajaye "Hisaab khatam" karein');
    }
    await saveKhata(s.copyWith(deleted: true));
  }

  Future<List<AgKhataSummary>> khataSummaries() async {
    final bills = await _bills();
    return [
      for (final s in await khatas()) AgKhataSummary(s, [for (final b in bills) if (b.link.khataId == s.id) b]),
    ];
  }

  /// Is customer ki khuli khatas (naam badla ho to bhi bill ke zariye mil jati hain).
  Future<List<AgKhata>> openKhatasOf(String customer) async => [
        for (final s in await khataSummaries())
          if (!s.khata.closed && (_same(s.customer, customer) || _same(s.khata.customer, customer))) s.khata,
      ];

  /// Khata ki wasooli: us ke bills par, purane pehle. Bills se zyada raqam customer ke aam khate mein (advance).
  Future<void> receiveForKhata(AgKhataSummary s, double amount, {String method = 'Cash', String note = ''}) async {
    if (!amount.isFinite || amount <= 0) throw ArgumentError('Raqam likhein');
    final fresh = (await khataSummaries()).where((x) => x.khata.id == s.khata.id).firstOrNull ?? s;
    final id = fresh.bills.map((b) => b.customerId).whereType<int>().firstOrNull;
    if (id == null) throw StateError('Is khate par kisi customer ka bill nahi');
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
      note: ['Khata: ${fresh.khata.name}', if (note.trim().isNotEmpty) note.trim()].join(' | '),
      dateMillis: DateTime.now().millisecondsSinceEpoch,
    );
  }

  // ------------------------------------------------------------------ bill <-> khata / agent

  Future<AgBillLink> linkOf(String invoice) async {
    final db = await AppDatabase.instance.database;
    final r = await db.query('app_settings', where: 'key = ?', whereArgs: ['$_bill$invoice'], limit: 1);
    return (r.isEmpty ? null : AgBillLink.decode((r.first['value'] as String?) ?? '')) ?? const AgBillLink();
  }

  Future<void> setLink(String invoice, AgBillLink link) async {
    final old = await linkOf(invoice);
    if (old.encode() == link.encode()) return; // khali -> khali: kuch likhne ki zaroorat nahi
    await _save('$_bill$invoice', link.encode());
  }

  /// Bill par chhapne ke liye khata ka naam ('' = nahi).
  Future<String> khataNameOf(String invoice) async {
    final l = await linkOf(invoice);
    if (l.khataId.isEmpty) return '';
    return (await khatas(withDeleted: true)).where((s) => s.id == l.khataId).firstOrNull?.name ?? '';
  }

  /// Jin bills ka khata / agent likha hai (poori wapas ya mitai hui bill nahi), naye pehle.
  Future<List<AgBill>> _bills() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
      'SELECT s.invoice, s.total, s.paid, s.createdAt, s.customerId, c.name AS cname, a.value AS link '
      'FROM app_settings a JOIN sales s ON s.invoice = substr(a.key, ${_bill.length + 1}) '
      'LEFT JOIN customers c ON c.id = s.customerId '
      "WHERE a.key LIKE '$_bill%' AND s.status != 'returned' ORDER BY s.createdAt DESC, s.invoice DESC",
    );
    return [
      for (final r in rows)
        if (AgBillLink.decode((r['link'] as String?) ?? '') case final l? when !l.isEmpty)
          AgBill(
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

  // ------------------------------------------------------------------ agent

  Future<List<AgAgent>> agents({bool withDeleted = false}) async {
    final l = (await _all(_agent, AgAgent.decode)).where((m) => withDeleted || !m.deleted).toList();
    return l..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<AgAgent> addAgent({required String name, String phone = '', String trade = '', double percent = 0}) async {
    final m = AgAgent(id: _newId(), name: name.trim(), phone: phone.trim(), trade: trade, percent: percent);
    await saveAgent(m);
    return m;
  }

  Future<void> saveAgent(AgAgent m) async {
    if (m.name.trim().isEmpty) throw ArgumentError('Agent ka naam likhein');
    if (!m.percent.isFinite || m.percent < 0 || m.percent > 100) throw ArgumentError('Commission 0 se 100% ke beech likhein');
    if (!m.deleted && (await agents()).any((x) => x.id != m.id && _same(x.name, m.name) && _same(x.phone, m.phone))) {
      throw StateError('"${m.name.trim()}" pehle se list mein hai');
    }
    await _save('$_agent${m.id}', m.encode());
  }

  Future<List<AgAgentSummary>> agentSummaries() async {
    final bills = await _bills();
    final pays = (await _all(_pay, AgAgentPayment.decode)).where((p) => !p.deleted).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final out = <AgAgentSummary>[];
    for (final m in await agents(withDeleted: true)) {
      final s = AgAgentSummary(m, [for (final b in bills) if (b.link.agentId == m.id) b],
          [for (final p in pays) if (p.agentId == m.id) p]);
      // Mitaya hua agent tab tak dikhta hai jab tak us ka hisaab baqi ho.
      if (!m.deleted || s.balance.abs() > 0.5) out.add(s);
    }
    return out;
  }

  void _money() {
    if (!Session.isAdminOrManager) throw StateError('Commission sirf Admin ya Manager de sakta hai');
  }

  /// Commission di: kharcha (Agent Commission) + cash / bank OUT + agent ke khate mein — ek transaction.
  Future<void> payAgent(AgAgent m, double amount, {String method = 'cash', String note = ''}) async {
    _money();
    if (!amount.isFinite || amount <= 0) throw ArgumentError('Raqam likhein');
    if (method != 'cash' && method != 'bank') throw ArgumentError('method must be cash or bank');
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final expId = await ExpenseRepository.insertExpenseWithCash(
        txn,
        category: CashCategories.agentCommission,
        description: [m.name, if (note.trim().isNotEmpty) note.trim()].join(' | '),
        amount: amount,
        method: method,
        now: now,
      );
      final pay = AgAgentPayment(
        id: _newId(),
        agentId: m.id,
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
  Future<void> undoAgentPayment(AgAgentPayment p) async {
    _money();
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      for (final r in await txn.query('expenses', where: 'category = ?', whereArgs: [CashCategories.agentCommission])) {
        if (SyncQueueHelper.expenseEntityId(r) == p.expenseRef) {
          await ExpenseRepository.deleteInTxn(txn, Expense.fromMap(r));
          break;
        }
      }
      await _put(txn, '$_pay${p.id}', p.encode(deleted: true));
    });
  }

  // ------------------------------------------------------------------ quotation

  Future<List<AgQuote>> quotes() async {
    final l = (await _all(_quote, AgQuote.decode)).where((q) => !q.deleted).toList();
    return l..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// [make] ko naya id aur waqt milta hai.
  Future<AgQuote> addQuote(AgQuote Function(String id, int now) make) async {
    final q = make(_newId(), DateTime.now().millisecondsSinceEpoch);
    if (q.lines.isEmpty) throw ArgumentError('Quotation mein kam az kam ek item chahiye');
    await _save('$_quote${q.id}', q.encode());
    return q;
  }

  Future<void> deleteQuote(AgQuote q) => _save('$_quote${q.id}', q.copyWith(deleted: true).encode());

  /// Is quotation ka bill ban gaya.
  Future<void> markSold(String quoteId, String invoice) async {
    final q = (await quotes()).where((x) => x.id == quoteId).firstOrNull;
    if (q != null) await _save('$_quote$quoteId', q.copyWith(invoice: invoice).encode());
  }
}
