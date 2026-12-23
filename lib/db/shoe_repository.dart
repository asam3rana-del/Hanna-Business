import '../models/category_unit.dart';
import '../models/product.dart';
import '../models/sale.dart';
import '../models/shoe.dart';
import '../models/sized_kind.dart';
import '../services/session.dart';
import '../utils/exchange_rate.dart';
import '../utils/loc.dart';
import '../sync/device_tag.dart';
import 'app_database.dart';
import 'category_unit_repository.dart';
import 'product_repository.dart';
import 'sale_repository.dart';

/// Size exchange ka nateeja (purana size wapas + naya size nayi bill par).
class ShoeExchangeResult {
  const ShoeExchangeResult({
    required this.returnedTotal,
    required this.newInvoice,
    required this.newTotal,
    required this.onCredit,
  });

  /// Purane size ki wapsi ki qeemat (bill ke discount ke hisaab se).
  final double returnedTotal;

  /// Nayi bill.
  final String newInvoice;
  final double newTotal;

  /// Asal bill udhaar thi to nayi bill bhi usi customer ke khate (udhaar) par.
  final bool onCredit;

  /// Musbat = customer ne mazeed dena hai, manfi = customer ko wapas dena hai.
  double get difference => newTotal - returnedTotal;
}

/// Purana stock: jo size stock mein hai magar [ShoeRepository.oldStock] ke din se nahi bika.
class ShoeOldStock {
  const ShoeOldStock(this.variant, this.lastSold, this.lastBought);
  final ShoeVariant variant;

  /// Aakhri bikri (null = kabhi nahi bika).
  final DateTime? lastSold;

  /// Aakhri khareed (null = sirf opening stock).
  final DateTime? lastBought;
}

/// Ek article ka munafa (muddat mein): poori bikri aur us mein se Sale (purana stock / discount) wali alag.
class ShoeProfit {
  ShoeProfit(this.articleKey, this.title);
  final String articleKey;
  final String title;
  double pairs = 0, revenue = 0, cost = 0;
  double salePairs = 0, saleRevenue = 0, saleCost = 0;

  double get profit => revenue - cost;
  double get saleProfit => saleRevenue - saleCost;
  double get normalPairs => pairs - salePairs;
  double get normalProfit => profit - saleProfit;

  /// Munafa % (bikri par).
  double get margin => revenue <= 0 ? 0 : profit / revenue * 100;
}

/// Kis article / size ki kitni bikri (pairs) — "best sellers".
class ShoeSales {
  const ShoeSales(this.variant, this.pairs, this.amount);
  final ShoeVariant variant;
  final double pairs;
  final double amount;
}

/// Shoe articles: har size / color ek alag product (apna barcode, apna stock) — is liye Sale, Purchase,
/// Return, Stock, Sync aur Backup sab pehle jaise chalte hain. Article ki maloomat product ke `searchTag`
/// mein ([ShoeTag]) rehti hai, jo pehle se cloud sync aur backup mein jata hai — alag table / migration nahi.
class ShoeRepository {
  ShoeRepository._();
  static final ShoeRepository instance = ShoeRepository._();

  /// Saare shoe variants (jin products ka tag `shoe|` se shuru).
  Future<List<ShoeVariant>> variants() async {
    final db = await AppDatabase.instance.executor;
    final rows = await db.query('products', where: 'searchTag LIKE ?', whereArgs: ['${ShoeTag.prefix}%']);
    return [
      for (final r in rows)
        if (ShoeVariant.fromProduct(Product.fromMap(r)) case final v?) v,
    ];
  }

  Future<List<ShoeArticle>> articles() async => groupArticles(await variants());

  Future<ShoeArticle?> article(String key) async {
    for (final a in await articles()) {
      if (a.key == key) return a;
    }
    return null;
  }

