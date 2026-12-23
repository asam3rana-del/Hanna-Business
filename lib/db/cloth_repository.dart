import '../models/cloth.dart';
import '../models/product.dart';
import '../models/sale.dart';
import '../services/session.dart';
import '../utils/exchange_rate.dart';
import '../sync/device_tag.dart';
import 'app_database.dart';
import 'product_repository.dart';
import 'sale_repository.dart';

/// Suit / rang exchange ka nateeja (purana wapas + naya nayi bill par).
class ClothExchangeResult {
  const ClothExchangeResult({
    required this.returnedTotal,
    required this.newInvoice,
    required this.newTotal,
    required this.onCredit,
  });

  /// Purane item ki wapsi ki qeemat (bill ke discount ke hisaab se).
  final double returnedTotal;

  /// Nayi bill.
  final String newInvoice;
  final double newTotal;

  /// Asal bill udhaar thi to nayi bill bhi usi customer ke khate (udhaar) par.
  final bool onCredit;

  /// Musbat = customer ne mazeed dena hai, manfi = customer ko wapas dena hai.
  double get difference => newTotal - returnedTotal;
}

/// Kis design / rang ki kitni bikri (suits ya gaz / meter) — "best sellers".
class ClothSales {
  const ClothSales(this.variant, this.qty, this.amount);
  final ClothVariant variant;
  final double qty;
  final double amount;
}

/// Cloth designs: har rang ek alag product (apna barcode, apna stock) — is liye Sale, Purchase,
/// Return, Stock, Sync aur Backup sab pehle jaise chalte hain. Design ki maloomat product ke `searchTag`
/// mein ([ClothTag]) rehti hai, jo pehle se cloud sync aur backup mein jata hai — alag table / migration nahi.
///
/// Suit: unit "suit" (ginti). Fabric (than): unit "gaz" / "meter" — fractional (2.5 gaz) bikta hai.
class ClothRepository {
  ClothRepository._();
  static final ClothRepository instance = ClothRepository._();

  /// Saare cloth variants (jin products ka tag `cloth|` se shuru).
  Future<List<ClothVariant>> variants() async {
    final db = await AppDatabase.instance.executor;
    final rows = await db.query('products', where: 'searchTag LIKE ?', whereArgs: ['${ClothTag.prefix}%']);
    return [
      for (final r in rows)
        if (ClothVariant.fromProduct(Product.fromMap(r)) case final v?) v,
    ];
  }

  Future<List<ClothArticle>> articles() async => groupClothArticles(await variants());

  Future<ClothArticle?> article(String key) async {
    for (final a in await articles()) {
      if (a.key == key) return a;
    }
    return null;
  }

  /// Is design + brand ka design pehle se hai?
  Future<ClothArticle?> existing(String design, String brand) => article(clothArticleKey(design, brand));

  /// Naya design: har rang ka product. [opening] = color -> stock (suits ya gaz / meter; khali = 0).
  /// Wapas: kitne naye rang bane (jo pehle se maujood the wo chhor diye).
  Future<int> createArticle(ClothArticleDraft d, {Map<String, double> opening = const {}}) async {
    return AppDatabase.instance.atomic((_) async {
      final same = [for (final v in await variants()) if (v.articleKey == d.key) v];
      // Ek design mein suit aur than (gaz) mila nahi sakte — stock / rate ka hisaab bigar jata.
      if (same.isNotEmpty && same.first.kind != d.kind) {
        throw StateError(same.first.isFabric
            ? '"${clothVariantName(d.design, '', brand: d.brand)}" pehle se Than / Gaz design hai — doosra naam rakhein'
            : '"${clothVariantName(d.design, '', brand: d.brand)}" pehle se Suit design hai — doosra naam rakhein');
      }
      final existing = {for (final v in same) v.color.toLowerCase()};
      final used = await _allBarcodes();
      var next = _nextSeq(used);
      var made = 0;
      for (final color in d.colors) {
        if (existing.contains(color.toLowerCase())) continue;
        late String code;
        do {
          code = _code(next++);
        } while (used.contains(code));
        used.add(code);
        final qty = opening[color] ?? 0;
        final p = Product(
          barcode: code,
          name: clothVariantName(d.design, color, brand: d.brand),
          category: d.category.isNotEmpty ? d.category : (d.fabric.isNotEmpty ? d.fabric : ClothKind.english(d.kind)),
          cost: d.cost,
          salePrice: d.salePrice,
          wholesalePrice: d.wholesalePrice,
          stock: qty,
          openingStock: qty,
          reorderLevel: d.reorderLevel,
          unit: d.productUnit,
          searchTag: ClothTag.build(
            design: d.design,
            color: color,
            kind: d.kind,
            brand: d.brand,
            fabric: d.fabric,
            pieces: d.isFabric ? '' : d.pieces,
            thanLength: d.isFabric ? d.thanLength : 0,
          ),
        );
        await ProductRepository.instance.upsert(p, isNew: true);
        made++;
      }
      return made;
    });
  }

