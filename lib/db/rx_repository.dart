import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/product.dart';
import '../sync/sync_queue_helper.dart';
import '../sync/sync_worker.dart';
import '../utils/medical_expiry.dart';
import 'app_database.dart';

/// Hanna Pharmacy POS: Controlled / Schedule B-D dawai ka register (Punjab Drugs Rules 2007, rule 20(1)(f)).
///
/// Bill mein parchi wali dawai ho to Sale save hone se pehle patient, doctor, parchi no. aur qualified person
/// poocha jata hai aur yahan bill (invoice) ke saath jama hota hai, register ke S. No. ke saath. Har dawai ki
/// line ki tafseel (naam, manufacturer, miqdar, batch, expiry) [lineDetails] mein JSON ki shakal mein — sale ke
/// waqt jaisi thi waisi (baad mein product badle to register na badle).
///
/// Cloud sync: record sale ke doc ke andar `rx` field mein jata hai (alag collection nahi).
class RxRecord {
  final String invoice;
  final String patientName;
  final String patientPhone;
  final String doctorName;
  final String prescriptionNo;
  final int createdAt;

  /// Register ka serial number (har dukaan / phone par 1, 2, 3 ...). 0 = abhi nahi diya (save par milta hai).
  final int serialNo;
  final String qualifiedPerson;

  /// JSON list: [{product, manufacturer, qty, unit, batch, expiry}].
  final String lineDetails;

  const RxRecord({
    required this.invoice,
    required this.patientName,
    this.patientPhone = '',
    required this.doctorName,
    this.prescriptionNo = '',
    required this.createdAt,
    this.serialNo = 0,
    this.qualifiedPerson = '',
    this.lineDetails = '',
  });

  RxRecord copyWith({String? invoice, int? serialNo, String? lineDetails}) => RxRecord(
        invoice: invoice ?? this.invoice,
        patientName: patientName,
        patientPhone: patientPhone,
        doctorName: doctorName,
        prescriptionNo: prescriptionNo,
        createdAt: createdAt,
        serialNo: serialNo ?? this.serialNo,
        qualifiedPerson: qualifiedPerson,
        lineDetails: lineDetails ?? this.lineDetails,
      );

  Map<String, Object?> toMap() => {
        'invoice': invoice,
        'patientName': patientName,
        'patientPhone': patientPhone,
        'doctorName': doctorName,
        'prescriptionNo': prescriptionNo,
        'createdAt': createdAt,
        'serialNo': serialNo,
        'qualifiedPerson': qualifiedPerson,
        'lineDetails': lineDetails,
      };

  factory RxRecord.fromMap(Map<String, Object?> m) => RxRecord(
        invoice: (m['invoice'] as String?) ?? '',
        patientName: (m['patientName'] as String?) ?? '',
        patientPhone: (m['patientPhone'] as String?) ?? '',
        doctorName: (m['doctorName'] as String?) ?? '',
        prescriptionNo: (m['prescriptionNo'] as String?) ?? '',
        createdAt: (m['createdAt'] as num?)?.toInt() ?? 0,
        serialNo: (m['serialNo'] as num?)?.toInt() ?? 0,
        qualifiedPerson: (m['qualifiedPerson'] as String?) ?? '',
        lineDetails: (m['lineDetails'] as String?) ?? '',
      );

  /// Sale sync payload ka `rx` hissa.
  Map<String, Object?> toSync() => {
        'patientName': patientName,
        'patientPhone': patientPhone,
        'doctorName': doctorName,
        'prescriptionNo': prescriptionNo,
        'createdAt': createdAt,
        'serialNo': serialNo,
        'qualifiedPerson': qualifiedPerson,
        'lineDetails': lineDetails,
      };

  List<RxLine> get lines => RxLine.decodeList(lineDetails);
}

/// Register ki ek dawai wali line.
class RxLine {
  final String product;
  final String manufacturer;
  final double qty;
  final String unit;
  final String batch;
  final String expiry;
  final String barcode;

  const RxLine({
    required this.product,
    this.manufacturer = '',
    required this.qty,
    this.unit = '',
    this.batch = '',
    this.expiry = '',
    this.barcode = '',
  });