  /// Is naam + brand ka article pehle se hai? Brand alag/khali likha ho magar is naam ka sirf ek hi
  /// article ho to wahi (warna dobara "New Article" se poora naya article — saare sizes duplicate — ban jata).
  Future<ShoeArticle?> existing(String article, String brand) async {
    final all = await articles();
    final key = shoeArticleKey(article, brand);
    for (final a in all) {
      if (a.key == key) return a;
    }
    final name = shoeArticleKey(article, '');
    final same = [for (final a in all) if (shoeArticleKey(a.article, '') == name) a];
    return same.length == 1 ? same.single : null;
  }

  /// Maujood article mein naye size / rang (sirf jo khane pehle nahi). [colors] khali = article ke saare rang.
  /// [only] diya ho to sirf wahi khane ('color|size') bante hain.
  Future<int> addCells(ShoeArticle a, {required List<String> sizes, List<String> colors = const [], Set<String>? only}) {
    final first = a.variants.first.product;
    return createArticle(
      ShoeArticleDraft(
        article: a.article,
        brand: a.brand,
        gender: a.gender,
        category: a.category,
        colors: colors.isEmpty ? a.colors : colors,
        sizes: sizes,
        cost: a.cost,
        salePrice: a.normalPrice,
        wholesalePrice: first.wholesalePrice,
        reorderLevel: first.reorderLevel,
      ),
      only: only,
    );
  }

  /// Naya article: har color x size ka product. [opening] = 'color|size' -> pairs (khali = 0).
  /// Wapas: kitne naye variants bane (jo pehle se maujood the wo chhor diye).
  /// [only] diya ho (khali na ho) to sirf wahi khane bante hain — maslan sirf jin sizes ki khareed hui.
  Future<int> createArticle(ShoeArticleDraft d, {Map<String, double> opening = const {}, Set<String>? only}) async {
    return AppDatabase.instance.atomic((_) async {
      final existing = {for (final v in await variants()) if (v.articleKey == d.key) shoeCellKey(v.color, v.size)};
      final allowed = (only == null || only.isEmpty) ? null : {for (final c in only) shoeCellKey(c.split('|').first, c.split('|').last)};
      final used = await _allBarcodes();
      var next = _nextSeq(used);
      var made = 0;
      for (final color in d.colors) {
        for (final size in d.sizes) {
          final cell = '$color|$size';
          final ck = shoeCellKey(color, size);
          if (existing.contains(ck) || (allowed != null && !allowed.contains(ck))) continue;
          existing.add(ck);
          late String code;
          do {
            code = _code(next++);
          } while (used.contains(code));
          used.add(code);
          final qty = opening[cell] ?? 0;
          final p = Product(
            barcode: code,
            name: shoeVariantName(d.article, color, size),
            category: d.category,
            cost: d.cost,
            salePrice: d.salePrice,
            wholesalePrice: d.wholesalePrice,
            stock: qty,
            openingStock: qty,
            reorderLevel: d.reorderLevel,
            unit: SizedKind.current.unit,
            searchTag: ShoeTag.build(
                article: d.article, color: color, size: size, gender: d.gender, brand: d.brand),
          );
          await ProductRepository.instance.upsert(p, isNew: true);
          made++;
        }
      }
      if (made > 0) await AppDatabase.instance.afterCommit('category', () => rememberCategory(d.category));
      return made;
    });
  }

  /// Nayi qism (Joggers, Sandal ...) categories list mein bhi — Items filter, Purchase aur agle article mein nazar aaye.
  Future<void> rememberCategory(String category) async {
    final c = category.trim();
    if (c.isEmpty) return;
    final have = await CategoryRepository.instance.listAll();
    if (have.any((x) => x.name.toLowerCase() == c.toLowerCase())) return;
    await CategoryRepository.instance.insert(Category(c));
  }