  /// Design ke saare rangon ka rate ek saath (0 / null = na badlo).
  Future<int> updatePrices(ClothArticle a,
      {double? cost, double? salePrice, double? wholesalePrice, double? reorderLevel}) async {
    return AppDatabase.instance.atomic((_) async {
      var n = 0;
      for (final v in a.variants) {
        final cur = await ProductRepository.instance.find(v.product.barcode);
        if (cur == null) continue;
        final next = cur.copyWith(
          cost: (cost != null && cost > 0) ? cost : cur.cost,
          salePrice: (salePrice != null && salePrice > 0) ? salePrice : cur.salePrice,
          wholesalePrice: (wholesalePrice != null && wholesalePrice >= 0) ? wholesalePrice : cur.wholesalePrice,
          reorderLevel: (reorderLevel != null && reorderLevel >= 0) ? reorderLevel : cur.reorderLevel,
        );
        await ProductRepository.instance.upsert(next);
        n++;
      }
      return n;
    });
  }

  /// Design ka naam / brand / kapra / piece / than ki lambai badlo (har rang ka naam aur tag saath).
  /// Barcode, stock, rate, unit aur qism (suit / than) wahi rehte hain.
  /// Naya naam kisi doosre design se takraye to [StateError].
  Future<int> updateArticleInfo(ClothArticle a,
      {required String design, String brand = '', String fabric = '', String pieces = '', double thanLength = 0}) async {
    return AppDatabase.instance.atomic((_) async {
      final d = design.trim();
      if (d.isEmpty) throw ArgumentError('Design ka naam khali nahi ho sakta');
      final newKey = clothArticleKey(d, brand);
      if (newKey != a.key && await article(newKey) != null) {
        throw StateError('"${clothVariantName(d, '', brand: brand)}" naam ka design pehle se hai');
      }
      var n = 0;
      for (final v in a.variants) {
        final cur = await ProductRepository.instance.find(v.product.barcode);
        if (cur == null) continue;
        // Category agar purane kapre ke naam par thi (form ka default) to naye kapre ke saath badle.
        final autoCat = cur.category.isEmpty || cur.category == a.fabric || cur.category == ClothKind.english(a.kind);
        final f = fabric.trim();
        await ProductRepository.instance.upsert(cur.copyWith(
          name: clothVariantName(d, v.color, brand: brand),
          category: autoCat ? (f.isNotEmpty ? f : ClothKind.english(a.kind)) : cur.category,
          searchTag: ClothTag.build(
            design: d,
            color: v.color,
            kind: a.kind,
            brand: brand,
            fabric: f,
            pieces: a.isFabric ? '' : pieces,
            thanLength: a.isFabric ? thanLength : 0,
          ),
        ));
        n++;
      }
      return n;
    });
  }

  /// Exchange (suit ka rang / design badalna): purani bill ki ek line (ya us ka hissa) wapas, aur naya item
  /// nayi bill par. Sirf Admin (wapsi ka asool). Asal bill poori adaa thi to nayi bill bhi naqad; udhaar thi to
  /// nayi bill bhi usi customer ke khate par. Farq [ClothExchangeResult.difference].
  /// Wapsi aur naya bill EK transaction: koi qadam na ho sake to dono wapas, purana bill jaisa tha waisa.
  Future<ClothExchangeResult> exchange({
    required String invoice,
    required int saleItemId,
    required Product newItem,
    double? qty,
    double? newPrice,
  }) async {
    return AppDatabase.instance.atomic((_) async {
      if (!Session.isAdmin) throw StateError('Exchange sirf Admin kar sakta hai');
      if (qty != null && (!qty.isFinite || qty <= 0)) throw ArgumentError('Miqdaar darust nahi');
      final db = await AppDatabase.instance.executor;
      final saleRows = await db.query('sales', where: 'invoice=?', whereArgs: [invoice], limit: 1);
      if (saleRows.isEmpty) throw ArgumentError('Ye bill nahi mili');
      final sale = Sale.fromMap(saleRows.first);
      if (sale.status == 'returned') throw ArgumentError('Ye bill pehle hi wapas ho chuki hai');
      final itemRows = await db.query('sale_items', where: 'id=? AND invoice=?', whereArgs: [saleItemId, invoice], limit: 1);
      if (itemRows.isEmpty) throw ArgumentError('Bill mein ye item nahi mila');
      final old = SaleItem.fromMap(itemRows.first);
      final want = qty ?? old.qty;
      final back = want > old.qty ? old.qty : want;
      if (back <= 0) throw ArgumentError('Is line ka sab maal pehle hi wapas ho chuka hai');
      var customerName = '';
      if (sale.customerId != null) {
        final c = await db.query('customers', columns: ['name'], where: 'id=?', whereArgs: [sale.customerId], limit: 1);
        if (c.isNotEmpty) customerName = (c.first['name'] as String?) ?? '';
      }
      final onCredit = sale.customerId != null && customerName.isNotEmpty && sale.paid < sale.total - 0.5;
      final oldProduct = await ProductRepository.instance.find(old.barcode);
      final was = oldProduct == null ? null : ClothVariant.fromProduct(oldProduct), now = ClothVariant.fromProduct(newItem);
      final sums = await db.rawQuery('SELECT SUM(amount) AS t FROM sale_items WHERE invoice=?', [invoice]);
      final price = (newPrice != null && newPrice.isFinite && newPrice >= 0)
          ? newPrice
          : exchangeRate(
              sale: sale,
              old: old,
              lineSum: (sums.first['t'] as num?)?.toDouble() ?? 0,
              oldProduct: oldProduct,
              newItem: newItem,
              sameArticle: was != null && now != null && was.articleKey == now.articleKey);

      final ret = await SaleRepository.instance.returnSaleItems(invoice, {saleItemId: back});
      final newTotal = (price * back).roundToDouble();
      final inv = await SaleRepository.instance.saveSale(
        lines: [
          SaleLine(
            itemName: newItem.name,
            barcode: newItem.barcode,
            qty: back,
            unit: newItem.unit,
            unitPrice: price,
            cost: newItem.cost * back, // poori line ki laagat (ek ki nahi)
            amount: back * price,
            mainUnit: newItem.unit,
          ),
        ],
        customerName: customerName,
        discountInput: 0,
        paidInput: onCredit ? 0 : newTotal,
        saleType: sale.saleType,
        saleDateMillis: DateTime.now().millisecondsSinceEpoch,
        overrideCreditLimit: true,
      );
      return ClothExchangeResult(returnedTotal: ret.returnedTotal, newInvoice: inv, newTotal: newTotal, onCredit: onCredit);
    });
  }

