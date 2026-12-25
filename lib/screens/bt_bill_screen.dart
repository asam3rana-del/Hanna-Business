import 'package:flutter/material.dart';

import '../db/agency_repository.dart';
import '../db/sale_repository.dart';
import '../db/user_repository.dart';
import '../models/agency.dart';
import '../models/product.dart' show ProductSearch;
import '../services/credit_override_policy.dart';
import '../services/session.dart';
import '../services/credit_risk.dart';
import '../theme/theme_manager.dart';
import '../utils/bill_doc.dart';
import '../utils/discount_calculator.dart';
import '../utils/due_days.dart';
import '../utils/loc.dart';
import '../utils/rate_mode.dart';
import '../utils/slip_pdf_data.dart' show slipDate, slipMoney;
import '../widgets/ag_ui.dart';
import '../widgets/bt_ui.dart';
import '../widgets/contact_pick_button.dart';
import 'bill_preview_screen.dart';

/// Sale (ya Orders se order): dukandar ka naam, pack ke + / - button, scheme khud, ek hi screen.
class BtBillScreen extends StatefulWidget {
  const BtBillScreen({super.key, this.shop, this.routeId = '', this.order, this.loadId, this.orderFirst = false});
  final BtShopRow? shop;
  final String routeId;

  /// Is order ka bill banana / order badalna.
  final BtOrder? order;
  final String? loadId;

  /// true = order likhna (Orders wali tile), warna sale.
  final bool orderFirst;

  @override
  State<BtBillScreen> createState() => _BtBillScreenState();
}

class _BtBillScreenState extends State<BtBillScreen> {
  final _repo = AgencyRepository.instance;
  bool _ready = false, _busy = false;
  String? _error;
  BtShopRow? _shop;
  List<BtItem> _items = const [];
  Map<String, BtItem> _map = const {};
  List<BtScheme> _schemes = const [];
  List<BtLoad> _loads = const [];
  Map<String, double> _onVans = const {};
  Map<String, double> _vanLeft = const {};
  String _loadId = '', _routeId = '', _size = '';
  final Map<String, double> _cart = {}, _rates = {};
  String _query = '';
  List<BtShopRow> _shops = const [];

  /// Salesman ki had; null = malik / manager (koi had nahi).
  BtLimits? _limits;
  final _name = TextEditingController(), _phone = TextEditingController();
  final _nameFocus = FocusNode();
  String _typedName = '';

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  /// Likha hua naam kisi purani dukan ka ho to wahi dukan (khata, rate, route) lag jati hai.
  void _onName() {
    if (!mounted || _name.text == _typedName) return;
    _typedName = _name.text;
    setState(() {
      _shop = _shops.where((s) => AgencyRepository.same(s.name, _name.text)).firstOrNull;
      if (_shop case final s? when s.shop.routeId.isNotEmpty) _routeId = s.shop.routeId;
    });
  }

  void _setShop(BtShopRow s) => setState(() {
        _shop = s;
        if (!_shops.any((x) => x.key == s.key)) _shops = [..._shops, s];
        _typedName = s.name;
        _name.text = s.name;
        if (s.shop.routeId.isNotEmpty) _routeId = s.shop.routeId;
      });

  void _askName(String why) {
    agToast(context, why);
    _nameFocus.requestFocus();
  }

  /// Naya naam likha ho to dukan abhi bana do. Naam khali = naqad gahak (null).
  Future<BtShopRow?> _shopNow() async {
    final n = _name.text.trim();
    if (_shop != null || n.isEmpty) return _shop;
    final s = await _repo.addShop(name: n, phone: _phone.text.trim(), routeId: _routeId);
    if (mounted) _setShop(s);
    return s;
  }

  @override
  void initState() {
    super.initState();
    _name.addListener(_onName);
    _init();
  }

