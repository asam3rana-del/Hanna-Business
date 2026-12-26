import 'package:sqflite/sqflite.dart';

import '../models/agency.dart';
import '../models/misc_entities.dart';
import '../models/due_followup.dart';
import '../models/party.dart';
import '../models/product.dart';
import '../services/session.dart';
import '../sync/device_tag.dart';
import '../sync/sync_queue_helper.dart';
import '../utils/rate_mode.dart';
import '../utils/stock_policy.dart';
import 'ag_lots_repository.dart';
import 'app_database.dart';
import 'cash_repository.dart';
import 'due_followup_repository.dart';
import 'due_reminders_repository.dart';
import 'expense_repository.dart';
import 'money_categories.dart';
import 'party_repository.dart';
import 'payment_repository.dart';
import 'product_repository.dart';
import 'sale_repository.dart';
import 'stock_adjustment_repository.dart';
import 'unit_cost.dart';

/// Dukaan + us ka route + abhi ka baqaya.
class BtShopRow {
  const BtShopRow(this.customer, this.key, this.shop, this.due);
  final Customer customer;
  final String key;
  final BtShop shop;

  /// Musbat = dukaandar ne dena hai.
  final double due;
  String get name => customer.name;
}

/// Aaj dukaan par kya hua.
enum BtVisit { none, order, bill }

/// Naye items ka form: ek company, kai flavour, kai size (har flavour x size ek item).
class BtSizeDraft {
  const BtSizeDraft({required this.size, required this.perPack, this.cost = 0, this.rate = 0, this.wholesale = 0, this.opening = 0});
  final String size;
  final double perPack;

  /// Fi pack.
  final double cost, rate, wholesale, opening;
}

/// Report ki ek line (salesman / route / item).
class BtTally {
  BtTally(this.name);
  final String name;
  double packs = 0, freePacks = 0, sale = 0, cost = 0, credit = 0;
  final Set<String> bills = {};
}

class BtReport {
  const BtReport(this.total, this.bySalesman, this.byRoute, this.byItem, this.bySize);
  final BtTally total;
  final List<BtTally> bySalesman, byRoute, byItem, bySize;
}

/// Collection ka khana (qist wale software jaisa).
enum BtWhen { late, today, coming, noDate }

/// Ek dukan se kab kitna lena hai. [promise] = dukandar ka diya hua naya din (us din tak late mein nahi ginti).
class BtCollect {
  BtCollect(this.shop, this.amount, {this.lateDays = 0, this.nextDate = 0, this.promise = 0, this.broken = false});
  final BtShopRow shop;
  final Map<BtWhen, double> amount;

  /// Sab se purana late bill kitne din late.
  final int lateDays;

  /// Aane wali sab se qareeb tareekh.
  final int nextDate;
  final int promise;

  /// Pichla wada guzar gaya, paisa nahi aaya.
  final bool broken;
  double of(BtWhen w) => amount[w] ?? 0;
  double get now => of(BtWhen.late) + of(BtWhen.today);
}

/// Daily Report: ek dukan ka us din ka lena dena. [cash] = usi waqt mila, [got] = khate ki wasooli.
class BtDayShop {
  BtDayShop(this.name);
  final String name;
  double sale = 0, cash = 0, got = 0;
  int bills = 0;
  double get credit => sale - cash > 0.009 ? sale - cash : 0;
}

/// Ek din ka poora kaam (malik ke liye).
class BtDayReport {
  const BtDayReport({required this.report, required this.shops, required this.walkIn, required this.bills, required this.cashIn, required this.cashOut,
      required this.bankIn, required this.bankOut, required this.saleGot, required this.khataGot, required this.otherIn, required this.expenses,
      required this.company, required this.returned, required this.otherOut, required this.bought, required this.vans, required this.booked,
      required this.pending, required this.late, required this.low});
  final BtReport report;

  /// Zyada sale wali pehle. [walkIn] = bina naam ki naqad sale.
  final List<BtDayShop> shops;
  final BtDayShop walkIn;
  final int bills;

  /// Us din cash book mein asal aana jana.
  final double cashIn, cashOut, bankIn, bankOut;

  /// Aane ke hisse: sale ke waqt, khate ki wasooli, baqi.
  final double saleGot, khataGot, otherIn;

  /// Jane ke hisse: kharcha (category wise), company ko, wapsi, baqi.
  final Map<String, double> expenses;
  final double company, returned, otherOut;

  /// Company se us din kitne ka maal aaya.
  final double bought;
  final List<BtLoadView> vans;
  final int booked, pending, late;
  final List<BtItem> low;

  Iterable<BtDayShop> get _all => [...shops, walkIn];
  double get sale => _all.fold(0.0, (a, s) => a + s.sale);
  double get credit => _all.fold(0.0, (a, s) => a + s.credit);
  double get spent => expenses.values.fold(0.0, (a, x) => a + x);
  int get shopCount => shops.where((s) => s.bills > 0).length;
  double get margin => report.total.sale - report.total.cost;
  bool get empty => bills == 0 && cashIn == 0 && cashOut == 0 && bankIn == 0 && bankOut == 0 && bought == 0 && vans.isEmpty && booked == 0;
}

/// Agency ka data layer. Bill, khata, cash aur stock wahi purane raaste (SaleRepository waghera) se jate hain;
/// yahan sirf un ke saath route / gaari / scheme ki maloomat jurti hai — ek hi transaction mein.
class AgencyRepository {
  AgencyRepository._();
  static final AgencyRepository instance = AgencyRepository._();

  static const _p = SyncQueueHelper.btKeyPrefix;
  static const _route = '${_p}route:', _shop = '${_p}shop:', _scheme = '${_p}scheme:', _order = '${_p}order:';
  static const _bill = '${_p}bill:', _load = '${_p}load:', _due = '${_p}due:', _trip = '${_p}trip:';
  static const _chiller = '${_p}chiller:', _claim = '${_p}claim:', _man = '${_p}man:', _limits = '${_p}limits:main';

  static const shortCategory = 'Salesman Short';
  static const claimCategory = 'Company Claim';
  static const tripCategories = ['Diesel / Petrol', 'Khana / Chai', 'Mazdoori', 'Gaari ka kaam', 'Toll / Challan'];

  static int _last = 0;
  static String newId() {
    var t = DateTime.now().millisecondsSinceEpoch;
    if (t <= _last) t = _last + 1;
    _last = t;
    return '${DeviceTag.current}-$t';
  }

  static int get _now => DateTime.now().millisecondsSinceEpoch;
  static int dayStart([DateTime? d]) {
    final t = d ?? DateTime.now();
    return DateTime(t.year, t.month, t.day).millisecondsSinceEpoch;
  }

  static String me() => Session.displayName.trim().isNotEmpty ? Session.displayName.trim() : (Session.username ?? '');
  static bool same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

  void _office() {
    if (!Session.isAdminOrManager) throw StateError('Ye kaam sirf Admin ya Manager kar sakta hai');
  }