  /// Taaza bills jin mein koi cloth design bika (exchange ke liye), naya pehle. [query] = invoice ka hissa.
  Future<List<Sale>> recentClothSales({int limit = 40, String query = ''}) async {
    final db = await AppDatabase.instance.database;
    final q = query.trim();
    final rows = await db.rawQuery(
      "SELECT s.* FROM sales s WHERE s.status != 'returned' "
      'AND EXISTS (SELECT 1 FROM sale_items si JOIN products p ON p.barcode = si.barcode '
      "WHERE si.invoice = s.invoice AND p.searchTag LIKE 'cloth|%') "
      '${q.isEmpty ? '' : 'AND s.invoice LIKE ? '}'
      'ORDER BY s.createdAt DESC LIMIT ?',
      [if (q.isNotEmpty) '%$q%', limit],
    );
    return rows.map(Sale.fromMap).toList();
  }

  /// Pichhle [days] din mein har rang ki bikri (wapas hui bills ke baghair), zyada bikne wale pehle.
  Future<List<ClothSales>> sales({int days = 30, DateTime? now}) async {
    final db = await AppDatabase.instance.database;
    final t = now ?? DateTime.now();
    final from = DateTime(t.year, t.month, t.day).subtract(Duration(days: days - 1)).millisecondsSinceEpoch;
    final rows = await db.rawQuery(
      'SELECT si.barcode AS barcode, SUM(si.qty) AS q, SUM(si.amount * CASE WHEN t.a > 0.009 THEN s.total / t.a ELSE 1 END) AS amt FROM sale_items si '
      'JOIN sales s ON s.invoice = si.invoice '
      'JOIN (SELECT invoice, SUM(amount) AS a FROM sale_items GROUP BY invoice) t ON t.invoice = s.invoice ' // bill ka discount
      "WHERE s.status != 'returned' AND s.createdAt >= ? GROUP BY si.barcode",
      [from],
    );
    final byCode = {for (final v in await variants()) v.product.barcode: v};
    final out = <ClothSales>[
      for (final r in rows)
        if (byCode[r['barcode']] case final v?)
          ClothSales(v, ((r['q'] as num?) ?? 0).toDouble(), ((r['amt'] as num?) ?? 0).toDouble()),
    ];
    out.sort((a, b) => b.amount.compareTo(a.amount));
    return out;
  }

  Future<Set<String>> _allBarcodes() async {
    final db = await AppDatabase.instance.executor;
    final rows = await db.query('products', columns: ['barcode']);
    return {for (final r in rows) '${r['barcode']}'};
  }

  /// Is device ke barcode: `C` + device tag (4 akhsar) + 5 hindse ginti — jaise `C7F3A00012`.
  /// Har phone ka apna tag, is liye do phone ek hi waqt design banayein to bhi barcode nahi takrate.
  static String get _prefix => 'C${DeviceTag.current}';

  String _code(int n) => '$_prefix${n.toString().padLeft(5, '0')}';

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