  Future<void> _init() async {
    try {
      final items = await _repo.items();
      final schemes = await _repo.schemes();
      final loads = await _repo.loads(openOnly: true);
      final vans = await _repo.onVans();
      final o = widget.order;
      var shop = widget.shop;
      _limits = Session.isAdminOrManager ? null : await _repo.limits();
      final all = await _repo.shops();
      if (shop == null && o != null) {
        shop = all.where((s) => s.key == o.shopKey).firstOrNull ?? all.where((s) => AgencyRepository.same(s.name, o.shop)).firstOrNull;
      }
      // Gaari: jo batayi gayi > meri apni > (salesman login na ho aur ek hi gaari is route par ho) wahi.
      final mine = loads.where((l) => AgencyRepository.same(l.salesman, AgencyRepository.me())).firstOrNull;
      final route = o?.routeId ?? (widget.routeId.isNotEmpty ? widget.routeId : (shop?.shop.routeId ?? ''));
      final onRoute = loads.where((l) => route.isNotEmpty && l.routeId == route).toList();
      _loadId = widget.loadId ?? mine?.id ?? (onRoute.length == 1 ? onRoute.single.id : '');
      _items = items;
      _map = {for (final i in items) i.code: i};
      _schemes = schemes;
      _loads = loads;
      _onVans = vans;
      _shops = all;
      _shop = shop;
      _typedName = shop?.name ?? o?.shop ?? '';
      _name.text = _typedName;
      _routeId = route;
      if (o != null) {
        for (final l in o.lines) {
          if (!_map.containsKey(l.code)) continue;
          _cart[l.code] = l.qty;
          _rates[l.code] = l.rate;
        }
        if (_cart.length < o.lines.length) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) agToast(context, Loc.t('Some items of this order are no longer in the list', 'آرڈر کے کچھ آئٹم اب لسٹ میں نہیں'));
          });
        }
      }
      await _loadVan();
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = btError(e));
    }
  }

  Future<void> _loadVan() async {
    final l = _loads.where((x) => x.id == _loadId).firstOrNull;
    if (l == null) {
      _loadId = '';
      _vanLeft = const {};
      return;
    }
    final v = await _repo.view(l);
    _vanLeft = {for (final c in v.codes) c: v.left(c)};
    if (_routeId.isEmpty) _routeId = l.routeId;
  }

  // ---------------------------------------------------------------- hisaab

  RateMode get _mode => rateModeFromString(_shop?.customer.rateType);
  double _rate(BtItem i) => _rates[i.code] ?? basePriceFor(i.product, _mode);
  List<BtFree> get _free => btFreeFor(_cart, _map, _schemes, DateTime.now());
  double get _subtotal => _cart.entries.fold(0.0, (a, e) => a + e.value / _map[e.key]!.perPack * _rate(_map[e.key]!));

  /// Is jagah (gaari ya godown) kitna maujood hai.
  double _have(BtItem i) => _loadId.isNotEmpty ? (_vanLeft[i.code] ?? 0) : i.product.stock - (_onVans[i.code] ?? 0);

  List<BtLine> get _lines => [
        for (final i in _items)
          if ((_cart[i.code] ?? 0) > 0) BtLine(i.code, i.product.name, _cart[i.code]!, _rate(i)),
      ];

  void _setQty(BtItem i, double q) => setState(() => q > 0 ? _cart[i.code] = q : _cart.remove(i.code));

  Future<void> _editRate(BtItem i) async {
    if (_limits case final l? when !l.rate) return agToast(context, Loc.t('Only the owner can change the rate', 'ریٹ صرف مالک بدل سکتا ہے'));
    final c = TextEditingController(text: btNum(_rate(i)));
    await btForm(
      context,
      title: i.product.name,
      fields: (_, __) => [AgNumField(c, Loc.t('Rate for this bill (per pack)', 'اس بل کا ریٹ (فی پیک)'), autofocus: true)],
      save: () async {
        final v = agNum(c);
        if (v <= 0) throw ArgumentError('Rate likhein');
        setState(() => _rates[i.code] = v);
      },
    );
  }

  Future<void> _chooseShop() async {
    final s = await btPickShop(context, routeId: _routeId);
    if (s == null || !mounted) return;
    _setShop(s);
  }

  // ---------------------------------------------------------------- save

  Future<void> _saveOrder() async {
    if (_busy) return;
    if (_shop == null && _name.text.trim().isEmpty) return _askName(Loc.t('Write the shopkeeper name', 'دکاندار کا نام لکھیں'));
    if (_cart.isEmpty) return agToast(context, Loc.t('Add items first', 'پہلے آئٹم لکھیں'));
    var day = widget.order?.day ?? AgencyRepository.dayStart(DateTime.now().add(const Duration(days: 1)));
    final note = TextEditingController(text: widget.order?.note ?? '');
    final ok = await btForm(
      context,
      title: _name.text.trim(),
      fields: (ctx, setD) => [
        Text('${Loc.t('Order total', 'آرڈر کی رقم')}: ${slipMoney(_subtotal)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        OutlinedButton.icon(
          icon: const Icon(Icons.event, size: 18),
          label: Text('${Loc.t('Deliver on', 'پہنچانا ہے')}: ${slipDate(DateTime.fromMillisecondsSinceEpoch(day))}'),
          onPressed: () async {
            final now = DateTime.now();
            final d = DateTime.fromMillisecondsSinceEpoch(day);
            final x = await showDatePicker(
                context: ctx,
                initialDate: d.isBefore(DateTime(now.year, now.month, now.day)) ? now : d,
                firstDate: DateTime(now.year, now.month, now.day),
                lastDate: now.add(const Duration(days: 60)));
            if (x != null) setD(() => day = AgencyRepository.dayStart(x));
          },
        ),
        TextField(controller: note, decoration: agDec(Loc.t('Note (optional)', 'نوٹ (اختیاری)'))),
      ],
      save: () async {
        final s = (await _shopNow())!;
        await _repo.saveOrder(id: widget.order?.id, shop: s.name, shopKey: s.key, routeId: _routeId, lines: _lines, day: day, note: note.text);
      },
      ok: Loc.t('Save order', 'آرڈر محفوظ کریں'),
    );
    if (ok && mounted) {
      agToast(context, Loc.t('Order saved', 'آرڈر محفوظ ہو گیا'));
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _bill() async {
    if (_busy) return;
    if (_cart.isEmpty) return agToast(context, Loc.t('Add items first', 'پہلے آئٹم لکھیں'));
    // Gaari / godown se zyada: aksar load ya qty likhne ki ghalti.
    final need = {..._cart};
    for (final f in _free) {
      need[f.item.code] = (need[f.item.code] ?? 0) + f.qty;
    }
    final over = [for (final e in need.entries) if (e.value > _have(_map[e.key]!) + 1e-6) _map[e.key]!];
    if (over.isNotEmpty) {
      final where = _loadId.isNotEmpty ? Loc.t('on the van', 'گاڑی پر') : Loc.t('in godown', 'گودام میں');
      final text = [for (final i in over) '${i.product.name}: ${btText(_have(i), i)}'].join('\n');
      if (_loadId.isNotEmpty && _limits != null && !_limits!.overVan) return agToast(context, '${Loc.t('Not enough stock $where', '$where اتنا مال نہیں')}\n$text');
      final ok = await agConfirm(context, Loc.t('Not enough stock $where', '$where اتنا مال نہیں'), text, Loc.t('Sell anyway', 'پھر بھی سیل کریں'));
      if (!ok || !mounted) return;
    }
    final pay = await showModalBottomSheet<_Pay>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PaySheet(
          subtotal: _subtotal,
          shop: _shop,
          discount: widget.order?.discount ?? 0,
          maxDiscount: _limits == null ? null : _subtotal * _limits!.discountPct / 100),
    );
    if (pay == null || !mounted) return;
    final due = pay.total - pay.paid;
    if (due > 0.009 && _shop == null && _name.text.trim().isEmpty) {
      return _askName(Loc.t('Write the shopkeeper name for udhaar', 'ادھار کے لیے دکاندار کا نام لکھیں'));
    }
    if (due > 0.009 && _shop != null && !await _riskOk()) return;
    if (mounted) await _save(pay);
  }

  /// Purana baqi late ho to poocho (ya sirf Admin / Manager).
  Future<bool> _riskOk() async {
    final r = await loadCreditRiskByName(_shop!.name);
    if (!r.risky) return true;
    final may = await CreditOverridePolicy.currentUserMayOverride();
    if (!mounted) return false;
    final text = [
      if (r.lateAmount > 0.009) Loc.t('${slipMoney(r.lateAmount)} is late by ${r.maxDaysLate} days.', '${slipMoney(r.lateAmount)} ${r.maxDaysLate} دن سے لیٹ ہے۔'),
      if (r.promiseBroken) Loc.t('Last payment promise was broken.', 'پچھلا وعدہ پورا نہیں ہوا۔'),
      if (!may) Loc.t('Only Admin / Manager can give more udhaar.', 'مزید ادھار صرف ایڈمن / مینیجر دے سکتا ہے۔'),
    ].join('\n');
    if (!may) {
      await showDialog<void>(context: context, builder: (c) => AlertDialog(title: Text(_shop!.name), content: Text(text), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))]));
      return false;
    }
    return agConfirm(context, Loc.t('Old dues pending', 'پرانا بقایا باقی ہے'), text, Loc.t('Give udhaar', 'ادھار دیں'));
  }

  Future<void> _save(_Pay pay, {bool override = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final lines = _lines, free = _free;
    try {
      final shop = await _shopNow();
      final c = shop?.customer;
      final due = pay.total - pay.paid;
      final days = effectiveDueDays(customerDays: c?.dueDays ?? 0, shopDays: parseShopDueDays(await UserRepository.instance.getSetting(kDueDaysSetting)));
      final invoice = await _repo.saveBill(
        shop: shop?.name ?? '',
        shopKey: shop?.key ?? '',
        routeId: _routeId,
        loadId: _loadId,
        orderId: widget.order?.id ?? '',
        lines: lines,
        free: free,
        discount: pay.discount,
        paid: pay.paid,
        method: pay.method,
        saleType: rateModeName(_mode),
        dueDateMillis: due > 0.009 && days > 0 ? AgencyRepository.dayStart(DateTime.now().add(Duration(days: days))) : 0,
        overrideCreditLimit: override,
      );
      if (!mounted) return;
      final sl = AgencyRepository.saleLines(lines, free, _map);
      final again = await BillPreviewScreen.open(
        context,
        BillDoc(
          isPurchase: false,
          ref: invoice,
          date: DateTime.now(),
          partyName: shop?.name ?? '',
          items: [for (final l in sl) BillItem(name: l.itemName, qty: l.qty, unit: l.unit, rate: l.unitPrice, amount: l.amount)],
          subtotal: _subtotal,
          discount: pay.discount,
          total: pay.total,
          paid: pay.paid,
          paymentMethod: pay.paid <= 0.009 ? 'Credit' : pay.method,
        ),
        showNewBill: widget.shop == null && widget.order == null,
        justSaved: true,
      );
      if (!mounted) return;
      if (again == 'new' && widget.shop == null && widget.order == null) {
        _cart.clear();
        _rates.clear();
        _shop = null;
        _phone.clear();
        setState(() => _ready = false);
        await _init();
      } else {
        Navigator.of(context).pop(true);
      }
    } on SaleCreditLimitException catch (e) {
      final may = Session.isAdminOrManager;
      if (!mounted) return;
      setState(() => _busy = false);
      final text = Loc.t('Limit ${slipMoney(e.creditLimit)}, balance will be ${slipMoney(e.projectedBalance)}.',
          'حد ${slipMoney(e.creditLimit)} ہے، بقایا ${slipMoney(e.projectedBalance)} ہو جائے گا۔');
      if (!may) return agToast(context, '$text ${Loc.t('Ask Admin / Manager.', 'ایڈمن / مینیجر سے پوچھیں۔')}');
      if (await agConfirm(context, Loc.t('Credit limit crossed', 'ادھار کی حد سے زیادہ'), text, Loc.t('Save anyway', 'پھر بھی محفوظ کریں')) && mounted) {
        await _save(pay, override: true);
      }
    } on SaleStockException catch (e) {
      if (mounted) agToast(context, e.message);
    } catch (e) {
      if (mounted) agToast(context, btError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final title = widget.order != null
        ? Loc.t('Deliver Order', 'آرڈر کا مال دیں')
        : widget.orderFirst
            ? Loc.t('New Order', 'نیا آرڈر')
            : Loc.t('Sale', 'سیل');
    if (_error != null || !_ready) {
      return Scaffold(
          backgroundColor: p.bg,
          appBar: agBar(title),
          body: _error != null ? AgEmpty(_error!, icon: Icons.error_outline) : const Center(child: CircularProgressIndicator()));
    }
    final sizes = <String>[];
    for (final i in _items) {
      if (!sizes.contains(i.size)) sizes.add(i.size);
    }
    final q = _query.toLowerCase();
    final show = [
      for (final i in _items)
        if ((_size.isEmpty || i.size == _size) && (q.isEmpty || i.product.matchesQuery(q))) i,
    ];
    final free = _free;
    return PopScope(
      canPop: _cart.isEmpty || _busy,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        final nav = Navigator.of(context);
        if (await agConfirm(context, Loc.t('Leave this?', 'چھوڑ دیں؟'), Loc.t('Items written here will be lost.', 'یہاں لکھے آئٹم ختم ہو جائیں گے۔'),
            Loc.t('Leave', 'چھوڑ دیں'), danger: true)) {
          nav.pop();
        }
      },
      child: Scaffold(
        backgroundColor: p.bg,
        appBar: agBar(title),
        bottomNavigationBar: _items.isEmpty ? null : _bottom(p, free),
        body: _items.isEmpty
            ? AgEmpty(Loc.t('No bottles yet.\nAdmin adds them from Bottles & Rates.', 'ابھی کوئی بوتل نہیں۔\nایڈمن "بوتلیں اور ریٹ" سے شامل کرے۔'), icon: Icons.local_drink_outlined)
            : btBody([
                _header(p),
                if (_items.length > 8) ...[
                  TextField(decoration: agDec(Loc.t('Search bottle', 'بوتل تلاش کریں'), icon: Icons.search), onChanged: (v) => setState(() => _query = v.trim())),
                  const SizedBox(height: 6),
                ],
                if (sizes.length > 1) AgChips<String>(options: [('', Loc.t('All', 'سب')), for (final s in sizes) (s, s)], selected: _size, onTap: (v) => setState(() => _size = v)),
                const SizedBox(height: 6),
                for (final i in show) _itemRow(p, i, free),
              ], padding: const EdgeInsets.fromLTRB(12, 12, 12, 16)),
      ),
    );
  }

  /// Dukandar ka naam: likhte hi purani dukanein samne; naya ho to sale ke saath khud khate mein.
  Widget _header(AppPalette p) {
    final s = _shop;
    final n = _name.text.trim();
    final q = n.toLowerCase();
    final hints = s != null || n.isEmpty
        ? const <BtShopRow>[]
        : ([for (final x in _shops) if ('${x.name} ${x.shop.area} ${x.customer.phone}'.toLowerCase().contains(q)) x]
              ..sort((a, b) => (a.name.toLowerCase().startsWith(q) ? 0 : 1).compareTo(b.name.toLowerCase().startsWith(q) ? 0 : 1)))
            .take(4)
            .toList();
    return AgCard(
      border: s == null ? p.teal : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: _name,
          focusNode: _nameFocus,
          textCapitalization: TextCapitalization.words,
          decoration: agDec(Loc.t('Shopkeeper name', 'دکاندار کا نام'), icon: Icons.storefront_outlined).copyWith(
            suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
              if (n.isEmpty) ContactPickButton(phone: _phone, name: _name),
              IconButton(tooltip: Loc.t('All shops', 'سب دکانیں'), icon: const Icon(Icons.list_alt), onPressed: _chooseShop),
            ]),
          ),
        ),
        for (final x in hints)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(x.name, style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark)),
            subtitle: x.shop.area.isEmpty ? null : Text(x.shop.area),
            trailing: x.due.abs() > 0.5 ? Text(slipMoney(x.due), style: TextStyle(fontWeight: FontWeight.w800, color: x.due > 0 ? p.red : p.teal)) : null,
            onTap: () => _setShop(x),
          ),
        if (s != null && s.due.abs() > 0.5)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${Loc.t('Old balance', 'پرانا بقایا')}: ${slipMoney(s.due)}', style: TextStyle(fontWeight: FontWeight.w800, color: s.due > 0 ? p.red : p.teal)),
          ),
        if (s == null && n.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(Loc.t('New shop: it will be added with this entry', 'نئی دکان: اس اندراج کے ساتھ خود شامل ہو جائے گی'),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.teal)),
          ),
          TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: agDec(Loc.t('Phone (optional)', 'فون (اختیاری)')).copyWith(suffixIcon: ContactPickButton(phone: _phone))),
        ],
        if (_loads.isNotEmpty) ...[
          const SizedBox(height: 10),
          btChoice<String>(
            Loc.t('Stock from', 'مال کہاں سے'),
            [('', Loc.t('Godown', 'گودام')), for (final l in _loads) (l.id, '${Loc.t('Van', 'گاڑی')}: ${l.salesman}')],
            _loadId,
            (v) async {
              _loadId = v;
              await _loadVan();
              if (mounted) setState(() {});
            },
          ),
        ],
      ]),
    );
  }

  Widget _itemRow(AppPalette p, BtItem i, List<BtFree> free) {
    final f = free.where((x) => x.item.code == i.code).firstOrNull;
    final have = _have(i);
    return AgCard(
      child: Row(children: [
        Expanded(
          child: InkWell(
            onTap: () => _editRate(i),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.product.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
              Text('${slipMoney(_rate(i))}${_rates.containsKey(i.code) ? ' ✎' : ''}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.teal)),
              Text(btText(have, i), style: TextStyle(fontSize: 12, color: have <= 0 ? p.red : p.textMuted)),
              if (f != null) Text('+ ${btText(f.qty, i)} ${Loc.t('free', 'مفت')}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: p.flatPurpleFg)),
            ]),
          ),
        ),
        BtStepper(item: i, qty: _cart[i.code] ?? 0, onChanged: (v) => _setQty(i, v)),
      ]),
    );
  }

  Widget _bottom(AppPalette p, List<BtFree> free) {
    final packs = _cart.entries.fold(0.0, (a, e) => a + e.value / _map[e.key]!.perPack);
    final freeBottles = free.fold(0.0, (a, f) => a + f.qty);
    // Sale aur order alag kaam: har screen par ek hi bara button. (Order ka maal dete waqt order badla bhi ja sakta hai.)
    final main = [
      if (widget.order != null) ...[
        Expanded(child: OutlinedButton(onPressed: _busy ? null : _saveOrder, child: Text(Loc.t('Change order', 'آرڈر بدلیں'), textAlign: TextAlign.center))),
        const SizedBox(width: 10),
      ],
      Expanded(
        flex: 2,
        child: widget.orderFirst
            ? FilledButton.icon(onPressed: _busy ? null : _saveOrder, icon: const Icon(Icons.event_note_outlined, size: 18), label: Text(Loc.t('Save Order', 'آرڈر محفوظ')))
            : FilledButton.icon(onPressed: _busy ? null : _bill, icon: const Icon(Icons.shopping_cart_checkout, size: 18), label: Text(Loc.t('Save Sale', 'سیل محفوظ کریں'))),
      ),
    ];
    return Material(
      color: p.cardWhite,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                child: Text(
                    '${btNum((packs * 10).round() / 10)} ${Loc.t('pack', 'پیک')}${freeBottles > 0 ? '  + ${btNum(freeBottles)} ${Loc.t('btl free', 'بوتل مفت')}' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.textMuted, fontWeight: FontWeight.w700)),
              ),
              Text(slipMoney(_subtotal), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: p.textDark)),
            ]),
            const SizedBox(height: 8),
            Row(children: main),
          ]),
        ),
      ),
    );
  }
}

