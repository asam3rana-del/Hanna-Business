import '../models/repair.dart';
import '../services/session.dart';
import '../sync/device_tag.dart';
import '../sync/sync_queue_helper.dart';
import 'app_database.dart';
import 'cash_repository.dart';
import 'user_repository.dart';

class RepairException implements Exception {
  const RepairException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Repairing jobs. Har job `app_settings` ki ek row (`repair:<id>` = JSON) — cloud sync aur backup pehle se.
///
/// Paisa asal Cash Book mein jata hai (Reports / Day Book / Balance Sheet khud ginte hain):
///  * advance / deliver par wusooli => Cash IN, category [CashCategories.repairIncome] (income)
///  * parts ka kharcha (deliver par likha) => Cash OUT, category [CashCategories.repairParts] (expense)
///  * advance wapas (cancel / bina theek kiye wapas) => Cash OUT (non-expense)
class RepairRepository {
  RepairRepository._();
  static final RepairRepository instance = RepairRepository._();

  static const prefix = SyncQueueHelper.repairKeyPrefix;

  /// Saare jobs (naye pehle). [includeCancelled] = false par cancelled chhup jate hain.
  Future<List<RepairJob>> all({bool includeCancelled = false}) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('app_settings', where: 'key LIKE ?', whereArgs: ['$prefix%']);
    final list = <RepairJob>[
      for (final r in rows)
        if (RepairJob.decode((r['value'] as String?) ?? '') case final j?)
          if (includeCancelled || j.status != RepairStatus.cancelled) j,
    ];
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  Future<RepairJob?> byId(String id) async {
    final raw = await UserRepository.instance.getSetting('$prefix$id');
    return raw == null ? null : RepairJob.decode(raw);
  }

  Future<void> _put(RepairJob j) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await UserRepository.instance.setSetting('$prefix${j.id}', j.copyWith(updatedAt: now).encode());
  }

  Future<void> _cashIn(double amount, String note) async {
    if (amount <= 0.009) return;
    await CashRepository.instance
        .save(type: 'IN', amount: amount, method: 'cash', category: CashCategories.repairIncome, note: note);
  }

  Future<void> _cashOutRefund(double amount, String note) async {
    if (amount <= 0.009) return;
    await CashRepository.instance
        .save(type: 'OUT', amount: amount, method: 'cash', category: CashCategories.nonExpense, note: note);
  }

  String _who(RepairJob j) => '${j.jobLabel} ${j.customerName}'.trim();

  /// Naya job. Advance foran Cash IN.
  Future<RepairJob> create({
    required String customerName,
    String customerPhone = '',
    required String device,
    String imei = '',
    String problem = '',
    String accessories = '',
    String technician = '',
    double estimate = 0,
    double advance = 0,
    int promisedAt = 0,
    String notes = '',
  }) async {
    if (customerName.trim().isEmpty) throw const RepairException('Customer ka naam likhein');
    if (device.trim().isEmpty) throw const RepairException('Mobile / device likhein');
    if (estimate < 0 || advance < 0) throw const RepairException('Raqam manfi nahi ho sakti');
    final existing = await all(includeCancelled: true);
    final next = existing.fold<int>(0, (m, j) => j.jobNo > m ? j.jobNo : m) + 1;
    final now = DateTime.now().millisecondsSinceEpoch;
    final job = RepairJob(
      id: '${DeviceTag.current}-$now',
      jobNo: next,
      createdAt: now,
      customerName: customerName.trim(),
      customerPhone: customerPhone.trim(),
      device: device.trim(),
      imei: imei.trim(),
      problem: problem.trim(),
      accessories: accessories.trim(),
      technician: technician.trim(),
      estimate: estimate,
      advance: advance,
      promisedAt: promisedAt,
      notes: notes.trim(),
      staff: Session.username ?? '',
      updatedAt: now,
    );
    await _put(job);
    await _cashIn(advance, 'Repair advance ${_who(job)}');
    return job;
  }

  /// Job ki maloomat badalna. Advance badla to sirf FARQ cash mein (barha = IN, ghata = wapas OUT).
  Future<RepairJob> update(RepairJob edited) async {
    final old = await byId(edited.id);
    if (old == null) throw const RepairException('Job nahi mila');
    if (edited.customerName.trim().isEmpty || edited.device.trim().isEmpty) {
      throw const RepairException('Customer ka naam aur device zaroori hain');
    }
    if (edited.estimate < 0 || edited.advance < 0) throw const RepairException('Raqam manfi nahi ho sakti');
    await _put(edited);
    final diff = edited.advance - old.advance;
    if (diff > 0) await _cashIn(diff, 'Repair advance ${_who(edited)}');
    if (diff < 0) await _cashOutRefund(-diff, 'Repair advance wapas ${_who(edited)}');
    return edited;
  }

