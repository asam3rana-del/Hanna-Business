import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/agency_repository.dart';
import '../models/agency.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipMoney;
import 'ag_ui.dart';
import 'contact_pick_button.dart';

/// Agency screens ke mushtarka hisse.

/// "12 pack + 3" — list aur card mein.
String btText(double smallest, BtItem i) {
  final (n, r) = btSplit(smallest.abs(), i.perPack);
  final minus = smallest < -1e-6 ? '-' : '';
  if (i.perPack <= 1) return '$minus$n ${Loc.t('btl', 'بوتل')}';
  return [
    if (n > 0 || r == 0) '$minus$n ${Loc.t('pack', 'پیک')}',
    if (r > 0) '${n > 0 ? '' : minus}${btNum(r)} ${Loc.t('btl', 'بوتل')}',
  ].join(' + ');
}

String btDay(int d) => switch (d) {
      1 => Loc.t('Mon', 'پیر'),
      2 => Loc.t('Tue', 'منگل'),
      3 => Loc.t('Wed', 'بدھ'),
      4 => Loc.t('Thu', 'جمعرات'),
      5 => Loc.t('Fri', 'جمعہ'),
      6 => Loc.t('Sat', 'ہفتہ'),
      _ => Loc.t('Sun', 'اتوار'),
    };

Widget btBody(List<Widget> children, {Future<void> Function()? onRefresh, EdgeInsets? padding}) {
  final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding ?? const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: children);
  return Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860),
      child: onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh, child: list),
    ),
  );
}

/// Data laao, intezar / ghalti khud dikhao, wapas aane par taza.
class BtLoader<T> extends StatefulWidget {
  const BtLoader({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;

  @override
  State<BtLoader<T>> createState() => _BtLoaderState<T>();
}

class _BtLoaderState<T> extends State<BtLoader<T>> {
  T? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await widget.load();
      if (mounted) {
        setState(() {
          _data = d;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = agError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (_error != null && d == null) return Scaffold(appBar: agBar(''), body: AgEmpty(_error!, icon: Icons.error_outline));
    if (d == null) {
      return Scaffold(backgroundColor: ThemeManager.palette.bg, appBar: agBar(''), body: const Center(child: CircularProgressIndicator()));
    }
    return widget.builder(context, d, _load);
  }
}

Future<T?> btPush<T>(BuildContext context, Widget w) => Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => w));

/// Kaam karo; ghalti ho to toast. true = ho gaya.
Future<bool> btTry(BuildContext context, Future<void> Function() f) async {
  try {
    await f();
    return true;
  } catch (e) {
    if (context.mounted) agToast(context, btError(e));
    return false;
  }
}

/// [StockAdjustmentException] jaisi apni ghaltiyon ka bhi saaf matn.
String btError(Object e) => agError(e);

/// Ek choti form wali dialog. [save] ghalti phenke to dialog khuli rehti hai.
Future<bool> btForm(
  BuildContext context, {
  required String title,
  required List<Widget> Function(BuildContext ctx, StateSetter setD) fields,
  required Future<void> Function() save,
  String? ok,
}) async {
  var busy = false;
  String? error;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final w in fields(ctx, setD)) Padding(padding: const EdgeInsets.only(bottom: 10, top: 2), child: w),
                  if (error != null) Text(error!, style: TextStyle(color: ThemeManager.palette.red, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: busy ? null : () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setD(() => busy = true);
                        try {
                          await save();
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          if (ctx.mounted) {
                            setD(() {
                              busy = false;
                              error = btError(e);
                            });
                          }
                        }
                      },
                child: Text(ok ?? Loc.t('Save', 'محفوظ کریں')),
              ),
            ],
          ),
        ),
      ) ??
      false;
}