  Map<String, Object?> toJson() => {
        'product': product,
        'manufacturer': manufacturer,
        'qty': qty,
        'unit': unit,
        'batch': batch,
        'expiry': expiry,
        'barcode': barcode,
      };

  factory RxLine.fromJson(Map<String, dynamic> m) => RxLine(
        product: (m['product'] ?? '').toString(),
        manufacturer: (m['manufacturer'] ?? '').toString(),
        qty: (m['qty'] as num?)?.toDouble() ?? 0.0,
        unit: (m['unit'] ?? '').toString(),
        batch: (m['batch'] ?? '').toString(),
        expiry: (m['expiry'] ?? '').toString(),
        barcode: (m['barcode'] ?? '').toString(),
      );

  static List<RxLine> decodeList(String s) {
    if (s.trim().isEmpty) return const [];
    try {
      final v = jsonDecode(s);
      if (v is! List) return const [];
      return [for (final e in v) if (e is Map) RxLine.fromJson(Map<String, dynamic>.from(e))];
    } catch (_) {
      return const [];
    }
  }

  static String encodeList(List<RxLine> lines) => jsonEncode([for (final l in lines) l.toJson()]);

  String get qtyText => '${RxRepository.fmtQty(qty)} $unit'.trim();
}

/// Register ki ek entry: record + us waqt ka bill status + har dawai ka kharid / baqi.
class RxRegisterRow {
  final RxRecord rx;
  final int saleDate;
  final String status;
  final List<RxLine> lines;

  /// barcode -> "Kharid kul 10 box • Baqi 3 box 4 strip"
  final Map<String, String> balances;

  const RxRegisterRow({
    required this.rx,
    required this.saleDate,
    required this.status,
    required this.lines,
    this.balances = const {},
  });
}

class RxRepository {
  RxRepository._();
  static final RxRepository instance = RxRepository._();

  /// Qualified person (pharmacist) ka aakhri likha naam — har dafa dobara na likhna pare (sirf is phone par).
  static const qualifiedPersonKey = 'rx_qualified_person';

  static const createSql = '''
      CREATE TABLE IF NOT EXISTS rx_records (
        invoice TEXT PRIMARY KEY NOT NULL,
        patientName TEXT NOT NULL DEFAULT '',
        patientPhone TEXT NOT NULL DEFAULT '',
        doctorName TEXT NOT NULL DEFAULT '',
        prescriptionNo TEXT NOT NULL DEFAULT '',
        createdAt INTEGER NOT NULL DEFAULT 0,
        serialNo INTEGER NOT NULL DEFAULT 0,
        qualifiedPerson TEXT NOT NULL DEFAULT '',
        lineDetails TEXT NOT NULL DEFAULT ''
      )
  ''';