  Future<RepairJob> markReady(RepairJob j) async {
    final fresh = await byId(j.id) ?? j;
    final r = fresh.copyWith(status: RepairStatus.ready, readyAt: DateTime.now().millisecondsSinceEpoch);
    await _put(r);
    return r;
  }

  Future<RepairJob> reopen(RepairJob j) async {
    final fresh = await byId(j.id) ?? j;
    if (fresh.isClosed) throw const RepairException('Band job dobara nahi khulta — naya job banayein');
    final r = fresh.copyWith(status: RepairStatus.pending, readyAt: 0);
    await _put(r);
    return r;
  }

  /// Customer ko de diya: [finalCharge] kul charges, [partsCost] parts ka kharcha (expense), [paidNow] abhi mila.
  Future<RepairJob> deliver(RepairJob j, {required double finalCharge, double partsCost = 0, required double paidNow}) async {
    final fresh = await byId(j.id) ?? j;
    if (fresh.isClosed) throw const RepairException('Ye job pehle hi band hai');
    if (finalCharge < 0 || partsCost < 0 || paidNow < 0) throw const RepairException('Raqam manfi nahi ho sakti');
    final r = fresh.copyWith(
      status: RepairStatus.delivered,
      finalCharge: finalCharge,
      partsCost: partsCost,
      paidOnDelivery: paidNow,
      deliveredAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _put(r);
    await _cashIn(paidNow, 'Repair ${_who(r)}');
    if (partsCost > 0.009) {
      await CashRepository.instance.save(
          type: 'OUT', amount: partsCost, method: 'cash', category: CashCategories.repairParts, note: _who(r));
    }
    // Advance charges se zyada tha => farq customer ko wapas.
    final extra = r.advance - finalCharge;
    if (extra > 0.009 && paidNow <= 0.009) await _cashOutRefund(extra, 'Repair advance wapas ${_who(r)}');
    return r;
  }

  /// Theek nahi hua — waise hi wapas. [checkingFee] (agar liya) income; advance ka baqi wapas.
  Future<RepairJob> returnUnfixed(RepairJob j, {double checkingFee = 0}) async {
    final fresh = await byId(j.id) ?? j;
    if (fresh.isClosed) throw const RepairException('Ye job pehle hi band hai');
    final fee = checkingFee < 0 ? 0.0 : checkingFee;
    final r = fresh.copyWith(
      status: RepairStatus.returned,
      finalCharge: fee,
      deliveredAt: DateTime.now().millisecondsSinceEpoch,
    );
    // Advance mein se fee rakh kar baqi wapas; fee advance se zyada ho to farq abhi liya.
    final refund = fresh.advance - fee;
    final paidNow = refund < 0 ? -refund : 0.0;
    final saved = r.copyWith(paidOnDelivery: paidNow);
    await _put(saved);
    if (refund > 0.009) await _cashOutRefund(refund, 'Repair advance wapas ${_who(saved)}');
    await _cashIn(paidNow, 'Repair checking ${_who(saved)}');
    return saved;
  }

  /// Baad mein baaqi wusooli (deliver ke waqt poore paise na mile hon).
  Future<RepairJob> receive(RepairJob j, double amount) async {
    final fresh = await byId(j.id) ?? j;
    if (amount <= 0) throw const RepairException('Raqam likhein');
    final r = fresh.copyWith(paidOnDelivery: fresh.paidOnDelivery + amount);
    await _put(r);
    await _cashIn(amount, 'Repair baaqi ${_who(r)}');
    return r;
  }

  /// Ghalti se bana job: list se hat jata hai (sync par bhi), advance wapas.
  Future<void> cancel(RepairJob j) async {
    final fresh = await byId(j.id) ?? j;
    if (fresh.status == RepairStatus.delivered) throw const RepairException('Deliver ho chuka job cancel nahi hota');
    await _put(fresh.copyWith(status: RepairStatus.cancelled));
    if (fresh.status != RepairStatus.returned) {
      await _cashOutRefund(fresh.received, 'Repair cancel ${_who(fresh)}');
    }
  }
}
