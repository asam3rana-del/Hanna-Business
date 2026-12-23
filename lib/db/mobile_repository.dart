import '../models/mobile.dart';
import '../models/product.dart';
import 'app_database.dart';
import 'product_repository.dart';
import 'purchase_repository.dart';

/// IMEI ki zindagi ka ek waqia (khareeda / becha / wapas).
class ImeiEvent {
  const ImeiEvent({
    required this.kind,
    required this.reference,
    required this.party,
    required this.partyPhone,
    required this.amount,
    required this.at,
    this.status = '',
  });

  /// 'purchase' ya 'sale'.
  final String kind;

  /// Bill no (purchase) ya invoice (sale).
  final String reference;
  final String party;
  final String partyPhone;
  final double amount;
  final DateTime at;

  /// Sale ka status ('active' / 'returned' ...).
  final String status;

  bool get isSale => kind == 'sale';
  bool get isReturned => status == 'returned';
}

/// Warranty ka hisaab (aakhri sale se).
class WarrantyInfo {
  const WarrantyInfo({required this.days, required this.soldAt});
  final int days;
  final DateTime soldAt;

  DateTime get endsAt => soldAt.add(Duration(days: days));
  int get daysLeft => endsAt.difference(DateTime.now()).inDays;
  bool get active => days > 0 && !DateTime.now().isAfter(endsAt);
}

/// Mobile dukaan ka stock summary (dashboard / list ke upar).
class MobileStockSummary {
  const MobileStockSummary({
    required this.inStock,
    required this.newInStock,
    required this.usedInStock,
    required this.stockValue,
    required this.saleValue,
  });
  final int inStock;
  final int newInStock;
  final int usedInStock;
  final double stockValue;
  final double saleValue;
}

class MobileSaveException implements Exception {
  const MobileSaveException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Mobiles (IMEI): sab kuch maujooda products / purchases / sales par — is liye Sale, Purchase, Return, Stock,
/// Udhaar, Cloud Sync aur Backup pehle jaise chalte hain. Mobile ki maloomat `searchTag` mein ([MobileTag]).
class MobileRepository {
  MobileRepository._();
  static final MobileRepository instance = MobileRepository._();

  /// Saare mobiles (jin products ka tag `mob|` se shuru). Naye pehle.
  Future<List<MobileUnit>> units({bool inStockOnly = false}) async {
    final db = await AppDatabase.instance.executor;
    final rows = await db.query(
      'products',
      where: inStockOnly ? 'searchTag LIKE ? AND stock > 0.5' : 'searchTag LIKE ?',
      whereArgs: ['${MobileTag.prefix}%'],
      orderBy: 'updatedAt DESC, name COLLATE NOCASE ASC',
    );
    return [
      for (final r in rows)
        if (MobileUnit.fromProduct(Product.fromMap(r)) case final u?) u,
    ];
  }

  MobileStockSummary summarize(List<MobileUnit> all) {
    var n = 0, fresh = 0, used = 0;
    var value = 0.0, sale = 0.0;
    for (final u in all) {
      if (!u.inStock) continue;
      n++;
      u.tag.isUsed ? used++ : fresh++;
      value += u.product.cost * u.product.stock;
      sale += u.product.salePrice * u.product.stock;
    }
    return MobileStockSummary(inStock: n, newInStock: fresh, usedInStock: used, stockValue: value, saleValue: sale);
  }

  /// IMEI 1 ya IMEI 2 se mobile.
  Future<MobileUnit?> find(String imei) async {
    final s = normalizeImei(imei);
    if (s.isEmpty) return null;
    final byBarcode = await ProductRepository.instance.find(s);
    if (byBarcode != null) {
      final u = MobileUnit.fromProduct(byBarcode);
      if (u != null) return u;
    }
    for (final u in await units()) {
      if (u.imei2 == s) return u;
    }
    return null;
  }

