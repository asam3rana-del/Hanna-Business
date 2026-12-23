import '../models/misc_entities.dart';
import 'app_database.dart';
import 'cash_repository.dart';

/// JazzCash / Easypaisa / Load / Bank ki khidmat.
class WalletService {
  WalletService._();
  static const jazzcash = 'JazzCash';
  static const easypaisa = 'Easypaisa';
  static const load = 'Load';
  static const bank = 'Bank';
  static const all = [jazzcash, easypaisa, load, bank];

  static String urdu(String s) => switch (s) {
        jazzcash => 'جیز کیش',
        easypaisa => 'ایزی پیسہ',
        load => 'لوڈ',
        bank => 'بینک',
        _ => s,
      };
}

/// Kaam: paisa bhejna (customer ne cash diya) ya nikalna (customer ko cash diya).
class WalletAction {
  WalletAction._();
  static const send = 'Send'; // deposit / bhejna / load / bill — galle mein cash AAYA
  static const withdraw = 'Withdraw'; // nikalna — galle se cash GAYA
  static const all = [send, withdraw];

  static String cashType(String a) => a == withdraw ? 'OUT' : 'IN';

  static String english(String service, String a) =>
      a == withdraw ? 'Cash withdraw (cash out)' : (service == WalletService.load ? 'Load / package sold' : 'Send / deposit (cash in)');
  static String urdu(String service, String a) =>
      a == withdraw ? 'رقم نکالی (کیش دیا)' : (service == WalletService.load ? 'لوڈ / پیکج بیچا' : 'رقم بھیجی (کیش لیا)');
}

/// Ek entry (cash row + us ka commission).
class WalletEntry {
  const WalletEntry({
    required this.service,
    required this.action,
    required this.amount,
    required this.note,
    required this.at,
    this.isCommission = false,
  });
  final String service;
  final String action;
  final double amount;
  final String note;
  final DateTime at;
  final bool isCommission;
}

class WalletDaySummary {
  WalletDaySummary(this.entries);
  final List<WalletEntry> entries;

  double cashIn(String service) =>
      entries.where((e) => !e.isCommission && e.service == service && e.action == WalletAction.send).fold(0.0, (a, e) => a + e.amount);
  double cashOut(String service) =>
      entries.where((e) => !e.isCommission && e.service == service && e.action == WalletAction.withdraw).fold(0.0, (a, e) => a + e.amount);
  double commission([String? service]) => entries
      .where((e) => e.isCommission && (service == null || e.service == service))
      .fold(0.0, (a, e) => a + e.amount);
  int count(String service) => entries.where((e) => !e.isCommission && e.service == service).length;
}

/// JazzCash / Easypaisa / Load ka hisaab — asal Cash Book (cash_transactions) mein, is liye Day Book, Cash Register,
/// Reports aur Cloud Sync khud shamil. Raqam = non-expense cash row (`<Service> <Action> | note`),
/// commission = income ([CashCategories.walletCommission]).
class WalletRepository {
  WalletRepository._();
  static final WalletRepository instance = WalletRepository._();

  static const _commissionReason = 'Income: ${CashCategories.walletCommission}';

  Future<void> record({
    required String service,
    required String action,
    required double amount,
    double commission = 0,
    String note = '',
  }) async {
    return AppDatabase.instance.atomic((_) async {
      if (!WalletService.all.contains(service)) throw ArgumentError('Service ghalat hai');
      if (!WalletAction.all.contains(action)) throw ArgumentError('Kaam ghalat hai');
      if (!amount.isFinite || amount <= 0) throw ArgumentError('Raqam likhein');
      if (!commission.isFinite || commission < 0) throw ArgumentError('Commission manfi nahi ho sakta');
      final n = note.trim().replaceAll('|', '/');
      await CashRepository.instance.save(
        type: WalletAction.cashType(action),
        amount: amount,
        method: 'cash',
        category: CashCategories.nonExpense,
        note: n.isEmpty ? '$service $action' : '$service $action | $n',
      );
      if (commission > 0.009) {
        await CashRepository.instance.save(
          type: 'IN',
          amount: commission,
          method: 'cash',
          category: CashCategories.walletCommission,
          note: n.isEmpty ? service : '$service | $n',
        );
      }
    });
  }

  /// Ek din ki entries (naye pehle).
  Future<WalletDaySummary> day(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    return range(start, DateTime(day.year, day.month, day.day + 1));
  }

  Future<WalletDaySummary> range(DateTime from, DateTime to) async {
    final db = await AppDatabase.instance.database;
    final likes = <String>[
      for (final s in WalletService.all)
        for (final a in WalletAction.all) '$s $a%',
      '$_commissionReason%',
    ];
    final rows = await db.query(
      'cash_transactions',
      where: 'createdAt >= ? AND createdAt < ? AND (${List.filled(likes.length, 'reason LIKE ?').join(' OR ')})',
      whereArgs: [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch, ...likes],
      orderBy: 'createdAt DESC, id DESC',
    );
    return WalletDaySummary([
      for (final r in rows)
        if (parse(CashTransaction.fromMap(r)) case final e?) e,
    ]);
  }

  /// Cash row ko entry mein badlo (hamari banayi row na ho to null).
  static WalletEntry? parse(CashTransaction t) {
    final reason = t.reason;
    final at = DateTime.fromMillisecondsSinceEpoch(t.createdAt);
    if (reason.startsWith(_commissionReason)) {
      final rest = reason.substring(_commissionReason.length).replaceFirst(RegExp(r'^\s*\|\s*'), '');
      final parts = rest.split('|');
      final service = parts.first.trim();
      return WalletEntry(
        service: WalletService.all.contains(service) ? service : WalletService.jazzcash,
        action: WalletAction.send,
        amount: t.amount,
        note: parts.length > 1 ? parts.sublist(1).join('|').trim() : '',
        at: at,
        isCommission: true,
      );
    }
    for (final s in WalletService.all) {
      for (final a in WalletAction.all) {
        final head = '$s $a';
        if (reason == head || reason.startsWith('$head |')) {
          final note = reason.length > head.length ? reason.substring(head.length).replaceFirst(RegExp(r'^\s*\|\s*'), '') : '';
          return WalletEntry(service: s, action: a, amount: t.amount, note: note.trim(), at: at);
        }
      }
    }
    return null;
  }
}
