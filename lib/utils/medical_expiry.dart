import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/product.dart';
import 'loc.dart';
import 'expiry.dart' show parseExpiry, daysUntilExpiry;

/// Hanna Pharmacy POS: batch / expiry helpers (Kotlin MedicalHelpers.kt ka port).
///
/// Expiry "yyyy-MM" mein jama hoti hai (e.g. "2027-06") kyun ke dawai par sirf mahina/saal chhapa hota
/// hai ("EXP 06/27"). Pack us mahine ke AAKHRI din tak valid samjha jata hai.
///
/// Batch ka alag stock table nahi (warna har sale/return/edit ka stock path badalna parta). Har purchase
/// line apna batchNo + expiry rakhti hai, aur [MedicalBatches.activeBatches] product ke MAUJOODA stock ko
/// purchase lines par naye-se-purane (FIFO: purani dawai pehle bikti hai) baant deta hai. Ye andaza hai.
class MedicalExpiry {
  static const nearDays = 90;

  /// "06/27", "6/27", "06/2027", "06-27", "0627", "062027", "2027-06" samajhta hai.
  /// "yyyy-MM" lautata hai, khali input par '', samajh na aaye to null.
  static String? parse(String? input) {
    final raw = (input ?? '').trim();
    if (raw.isEmpty) return '';
    int? month;
    int? year;
    final iso = RegExp(r'^(\d{4})[-/.](\d{1,2})$').firstMatch(raw);
    final mmyy = RegExp(r'^(\d{1,2})\s*[-/.\s]\s*(\d{4}|\d{2})$').firstMatch(raw);
    final digits = RegExp(r'^(\d{2})(\d{4}|\d{2})$').firstMatch(raw);
    if (iso != null) {
      year = int.parse(iso.group(1)!);
      month = int.parse(iso.group(2)!);
    } else if (mmyy != null) {
      month = int.parse(mmyy.group(1)!);
      year = int.parse(mmyy.group(2)!);
    } else if (digits != null) {
      month = int.parse(digits.group(1)!);
      year = int.parse(digits.group(2)!);
    }
    if (month == null || year == null) return null;
    if (year < 100) year += 2000;
    if (month < 1 || month > 12 || year < 2000 || year > 2099) return null;
    return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
  }

  /// "2027-06" -> "06/27" (jaise pack par). Samajh na aaye to jaisa hai waisa.
  static String display(String? stored) {
    final s = (stored ?? '').trim();
    final n = parse(s);
    if (n == null) return s;
    if (n.isEmpty) return '';
    return '${n.substring(5, 7)}/${n.substring(2, 4)}';
  }

  /// Expiry mahine ke aakhir tak kitne din (manfi = expire ho chuki). Set nahi / ghalat = null.
  static int? daysLeft(String? stored, {DateTime? now}) {
    final n = parse(stored);
    if (n == null) {
      // Product form ki poori tareekh (yyyy-MM-dd / dd/MM/yyyy) — utils/expiry.dart wala parser.
      final full = parseExpiry(stored ?? '');
      return full == null ? null : daysUntilExpiry(full, now: now);
    }
    if (n.isEmpty) return null;
    final y = int.parse(n.substring(0, 4));
    final m = int.parse(n.substring(5, 7));
    final lastDay = DateTime(y, m + 1, 0); // agle mahine ka 0 din = is mahine ka aakhri din
    final t = now ?? DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    return DateTime(lastDay.year, lastDay.month, lastDay.day).difference(today).inDays;
  }

  static bool isExpired(String? stored) => (daysLeft(stored) ?? 1 << 30) < 0;

  static String statusLabel(int days) {
    if (days < 0) return Loc.t('Expired (${-days} days ago)', 'ایکسپائر (${-days} دن پہلے)');
    if (days == 0) return Loc.t('Expires today', 'آج ایکسپائر');
    if (days <= 30) return Loc.t('$days days left', '$days دن باقی');
    if (days <= 365) return Loc.t('${days ~/ 30} months left', '${days ~/ 30} مہینے باقی');
    return Loc.t('${days ~/ 365}+ years left', '${days ~/ 365}+ سال باقی');
  }
}