  /// Saari qismen: bani hui categories + articles par lagi hui (dohri nahi).
  Future<List<String>> categories() async {
    final out = <String>[];
    void add(String c) {
      final t = c.trim();
      if (t.isNotEmpty && !out.any((x) => x.toLowerCase() == t.toLowerCase())) out.add(t);
    }
    for (final c in await CategoryRepository.instance.listAll()) {
      add(c.name);
    }
    for (final a in await articles()) {
      add(a.category);
    }
    out.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return out;
  }

  /// Faltu khane: stock 0 aur kabhi kisi sale / khareed / wapsi mein nahi aaye (sirf "bane" the).
  /// Bika hua (khatam) size is mein nahi aata — us ki history hai aur dobara mangwana hota hai.
  Future<List<ShoeVariant>> unusedEmptySizes(ShoeArticle a) async {
    final db = await AppDatabase.instance.database;
    final out = <ShoeVariant>[];
    for (final v in a.variants) {
      if (v.product.stock.abs() > 1e-9) continue;
      final code = v.product.barcode;
      var used = false;
      for (final t in const ['sale_items', 'purchase_items', 'returns']) {
        final r = await db.rawQuery('SELECT 1 FROM $t WHERE barcode = ? LIMIT 1', [code]);
        if (r.isNotEmpty) {
          used = true;
          break;
        }
      }
      if (!used) out.add(v);
    }
    // Article ka kam az kam ek size rahe (warna article hi gayab ho jata).
    if (out.length == a.variants.length && out.isNotEmpty) out.removeAt(0);
    return out;
  }

  /// [unusedEmptySizes] hatao (Recycle Bin mein jate hain). Wapas: (hataye, sync baqi hone ki wajah se ruke).
  Future<(int, int)> removeUnusedEmptySizes(ShoeArticle a) async {
    if (!Session.isAdmin) throw StateError('Only Admin can remove sizes');
    var removed = 0, blocked = 0;
    for (final v in await unusedEmptySizes(a)) {
      try {
        await ProductRepository.instance.delete(v.product);
        removed++;
      } catch (_) {
        blocked++;
      }
    }
    return (removed, blocked);
  }