  static Future<void> _put(String key, String value) => AppDatabase.instance.atomic((txn) async {
        await txn.insert('app_settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
        await SyncQueueHelper.enqueueAppSetting(txn, key, value);
      });

  static Future<T?> _one<T>(String key, T? Function(String) decode) async {
    final db = await AppDatabase.instance.executor;
    final r = await db.query('app_settings', where: 'key = ?', whereArgs: [key], limit: 1);
    return r.isEmpty ? null : decode((r.first['value'] as String?) ?? '');
  }

  /// `key LIKE 'x%'` index istemal nahi karta; range karti hai (bill ki rows hazaron hoti hain).
  static Future<List<T>> _all<T>(String prefix, T? Function(String) decode) async {
    final db = await AppDatabase.instance.executor;
    final end = '${prefix.substring(0, prefix.length - 1)};'; // ':' ke baad wala harf
    final rows = await db.query('app_settings', where: 'key >= ? AND key < ?', whereArgs: [prefix, end]);
    return [
      for (final r in rows)
        if (decode((r['value'] as String?) ?? '') case final v?) v,
    ];
  }

  // ------------------------------------------------------------------ maal

  Future<List<BtItem>> items() async {
    final db = await AppDatabase.instance.executor;
    final rows = await db.query('products');
    return [
      for (final r in rows)
        if (BtItem.of(Product.fromMap(r)) case final i?) i,
    ]..sort(compareBtItems);
  }

  Future<Map<String, BtItem>> itemMap() async => {for (final i in await items()) i.code: i};

  static String itemName(String brand, String flavour, String size) => [
        brand.trim(),
        if (flavour.trim().isNotEmpty && !same(flavour, brand)) flavour.trim(),
        size.trim(),
      ].where((x) => x.isNotEmpty).join(' ');

  /// Har flavour x size ek alag item. Jo pehle se hai wo nahi chherta. Wapas: kitne naye bane.
  Future<int> createItems({required String brand, required List<String> flavours, required List<BtSizeDraft> sizes}) =>
      AppDatabase.instance.atomic((_) async {
        if (!Session.isAdmin) throw StateError('Ye kaam sirf Admin kar sakta hai');
        if (brand.trim().isEmpty) throw ArgumentError('Company / brand ka naam likhein');
        if (sizes.isEmpty) throw ArgumentError('Kam az kam ek size likhein');
        for (final s in sizes) {
          if (s.size.trim().isEmpty) throw ArgumentError('Size likhein (maslan 1.5 L)');
          if (!s.perPack.isFinite || s.perPack < 1 || s.perPack != s.perPack.roundToDouble()) {
            throw ArgumentError('"${s.size}": ek pack mein kitni bottle hain?');
          }
          for (final v in [s.cost, s.rate, s.wholesale, s.opening]) {
            if (!v.isFinite || v < 0) throw ArgumentError('"${s.size}": rate theek likhein');
          }
        }
        final db = await AppDatabase.instance.executor;
        final all = await db.query('products', columns: ['barcode', 'name']);
        final codes = {for (final r in all) '${r['barcode']}'};
        final names = {for (final r in all) '${r['name']}'.trim().toLowerCase()};
        final prefix = 'B${DeviceTag.current}';
        var next = 1;
        var made = 0;
        for (final f in flavours.isEmpty ? const [''] : flavours) {
          for (final s in sizes) {
            final name = itemName(brand, f, s.size);
            if (!names.add(name.toLowerCase())) continue;
            late String code;
            do {
              code = '$prefix${(next++).toString().padLeft(5, '0')}';
            } while (!codes.add(code));
            final single = s.perPack <= 1;
            await ProductRepository.instance.upsert(
                Product(
                  barcode: code,
                  name: name,
                  category: s.size.trim(),
                  company: brand.trim(),
                  cost: s.cost,
                  salePrice: s.rate,
                  wholesalePrice: s.wholesale > 0 ? s.wholesale : s.rate,
                  unit: single ? btBottle : btPack,
                  secondaryUnit: single ? '' : btBottle,
                  secondaryUnitQty: single ? 0 : s.perPack,
                  stock: s.opening * s.perPack,
                  openingStock: s.opening * s.perPack,
                  reorderLevel: 5 * s.perPack,
                  defaultUnitIndex: 0,
                  quickSaleDefaultUnitIndex: 0,
                  searchTag: BtTag.build(brand: brand, flavour: f, size: s.size),
                ),
                isNew: true);
            made++;
          }
        }
        return made;
      });

  // ------------------------------------------------------------------ route / dukaan

  Future<List<BtRoute>> routes({bool withDeleted = false}) async =>
      (await _all(_route, BtRoute.decode)).where((r) => withDeleted || !r.deleted).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  Future<BtRoute> saveRoute({String? id, required String name, List<int> days = const [], String salesman = ''}) async {
    _office();
    if (name.trim().isEmpty) throw ArgumentError('Route ka naam likhein');
    if ((await routes()).any((r) => r.id != id && same(r.name, name))) throw StateError('"${name.trim()}" route pehle se hai');
    final r = BtRoute(id: id ?? newId(), name: name.trim(), days: [...days]..sort(), salesman: salesman.trim());
    await _put('$_route${r.id}', r.encode());
    return r;
  }

  Future<void> deleteRoute(BtRoute r) async {
    _office();
    if ((await loads(openOnly: true)).any((l) => l.routeId == r.id)) {
      throw StateError('Is route ki gaari abhi bahar hai — pehle us ka hisaab band karein');
    }
    await _put('$_route${r.id}', BtRoute(id: r.id, name: r.name, days: r.days, salesman: r.salesman, deleted: true).encode());
  }

  Future<List<BtShopRow>> shops({String? routeId}) async {
    final db = await AppDatabase.instance.executor;
    final info = await _all(_shop, BtShop.decode);
    final byKey = {for (final s in info) s.key: s};
    final byName = {for (final s in info) if (s.name.isNotEmpty) s.name.trim().toLowerCase(): s};
    final live = {for (final r in await routes()) r.id};
    final balances = await PartyRepository.instance.liveCustomerBalances();
    final out = <BtShopRow>[];
    for (final r in await db.query('customers', orderBy: 'name COLLATE NOCASE ASC')) {
      final c = Customer.fromMap(r);
      final key = SyncQueueHelper.customerEntityId(r);
      var s = byKey[key] ?? byName[c.name.trim().toLowerCase()] ?? BtShop(key: key, name: c.name);
      if (s.routeId.isNotEmpty && !live.contains(s.routeId)) s = BtShop(key: key, name: c.name, area: s.area);
      if (routeId != null && s.routeId != routeId) continue;
      out.add(BtShopRow(c, key, s,
          partyClosing(opening: c.openingBalance, running: balances[c.id] ?? 0, stuck: c.stuckBalance)));
    }
    if (routeId != null) out.sort((a, b) => a.shop.seq.compareTo(b.shop.seq));
    return out;
  }

  Future<void> setShop(BtShopRow r, {String? routeId, String? area, int? seq}) => _put(
      '$_shop${r.key}',
      BtShop(key: r.key, name: r.name, routeId: routeId ?? r.shop.routeId, area: area ?? r.shop.area, seq: seq ?? r.shop.seq)
          .encode());

  /// Route par dukaanon ki tarteeb (jis tarteeb se gaari jati hai).
  Future<void> reorder(List<BtShopRow> rows) => AppDatabase.instance.atomic((_) async {
        for (final (i, r) in rows.indexed) {
          if (r.shop.seq != i + 1) await setShop(r, seq: i + 1);
        }
      });

  Future<BtShopRow> addShop({required String name, String phone = '', String area = '', String routeId = '', double opening = 0,
      double limit = 0}) async {
    // Udhaar ki limit aur purana baqaya dafter ka kaam hai.
    if (!Session.isAdminOrManager && (opening != 0 || limit != 0)) throw StateError('Baqaya aur limit sirf Admin / Manager likh sakta hai');
    if (!opening.isFinite || !limit.isFinite || limit < 0) throw ArgumentError('Raqam theek likhein');
    final r = await PartyRepository.instance.addCustomer(name: name, phone: phone, creditLimit: limit, openingBalance: opening);
    if (r == SavePartyResult.nameRequired) throw ArgumentError('Dukaan ka naam likhein');
    if (r == SavePartyResult.duplicateName) throw StateError('"${name.trim()}" naam ki dukaan pehle se hai');
    final row = (await shops()).firstWhere((s) => same(s.name, name));
    final seq = routeId.isEmpty ? 0 : (await shops(routeId: routeId)).length + 1;
    await setShop(row, routeId: routeId, area: area.trim(), seq: seq);
    return (await shops()).firstWhere((s) => same(s.name, name));
  }

  /// Aaj kis dukaan ka bill / order hua.
  Future<Map<String, BtVisit>> visitsToday() async {
    final from = dayStart();
    final out = <String, BtVisit>{};
    for (final o in await _all(_order, BtOrder.decode)) {
      if (!o.cancelled && o.at >= from) out[o.shopKey] = BtVisit.order;
    }
    for (final b in await bills(from: from)) {
      out[b.link.shopKey] = BtVisit.bill;
    }
    return out;
  }

  // ------------------------------------------------------------------ scheme

  Future<List<BtScheme>> schemes() async => (await _all(_scheme, BtScheme.decode)).where((s) => !s.deleted).toList()
    ..sort((a, b) => a.active == b.active ? a.name.toLowerCase().compareTo(b.name.toLowerCase()) : (a.active ? -1 : 1));

  Future<void> saveScheme(BtScheme s) async {
    _office();
    if (!s.deleted) {
      bool whole(double v) => v.isFinite && v >= 1 && v == v.roundToDouble();
      if (!whole(s.buy)) throw ArgumentError('Kitne pack par scheme hai?');
      if (!whole(s.free)) throw ArgumentError('Kitna muft hai?');
      if (s.from > 0 && s.to > 0 && s.to < s.from) throw ArgumentError('Aakhri tareekh shuru ki tareekh se pehle hai');
    }
    await _put('$_scheme${s.id}', s.encode());
  }

  // ------------------------------------------------------------------ order

  Future<List<BtOrder>> orders({bool openOnly = true}) async =>
      (await _all(_order, BtOrder.decode)).where((o) => openOnly ? o.open : !o.cancelled).toList()
        ..sort((a, b) => openOnly ? a.day.compareTo(b.day) : b.at.compareTo(a.at));

  Future<BtOrder?> order(String id) => _one('$_order$id', BtOrder.decode);

  Future<BtOrder> saveOrder({
    String? id,
    required String shop,
    String shopKey = '',
    String routeId = '',
    required List<BtLine> lines,
    double discount = 0,
    int day = 0,
    String note = '',
  }) =>
      AppDatabase.instance.atomic((_) async {
        if (shop.trim().isEmpty) throw ArgumentError('Pehle dukaan chunein');
        if (lines.isEmpty) throw ArgumentError('Kam az kam ek item likhein');
        final old = id == null ? null : await order(id);
        if (old != null && !old.open) throw StateError('Is order ka bill ban chuka hai ya ye cancel ho chuka hai');
        await _checkPrice(await AppDatabase.instance.executor, shop, lines, discount, await itemMap(), old);
        final o = BtOrder(
          id: id ?? newId(), at: old?.at ?? _now, by: old?.by ?? me(), shop: shop.trim(), shopKey: shopKey, routeId: routeId,
          lines: lines, discount: discount, day: day == 0 ? dayStart() : day, note: note.trim(),
        );
        await _put('$_order${o.id}', o.encode());
        return o;
      });

  Future<void> cancelOrder(BtOrder o) => AppDatabase.instance.atomic((_) async {
        final now = await order(o.id);
        if (now == null || !now.open) throw StateError('Is order ka bill ban chuka hai');
        await _put('$_order${o.id}', now.copyWith(cancelled: true).encode());
      });

  /// In orders ke liye kul kitna maal chahiye (muft samet) — gaari load karne ki list.
  Future<Map<String, double>> needFor(Iterable<BtOrder> list) async {
    final map = await itemMap();
    final sch = await schemes();
    final out = <String, double>{};
    void add(String c, double q) => out[c] = (out[c] ?? 0) + q;
    for (final o in list) {
      final cart = {for (final l in o.lines) if (map.containsKey(l.code)) l.code: l.qty};
      cart.forEach(add);
      for (final f in btFreeFor(cart, map, sch, DateTime.now())) {
        add(f.item.code, f.qty);
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ bill

  static List<SaleLine> saleLines(List<BtLine> lines, List<BtFree> free, Map<String, BtItem> items) {
    SaleLine make(BtItem i, double qty, String unit, double rate, {bool muft = false}) {
      final p = i.product;
      final small = p.toSmallestUnits(qty, unit);
      return SaleLine(
        itemName: muft ? '${p.name} (Free)' : p.name,
        barcode: p.barcode,
        qty: qty,
        unit: unit,
        unitPrice: rate,
        cost: costPerSmallestOf(p.cost, p.smallestUnitFactor()) * small,
        amount: qty * rate,
        mainUnit: p.unit,
        secondaryUnit: p.secondaryUnit,
        secondaryUnitQty: p.secondaryUnitQty,
        tertiaryUnit: p.tertiaryUnit,
        tertiaryUnitQty: p.tertiaryUnitQty,
      );
    }

    final out = <SaleLine>[];
    void add(BtItem i, double smallest, double packRate, {bool muft = false}) {
      final (packs, loose) = btSplit(smallest, i.perPack);
      if (packs > 0) out.add(make(i, packs.toDouble(), i.product.unit, packRate, muft: muft));
      if (loose > 0) out.add(make(i, loose, i.product.smallestUnitName(), packRate / i.perPack, muft: muft));
    }

    for (final l in lines) {
      final i = items[l.code];
      if (i == null) throw StateError('"${l.name}" ab list mein nahi hai');
      add(i, l.qty, l.rate);
    }
    for (final f in free) {
      add(f.item, f.qty, 0, muft: true);
    }
    return out;
  }

  /// Bill + stock + khata + cash + route / gaari ka taalluq + order band: sab ek transaction.
  Future<String> saveBill({
    required String shop,
    String shopKey = '',
    String routeId = '',
    String loadId = '',
    String orderId = '',
    required List<BtLine> lines,
    required List<BtFree> free,
    double discount = 0,
    double paid = 0,
    String method = 'Cash',
    String saleType = 'retail',
    int? dueDateMillis,
    bool overrideCreditLimit = false,
  }) async {
    if (lines.isEmpty) throw ArgumentError('Kam az kam ek item likhein');
    final need = <String, double>{};
    for (final l in lines) {
      need[l.code] = (need[l.code] ?? 0) + l.qty;
    }
    for (final f in free) {
      need[f.item.code] = (need[f.item.code] ?? 0) + f.qty;
    }
    final bad = await AgLotsRepository.instance.expiredBlock(need);
    if (bad != null) {
      throw StateError(bad.usable > 0
          ? '"${bad.product.name}" mein sirf ${btQty(bad.usable, bad.product.smallestUnitFactor())} bik sakta hai, baqi expire hai'
          : '"${bad.product.name}" expire ho chuka hai — nahi bik sakta');
    }
    return AppDatabase.instance.atomic((txn) async {
      final o = orderId.isEmpty ? null : await order(orderId);
      if (orderId.isNotEmpty && (o == null || !o.open)) throw StateError('Is order ka bill pehle ban chuka hai');
      if (overrideCreditLimit && !Session.isAdminOrManager) throw StateError('Is dukan ki udhaar limit se upar sirf Admin / Manager de sakta hai');
      var by = me();
      BtLoad? van;
      if (loadId.isNotEmpty) {
        final l = await load(loadId);
        if (l == null || l.closed || l.deleted) throw StateError('Is gaari ka hisaab band ho chuka hai — doosri gaari chunein');
        by = l.salesman;
        van = l;
      }
      final map = await itemMap(); // cost aaj ki
      await _checkBill(txn, shop: shop, lines: lines, free: free, discount: discount, paid: paid, map: map, need: need, van: van, order: o);
      final invoice = await SaleRepository.instance.saveSale(
        lines: saleLines(lines, free, map),
        customerName: shop.trim(),
        discountInput: discount,
        paidInput: paid,
        saleType: saleType,
        saleDateMillis: _now,
        paymentMethod: method,
        overrideCreditLimit: overrideCreditLimit,
        dueDateMillis: dueDateMillis ?? 0,
        limitsChecked: true,
      );
      var key = shopKey;
      if (key.isEmpty && shop.trim().isNotEmpty) {
        final c = await txn.query('customers', where: 'LOWER(name) = ?', whereArgs: [shop.trim().toLowerCase()], limit: 1);
        if (c.isNotEmpty) key = SyncQueueHelper.customerEntityId(c.first);
      }
      await _put(
          '$_bill$invoice',
          BtBillLink(routeId: routeId, loadId: loadId, by: by, shopKey: key, orderId: orderId,
              claim: {for (final f in free) if (f.claim > 0) f.item.code: f.claim}).encode());
      if (o != null) await _put('$_order${o.id}', o.copyWith(invoice: invoice).encode());
      return invoice;
    });
  }

  Future<BtBillLink?> linkOf(String invoice) => _one('$_bill$invoice', BtBillLink.decode);

  /// Bill par chhapne wali lines: route aur salesman.
  Future<List<String>> billNotes(String invoice) async {
    final l = await linkOf(invoice);
    if (l == null) return const [];
    final r = l.routeId.isEmpty ? null : await _one('$_route${l.routeId}', BtRoute.decode);
    return [if (r != null) 'Route: ${r.name}', if (l.by.isNotEmpty && !(await _officeNames()).contains(l.by.trim().toLowerCase())) 'Salesman: ${l.by}'];
  }

  Future<List<BtBillRow>> bills({int from = 0, int? to, String? loadId, bool fromOrders = false}) async {
    final db = await AppDatabase.instance.executor;
    final rows = await db.rawQuery(
      'SELECT s.invoice, s.total, s.paid, s.createdAt, c.name AS cname, a.value AS link FROM sales s '
      "JOIN app_settings a ON a.key = '$_bill' || s.invoice LEFT JOIN customers c ON c.id = s.customerId "
      "WHERE s.status != 'returned' AND s.createdAt >= ? AND s.createdAt < ? ${loadId == null ? '' : 'AND a.value LIKE ? '}"
      "${fromOrders ? 'AND a.value LIKE \'%\"order\":\"%\' ' : ''}"
      'ORDER BY s.createdAt DESC, s.invoice DESC',
      [from, to ?? 1 << 52, if (loadId != null) '%"load":"$loadId"%'],
    );
    return [
      for (final r in rows)
        if (BtBillLink.decode((r['link'] as String?) ?? '') case final l?)
          BtBillRow('${r['invoice']}', (r['cname'] as String?) ?? '', _n(r['total']), _n(r['paid']), _n(r['createdAt']).toInt(), l),
    ];
  }

  /// Order jin ke ek se zyada bill hain: do phone net ke baghair ek doosre ko nahi dekh sakte, is liye rok nahi sakte —
  /// sync ke baad office ko dikhate hain. Wapas hua bill nahi ginte; "dono sahi" kaha hua order bhi nahi.
  Future<List<BtDouble>> doubleBills() async {
    final by = <String, List<BtBillRow>>{};
    for (final b in await bills(fromOrders: true)) {
      if (b.link.orderId.isNotEmpty) (by[b.link.orderId] ??= []).add(b);
    }
    final out = <BtDouble>[];
    for (final e in by.entries) {
      if (e.value.length < 2) continue;
      final o = await order(e.key);
      if (o == null || e.value.every((b) => o.okBills.contains(b.invoice))) continue;
      out.add(BtDouble(o, e.value.reversed.toList()));
    }
    return out;
  }

  /// Do bill mein se [invoice] wapas: maal stock mein, udhaar aur likhi hui wasooli ulti. Aakhri bill yahan se wapas nahi hota.
  Future<void> returnDouble(BtDouble d, String invoice) => AppDatabase.instance.atomic((_) async {
        final now = (await doubleBills()).where((x) => x.order.id == d.order.id).firstOrNull;
        if (now == null || !now.bills.any((b) => b.invoice == invoice)) {
          throw StateError('Is order ka ab ek hi bill hai — shayad kisi aur ne wapas kar diya');
        }
        await SaleRepository.instance.returnSale(invoice);
        final keep = now.bills.firstWhere((b) => b.invoice != invoice).invoice;
        if (now.order.invoice == invoice) await _put('$_order${now.order.id}', now.order.copyWith(invoice: keep).encode());
      });

  /// Shop ko waqai do dafa maal gaya: dono bill rahein, warning band.
  Future<void> keepBoth(BtDouble d) => AppDatabase.instance.atomic((_) async {
        _office();
        final o = await order(d.order.id);
        if (o == null) throw StateError('Order nahi mila');
        await _put('$_order${o.id}', o.copyWith(okBills: {...o.okBills, for (final b in d.bills) b.invoice}.toList()).encode());
      });

  static double _n(Object? v) => v is num ? v.toDouble() : 0.0;

  /// invoice -> (barcode, bottle, raqam, laagat) rows.
  Future<List<Map<String, Object?>>> _saleItems(String where, List<Object?> args) async {
    final db = await AppDatabase.instance.executor;
    return db.rawQuery(
        'SELECT si.invoice, si.barcode, si.product, si.qty, si.unit, si.unitPrice, si.amount, si.cost, si.conversionFactor '
        "FROM sale_items si JOIN sales s ON s.invoice = si.invoice WHERE s.status != 'returned' AND $where",
        args);
  }

  static double _small(Map<String, Object?> r, Product? p) {
    final q = _n(r['qty']), f = _n(r['conversionFactor']);
    if (f > 0) return q * f;
    final u = '${r['unit'] ?? ''}'.trim();
    return p == null ? q : p.toSmallestUnits(q, u.isEmpty ? p.unit : u);
  }

  // ------------------------------------------------------------------ gaari

  Future<BtLoad?> load(String id) => _one('$_load$id', BtLoad.decode);

  Future<List<BtLoad>> loads({bool openOnly = false}) async =>
      (await _all(_load, BtLoad.decode)).where((l) => !l.deleted && (!openOnly || !l.closed)).toList()
        ..sort((a, b) => b.at.compareTo(a.at));

  /// Is salesman ki bahar gayi hui gaari.
  Future<BtLoad?> openLoadOf(String salesman) async =>
      (await loads(openOnly: true)).where((l) => same(l.salesman, salesman)).firstOrNull;

  Future<BtLoadView> view(BtLoad l) async {
    final db = await AppDatabase.instance.executor;
    final map = await itemMap();
    final b = await bills(loadId: l.id, from: l.at - 86400000);
    final sold = <String, double>{};
    var cash = 0.0, bank = 0.0;
    for (var i = 0; i < b.length; i += 400) {
      final inv = [for (final x in b.skip(i).take(400)) x.invoice];
      final marks = List.filled(inv.length, '?').join(',');
      for (final r in await _saleItems('si.invoice IN ($marks)', inv)) {
        final c = '${r['barcode']}';
        sold[c] = (sold[c] ?? 0) + _small(r, map[c]?.product);
      }
      for (final r in await db.rawQuery(
          'SELECT method, SUM(CASE type WHEN \'IN\' THEN amount ELSE -amount END) AS t FROM cash_transactions '
          'WHERE reference IN ($marks) GROUP BY method',
          inv)) {
        '${r['method']}'.toLowerCase() == 'cash' ? cash += _n(r['t']) : bank += _n(r['t']);
      }
    }
    final money = await tripMoney(await trips(l.id));
    return BtLoadView(
      load: l, sold: sold, bills: b, saleCash: cash, saleBank: bank,
      gotCash: money.where((m) => m.trip.kind == BtTrip.receipt && m.cash).fold(0.0, (a, m) => a + m.amount),
      gotBank: money.where((m) => m.trip.kind == BtTrip.receipt && !m.cash).fold(0.0, (a, m) => a + m.amount),
      spent: money.where((m) => m.trip.kind == BtTrip.expense && m.cash).fold(0.0, (a, m) => a + m.amount),
      items: map,
    );
  }

  /// barcode -> abhi gaariyon par kitna hai (khuli gaariyon ka load - bika).
  Future<Map<String, double>> onVans({String? except}) async {
    final out = <String, double>{};
    for (final l in await loads(openOnly: true)) {
      if (l.id == except) continue;
      final v = await view(l);
      for (final c in l.lines.keys) {
        final q = v.left(c);
        if (q > 0) out[c] = (out[c] ?? 0) + q;
      }
    }
    return out;
  }

  Future<BtLoad> saveLoad({String? id, required String salesman, String vehicle = '', String routeId = '',
      required Map<String, double> lines, String note = ''}) =>
      AppDatabase.instance.atomic((txn) async {
        _office();
        if (salesman.trim().isEmpty) throw ArgumentError('Salesman chunein');
        final clean = {for (final e in lines.entries) if (e.value > 0) e.key: e.value};
        if (clean.isEmpty) throw ArgumentError('Gaari par kam az kam ek item likhein');
        final old = id == null ? null : await load(id);
        if (old != null && old.closed) throw StateError('Is gaari ka hisaab band ho chuka hai');
        final mine = await openLoadOf(salesman);
        if (mine != null && mine.id != id) throw StateError('${salesman.trim()} ki gaari pehle se bahar hai — pehle us ka hisaab band karein');
        final map = await itemMap();
        final others = await onVans(except: id);
        final sold = old == null ? const <String, double>{} : (await view(old)).sold;
        final short = await StockPolicy.readFrom(txn);
        for (final e in {...clean, for (final c in sold.keys) c: clean[c] ?? 0}.entries) {
          final i = map[e.key];
          if (i == null && !clean.containsKey(e.key)) continue;
          if (i == null) throw StateError('Ek item ab list mein nahi hai — dobara chunein');
          final gone = sold[e.key] ?? 0;
          if (old != null && old.lines.containsKey(e.key) && e.value < gone - 1e-6) {
            throw StateError('"${i.product.name}": ${btQty(gone, i.perPack)} bik chuka hai, load us se kam nahi ho sakta');
          }
          final free = i.product.stock - (others[e.key] ?? 0) + gone;
          if (!short && e.value > free + 1e-6) {
            throw StateError('"${i.product.name}": godown mein sirf ${btQty(free < 0 ? 0 : free, i.perPack)} hai');
          }
        }
        final l = old?.copyWith(vehicle: vehicle.trim(), routeId: routeId, lines: clean, note: note.trim()) ??
            BtLoad(id: newId(), at: _now, salesman: salesman.trim(), vehicle: vehicle.trim(), routeId: routeId, lines: clean, note: note.trim());
        await _put('$_load${l.id}', l.encode());
        return l;
      });

  Future<void> deleteLoad(BtLoad l) => AppDatabase.instance.atomic((_) async {
        _office();
        final now = await load(l.id);
        if (now == null || now.closed) throw StateError('Is gaari ka hisaab band ho chuka hai');
        final v = await view(now);
        if (v.bills.isNotEmpty || (await trips(l.id)).isNotEmpty) throw StateError('Is gaari par bill / wasooli hai — mitane ke bajaye hisaab band karein');
        await _put('$_load${l.id}', now.copyWith(deleted: true).encode());
      });

  /// Shaam ka hisaab. Kam nikla maal stock se nikalta hai (nuqsan, ya salesman ke zimme shop rate par);
  /// kam naqad salesman ke zimme aur cash book se bahar, taake dukaan ka cash asal ke barabar rahe.
  Future<BtLoad> closeLoad(String id, {required Map<String, double> back, required double cashGiven, bool chargeGoods = false,
      String note = ''}) =>
      AppDatabase.instance.atomic((_) async {
        _office();
        if (!cashGiven.isFinite || cashGiven < 0) throw ArgumentError('Salesman ne kitna cash diya?');
        final l = await load(id);
        if (l == null || l.closed) throw StateError('Is gaari ka hisaab pehle band ho chuka hai');
        final v = await view(l);
        final short = <String, double>{}, cut = <String, double>{};
        var goods = 0.0;
        for (final c in v.codes) {
          final miss = v.left(c) - (back[c] ?? 0);
          if (miss <= 1e-6) continue;
          final i = v.items[c];
          if (i == null) continue;
          short[c] = miss;
          goods += miss / i.perPack * i.product.salePrice;
          // Stock pehle hi kam / minus ho to jitna maujood hai utna hi nikle, hisaab na ruke.
          final have = i.product.stock > 0 ? i.product.stock : 0.0;
          final q = miss < have ? miss : have;
          if (q <= 1e-6) continue;
          cut[c] = q;
          await StockAdjustmentRepository.instance.save(c, AdjustmentKind.damage, q, note: 'Gaari short: ${l.salesman}');
        }
        final diff = v.cashDue - cashGiven;
        final cashShort = diff.abs() < 0.5 ? 0.0 : diff;
        if (cashShort != 0) await _shortCash(l.salesman, cashShort);
        final owe = chargeGoods ? goods.roundToDouble() : 0.0;
        if (cashShort != 0 || owe > 0) {
          final d = BtDue(id: newId(), salesman: l.salesman, at: _now, loadId: id, cash: cashShort, goods: owe);
          await _put('$_due${d.id}', d.encode());
        }
        final done = l.copyWith(closedAt: _now, closedBy: me(), back: {for (final e in back.entries) if (e.value > 0) e.key: e.value},
            short: short, cut: cut, chargeGoods: chargeGoods, cashGiven: cashGiven, cashShort: cashShort, soldAtClose: v.soldTotal, note: note.trim());
        await _put('$_load$id', done.encode());
        return done;
      });

  /// Musbat = cash book se nikalo (paisa salesman ke paas), manfi = daalo.
  static Future<void> _shortCash(String salesman, double v) => CashRepository.instance.save(
      type: v > 0 ? 'OUT' : 'IN', amount: v.abs(), method: 'cash', category: shortCategory, note: salesman, kind: MoneyKind.other);

  /// Ghalti se band hua / baad mein bill aaya: kami wapas, hisaab dobara khula. Sirf Admin.
  Future<void> reopenLoad(String id) => AppDatabase.instance.atomic((_) async {
        if (!Session.isAdmin) throw StateError('Hisaab dobara sirf Admin khol sakta hai');
        final l = await load(id);
        if (l == null || !l.closed) throw StateError('Ye hisaab band nahi');
        if (await openLoadOf(l.salesman) != null) throw StateError('${l.salesman} ki doosri gaari bahar hai — pehle us ka hisaab band karein');
        for (final e in l.cut.entries) {
          await StockAdjustmentRepository.instance.save(e.key, AdjustmentKind.correctionAdd, e.value, note: 'Gaari ka hisaab dobara khula');
        }
        if (l.cashShort != 0) await _shortCash('${l.salesman} (hisaab dobara khula)', -l.cashShort);
        for (final d in await _all(_due, BtDue.decode)) {
          if (d.loadId == id && !d.deleted) await _put('$_due${d.id}', d.encode(deleted: true));
        }
        await _put('$_load$id', l.copyWith(closedAt: 0, closedBy: '', short: const {}, cut: const {}, cashShort: 0, cashGiven: 0, soldAtClose: 0).encode());
      });

  // ------------------------------------------------------------------ wasooli / raste ka kharcha

  Future<List<BtTrip>> trips(String loadId) async => (await _all(_trip, BtTrip.decode))
      .where((t) => !t.deleted && t.loadId == loadId).toList()
    ..sort((a, b) => b.at.compareTo(a.at));

  /// Raqam hamesha asal payment / kharche se: wahan mite ya badle to yahan bhi khud theek.
  Future<List<({BtTrip trip, double amount, bool cash})>> tripMoney(List<BtTrip> l) async {
    final db = await AppDatabase.instance.executor;
    final out = <({BtTrip trip, double amount, bool cash})>[];
    for (final t in l) {
      final rows = await db.rawQuery(
          'SELECT method, SUM(amount) AS t FROM cash_transactions WHERE reference = ? OR (reference >= ? AND reference < ?) GROUP BY method',
          [t.ref, '${t.ref}-', '${t.ref}.']);
      for (final r in rows) {
        if (_n(r['t']) > 0) out.add((trip: t, amount: _n(r['t']), cash: '${r['method']}'.toLowerCase() == 'cash'));
      }
    }
    return out;
  }

  Future<void> _tripPut(BtTrip t) => _put('$_trip${t.id}', t.encode());

  /// Dukaandar se wasooli: purane bill pehle, baqi khate mein. Gaari bahar ho to us ke cash mein bhi ginti.
  Future<void> receive(BtShopRow s, double amount, {String method = 'cash', String note = '', String loadId = ''}) =>
      AppDatabase.instance.atomic((txn) async {
        if (!amount.isFinite || amount <= 0) throw ArgumentError('Raqam likhein');
        if (loadId.isNotEmpty) {
          final l = await load(loadId);
          if (l == null || l.closed) throw StateError('Is gaari ka hisaab band ho chuka hai');
        }
        var left = amount;
        final shares = <MapEntry<String, double>>[];
        for (final r in await txn.rawQuery(
            "SELECT invoice, total - paid AS due FROM sales WHERE customerId = ? AND status = 'active' AND total - paid > 0.009 "
            'ORDER BY createdAt ASC, invoice ASC',
            [s.customer.id])) {
          if (left <= 0.009) break;
          final x = left < _n(r['due']) ? left : _n(r['due']);
          shares.add(MapEntry('${r['invoice']}', x));
          left -= x;
        }
        final ref = await PaymentRepository.instance.saveAllocated(
            isCustomer: true, partyId: s.customer.id!, partyName: s.name, shares: shares,
            generalAmount: left > 0.009 ? left : 0, method: method, note: note.trim(), dateMillis: _now);
        if (loadId.isNotEmpty) {
          await _tripPut(BtTrip(id: newId(), loadId: loadId, kind: BtTrip.receipt, ref: ref, at: _now, by: me(), label: s.name, shopKey: s.key));
        }
      });

  Future<void> spend(String loadId, {required String category, required double amount, String note = ''}) =>
      AppDatabase.instance.atomic((txn) async {
        if (!amount.isFinite || amount <= 0) throw ArgumentError('Raqam likhein');
        if (category.trim().isEmpty) throw ArgumentError('Kharcha kis cheez ka hai?');
        final l = await load(loadId);
        if (l == null || l.closed) throw StateError('Is gaari ka hisaab band ho chuka hai');
        final id = await ExpenseRepository.insertExpenseWithCash(txn, category: category.trim(),
            description: ['Gaari: ${l.salesman}', if (note.trim().isNotEmpty) note.trim()].join(' | '), amount: amount, method: 'cash', now: _now);
        await _tripPut(BtTrip(id: newId(), loadId: loadId, kind: BtTrip.expense, ref: expenseCashReference(id), at: _now, by: me(), label: category.trim()));
      });

  // ------------------------------------------------------------------ salesman ki had

  Future<BtLimits> limits() async => await _one(_limits, BtLimits.decode) ?? const BtLimits();

  Future<void> saveLimits(BtLimits l) async {
    if (!Session.isAdmin) throw StateError('Salesman ki had sirf Admin badal sakta hai');
    if (!l.discountPct.isFinite || l.discountPct < 0 || l.discountPct > 100) throw ArgumentError('Discount 0 se 100 ke beech likhein');
    if (!l.maxDue.isFinite || l.maxDue < 0) throw ArgumentError('Udhaar ki had theek likhein');
    await _put(_limits, l.encode());
  }

  /// Is gaari par bill bana sakta hai: apni gaari, ya aise salesman ki jis ka apna login nahi. Malik / manager: har gaari.
  Future<bool> mayUseLoad(BtLoad l) async =>
      Session.isAdminOrManager ||
      same(l.salesman, me()) ||
      !(await _users()).any((u) => u.active && (same(u.displayName, l.salesman) || same(u.username, l.salesman)));

  /// Rate aur discount. [ok] = pehle se manzoor (order ka) rate / discount: utna chalega.
  Future<BtLimits?> _checkPrice(DatabaseExecutor txn, String shop, List<BtLine> lines, double discount, Map<String, BtItem> map, BtOrder? ok) async {
    if (Session.isAdminOrManager) return null;
    final lim = await limits();
    final c = await txn.query('customers', columns: ['rateType'], where: 'LOWER(name) = ?', whereArgs: [shop.trim().toLowerCase()], limit: 1);
    final mode = rateModeFromString(c.isEmpty ? null : c.first['rateType'] as String?);
    final given = {for (final l in ok?.lines ?? const <BtLine>[]) l.code: l.rate};
    var sub = 0.0;
    for (final l in lines) {
      final i = map[l.code];
      if (i == null) throw StateError('"${l.name}" ab list mein nahi hai');
      sub += l.qty / i.perPack * l.rate;
      final g = given[l.code];
      if (g != null && l.rate >= g - 0.01) continue;
      if (!lim.rate && l.rate < basePriceFor(i.product, mode) - 0.01) throw StateError('"${i.product.name}": rate kam karne ki ijazat nahi. Malik se poochein.');
      if (lim.rate && l.rate < i.product.cost - 0.01) throw StateError('"${i.product.name}": rate laagat se kam hai');
    }
    final most = sub * lim.discountPct / 100;
    if (discount > 0 && discount > (ok != null && ok.discount > most ? ok.discount : most) + 0.5) {
      throw StateError(lim.discountPct <= 0 ? 'Discount ki ijazat nahi. Malik se poochein.' : 'Discount ${btQtyPct(lim.discountPct)}% se zyada nahi (Rs ${most.floor()} tak)');
    }
    return lim;
  }

  static String btQtyPct(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  /// Salesman ka bill: rate, discount, muft maal, gaari ka maal aur udhaar ki had.
  Future<void> _checkBill(DatabaseExecutor txn, {required String shop, required List<BtLine> lines, required List<BtFree> free, required double discount,
      required double paid, required Map<String, BtItem> map, required Map<String, double> need, BtLoad? van, BtOrder? order}) async {
    final lim = await _checkPrice(txn, shop, lines, discount, map, order);
    if (lim == null) return;
    final cart = <String, double>{};
    var sub = 0.0;
    for (final l in lines) {
      cart[l.code] = (cart[l.code] ?? 0) + l.qty;
      sub += l.qty / map[l.code]!.perPack * l.rate;
    }
    final right = {for (final f in btFreeFor(cart, map, await schemes(), DateTime.now())) f.item.code: f.qty};
    final got = <String, double>{};
    for (final f in free) {
      got[f.item.code] = (got[f.item.code] ?? 0) + f.qty;
    }
    for (final e in got.entries) {
      if (e.value > (right[e.key] ?? 0) + 1e-6) throw StateError('"${map[e.key]?.product.name ?? e.key}": scheme se zyada muft maal nahi de sakte');
    }
    if (van != null) {
      if (!await mayUseLoad(van)) throw StateError('Ye ${van.salesman} ki gaari hai. Apni gaari chunein.');
      if (!lim.overVan) {
        final v = await view(van);
        for (final e in need.entries) {
          final i = map[e.key], left = v.left(e.key);
          if (i != null && e.value > left + 1e-6) {
            throw StateError('"${i.product.name}": gaari par sirf ${btQty(left < 0 ? 0 : left, i.perPack)} hai');
          }
        }
      }
    }
    final due = (sub - discount).roundToDouble() - paid;
    if (due > 0.5 && lim.maxDue > 0) {
      final r = await txn.query('customers', where: 'LOWER(name) = ?', whereArgs: [shop.trim().toLowerCase()], limit: 1);
      final c = r.isEmpty ? null : Customer.fromMap(r.first);
      final old = c?.id == null
          ? 0.0
          : partyClosing(opening: c!.openingBalance, running: await PartyRepository.instance.liveCustomerBalanceIn(txn, c.id!), stuck: c.stuckBalance);
      // Dukan ki apni limit ho to wo SaleRepository dekhta hai.
      if ((c?.creditLimit ?? 0) <= 0 && old + due > lim.maxDue + 0.5) {
        throw StateError('Is dukan ka udhaar Rs ${(old + due).round()} ho jayega, had Rs ${lim.maxDue.round()} hai. Payment lein ya malik se poochein.');
      }
    }
  }

  // ------------------------------------------------------------------ salesman ki list

  /// Chunne ke liye naam: jo khud add kiye + staff (cashier) ke login + route / gaari par likhe naam.
  /// Malik aur manager khud nahi aate (jab tak khud add na kiye jayen); jo hata diya wo bhi nahi.
  Future<List<String>> salesmen() async {
    final saved = await _all(_man, BtMan.decode);
    final users = (await _users()).where((u) => u.active);
    final skip = {
      for (final m in saved) if (m.deleted) m.name.trim().toLowerCase(),
      ...await _officeNames(saved),
    };
    final out = <String, String>{};
    void add(String n) {
      final k = n.trim().toLowerCase();
      if (k.isNotEmpty && !skip.contains(k)) out.putIfAbsent(k, () => n.trim());
    }

    for (final m in saved) {
      if (!m.deleted) add(m.name);
    }
    for (final u in users) {
      add(u.displayName.trim().isEmpty ? u.username : u.displayName);
    }
    for (final r in await routes()) {
      add(r.salesman);
    }
    for (final l in await loads()) {
      add(l.salesman);
    }
    return out.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  Future<List<User>> _users() async =>
      [for (final r in await (await AppDatabase.instance.executor).query('users', orderBy: 'username')) User.fromMap(r)];

  /// Admin / manager ke naam jo salesman ki list mein add nahi: un ki apni sale "Office" hai.
  Future<Set<String>> _officeNames([List<BtMan>? saved]) async {
    final men = {for (final m in saved ?? await _all(_man, BtMan.decode)) if (!m.deleted) m.name.trim().toLowerCase()};
    return {
      for (final u in await _users())
        if (u.role == 'admin' || u.role == 'manager')
          for (final n in [u.displayName, u.username])
            if (n.trim().isNotEmpty && !men.contains(n.trim().toLowerCase())) n.trim().toLowerCase(),
    };
  }

  Future<void> addSalesman(String name, {String phone = ''}) => AppDatabase.instance.atomic((_) async {
        _office();
        final n = name.trim();
        if (n.isEmpty) throw ArgumentError('Salesman ka naam likhein');
        if ((await salesmen()).any((x) => same(x, n))) throw StateError('"$n" pehle se list mein hai');
        final old = (await _all(_man, BtMan.decode)).where((m) => same(m.name, n)).firstOrNull;
        final m = BtMan(id: old?.id ?? newId(), name: n, phone: phone.trim());
        await _put('$_man${m.id}', m.encode());
      });

  /// List se hatao. Us ke purane bill, gaari aur baqaya waise hi rehte hain; gaari bahar ho to pehle hisaab.
  Future<void> removeSalesman(String name) => AppDatabase.instance.atomic((_) async {
        _office();
        if (await openLoadOf(name) != null) throw StateError('$name ki gaari bahar hai — pehle us ka hisaab band karein');
        final old = (await _all(_man, BtMan.decode)).where((m) => same(m.name, name)).firstOrNull;
        final m = BtMan(id: old?.id ?? newId(), name: name.trim(), phone: old?.phone ?? '', deleted: true);
        await _put('$_man${m.id}', m.encode());
      });

  // ------------------------------------------------------------------ salesman ka khata

  Future<List<BtDue>> dues() async =>
      (await _all(_due, BtDue.decode)).where((d) => !d.deleted).toList()..sort((a, b) => b.at.compareTo(a.at));

  /// Salesman ne kami wapas ki. Pehle cash ki kami, phir maal ki. Munafe par asar nahi (kami bhi munafe mein nahi gini gayi).
  Future<void> recover(String salesman, double amount, {String method = 'cash', String note = ''}) =>
      AppDatabase.instance.atomic((_) async {
        _office();
        if (!amount.isFinite || amount <= 0) throw ArgumentError('Raqam likhein');
        final mine = (await dues()).where((d) => same(d.salesman, salesman));
        final owe = mine.fold(0.0, (a, d) => a + d.total);
        if (amount > owe + 0.5) throw StateError('$salesman ke zimme sirf Rs ${owe.round()} hai');
        final cashOwe = mine.fold(0.0, (a, d) => a + d.cash);
        final c = cashOwe <= 0 ? 0.0 : (amount < cashOwe ? amount : cashOwe);
        await CashRepository.instance.save(type: 'IN', amount: amount, method: method, category: shortCategory, note: '$salesman ne wapas kiya', kind: MoneyKind.other);
        final d = BtDue(id: newId(), salesman: salesman, at: _now, cash: -c, goods: -(amount - c), note: note.trim());
        await _put('$_due${d.id}', d.encode());
      });

  // ------------------------------------------------------------------ chiller

  Future<List<BtChiller>> chillers() async => (await _all(_chiller, BtChiller.decode)).where((c) => !c.deleted).toList()
    ..sort((a, b) => a.out == b.out ? a.shop.toLowerCase().compareTo(b.shop.toLowerCase()) : (a.out ? -1 : 1));

  Future<void> saveChiller(BtChiller c) async {
    _office();
    if (c.model.trim().isEmpty) throw ArgumentError('Chiller ka naam / model likhein');
    if (!c.deleted && c.serial.trim().isNotEmpty && (await chillers()).any((x) => x.id != c.id && same(x.serial, c.serial))) {
      throw StateError('Serial "${c.serial}" pehle se likha hua hai');
    }
    if (c.deleted && c.out) throw StateError('Pehle dukaan se wapas likhein');
    await _put('$_chiller${c.id}', c.encode());
  }

  // ------------------------------------------------------------------ company claim

  Future<List<BtClaim>> claims() async => (await _all(_claim, BtClaim.decode)).where((c) => !c.deleted).toList()
    ..sort((a, b) => a.pending == b.pending ? b.at.compareTo(a.at) : (a.pending ? -1 : 1));

  /// Company ki schemes mein diya muft maal (laagat par) jis ka claim abhi nahi bana.
  Future<double> unclaimedScheme() async {
    final db = await AppDatabase.instance.executor;
    final rows = await db.rawQuery(
        'SELECT si.barcode, si.cost, si.qty, si.unit, si.conversionFactor, a.value AS link FROM sale_items si '
        "JOIN sales s ON s.invoice = si.invoice JOIN app_settings a ON a.key = '$_bill' || si.invoice "
        "WHERE si.unitPrice = 0 AND s.status != 'returned'");
    final map = await itemMap();
    var total = 0.0;
    for (final r in rows) {
      final c = '${r['barcode']}';
      final owed = BtBillLink.decode('${r['link']}')?.claim[c] ?? 0;
      final q = _small(r, map[c]?.product);
      if (owed <= 0 || q <= 0) continue;
      total += _n(r['cost']) * (owed < q ? owed / q : 1);
    }
    for (final c in await claims()) {
      if (c.kind == BtClaim.scheme) total -= c.amount;
    }
    return total < 1 ? 0 : total.roundToDouble();
  }

  Future<void> addClaim({required String kind, required double amount, String note = ''}) async {
    _office();
    if (!amount.isFinite || amount <= 0) throw ArgumentError('Raqam likhein');
    final c = BtClaim(id: newId(), kind: kind, amount: amount, at: _now, note: note.trim());
    await _put('$_claim${c.id}', c.encode());
  }

  Future<void> deleteClaim(BtClaim c) async {
    _office();
    if (!c.pending) throw StateError('Is claim ki raqam mil chuki hai');
    await _put('$_claim${c.id}', c.copyWith(deleted: true).encode());
  }

  /// Company ne claim diya: cash / bank mein, ya [supplierId] ke khate se kaat kar.
  /// Scheme ka muft maal bill ki laagat mein tha, is liye us ki wapsi munafe mein jurti hai; toot phoot munafe mein gini nahi gayi thi.
  Future<void> receiveClaim(BtClaim c, double amount, {String method = 'cash', int? supplierId, String supplier = ''}) =>
      AppDatabase.instance.atomic((_) async {
        _office();
        if (!amount.isFinite || amount <= 0) throw ArgumentError('Raqam likhein');
        final now = await _one('$_claim${c.id}', BtClaim.decode);
        if (now == null || now.deleted || !now.pending) throw StateError('Is claim ki raqam pehle likhi ja chuki hai');
        final income = c.kind == BtClaim.scheme || c.kind == BtClaim.other;
        await CashRepository.instance.save(type: 'IN', amount: amount, method: method, category: claimCategory,
            note: c.note, kind: income ? MoneyKind.income : MoneyKind.other);
        if (supplierId != null) {
          await PaymentRepository.instance.saveAllocated(isCustomer: false, partyId: supplierId, partyName: supplier, shares: const [],
              generalAmount: amount, method: method, note: 'Company claim', dateMillis: _now);
        }
        await _put('$_claim${c.id}', now.copyWith(got: amount, gotAt: _now, how: supplierId != null ? supplier : method).encode());
      });

  // ------------------------------------------------------------------ report

  /// Kis dukan se kab lena hai. Bill ki due date se; dukandar ne naya din diya ho to wo poora baqaya us din par.
  Future<List<BtCollect>> collection({DateTime? now}) async {
    final n = now ?? DateTime.now(), today = dayStart(n), tomorrow = DateTime(n.year, n.month, n.day + 1).millisecondsSinceEpoch;
    final byShop = <int, List<DueBill>>{};
    for (final b in await DueRemindersRepository.instance.dueSales()) {
      if (b.isSale && !b.isAdvance && b.partyId != null) (byShop[b.partyId!] ??= []).add(b);
    }
    final notes = await DueFollowUpRepository.instance.allByParty();
    final out = <BtCollect>[];
    for (final s in await shops()) {
      final bills = byShop[s.customer.id];
      if (bills == null) continue;
      final party = groupDueByParty(bills).first;
      final st = followUpState(entriesForCurrentDebt(notes[s.customer.id] ?? const [], party.debtSince), nowMillis: n.millisecondsSinceEpoch);
      final promise = st.onPromise ? st.promise!.promiseDate : 0;
      final m = <BtWhen, double>{};
      var first = 0, next = promise > today ? promise : 0;
      for (final b in bills) {
        var w = b.dueDate <= 0 ? BtWhen.noDate : b.dueDate < today ? BtWhen.late : b.dueDate < tomorrow ? BtWhen.today : BtWhen.coming;
        if (promise > 0 && w != BtWhen.coming) w = promise < tomorrow ? BtWhen.today : BtWhen.coming;
        m[w] = (m[w] ?? 0) + b.due;
        if (w == BtWhen.late && (first == 0 || b.dueDate < first)) first = b.dueDate;
        if (w == BtWhen.coming && b.dueDate >= tomorrow && (next == 0 || b.dueDate < next)) next = b.dueDate;
      }
      out.add(BtCollect(s, m, lateDays: first == 0 ? 0 : ((today - dayStart(DateTime.fromMillisecondsSinceEpoch(first))) / 86400000).round(),
          nextDate: next, promise: promise, broken: st.promiseBroken));
    }
    return out;
  }

  /// Dukandar ne kaha "is din dunga".
  Future<void> promise(BtShopRow s, DateTime day, {double amount = 0, String note = ''}) async {
    if (dayStart(day) < dayStart()) throw ArgumentError('Aaj ya aage ka din chunein');
    await DueFollowUpRepository.instance.add(partyId: s.customer.id!, partyName: s.name, method: FollowUpMethod.visit,
        outcome: FollowUpOutcome.promised, amount: amount, promiseDate: dayStart(day), note: note);
  }

  /// Aaj khate mein kitni wasooli aayi (nayi sale ke sath mila paisa is mein nahi).
  Future<double> collectedToday() async {
    final db = await AppDatabase.instance.executor;
    final r = await db.rawQuery(
        "SELECT SUM(amount) AS t FROM cash_transactions WHERE type = 'IN' AND createdAt >= ? AND reference != '' "
        "AND reference IN (SELECT reference FROM payments WHERE partyType = 'customer') AND reference NOT IN (SELECT invoice FROM sales)",
        [dayStart()]);
    return _n(r.first['t']);
  }

  /// Malik ki Daily Report. Raqam cash book ki asal rows se, is liye wasooli usi din mein ginti hai jis din paisa aaya.
  Future<BtDayReport> day(DateTime d) async {
    _office();
    final from = dayStart(d), to = DateTime(d.year, d.month, d.day + 1).millisecondsSinceEpoch;
    final db = await AppDatabase.instance.executor;
    final shops = <String, BtDayShop>{}, walkIn = BtDayShop('');
    BtDayShop of(Object? id, Object? name) => id == null ? walkIn : shops['$id'] ??= BtDayShop('${name ?? ''}');

    // Bill ke apne cash rows (kisi bhi din ke), wapsi nikal kar = bechte waqt kitna mila.
    final own = {
      for (final r in await db.rawQuery(
          "SELECT s.invoice AS inv, SUM(CASE WHEN c.type = 'IN' THEN c.amount ELSE -c.amount END) AS t FROM sales s "
          "JOIN cash_transactions c ON c.reference = s.invoice OR c.reference = 'return:' || s.invoice "
          "WHERE s.createdAt >= ? AND s.createdAt < ? AND s.status != 'returned' GROUP BY s.invoice",
          [from, to]))
        '${r['inv']}': _n(r['t']),
    };
    var bills = 0;
    for (final r in await db.rawQuery(
        "SELECT s.invoice, s.customerId, s.total, c.name FROM sales s LEFT JOIN customers c ON c.id = s.customerId "
        "WHERE s.createdAt >= ? AND s.createdAt < ? AND s.status != 'returned'",
        [from, to])) {
      bills++;
      final x = of(r['customerId'], r['name']), t = _n(r['total']);
      x.bills++;
      x.sale += t;
      x.cash += (own['${r['invoice']}'] ?? 0.0).clamp(0.0, t);
    }

    final spentRefs = <String, String>{};
    for (final r in await db.query('expenses', columns: ['id', 'serverId', 'category'])) {
      final id = (r['id'] as num).toInt();
      spentRefs[expenseCashReference(id, serverId: r['serverId'] as String?)] = '${r['category']}';
      spentRefs.putIfAbsent(legacyExpenseCashReference(id), () => '${r['category']}');
    }
    final pays = {
      for (final r in await db.rawQuery(
          'SELECT p.reference, p.partyType, p.partyId, c.name FROM payments p LEFT JOIN customers c ON c.id = p.partyId '
          'WHERE p.reference IN (SELECT reference FROM cash_transactions WHERE createdAt >= ? AND createdAt < ?)',
          [from, to]))
        '${r['reference']}': r,
    };
    var cashIn = 0.0, cashOut = 0.0, bankIn = 0.0, bankOut = 0.0, saleGot = 0.0, khataGot = 0.0, otherIn = 0.0, company = 0.0, returned = 0.0, otherOut = 0.0;
    final expenses = <String, double>{};
    for (final r in await db.rawQuery(
        'SELECT t.type, t.method, t.amount, t.reference AS ref, s.invoice AS inv, b.billNo AS bill FROM cash_transactions t '
        "LEFT JOIN sales s ON s.invoice = t.reference AND t.reference != '' LEFT JOIN purchases b ON b.billNo = t.reference AND t.reference != '' "
        'WHERE t.createdAt >= ? AND t.createdAt < ?',
        [from, to])) {
      final a = _n(r['amount']), ref = '${r['ref'] ?? ''}', isIn = r['type'] == 'IN', cash = '${r['method']}'.toLowerCase() == 'cash';
      final pay = pays[ref];
      if (isIn) {
        cash ? cashIn += a : bankIn += a;
        if (r['inv'] != null) {
          saleGot += a;
        } else if (pay?['partyType'] == 'customer') {
          khataGot += a;
          of(pay!['partyId'], pay['name']).got += a;
        } else {
          otherIn += a;
        }
      } else {
        cash ? cashOut += a : bankOut += a;
        if (spentRefs[ref] case final c?) {
          expenses[c] = (expenses[c] ?? 0) + a;
        } else if (r['bill'] != null || pay?['partyType'] == 'supplier') {
          company += a;
        } else if (ref.startsWith('return:')) {
          returned += a;
        } else {
          otherOut += a;
        }
      }
    }
    final bought = await db.rawQuery(
        "SELECT SUM(total) AS t FROM purchases WHERE createdAt >= ? AND createdAt < ? AND status != 'returned'", [from, to]);

    final today = from == dayStart();
    final all = await orders(openOnly: false);
    final open = [for (final o in all) if (o.open) o];
    return BtDayReport(
      report: await report(from, to),
      shops: shops.values.toList()..sort((a, b) => b.sale != a.sale ? b.sale.compareTo(a.sale) : b.got.compareTo(a.got)),
      walkIn: walkIn,
      bills: bills,
      cashIn: cashIn, cashOut: cashOut, bankIn: bankIn, bankOut: bankOut,
      saleGot: saleGot, khataGot: khataGot, otherIn: otherIn,
      expenses: Map.fromEntries(expenses.entries.toList()..sort((a, b) => b.value.compareTo(a.value))),
      company: company, returned: returned, otherOut: otherOut,
      bought: _n(bought.first['t']),
      vans: [
        for (final l in await loads())
          if ((l.at >= from && l.at < to) || (today && !l.closed)) await view(l),
      ],
      booked: all.where((o) => !o.cancelled && o.at >= from && o.at < to).length,
      pending: today ? open.length : 0,
      late: today ? open.where((o) => o.day < from).length : 0,
      low: today ? ([for (final i in await items()) if (i.product.stock <= i.product.reorderLevel) i]..sort((a, b) => (a.product.stock / a.perPack).compareTo(b.product.stock / b.perPack))) : const [],
    );
  }

  Future<BtReport> report(int from, int to) async {
    final map = await itemMap();
    final links = {for (final b in await bills(from: from, to: to)) b.invoice: b};
    final names = {for (final r in await routes(withDeleted: true)) r.id: r.name};
    final office = await _officeNames();
    final total = BtTally('');
    final man = <String, BtTally>{}, route = <String, BtTally>{}, item = <String, BtTally>{}, size = <String, BtTally>{};
    BtTally of(Map<String, BtTally> m, String k) => m[k.trim().toLowerCase()] ??= BtTally(k.trim());
    // Bill ki riayat (discount) har line par us ke hisse ke mutabiq.
    final rows = await _saleItems('s.createdAt >= ? AND s.createdAt < ?', [from, to]);
    final gross = <String, double>{};
    for (final r in rows) {
      gross['${r['invoice']}'] = (gross['${r['invoice']}'] ?? 0) + _n(r['amount']);
    }
    final db = await AppDatabase.instance.executor;
    final totals = {
      for (final r in await db.query('sales', columns: ['invoice', 'total', 'paid'], where: "createdAt >= ? AND createdAt < ? AND status != 'returned'", whereArgs: [from, to]))
        '${r['invoice']}': (_n(r['total']), _n(r['paid'])),
    };
    for (final r in rows) {
      final inv = '${r['invoice']}', code = '${r['barcode']}';
      final i = map[code];
      if (i == null) continue; // agency ka maal nahi
      final g = gross[inv] ?? 0;
      final (t, paid) = totals[inv] ?? (0.0, 0.0);
      final share = g > 0 ? _n(r['amount']) / g : 0.0;
      final packs = _small(r, i.product) / i.perPack;
      final free = _n(r['unitPrice']) == 0;
      final link = links[inv]?.link;
      for (final x in [
        total,
        of(man, link == null || link.by.isEmpty ? 'Counter' : (link.loadId.isEmpty && office.contains(link.by.trim().toLowerCase()) ? 'Office' : link.by)),
        of(route, link == null || link.routeId.isEmpty ? 'Counter' : (names[link.routeId] ?? 'Counter')),
        of(item, i.product.name),
        of(size, i.size),
      ]) {
        free ? x.freePacks += packs : x.packs += packs;
        x.sale += t * share;
        x.cost += _n(r['cost']);
        x.credit += (t - paid) * share;
        x.bills.add(inv);
      }
    }
    List<BtTally> sorted(Map<String, BtTally> m) => m.values.toList()..sort((a, b) => b.sale.compareTo(a.sale));
    return BtReport(total, sorted(man), sorted(route), sorted(item), sorted(size));
  }
}