Widget btChoice<T>(String label, List<(T, String)> options, T value, ValueChanged<T> onChanged) => InputDecorator(
      decoration: agDec(label),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: options.any((o) => o.$1 == value) ? value : options.first.$1,
          isExpanded: true,
          isDense: true,
          items: [for (final o in options) DropdownMenuItem(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis))],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );

/// Naya salesman: naam aur phone (contacts se bhi). null = cancel.
Future<String?> btNewSalesman(BuildContext context) async {
  final n = TextEditingController(), phone = TextEditingController();
  final ok = await btForm(
    context,
    title: Loc.t('Add Salesman', 'سیلز مین شامل کریں'),
    fields: (_, __) => [
      TextField(controller: n, autofocus: true, textCapitalization: TextCapitalization.words, decoration: agDec(Loc.t('Salesman name *', 'سیلز مین کا نام *'))),
      TextField(
          controller: phone,
          keyboardType: TextInputType.phone,
          decoration: agDec(Loc.t('Phone (optional)', 'فون (اختیاری)')).copyWith(suffixIcon: ContactPickButton(phone: phone, name: n))),
    ],
    save: () => AgencyRepository.instance.addSalesman(n.text, phone: phone.text),
  );
  return ok ? n.text.trim() : null;
}

/// Salesman chunein, naya add karein ya list se hatayein (add / hatana sirf admin / manager).
class BtSalesmanField extends StatefulWidget {
  const BtSalesmanField(this.controller, this.label, {super.key, this.onPick});
  final TextEditingController controller;
  final String label;
  final VoidCallback? onPick;

  @override
  State<BtSalesmanField> createState() => _BtSalesmanFieldState();
}

class _BtSalesmanFieldState extends State<BtSalesmanField> {
  List<String> _men = const [];

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_redraw);
    _load();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final l = await AgencyRepository.instance.salesmen();
    if (mounted) setState(() => _men = l);
  }

  void _pick(String n) {
    widget.controller.text = n;
    widget.onPick?.call();
  }

  Future<void> _add() async {
    final n = await btNewSalesman(context);
    if (n == null || !mounted) return;
    await _load();
    _pick(n);
  }

  Future<void> _remove(String n) async {
    if (!await agConfirm(
            context,
            Loc.t('Remove $n?', '$n کو ہٹائیں؟'),
            Loc.t('Only leaves this list. Old bills and accounts stay as they are.', 'صرف اس لسٹ سے ہٹے گا۔ پرانے بل اور حساب ویسے ہی رہیں گے۔'),
            Loc.t('Remove', 'ہٹائیں'),
            danger: true) ||
        !mounted) {
      return;
    }
    if (!await btTry(context, () => AgencyRepository.instance.removeSalesman(n)) || !mounted) return;
    if (AgencyRepository.same(widget.controller.text, n)) _pick('');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final office = Session.isAdminOrManager;
    final now = widget.controller.text.trim();
    return InputDecorator(
      decoration: agDec(widget.label),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (now.isNotEmpty && !_men.any((m) => AgencyRepository.same(m, now)))
          InputChip(label: Text(now), selected: true, onDeleted: () => _pick(''), deleteButtonTooltipMessage: Loc.t('Clear', 'صاف کریں')), // purana naam, ab list mein nahi
        if (_men.isEmpty)
          Text(Loc.t('No salesman yet', 'ابھی کوئی سیلز مین نہیں'), style: TextStyle(fontSize: 13, color: p.textMuted)),
        Wrap(spacing: 6, runSpacing: 2, children: [
          for (final m in _men)
            InputChip(
              label: Text(m),
              showCheckmark: true,
              selected: AgencyRepository.same(m, now),
              onSelected: (v) => _pick(v ? m : ''),
              onDeleted: office ? () => _remove(m) : null,
              deleteButtonTooltipMessage: Loc.t('Remove from list', 'لسٹ سے ہٹائیں'),
            ),
          if (office)
            ActionChip(avatar: Icon(Icons.person_add_alt_1_outlined, size: 18, color: p.teal), label: Text(Loc.t('Add Salesman', 'سیلز مین شامل کریں')), onPressed: _add),
        ]),
      ]),
    );
  }
}