  /// Article ke saare sizes / colors ka rate ek saath (0 / null = na badlo).
  Future<int> updatePrices(ShoeArticle a, {double? cost, double? salePrice, double? wholesalePrice, double? reorderLevel}) async {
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

  /// Article ka naam / brand / gender / qism badlo (har size ka naam aur tag saath). Barcode, stock, rate wahi.
  /// Naya naam kisi doosre article se takraye to [StateError].
  Future<int> updateArticleInfo(ShoeArticle a,
      {required String article, String brand = '', String gender = '', String category = ''}) async {
    return AppDatabase.instance.atomic((_) async {
      final art = article.trim();
      if (art.isEmpty) throw ArgumentError('Article ka naam khali nahi ho sakta');
      final newKey = shoeArticleKey(art, brand);
      if (newKey != a.key && await this.article(newKey) != null) {
        throw StateError('"${brand.trim().isEmpty ? art : '${brand.trim()} $art'}" naam ka article pehle se hai');
      }
      var n = 0;
      for (final v in a.variants) {
        final cur = await ProductRepository.instance.find(v.product.barcode);
        if (cur == null) continue;
        await ProductRepository.instance.upsert(cur.copyWith(
          name: shoeVariantName(art, v.color, v.size),
          category: category.trim(),
          searchTag: v.retag(article: art, gender: gender, brand: brand),
        ));
        n++;
      }
      await AppDatabase.instance.afterCommit('category', () => rememberCategory(category));
      return n;
    });
  }

  /// Size badalna: purani bill ki ek line (ya us ka hissa) wapas, aur naya size nayi bill par.
  /// Sirf Admin (wapsi ka asool). Asal bill poori adaa thi to nayi bill bhi naqad; udhaar thi to
  /// nayi bill bhi usi customer ke khate par. Farq [ShoeExchangeResult.difference].
  /// Wapsi aur naya bill EK transaction: koi qadam na ho sake to dono wapas, purana bill jaisa tha waisa.
  Future<ShoeExchangeResult> exchange({
    required String invoice,
    required int saleItemId,
    required Product newItem,
    double qty = 1,
    double? newPrice,
  }) async {
    return AppDatabase.instance.atomic((_) async {
      if (!Session.isAdmin) throw StateError('Size exchange sirf Admin kar sakta hai');
      if (!qty.isFinite || qty <= 0) throw ArgumentError('Miqdaar darust nahi');
      final db = await AppDatabase.instance.executor;
      final saleRows = await db.query('sales', where: 'invoice=?', whereArgs: [invoice], limit: 1);
      if (saleRows.isEmpty) throw ArgumentError('Ye bill nahi mili');
      final sale = Sale.fromMap(saleRows.first);
      if (sale.status == 'returned') throw ArgumentError('Ye bill pehle hi wapas ho chuki hai');
      final itemRows = await db.query('sale_items', where: 'id=? AND invoice=?', whereArgs: [saleItemId, invoice], limit: 1);
      if (itemRows.isEmpty) throw ArgumentError('Bill mein ye item nahi mila');
      final old = SaleItem.fromMap(itemRows.first);
      final back = qty > old.qty ? old.qty : qty;
      var customerName = '';
      if (sale.customerId != null) {
        final c = await db.query('customers', columns: ['name'], where: 'id=?', whereArgs: [sale.customerId], limit: 1);
        if (c.isNotEmpty) customerName = (c.first['name'] as String?) ?? '';
      }
      final onCredit = sale.customerId != null && customerName.isNotEmpty && sale.paid < sale.total - 0.5;
      final oldProduct = await ProductRepository.instance.find(old.barcode);
      final was = oldProduct == null ? null : ShoeVariant.fromProduct(oldProduct), now = ShoeVariant.fromProduct(newItem);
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
      return ShoeExchangeResult(returnedTotal: ret.returnedTotal, newInvoice: inv, newTotal: newTotal, onCredit: onCredit);
    });
  }

  /// Taaza bills jin mein koi juta bika (exchange ke liye), naya pehle. [query] = invoice ka hissa.
  Future<List<Sale>> recentShoeSales({int limit = 40, String query = ''}) async {
    final db = await AppDatabase.instance.database;
    final q = query.trim();
    final rows = await db.rawQuery(
      'SELECT s.* FROM sales s WHERE s.status != \'returned\' '
      "AND EXISTS (SELECT 1 FROM sale_items si WHERE si.invoice = s.invoice AND si.barcode LIKE '$_letter%') "
      '${q.isEmpty ? '' : 'AND s.invoice LIKE ? '}'
      'ORDER BY s.createdAt DESC LIMIT ?',
      [if (q.isNotEmpty) '%$q%', limit],
    );
    return rows.map(Sale.fromMap).toList();
  }

  /// Purane stock par **Sale**: har size ka rate [percent] % kam (ya seedha [price]). Asal rate tag mein yaad
  /// rehta hai (pehle se Sale ho to asal wahi rehta hai). Wapas: kitne sizes.
  Future<int> startSale(ShoeArticle a, {double percent = 0, double price = 0}) async {
    return AppDatabase.instance.atomic((_) async {
      if (percent <= 0 && price <= 0) throw ArgumentError('Discount % ya Sale rate likhein');
      if (percent >= 100) throw ArgumentError('Discount 100% se kam ho');
      var n = 0;
      for (final v in a.variants) {
        final cur = await ProductRepository.instance.find(v.product.barcode);
        if (cur == null) continue;
        final cv = ShoeVariant.fromProduct(cur) ?? v;
        final regular = cv.normalPrice;
        if (regular <= 0) continue;
        final newPrice = price > 0 ? price : (regular * (100 - percent) / 100).roundToDouble();
        await ProductRepository.instance.upsert(cur.copyWith(
          salePrice: newPrice,
          searchTag: ShoeTag.build(
              article: cv.article, color: cv.color, size: cv.size, gender: cv.gender, brand: cv.brand, regularPrice: regular),
        ));
        n++;
      }
      return n;
    });
  }

  /// Sale khatam: asal rate wapas.
  Future<int> endSale(ShoeArticle a) async {
    return AppDatabase.instance.atomic((_) async {
      var n = 0;
      for (final v in a.variants) {
        final cur = await ProductRepository.instance.find(v.product.barcode);
        if (cur == null) continue;
        final cv = ShoeVariant.fromProduct(cur);
        if (cv == null || !cv.onSale) continue;
        await ProductRepository.instance.upsert(cur.copyWith(
          salePrice: cv.regularPrice,
          searchTag: ShoeTag.build(article: cv.article, color: cv.color, size: cv.size, gender: cv.gender, brand: cv.brand),
        ));
        n++;
      }
      return n;
    });
  }

  /// Purana stock: stock mein hai magar pichhle [days] din mein nahi bika (kabhi nahi bika wale bhi).
  Future<List<ShoeOldStock>> oldStock({int days = 90, DateTime? now}) async {
    final db = await AppDatabase.instance.database;
    final cutoff = (now ?? DateTime.now()).subtract(Duration(days: days));
    final sold = {
      for (final r in await db.rawQuery(
          "SELECT si.barcode AS b, MAX(s.createdAt) AS t FROM sale_items si JOIN sales s ON s.invoice = si.invoice "
          "WHERE s.status != 'returned' AND si.barcode LIKE '$_letter%' GROUP BY si.barcode"))
        '${r['b']}': (r['t'] as num?)?.toInt() ?? 0,
    };
    final bought = {
      for (final r in await db.rawQuery(
          "SELECT pi.barcode AS b, MAX(p.createdAt) AS t FROM purchase_items pi JOIN purchases p ON p.billNo = pi.billNo "
          "WHERE p.status != 'deleted' AND pi.barcode LIKE '$_letter%' GROUP BY pi.barcode"))
        '${r['b']}': (r['t'] as num?)?.toInt() ?? 0,
    };
    DateTime? at(int? ms) => (ms == null || ms <= 0) ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    final out = <ShoeOldStock>[];
    for (final v in await variants()) {
      if (v.stock <= 0) continue;
      final ls = at(sold[v.product.barcode]);
      if (ls != null && ls.isAfter(cutoff)) continue;
      final lb = at(bought[v.product.barcode]);
      // Haal hi mein aaya maal (kabhi nahi bika magar naya khareeda) purana nahi.
      if (ls == null && lb != null && lb.isAfter(cutoff)) continue;
      out.add(ShoeOldStock(v, ls, lb));
    }
    return out;
  }

  /// Munafa [from]..[to] (wapas hui bills ke baghair). Bill ka discount lines mein baant kar asal bikri.
  /// "Sale" wali bikri = jo joota asal rate se kam par bika (purane stock ki Sale ya bill par discount).
  Future<List<ShoeProfit>> profit({required DateTime from, required DateTime to}) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
      'SELECT si.barcode AS b, si.qty AS q, si.unitPrice AS up, si.cost AS c, si.amount AS a, s.invoice AS inv, s.total AS tot '
      'FROM sale_items si JOIN sales s ON s.invoice = si.invoice '
      "WHERE s.status != 'returned' AND s.createdAt >= ? AND s.createdAt < ?",
      [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
    );
    // Bill ka discount: bill ki lines ka jor vs bill ka total.
    final lineSum = <String, double>{};
    final billTotal = <String, double>{};
    for (final r in rows) {
      final inv = '${r['inv']}';
      lineSum[inv] = (lineSum[inv] ?? 0) + ((r['a'] as num?) ?? 0).toDouble();
      billTotal[inv] = ((r['tot'] as num?) ?? 0).toDouble();
    }
    final byCode = {for (final v in await variants()) v.product.barcode: v};
    final live = await _allBarcodes();
    final out = <String, ShoeProfit>{};
    for (final r in rows) {
      final code = '${r['b']}';
      final v = byCode[code];
      // Article delete ho chuka: uski bikri / munafa phir bhi ginti mein (warna Reports se kam dikhta).
      final gone = v == null && !live.contains(code) && RegExp('^S[0-9A-Z]{4}[0-9]{5}\$').hasMatch(code);
      if (v == null && !gone) continue;
      final inv = '${r['inv']}';
      final ls = lineSum[inv] ?? 0;
      final scale = ls > 0.009 ? (billTotal[inv] ?? ls) / ls : 1.0;
      final qty = ((r['q'] as num?) ?? 0).toDouble();
      final revenue = ((r['a'] as num?) ?? 0).toDouble() * scale;
      final cost = ((r['c'] as num?) ?? 0).toDouble();
      final perPair = qty > 0 ? revenue / qty : 0.0;
      final p = v == null
          ? out.putIfAbsent('', () => ShoeProfit('', Loc.t('Deleted articles', 'ڈیلیٹ شدہ آرٹیکل')))
          : out.putIfAbsent(v.articleKey, () => ShoeProfit(v.articleKey, v.brand.isEmpty ? v.article : '${v.brand} ${v.article}'));
      p.pairs += qty;
      p.revenue += revenue;
      p.cost += cost;
      if (v != null && v.normalPrice > 0 && perPair < v.normalPrice - 0.5) {
        p.salePairs += qty;
        p.saleRevenue += revenue;
        p.saleCost += cost;
      }
    }
    final list = out.values.toList()..sort((a, b) => b.profit.compareTo(a.profit));
    return list;
  }