  static String fmtQty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  Future<RxRecord?> get(String invoice) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('rx_records', where: 'invoice = ?', whereArgs: [invoice], limit: 1);
    return rows.isEmpty ? null : RxRecord.fromMap(rows.first);
  }

  Future<String> lastQualifiedPerson() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query('app_settings', where: 'key = ?', whereArgs: [qualifiedPersonKey], limit: 1);
      return rows.isEmpty ? '' : ((rows.first['value'] as String?) ?? '');
    } catch (_) {
      return '';
    }
  }

  /// Bill ki parchi-wali dawaiyon ki lines: naam, manufacturer, miqdar, aur batch (FEFO: jo batch pehle expire
  /// hota hai aur abhi expire nahi hua — shelf par wahi pehle diya jata hai).
  Future<List<RxLine>> _linesFor(DatabaseExecutor db, String invoice) async {
    final items = await db.rawQuery('''
      SELECT si.barcode AS barcode, si.product AS product, si.qty AS qty, si.unit AS unit
      FROM sale_items si WHERE si.invoice = ? ORDER BY si.id
    ''', [invoice]);
    final out = <RxLine>[];
    for (final i in items) {
      final barcode = (i['barcode'] as String?) ?? '';
      final pRows = await db.query('products', where: 'barcode = ?', whereArgs: [barcode], limit: 1);
      if (pRows.isEmpty) continue;
      final p = Product.fromMap(pRows.first);
      if (!p.needsRx) continue;
      String batch = '';
      String expiry = '';
      // Bill par jo batch jama hua (sale_batches) wahi pehle.
      try {
        final sb = await db.query('sale_batches', where: 'invoice = ? AND barcode = ?', whereArgs: [invoice, barcode], limit: 1);
        if (sb.isNotEmpty) {
          batch = (sb.first['batchNo'] as String?) ?? '';
          expiry = (sb.first['expiry'] as String?) ?? '';
        }
      } catch (_) {}
      if (batch.isEmpty && expiry.isEmpty) try {
        final batches = await MedicalBatches.batchesFor(p, ex: db);
        final usable = batches.where((b) => (b.daysLeft ?? 1) >= 0).toList()
          ..sort((a, b) => (a.daysLeft ?? 1 << 30).compareTo(b.daysLeft ?? 1 << 30));
        final pick = usable.isNotEmpty ? usable.first : (batches.isNotEmpty ? batches.first : null);
        if (pick != null) {
          batch = pick.batchNo;
          expiry = pick.expiry;
        }
        if (batch.isEmpty) {
          // Stock khatam ho gaya ho to aakhri purchase ka batch.
          final last = await db.rawQuery('''
            SELECT pi.batchNo AS batchNo, pi.expiry AS expiry FROM purchase_items pi
            INNER JOIN purchases pu ON pu.billNo = pi.billNo
            WHERE pi.barcode = ? AND pu.status != 'returned' AND pi.batchNo != ''
            ORDER BY pu.createdAt DESC, pi.id DESC LIMIT 1
          ''', [barcode]);
          if (last.isNotEmpty) {
            batch = (last.first['batchNo'] as String?) ?? '';
            expiry = (last.first['expiry'] as String?) ?? expiry;
          }
        }
      } catch (_) {}
      out.add(RxLine(
        product: (i['product'] as String?) ?? p.name,
        manufacturer: p.company,
        qty: (i['qty'] as num?)?.toDouble() ?? 0.0,
        unit: (i['unit'] as String?) ?? '',
        batch: batch,
        expiry: expiry,
        barcode: barcode,
      ));
    }
    return out;
  }

  /// Record jama karo: naya ho to agla S. No., purana (bill edit) ho to wahi S. No. Dawai ki lines bill se.
  /// Bill dobara sync queue mein (taake `rx` cloud par jaye). Lautaya hua record = jo jama hua.
  Future<RxRecord> save(RxRecord r) async {
    final db = await AppDatabase.instance.database;
    late RxRecord saved;
    await db.transaction((txn) async {
      final existing = await txn.query('rx_records', where: 'invoice = ?', whereArgs: [r.invoice], limit: 1);
      var serial = existing.isNotEmpty ? ((existing.first['serialNo'] as num?)?.toInt() ?? 0) : 0;
      if (serial <= 0) {
        final m = await txn.rawQuery('SELECT COALESCE(MAX(serialNo), 0) AS m FROM rx_records');
        serial = ((m.first['m'] as num?)?.toInt() ?? 0) + 1;
      }
      final lines = await _linesFor(txn, r.invoice);
      saved = r.copyWith(serialNo: serial, lineDetails: RxLine.encodeList(lines));
      await txn.insert('rx_records', saved.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      if (r.qualifiedPerson.trim().isNotEmpty) {
        await txn.insert('app_settings', {'key': qualifiedPersonKey, 'value': r.qualifiedPerson.trim()},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await SyncQueueHelper.enqueueSale(txn, r.invoice);
    });
    try {
      await SyncWorker.instance.triggerNow();
    } catch (_) {}
    return saved;
  }

  /// Ek dawai: kul kharid (returned bills chhor kar) aur abhi ka stock — product ki units mein.
  Future<String> _balanceText(DatabaseExecutor db, String barcode) async {
    final pRows = await db.query('products', where: 'barcode = ?', whereArgs: [barcode], limit: 1);
    if (pRows.isEmpty) return '';
    final p = Product.fromMap(pRows.first);
    final rows = await db.rawQuery('''
      SELECT pi.qty AS qty, pi.unit AS unit, pi.conversionFactor AS cf FROM purchase_items pi
      INNER JOIN purchases pu ON pu.billNo = pi.billNo
      WHERE pi.barcode = ? AND pu.status != 'returned'
    ''', [barcode]);
    var bought = 0.0;
    for (final r in rows) {
      final q = (r['qty'] as num?)?.toDouble() ?? 0.0;
      final cf = (r['cf'] as num?)?.toDouble() ?? 0.0;
      final u = (r['unit'] as String?) ?? '';
      bought += cf > 0 ? q * cf : p.toSmallestUnits(q, u.isEmpty ? p.unit : u);
    }
    final boughtText = p.copyWith(stock: bought).formatStockBreakdown();
    return 'Purchased $boughtText  •  Left ${p.formatStockBreakdown()}';
  }

  /// Register: [fromMillis]..[toMillis] (dono shamil), naye pehle.
  Future<List<RxRegisterRow>> register({int? fromMillis, int? toMillis, String query = ''}) async {
    final db = await AppDatabase.instance.database;
    final where = <String>[];
    final args = <Object?>[];
    if (fromMillis != null) {
      where.add('s.createdAt >= ?');
      args.add(fromMillis);
    }
    if (toMillis != null) {
      where.add('s.createdAt <= ?');
      args.add(toMillis);
    }
    final rows = await db.rawQuery('''
      SELECT r.*, s.createdAt AS saleDate, s.status AS saleStatus
      FROM rx_records r INNER JOIN sales s ON s.invoice = r.invoice
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY r.serialNo DESC, s.createdAt DESC
    ''', args);
    final q = query.trim().toLowerCase();
    final balanceCache = <String, String>{};
    final out = <RxRegisterRow>[];
    for (final m in rows) {
      final rx = RxRecord.fromMap(m);
      var lines = rx.lines;
      if (lines.isEmpty) {
        // Purane (v40) record: tafseel jama nahi thi — bill se abhi bana lo.
        lines = await _linesFor(db, rx.invoice);
      }
      if (q.isNotEmpty) {
        final hay = '${rx.serialNo} ${rx.patientName} ${rx.patientPhone} ${rx.doctorName} ${rx.prescriptionNo} '
                '${rx.invoice} ${rx.qualifiedPerson} ${lines.map((l) => '${l.product} ${l.batch} ${l.manufacturer}').join(' ')}'
            .toLowerCase();
        if (!hay.contains(q)) continue;
      }
      final balances = <String, String>{};
      for (final l in lines) {
        if (l.barcode.isEmpty) continue;
        balances[l.barcode] = balanceCache[l.barcode] ??= await _balanceText(db, l.barcode);
      }
      out.add(RxRegisterRow(
        rx: rx,
        saleDate: (m['saleDate'] as num?)?.toInt() ?? rx.createdAt,
        status: (m['saleStatus'] as String?) ?? 'active',
        lines: lines,
        balances: balances,
      ));
    }
    return out;
  }
}

/// Sync: sale payload mein `rx` (agar record ho). Purane schema / test DB mein table na ho to chup chaap null.
Future<Map<String, Object?>?> rxSyncFor(DatabaseExecutor ex, String invoice) async {
  try {
    final rows = await ex.query('rx_records', where: 'invoice = ?', whereArgs: [invoice], limit: 1);
    return rows.isEmpty ? null : RxRecord.fromMap(rows.first).toSync();
  } catch (_) {
    return null;
  }
}

/// Sync apply: doosre device se aaya `rx` local table mein. Table na ho to kuch nahi.
Future<void> applyRxFromSale(DatabaseExecutor ex, String invoice, Object? rx) async {
  if (rx is! Map) return;
  try {
    await ex.insert(
      'rx_records',
      {
        'invoice': invoice,
        'patientName': (rx['patientName'] ?? '').toString(),
        'patientPhone': (rx['patientPhone'] ?? '').toString(),
        'doctorName': (rx['doctorName'] ?? '').toString(),
        'prescriptionNo': (rx['prescriptionNo'] ?? '').toString(),
        'createdAt': (rx['createdAt'] as num?)?.toInt() ?? 0,
        'serialNo': (rx['serialNo'] as num?)?.toInt() ?? 0,
        'qualifiedPerson': (rx['qualifiedPerson'] ?? '').toString(),
        'lineDetails': (rx['lineDetails'] ?? '').toString(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  } catch (_) {}
}