  /// Mobile Khareed: har mobile ka product (pehli dafa) phir ek asal Purchase bill — supplier ka khata,
  /// stock (+1 har IMEI), cash-out, stock ledger, sync sab Purchase ke apne raste se.
  /// Wapas: purchase bill no.
  Future<String> buy({
    required List<MobileDraft> mobiles,
    required String supplierName,
    required double amountPaid,
    String paymentMethod = 'Cash',
  }) async {
    return AppDatabase.instance.atomic((_) async {
      if (mobiles.isEmpty) throw const MobileSaveException('Kam az kam ek mobile likhein');
      final seen = <String>{};
      for (final m in mobiles) {
        final imei = m.imei1;
        if (imei.isEmpty) throw const MobileSaveException('IMEI 1 zaroori hai');
        if (!seen.add(imei) || (m.tag.imei2.isNotEmpty && !seen.add(m.tag.imei2))) {
          throw MobileSaveException('IMEI $imei is bill mein do dafa hai');
        }
        if (m.cost < 0 || m.salePrice < 0) throw const MobileSaveException('Rate manfi nahi ho sakta');
        final existing = await find(imei);
        if (existing != null && existing.inStock) {
          throw MobileSaveException('IMEI $imei pehle se stock mein hai (${existing.title})');
        }
        if (m.tag.imei2.isNotEmpty) {
          final other = await find(m.tag.imei2);
          if (other != null && other.inStock && other.imei1 != imei) {
            throw MobileSaveException('IMEI ${m.tag.imei2} pehle se stock mein hai (${other.title})');
          }
        }
        // Koi aur (mobile ke ilawa) product isi barcode par?
        final p = await ProductRepository.instance.find(imei);
        if (p != null && MobileTag.parse(p.searchTag) == null) {
          throw MobileSaveException('Barcode $imei pehle se "${p.name}" ka hai');
        }
      }

      // Product bana do / purana (bika hua, dobara khareeda) update — stock 0, Purchase +1 karegi.
      for (final m in mobiles) {
        final old = await ProductRepository.instance.find(m.imei1);
        final product = Product(
          barcode: m.imei1,
          name: mobileProductName(m.tag, m.imei1),
          category: m.tag.brand.isEmpty ? 'Mobiles' : m.tag.brand,
          cost: old?.cost ?? m.cost,
          salePrice: m.salePrice,
          stock: old?.stock ?? 0,
          unit: 'pcs',
          searchTag: m.tag.build(),
        );
        await ProductRepository.instance.upsert(product, isNew: old == null);
      }

      final lines = [
        for (final m in mobiles)
          PurchaseLine(
            itemName: mobileProductName(m.tag, m.imei1),
            barcode: m.imei1,
            qty: 1,
            unit: 'pcs',
            rate: m.cost,
            amount: m.cost,
            retailRate: m.salePrice,
          ),
      ];
      return PurchaseRepository.instance.savePurchase(
        supplierName: supplierName.trim().isEmpty ? 'Walk-in Seller' : supplierName.trim(),
        lines: lines,
        amountPaid: amountPaid,
        purchaseDateMillis: DateTime.now().millisecondsSinceEpoch,
        paymentMethod: paymentMethod,
      );
    });
  }

  /// Maloomat badalna (model, rang, PTA, warranty, sale rate...). IMEI 1 nahi badalta (wo product ka barcode hai).
  Future<void> updateDetails(MobileUnit u, MobileTag tag, {required double salePrice}) async {
    final fresh = await ProductRepository.instance.find(u.imei1);
    if (fresh == null) throw const MobileSaveException('Mobile nahi mila');
    if (tag.imei2.isNotEmpty && tag.imei2 != u.imei2) {
      final other = await find(tag.imei2);
      if (other != null && other.imei1 != u.imei1) {
        throw MobileSaveException('IMEI ${tag.imei2} pehle se "${other.title}" ka hai');
      }
    }
    await ProductRepository.instance.upsert(
      fresh.copyWith(
        name: mobileProductName(tag, u.imei1),
        category: tag.brand.isEmpty ? 'Mobiles' : tag.brand,
        salePrice: salePrice,
        searchTag: tag.build(),
      ),
    );
  }