/// [-] 12 [+]  — tap = pack / bottle likhein.
class BtStepper extends StatelessWidget {
  const BtStepper({super.key, required this.item, required this.qty, required this.onChanged, this.title});
  final BtItem item;
  final double qty;
  final ValueChanged<double> onChanged;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final on = qty > 0;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        tooltip: Loc.t('Less', 'کم'),
        onPressed: on ? () => onChanged(qty - item.perPack < 0 ? 0 : qty - item.perPack) : null,
        icon: Icon(Icons.remove_circle_outline, color: on ? p.red : p.border),
      ),
      InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          final v = await btAskQty(context, item, qty, title: title);
          if (v != null) onChanged(v);
        },
        child: Container(
          constraints: const BoxConstraints(minWidth: 52, minHeight: 40),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
              color: on ? p.flatTealBg : p.fieldFill, borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? p.teal : p.border)),
          child: Text(btQty(qty, item.perPack),
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: on ? p.flatTealFg : p.textMuted)),
        ),
      ),
      IconButton(
        tooltip: Loc.t('More', 'زیادہ'),
        onPressed: () => onChanged(qty + item.perPack),
        icon: Icon(Icons.add_circle, color: p.teal),
      ),
    ]);
  }
}

/// Pack aur khuli bottle likhne ki dialog. null = cancel.
Future<double?> btAskQty(BuildContext context, BtItem i, double qty, {String? title}) async {
  final (n, r) = btSplit(qty, i.perPack);
  final packs = TextEditingController(text: n > 0 ? '$n' : ''), loose = TextEditingController(text: r > 0 ? btNum(r) : '');
  double? out;
  final ok = await btForm(
    context,
    title: title ?? i.product.name,
    fields: (_, __) => [
      AgNumField(packs, i.perPack > 1 ? Loc.t('Packs (1 = ${btNum(i.perPack)} bottles)', 'پیک (1 = ${btNum(i.perPack)} بوتل)') : Loc.t('Bottles', 'بوتلیں'),
          autofocus: true),
      if (i.perPack > 1) AgNumField(loose, Loc.t('Loose bottles', 'کھلی بوتلیں')),
    ],
    save: () async {
      final a = agNum(packs), b = agNum(loose);
      if (a != a.roundToDouble() || b != b.roundToDouble()) throw ArgumentError('Poora adad likhein');
      out = a * i.perPack + b;
    },
    ok: Loc.t('OK', 'ٹھیک ہے'),
  );
  return ok ? out : null;
}

/// Naqad ka sawal: raqam + cash / bank. true = ho gaya.
Future<bool> btMoney(BuildContext context, String title,
    {double suggested = 0, bool bank = true, String? hint, required Future<void> Function(double amount, String method, String note) save}) {
  final amount = TextEditingController(text: suggested > 0.5 ? btNum(suggested.roundToDouble()) : '');
  final note = TextEditingController();
  var method = 'cash';
  return btForm(
    context,
    title: title,
    fields: (_, setD) => [
      if (hint != null) Text(hint, style: TextStyle(color: ThemeManager.palette.textMuted)),
      AgNumField(amount, Loc.t('Amount (Rs)', 'رقم (روپے)'), autofocus: true),
      if (bank)
        btChoice(Loc.t('How', 'کیسے'), [('cash', Loc.t('Cash', 'نقد')), ('bank', Loc.t('Bank / JazzCash', 'بینک / جیز کیش'))], method,
            (v) => setD(() => method = v)),
      TextField(controller: note, decoration: agDec(Loc.t('Note (optional)', 'نوٹ (اختیاری)'))),
    ],
    save: () => save(agNum(amount), method, note.text),
  );
}

