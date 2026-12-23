import '../models/hardware.dart';
import '../models/product.dart';
import '../services/session.dart';
import '../sync/device_tag.dart';
import '../sync/sync_queue_helper.dart';
import 'app_database.dart';
import 'product_repository.dart';

/// Kis size ki kitni bikri (bikne wali unit mein).
class HwSales {
  const HwSales(this.variant, this.qty, this.amount);
  final HwVariant variant;
  final double qty;
  final double amount;
}

/// Hardware items: har size / shade ek alag product (apna barcode, rate, stock) — is liye Sale, Purchase,
/// Return, Stock, Sync aur Backup sab pehle jaise chalte hain. Maloomat [HwTag] mein.
class HardwareRepository {
  HardwareRepository._();
  static final HardwareRepository instance = HardwareRepository._();

  void _admin() {
    if (!Session.isAdmin) throw StateError('Ye kaam sirf Admin kar sakta hai');
  }

  Future<List<HwVariant>> variants() async {
    final db = await AppDatabase.instance.executor;
    final rows = await db.query('products', where: 'searchTag LIKE ?', whereArgs: ['${HwTag.prefix}%']);
    return [
      for (final r in rows)
        if (HwVariant.fromProduct(Product.fromMap(r)) case final v?) v,
    ];
  }

  Future<List<HwItem>> items() async => groupHwItems(await variants());

  Future<HwItem?> item(String key) async {
    for (final i in await items()) {
      if (i.key == key) return i;
    }
    return null;
  }