class _Pay {
  const _Pay(this.discount, this.total, this.paid, this.method);
  final double discount, total, paid;
  final String method;
}

class _PaySheet extends StatefulWidget {
  const _PaySheet({required this.subtotal, required this.shop, this.discount = 0, this.maxDiscount});
  final double subtotal, discount;

  /// null = koi had nahi (malik / manager).
  final double? maxDiscount;
  final BtShopRow? shop;

  @override
  State<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<_PaySheet> {
  late final _disc = TextEditingController(text: widget.discount > 0 ? btNum(widget.discount) : '');
  final _paid = TextEditingController();
  String _method = 'Cash';

  /// "Kuch payment, kuch baqi" chuna: raqam ka khana khula.
  bool _some = false;

  BillTotals get _t => DiscountCalculator.compute(widget.subtotal, agNum(_disc), agNum(_paid));

  @override
  void dispose() {
    _disc.dispose();
    _paid.dispose();
    super.dispose();
  }

  void _done(double paid) {
    final t = _t;
    if (agNum(_disc) > widget.subtotal) return agToast(context, Loc.t('Discount is more than the bill', 'رعایت بل سے زیادہ ہے'));
    if (paid > t.total + 0.5) {
      return agToast(context, Loc.t('More than the bill. Write old payment with Receive.', 'بل سے زیادہ ہے۔ پرانی رقم "وصولی" سے لکھیں۔'));
    }
    Navigator.pop(context, _Pay(t.discount, t.total, paid > t.total ? t.total : paid, _method));
  }

  Widget _choice(AppPalette p, IconData icon, String title, String sub, Color color, VoidCallback onTap, {bool on = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: on ? color.withValues(alpha: 0.12) : p.cardWhite,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: color, width: on ? 2 : 1.2)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Icon(icon, color: color, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textDark)),
                    Text(sub, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                  ]),
                ),
                Icon(on ? Icons.expand_less : Icons.chevron_right, color: p.textMuted),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final t = _t;
    final paid = agNum(_paid), due = t.total - paid;
    final old = widget.shop?.due ?? 0;
    final most = widget.maxDiscount;
    Widget line(String k, double v, Color c, {bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(k, style: TextStyle(fontSize: big ? 15.5 : 14, fontWeight: FontWeight.w700, color: p.textDark))),
            Text(slipMoney(v), style: TextStyle(fontSize: big ? 18 : 15, fontWeight: FontWeight.w900, color: c)),
          ]),
        );
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(slipMoney(t.total), textAlign: TextAlign.center, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: p.textDark)),
          if (old.abs() > 0.5)
            Text('${Loc.t('Old balance', 'پرانا بقایا')}: ${slipMoney(old)}', textAlign: TextAlign.center, style: TextStyle(color: old > 0 ? p.red : p.teal, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          if (most == null || most >= 1 || widget.discount > 0) ...[
            AgNumField(_disc, most == null ? Loc.t('Discount (Rs)', 'رعایت (روپے)') : Loc.t('Discount (up to Rs ${most.floor()})', 'رعایت (${most.floor()} روپے تک)'),
                onChanged: (_) => setState(() {})),
            const SizedBox(height: 10),
          ],
          btChoice(Loc.t('Paid by', 'رقم کیسے ملی'), [('Cash', Loc.t('Cash', 'نقد')), ('Bank', Loc.t('Bank / JazzCash', 'بینک / جیز کیش'))], _method, (v) => setState(() => _method = v)),
          const SizedBox(height: 14),
          _choice(p, Icons.check_circle_outline, Loc.t('Full paid', 'پوری رقم ملی'), Loc.t('Nothing left', 'کچھ باقی نہیں'), p.teal, () => _done(t.total)),
          _choice(p, Icons.pie_chart_outline, Loc.t('Some paid, some left', 'کچھ رقم ملی، کچھ باقی'), Loc.t('Write what he paid, the rest goes on udhaar', 'جتنی ملی لکھیں، باقی ادھار'),
              p.flatAmberFg, () => setState(() => _some = !_some), on: _some),
          if (_some)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AgNumField(_paid, Loc.t('Paid now (Rs)', 'ابھی کتنی رقم ملی (روپے)'), autofocus: true, onChanged: (_) => setState(() {})),
                const SizedBox(height: 8),
                line(Loc.t('Bill', 'بل'), t.total, p.textDark),
                line(Loc.t('Paid now', 'ابھی ملی'), paid, p.flatTealFg),
                line(Loc.t('Left (udhaar)', 'باقی (ادھار)'), due > 0 ? due : 0, p.red, big: true),
                if (old.abs() > 0.5) line(Loc.t('With old balance', 'پرانے بقایا سمیت'), old + (due > 0 ? due : 0), p.textDark),
                const SizedBox(height: 8),
                FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    onPressed: paid > 0 ? () => _done(paid) : null,
                    child: Text(Loc.t('Save Sale', 'سیل محفوظ کریں'))),
              ]),
            ),
          _choice(p, Icons.schedule, Loc.t('All udhaar', 'سارا ادھار'), Loc.t('Nothing paid now', 'ابھی کوئی رقم نہیں ملی'), p.red, () => _done(0)),
        ]),
      ),
    );
  }
}