/// Hardware / agri / cloth / shoe / mobile screens ka apna item (searchTag `hw|...`), dawai nahi.
bool isBizItem(String tag) => const ['hw|', 'ag|', 'cloth|', 'shoe|', 'grm|', 'mob|', 'bt|'].any(tag.startsWith);

/// Ek batch jo (andazan) abhi shelf par hai.
class ActiveBatch {
  final Product product;
  final String batchNo;
  final String expiry; // "yyyy-MM" ya ''
  final double remainingSmallest;
  final String billNo; // '' = product ki apni expiry / opening stock
  final int purchasedAt;
  final String supplierName;
  // Supplier ko wapsi ke liye: purchase line ki id, uski unit aur 1 unit = kitne chhote units.
  final int? itemId;
  final String lineUnit;
  final double lineFactor;

  const ActiveBatch({
    required this.product,
    required this.batchNo,
    required this.expiry,
    required this.remainingSmallest,
    required this.billNo,
    required this.purchasedAt,
    required this.supplierName,
    this.itemId,
    this.lineUnit = '',
    this.lineFactor = 0.0,
  });

  /// Bacha stock purchase line ki unit mein (supplier return isi unit mein hota hai).
  double get remainingInLineUnit {
    final f = lineFactor > 0 ? lineFactor : product.smallestPerUnitOf(lineUnit.isEmpty ? product.unit : lineUnit);
    return f > 0 ? remainingSmallest / f : 0.0;
  }

  /// Supplier ko wapas ho sakta hai: purchase bill se aaya ho.
  bool get canReturnToSupplier => billNo.isNotEmpty && itemId != null && remainingSmallest > 0;

  int? get daysLeft => MedicalExpiry.daysLeft(expiry);

  /// Bacha stock product ki units mein ("2 box 3 strip").
  String get stockText => product.copyWith(stock: remainingSmallest).formatStockBreakdown();

  /// Cost par qeemat (product.cost primary unit par hai).
  double get costValue {
    final f = product.smallestPerUnitOf(product.unit);
    return f > 0 ? remainingSmallest / f * product.cost : 0.0;
  }
}

class MedicalBatches {
  static const _batchSql = '''
    SELECT pi.id AS itemId, pi.billNo AS billNo, pi.barcode AS barcode, pi.qty AS qty, pi.unit AS unit,
           pi.conversionFactor AS conversionFactor, pi.batchNo AS batchNo, pi.expiry AS expiry,
           p.createdAt AS createdAt, COALESCE(s.name, '') AS supplierName
    FROM purchase_items pi
    INNER JOIN purchases p ON p.billNo = pi.billNo
    LEFT JOIN suppliers s ON s.id = p.supplierId
    WHERE p.status != 'returned' %WHERE%
    ORDER BY p.createdAt DESC, pi.id DESC
  ''';

  /// Ek product ka maujooda stock uski purchase lines (naye pehle) par FIFO se.
  static List<ActiveBatch> spreadStock(Product product, List<Map<String, Object?>> rowsNewestFirst) {
    var remaining = product.stock;
    final out = <ActiveBatch>[];
    if (remaining <= 0) return out;
    for (final r in rowsNewestFirst) {
      if (remaining <= 0) break;
      final qty = (r['qty'] as num?)?.toDouble() ?? 0.0;
      final factor = (r['conversionFactor'] as num?)?.toDouble() ?? 0.0;
      final unit = (r['unit'] as String?) ?? '';
      final lineSmallest = factor > 0 ? qty * factor : product.toSmallestUnits(qty, unit.isEmpty ? product.unit : unit);
      if (lineSmallest <= 0) continue;
      final take = remaining < lineSmallest ? remaining : lineSmallest;
      remaining -= take;
      out.add(ActiveBatch(
        product: product,
        batchNo: (r['batchNo'] as String?) ?? '',
        expiry: MedicalExpiry.parse(r['expiry'] as String?) ?? '',
        remainingSmallest: take,
        billNo: (r['billNo'] as String?) ?? '',
        purchasedAt: (r['createdAt'] as num?)?.toInt() ?? 0,
        supplierName: (r['supplierName'] as String?) ?? '',
        itemId: (r['itemId'] as num?)?.toInt(),
        lineUnit: unit,
        lineFactor: factor,
      ));
    }
    // Jo stock kisi purchase line se na aaye (opening stock / adjustment): product ki apni expiry.
    if (remaining > 0.0001) {
      out.add(ActiveBatch(
        product: product,
        batchNo: '',
        expiry: product.expiry.trim(),
        remainingSmallest: remaining,
        billNo: '',
        purchasedAt: 0,
        supplierName: '',
      ));
    }
    return out;
  }

