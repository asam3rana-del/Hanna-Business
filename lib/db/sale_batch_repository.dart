import 'package:sqflite/sqflite.dart';

import '../models/product.dart';
import '../sync/sync_queue_helper.dart';
import '../utils/medical_expiry.dart';
import 'app_database.dart';

/// Hanna Pharmacy POS: bill ki har dawai kis batch se di gayi (batch no. + expiry).
///
/// Item chunte hi FEFO se batch chuna jata hai (jo theek batch pehle expire hota hai — shelf par pehle wahi
/// diya jata hai) aur bill save hone ke baad yahan jama hota hai. Bill par chhapta hai, ℞ register yahi use karta
/// hai, aur recall / complaint par pata chalta hai kis customer ko kaunsa batch gaya.
/// Cloud sync: sale doc ke `batches` field mein (alag collection nahi).
class SaleBatchPick {
  final String batchNo;
  final String expiry; // "yyyy-MM" / product ki poori tareekh / ''
  const SaleBatchPick(this.batchNo, this.expiry);

  bool get isEmpty => batchNo.trim().isEmpty && expiry.trim().isEmpty;

  /// Bill par: "B: X / Exp 06/27".
  String get label => [
        if (batchNo.trim().isNotEmpty) 'B: ${batchNo.trim()}',
        if (expiry.trim().isNotEmpty) 'Exp ${MedicalExpiry.display(expiry)}',
      ].join(' / ');
}

class SaleBatchRepository {
  SaleBatchRepository._();
  static final SaleBatchRepository instance = SaleBatchRepository._();

  static const createSql = '''
      CREATE TABLE IF NOT EXISTS sale_batches (
        invoice TEXT NOT NULL,
        barcode TEXT NOT NULL,
        batchNo TEXT NOT NULL DEFAULT '',
        expiry TEXT NOT NULL DEFAULT '',
        PRIMARY KEY (invoice, barcode)
      )
  ''';

  /// FEFO: shelf par maujood batches mein se jo abhi expire nahi hua aur sab se pehle expire hoga.
  /// Sab expire ho chuke hon to sab se purana; koi batch / expiry na ho to null.
  static Future<SaleBatchPick?> fefoPick(Product p, {DatabaseExecutor? ex}) async {
    final batches = (await MedicalBatches.batchesFor(p, ex: ex))
        .where((b) => b.batchNo.trim().isNotEmpty || b.expiry.trim().isNotEmpty)
        .toList();
    if (batches.isEmpty) return null;
    final ok = batches.where((b) => (b.daysLeft ?? 1) >= 0).toList()
      ..sort((a, b) => (a.daysLeft ?? 1 << 30).compareTo(b.daysLeft ?? 1 << 30));
    final pick = ok.isNotEmpty ? ok.first : batches.last;
    return SaleBatchPick(pick.batchNo, pick.expiry);
  }

  Future<Map<String, SaleBatchPick>> forInvoice(String invoice, {DatabaseExecutor? ex}) async {
    final db = ex ?? await AppDatabase.instance.database;
    try {
      final rows = await db.query('sale_batches', where: 'invoice = ?', whereArgs: [invoice]);
      return {
        for (final r in rows)
          (r['barcode'] as String?) ?? '': SaleBatchPick((r['batchNo'] as String?) ?? '', (r['expiry'] as String?) ?? ''),
      };
    } catch (_) {
      return {};
    }
  }

  /// Bill ke batches jama karo (purane hata kar) aur bill dobara sync queue mein.
  Future<void> save(String invoice, Map<String, SaleBatchPick> picks) async {
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      await txn.delete('sale_batches', where: 'invoice = ?', whereArgs: [invoice]);
      for (final e in picks.entries) {
        if (e.key.isEmpty || e.value.isEmpty) continue;
        await txn.insert(
          'sale_batches',
          {'invoice': invoice, 'barcode': e.key, 'batchNo': e.value.batchNo, 'expiry': e.value.expiry},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await SyncQueueHelper.enqueueSale(txn, invoice);
    });
  }
}

/// Sync: sale payload mein `batches` (agar hon). Table na ho (purana schema / test DB) to null.
Future<List<Map<String, Object?>>?> saleBatchesSyncFor(DatabaseExecutor ex, String invoice) async {
  try {
    final rows = await ex.query('sale_batches', where: 'invoice = ?', whereArgs: [invoice]);
    if (rows.isEmpty) return null;
    return [
      for (final r in rows) {'barcode': r['barcode'], 'batchNo': r['batchNo'], 'expiry': r['expiry']},
    ];
  } catch (_) {
    return null;
  }
}

/// Sync apply: doosre device se aaye `batches` local table mein.
Future<void> applySaleBatches(DatabaseExecutor ex, String invoice, Object? list) async {
  if (list is! List) return;
  try {
    await ex.delete('sale_batches', where: 'invoice = ?', whereArgs: [invoice]);
    for (final e in list) {
      if (e is! Map) continue;
      final barcode = (e['barcode'] ?? '').toString();
      if (barcode.isEmpty) continue;
      await ex.insert(
        'sale_batches',
        {
          'invoice': invoice,
          'barcode': barcode,
          'batchNo': (e['batchNo'] ?? '').toString(),
          'expiry': (e['expiry'] ?? '').toString(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  } catch (_) {}
}