Future<void> btCall(String phone) async {
  final d = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (d.isEmpty) return;
  try {
    await launchUrl(Uri(scheme: 'tel', path: d));
  } catch (_) {} // PC par dialer nahi
}

/// Nayi dukaan. null = cancel.
Future<BtShopRow?> btNewShop(BuildContext context, {String routeId = '', String name = ''}) async {
  final routes = await AgencyRepository.instance.routes();
  if (!context.mounted) return null;
  final n = TextEditingController(text: name), phone = TextEditingController(), area = TextEditingController();
  final opening = TextEditingController(), limit = TextEditingController();
  var route = routeId;
  BtShopRow? out;
  await btForm(
    context,
    title: Loc.t('New Shop', 'نئی دکان'),
    fields: (_, setD) => [
      TextField(controller: n, autofocus: true, textCapitalization: TextCapitalization.words, decoration: agDec(Loc.t('Shop name *', 'دکان کا نام *'))),
      TextField(controller: phone, keyboardType: TextInputType.phone, decoration: agDec(Loc.t('Phone', 'فون')).copyWith(suffixIcon: ContactPickButton(phone: phone, name: n))),
      TextField(controller: area, decoration: agDec(Loc.t('Area / address', 'علاقہ / پتہ'))),
      btChoice(Loc.t('Route', 'روٹ'), [('', Loc.t('No route', 'کوئی روٹ نہیں')), for (final r in routes) (r.id, r.name)], route, (v) => setD(() => route = v)),
      if (Session.isAdminOrManager) ...[
        AgNumField(opening, Loc.t('Old balance (they owe)', 'پرانا بقایا (دینا ہے)')),
        AgNumField(limit, Loc.t('Credit limit (0 = no limit)', 'ادھار کی حد (0 = کوئی حد نہیں)')),
      ],
    ],
    save: () async => out = await AgencyRepository.instance.addShop(
        name: n.text, phone: phone.text, area: area.text, routeId: route, opening: agNum(opening), limit: agNum(limit)),
  );
  return out;
}

/// Dukaan chunne ki list (search, route pehle).
Future<BtShopRow?> btPickShop(BuildContext context, {String routeId = '', String? title}) async {
  final all = await AgencyRepository.instance.shops();
  if (!context.mounted) return null;
  var query = '';
  return showModalBottomSheet<BtShopRow>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final p = ThemeManager.palette;
      final q = query.toLowerCase();
      final l = [
        for (final s in all)
          if (q.isEmpty || '${s.name} ${s.shop.area} ${s.customer.phone}'.toLowerCase().contains(q)) s,
      ]..sort((a, b) => (a.shop.routeId == routeId ? 0 : 1).compareTo(b.shop.routeId == routeId ? 0 : 1));
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.75,
            child: Column(children: [
              Text(title ?? Loc.t('Choose shop', 'دکان چنیں'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: TextField(decoration: agDec(Loc.t('Search name, area, phone', 'نام، علاقہ، فون'), icon: Icons.search), onChanged: (v) => setS(() => query = v.trim())),
              ),
              Expanded(
                child: ListView(children: [
                  ListTile(
                    leading: Icon(Icons.add_business_outlined, color: p.teal),
                    title: Text(Loc.t('New shop', 'نئی دکان'), style: TextStyle(color: p.teal, fontWeight: FontWeight.w800)),
                    onTap: () async {
                      final s = await btNewShop(ctx, routeId: routeId, name: query);
                      if (s != null && ctx.mounted) Navigator.pop(ctx, s);
                    },
                  ),
                  for (final s in l.take(200))
                    ListTile(
                      title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: s.shop.area.isEmpty ? null : Text(s.shop.area, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: s.due.abs() < 0.5
                          ? null
                          : Text(slipMoney(s.due), style: TextStyle(fontWeight: FontWeight.w800, color: s.due > 0 ? p.red : p.teal)),
                      onTap: () => Navigator.pop(ctx, s),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      );
    }),
  );
}