  /// Pichhle [days] din mein har size ki bikri (wapas hui bills ke baghair), zyada bikne wale pehle.
  Future<List<ShoeSales>> sales({int days = 30, DateTime? now}) async {
    final db = await AppDatabase.instance.database;
    final t = now ?? DateTime.now();
    final from = DateTime(t.year, t.month, t.day).subtract(Duration(days: days - 1)).millisecondsSinceEpoch;
    final rows = await db.rawQuery(
      'SELECT si.barcode AS barcode, SUM(si.qty) AS q, SUM(si.amount * CASE WHEN t.a > 0.009 THEN s.total / t.a ELSE 1 END) AS amt FROM sale_items si '
      'JOIN sales s ON s.invoice = si.invoice '
      'JOIN (SELECT invoice, SUM(amount) AS a FROM sale_items GROUP BY invoice) t ON t.invoice = s.invoice ' // bill ka discount
      "WHERE s.status != 'returned' AND s.createdAt >= ? AND si.barcode LIKE '$_letter%' GROUP BY si.barcode",
      [from],
    );
    final byCode = {for (final v in await variants()) v.product.barcode: v};
    final out = <ShoeSales>[
      for (final r in rows)
        if (byCode[r['barcode']] case final v?)
          ShoeSales(v, ((r['q'] as num?) ?? 0).toDouble(), ((r['amt'] as num?) ?? 0).toDouble()),
    ];
    out.sort((a, b) => b.pairs.compareTo(a.pairs));
    return out;
  }

  Future<Set<String>> _allBarcodes() async {
    final db = await AppDatabase.instance.executor;
    final rows = await db.query('products', columns: ['barcode']);
    return {for (final r in rows) '${r['barcode']}'};
  }

  /// Is device ke barcode: `S` + device tag (4 akhsar) + 5 hindse ginti — jaise `S7F3A00012`.
  /// Har phone ka apna tag, is liye do phone ek hi waqt article banayein to bhi barcode nahi takrate.
  static String get _prefix => '$_letter${DeviceTag.current}';
  static String get _letter => SizedKind.current.letter;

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