  /// Sab products ke shelf par maujood batches.
  static Future<List<ActiveBatch>> activeBatches() async {
    final Database db = await AppDatabase.instance.database;
    final products = (await db.query('products', where: 'stock > 0')).map(Product.fromMap).toList();
    final rows = await db.rawQuery(_batchSql.replaceFirst('%WHERE%', ''));
    final byBarcode = <String, List<Map<String, Object?>>>{};
    for (final r in rows) {
      byBarcode.putIfAbsent((r['barcode'] as String?) ?? '', () => []).add(r);
    }
    return [for (final p in products) if (!isBizItem(p.searchTag)) ...spreadStock(p, byBarcode[p.barcode] ?? const [])];
  }

  /// [ex] = transaction ke andar se bulana ho to wahi txn do (warna sqflite atak jata hai).
  static Future<List<ActiveBatch>> batchesFor(Product product, {DatabaseExecutor? ex}) async {
    final DatabaseExecutor db = ex ?? await AppDatabase.instance.database;
    final rows = await db.rawQuery(_batchSql.replaceFirst('%WHERE%', 'AND pi.barcode = ?'), [product.barcode]);
    return spreadStock(product, rows);
  }

  /// true = stock hai magar saare batch expire ho chuke (koi theek batch nahi) — aisi dawai ki sale band.
  static Future<bool> onlyExpiredStock(Product product) async {
    if (product.stock <= 0) return false;
    final batches = await batchesFor(product);
    if (batches.isEmpty) return false;
    return batches.every((b) => b.daysLeft != null && b.daysLeft! < 0);
  }

  /// Sale screen par item chunte hi: expired / 30 din mein expire hone wali dawai ki warning (warna null).
  static Future<String?> saleWarning(Product product) async {
    final dated = (await batchesFor(product)).where((b) => b.daysLeft != null).toList();
    if (dated.isEmpty) return null;
    dated.sort((a, b) => a.daysLeft!.compareTo(b.daysLeft!));
    final s = dated.first;
    final d = s.daysLeft!;
    final batch = s.batchNo.isNotEmpty ? ' (Batch ${s.batchNo})' : '';
    if (d < 0) return Loc.t('⚠ ${product.name}$batch is EXPIRED (${MedicalExpiry.display(s.expiry)}). Check before giving.', '⚠ ${product.name}$batch ایکسپائر ہے (${MedicalExpiry.display(s.expiry)})۔ دیکھ کر دیں۔');
    if (d <= 30) return Loc.t('⚠ ${product.name}$batch expires in $d days (${MedicalExpiry.display(s.expiry)}).', '⚠ ${product.name}$batch $d دن میں ایکسپائر ہوگی (${MedicalExpiry.display(s.expiry)})۔');
    return null;
  }

  /// Same formula wali doosri dawaiyan (substitute) — stock wali pehle, phir sasti.
  static List<Product> substitutes(List<Product> all, Product product) {
    final g = product.genericName.trim().toLowerCase();
    if (g.isEmpty) return const [];
    final list = all.where((p) => p.barcode != product.barcode && p.genericName.trim().toLowerCase() == g).toList();
    list.sort((a, b) {
      final sa = a.stock > 0 ? 0 : 1, sb = b.stock > 0 ? 0 : 1;
      if (sa != sb) return sa.compareTo(sb);
      return a.salePrice.compareTo(b.salePrice);
    });
    return list;
  }
}

/// "Paracetamol · GSK · Rack A3" — khali hisse chhod deta hai.
extension MedicalInfo on Product {
  String get medicalInfoLine => [
        if (needsRx) drugSchedule.isNotEmpty ? '℞ Sch-$drugSchedule' : '℞ Parchi',
        if (drugSchedule == 'G' && !needsRx) 'Sch-G',
        if (genericName.trim().isNotEmpty) genericName.trim(),
        if (company.trim().isNotEmpty) company.trim(),
        if (rackLocation.trim().isNotEmpty) 'Rack ${rackLocation.trim()}',
      ].join(' · ');
}