  /// Jitni companies pehle se likhi hain (form aur rate update ke liye).
  Future<List<String>> companies() async {
    final m = <String, String>{};
    for (final v in await variants()) {
      if (v.company.isNotEmpty) m.putIfAbsent(v.company.toLowerCase(), () => v.company);
    }
    return m.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  /// Naya item, ya maujooda item mein naye size. Jo size pehle se hain wo nahi chhere jate.
  /// Wapas: kitne naye size bane.
  Future<int> create(HwItemDraft d) async {
    return AppDatabase.instance.atomic((_) async {
      _admin();
      if (d.item.trim().isEmpty) throw ArgumentError('Item ka naam likhein');
      final same = [for (final v in await variants()) if (v.itemKey == d.key) v];
      if (same.isNotEmpty && same.first.unit.toLowerCase() != d.unit.toLowerCase()) {
        throw StateError('"${hwName(d.item, company: d.company)}" pehle se ${same.first.unit} mein hai — '
            'isi unit mein size shamil karein ya doosra naam rakhein');
      }
      final have = {for (final v in same) v.sizeKey};
      final used = await _allBarcodes();
      var next = _nextSeq(used);
      var made = 0;
      for (final s in d.sizes) {
        if (!have.add(s.key)) continue;
        late String code;
        do {
          code = '$_prefix${(next++).toString().padLeft(5, '0')}';
        } while (!used.add(code));
        await ProductRepository.instance.upsert(d.toProduct(s, code), isNew: true);
        made++;
      }
      return made;
    });
  }

  /// Item ka naam / company / shoba badlo (har size ka naam aur tag saath). Barcode, stock, rate wahi.
  Future<int> rename(HwItem a, {required String item, String company = '', required String group}) async {
    return AppDatabase.instance.atomic((_) async {
      _admin();
      final name = item.trim();
      if (name.isEmpty) throw ArgumentError('Item ka naam khali nahi ho sakta');
      final newKey = hwItemKey(name, company);
      if (newKey != a.key && await this.item(newKey) != null) {
        throw StateError('"${hwName(name, company: company)}" naam ka item pehle se hai');
      }
      var n = 0;
      for (final v in a.variants) {
        final cur = await ProductRepository.instance.find(v.product.barcode);
        if (cur == null) continue;
        // Category agar shobe ke naam par thi to naye shobe ke saath badle; apni rakhi ho to wahi rahe.
        final auto = cur.category.isEmpty || cur.category == HwGroup.english(a.group);
        await ProductRepository.instance.upsert(cur.copyWith(
          name: hwName(name, size: v.size, company: company, shade: v.shade),
          category: auto ? HwGroup.english(group) : cur.category,
          searchTag: HwTag.build(item: name, size: v.size, company: company, group: group, shade: v.shade),
        ));
        n++;
      }
      return n;
    });
  }

  /// Rate update ka plan lagao — sab ek transaction mein (adhoora nahi), har product sync queue mein.
  Future<int> applyRates(List<HwRateRow> rows) async {
    _admin();
    if (rows.isEmpty) return 0;
    const col = {
      HwRateKind.cost: 'cost',
      HwRateKind.retail: 'salePrice',
      HwRateKind.wholesale: 'wholesalePrice',
      HwRateKind.contractor: 'shopkeeperPrice',
    };
    final db = await AppDatabase.instance.database;
    var n = 0;
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final r in rows) {
        final c = await txn.update(
          'products',
          {
            for (final e in r.newRates.entries) col[e.key]!: e.value,
            // Retail / thok badla => purani date ki purchase isay wapas purane rate par na laye.
            if (r.newRates.containsKey(HwRateKind.retail) || r.newRates.containsKey(HwRateKind.wholesale)) 'ratesAt': now,
            'dirty': 1,
            'updatedAt': now,
          },
          where: 'barcode=?',
          whereArgs: [r.variant.product.barcode],
        );
        if (c > 0) await SyncQueueHelper.enqueueProduct(txn, r.variant.product.barcode);
        n += c;
      }
    });
    await ProductRepository.instance.refresh();
    return n;
  }

  /// Pichhle [days] din ki bikri (wapas hui bills ke baghair), zyada raqam pehle.
  Future<List<HwSales>> sales({int days = 30, DateTime? now}) async {
    final db = await AppDatabase.instance.database;
    final t = now ?? DateTime.now();
    final from = DateTime(t.year, t.month, t.day).subtract(Duration(days: days - 1)).millisecondsSinceEpoch;
    final rows = await db.rawQuery(
      'SELECT si.barcode AS barcode, si.unit AS unit, SUM(si.qty) AS q, SUM(si.amount) AS amt FROM sale_items si '
      "JOIN sales s ON s.invoice = si.invoice WHERE s.status != 'returned' AND s.createdAt >= ? "
      'GROUP BY si.barcode, si.unit',
      [from],
    );
    final byCode = {for (final v in await variants()) v.product.barcode: v};
    final qty = <String, double>{}, amt = <String, double>{};
    for (final r in rows) {
      final code = '${r['barcode']}';
      final v = byCode[code];
      if (v == null) continue;
      final unit = (r['unit'] as String?)?.trim() ?? '';
      final q = ((r['q'] as num?) ?? 0).toDouble();
      // Coil aur meter dono mein bika ho to ek hi (bikne wali) unit mein jama.
      qty[code] = (qty[code] ?? 0) + v.product.toSmallestUnits(q, unit.isEmpty ? v.product.unit : unit);
      amt[code] = (amt[code] ?? 0) + ((r['amt'] as num?) ?? 0).toDouble();
    }
    return [for (final e in qty.entries) HwSales(byCode[e.key]!, e.value, amt[e.key] ?? 0)]
      ..sort((a, b) => b.amount.compareTo(a.amount));
  }

  Future<Set<String>> _allBarcodes() async {
    final db = await AppDatabase.instance.executor;
    return {for (final r in await db.query('products', columns: ['barcode'])) '${r['barcode']}'};
  }

  /// Is device ke barcode: `H` + device tag + 5 hindse. Har phone ka apna tag, is liye do phone ek waqt par
  /// item banayein to bhi barcode nahi takrate.
  static String get _prefix => 'H${DeviceTag.current}';

  int _nextSeq(Set<String> used) {
    final p = _prefix;
    var max = 0;
    for (final c in used) {
      if (c.length == p.length + 5 && c.startsWith(p)) {
        final n = int.tryParse(c.substring(p.length));
        if (n != null && n > max) max = n;
      }
    }
    return max + 1;
  }
}