  /// Is IMEI ki poori kahani: kab, kis se khareeda; kab, kis ko becha (wapsi samet). Purane pehle.
  Future<List<ImeiEvent>> history(String imei1) async {
    final db = await AppDatabase.instance.database;
    final out = <ImeiEvent>[];
    final buys = await db.rawQuery(
      'SELECT pi.billNo, pi.unitCost, pu.createdAt, pu.status, s.name AS sname, s.phone AS sphone '
      'FROM purchase_items pi JOIN purchases pu ON pu.billNo = pi.billNo '
      'LEFT JOIN suppliers s ON s.id = pu.supplierId WHERE pi.barcode = ?',
      [imei1],
    );
    for (final r in buys) {
      out.add(ImeiEvent(
        kind: 'purchase',
        reference: '${r['billNo']}',
        party: (r['sname'] as String?) ?? '',
        partyPhone: (r['sphone'] as String?) ?? '',
        amount: (r['unitCost'] as num?)?.toDouble() ?? 0,
        at: DateTime.fromMillisecondsSinceEpoch((r['createdAt'] as num?)?.toInt() ?? 0),
        status: (r['status'] as String?) ?? '',
      ));
    }
    final sells = await db.rawQuery(
      'SELECT si.invoice, si.unitPrice, sa.createdAt, sa.status, c.name AS cname, c.phone AS cphone '
      'FROM sale_items si JOIN sales sa ON sa.invoice = si.invoice '
      'LEFT JOIN customers c ON c.id = sa.customerId WHERE si.barcode = ?',
      [imei1],
    );
    for (final r in sells) {
      out.add(ImeiEvent(
        kind: 'sale',
        reference: '${r['invoice']}',
        party: (r['cname'] as String?) ?? '',
        partyPhone: (r['cphone'] as String?) ?? '',
        amount: (r['unitPrice'] as num?)?.toDouble() ?? 0,
        at: DateTime.fromMillisecondsSinceEpoch((r['createdAt'] as num?)?.toInt() ?? 0),
        status: (r['status'] as String?) ?? '',
      ));
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// Aakhri (wapas na hui) sale se warranty. Mobile stock mein ho ya warranty 0 ho to null.
  Future<WarrantyInfo?> warranty(MobileUnit u) async {
    if (u.inStock || u.tag.warrantyDays <= 0) return null;
    final h = await history(u.imei1);
    final sale = h.lastWhere((e) => e.isSale && !e.isReturned, orElse: () => ImeiEvent(
          kind: '', reference: '', party: '', partyPhone: '', amount: 0, at: DateTime(0)));
    if (!sale.isSale) return null;
    return WarrantyInfo(days: u.tag.warrantyDays, soldAt: sale.at);
  }

  /// Aaj kitne mobile bike (wapas na hue) aur un ka munafa.
  Future<({int count, double profit})> soldBetween(DateTime from, DateTime to) async {
    final db = await AppDatabase.instance.database;
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(si.amount - si.cost), 0) AS p '
      'FROM sale_items si JOIN sales sa ON sa.invoice = si.invoice '
      'JOIN products pr ON pr.barcode = si.barcode '
      "WHERE pr.searchTag LIKE ? AND sa.status != 'returned' AND sa.createdAt >= ? AND sa.createdAt < ?",
      ['${MobileTag.prefix}%', from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
    );
    final row = r.isEmpty ? const <String, Object?>{} : r.first;
    return (count: (row['n'] as num?)?.toInt() ?? 0, profit: (row['p'] as num?)?.toDouble() ?? 0.0);
  }
}
