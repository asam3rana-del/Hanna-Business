import 'package:flutter/material.dart';

import '../db/agency_repository.dart';
import '../models/agency.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipDate, slipDateTime, slipMoney;
import '../widgets/ag_ui.dart';
import '../widgets/bt_ui.dart';
import 'bt_bill_screen.dart';

DateTime _at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

/// Gaariyan: kaun si bahar hai, kis ka hisaab baqi hai, aur salesman ke zimme kitna.
class BtLoadsScreen extends StatelessWidget {
  const BtLoadsScreen({super.key});

  @override
  Widget build(BuildContext context) => BtLoader(
        load: () async {
          final repo = AgencyRepository.instance;
          final office = Session.isAdminOrManager;
          final all = [for (final l in await repo.loads()) if (office || AgencyRepository.same(l.salesman, AgencyRepository.me())) l];
          final open = [for (final l in all) if (!l.closed) await repo.view(l)];
          final owe = <String, double>{};
          for (final d in await repo.dues()) {
            if (!office && !AgencyRepository.same(d.salesman, AgencyRepository.me())) continue;
            final k = owe.keys.where((x) => AgencyRepository.same(x, d.salesman)).firstOrNull ?? d.salesman;
            owe[k] = (owe[k] ?? 0) + d.total;
          }
          return (open, [for (final l in all) if (l.closed) l], owe, {for (final r in await repo.routes(withDeleted: true)) r.id: r.name});
        },
        builder: (context, d, reload) {
          final p = ThemeManager.palette;
          final (open, closed, owe, routes) = d;
          final office = Session.isAdminOrManager;
          Future<void> go(Widget w) async {
            await btPush(context, w);
            reload();
          }

          final debts = owe.entries.where((e) => e.value.abs() > 0.5).toList();
          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(Loc.t('Vans', 'گاڑیاں')),
            floatingActionButton: office
                ? FloatingActionButton.extended(
                    onPressed: () => go(const BtLoadFormScreen()), icon: const Icon(Icons.local_shipping_outlined), label: Text(Loc.t('Load a Van', 'گاڑی لوڈ کریں')))
                : null,
            body: open.isEmpty && closed.isEmpty
                ? AgEmpty(
                    office
                        ? Loc.t('No van loaded yet.\nLoad it in the morning, settle it in the evening.', 'ابھی کوئی گاڑی لوڈ نہیں۔\nصبح لوڈ کریں، شام کو حساب بند کریں۔')
                        : Loc.t('No van is loaded in your name yet.', 'ابھی آپ کے نام کوئی گاڑی لوڈ نہیں۔'),
                    icon: Icons.local_shipping_outlined)
                : btBody([
                    if (open.isNotEmpty) AgSection(Loc.t('Out now', 'ابھی باہر')),
                    for (final v in open)
                      AgCard(
                        border: p.teal,
                        onTap: () => go(BtLoadScreen(id: v.load.id)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Icon(Icons.local_shipping, color: p.teal),
                            const SizedBox(width: 10),
                            Expanded(child: Text(v.load.salesman, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textDark))),
                            Text(slipDate(_at(v.load.at)), style: TextStyle(fontSize: 12.5, color: v.load.at < AgencyRepository.dayStart() ? p.red : p.textMuted)),
                          ]),
                          if (v.load.vehicle.isNotEmpty || routes[v.load.routeId] != null)
                            Text([if (v.load.vehicle.isNotEmpty) v.load.vehicle, if (routes[v.load.routeId] != null) routes[v.load.routeId]!].join('  •  '),
                                style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                          const SizedBox(height: 10),
                          AgFigures([
                            (Loc.t('Loaded', 'لوڈ'), btNum((v.packs(v.load.lines) * 10).round() / 10), null),
                            (Loc.t('Sold', 'بکا'), btNum((v.packs(v.sold) * 10).round() / 10), null),
                            (Loc.t('Cash', 'کیش'), slipMoney(v.cashDue), null),
                          ]),
                        ]),
                      ),
                    if (debts.isNotEmpty) AgSection(Loc.t('Salesman owes (short)', 'سیلز مین کے ذمے (کمی)')),
                    for (final e in debts)
                      AgCard(
                        child: Row(children: [
                          Expanded(child: Text(e.key, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark))),
                          Text(slipMoney(e.value), style: TextStyle(fontWeight: FontWeight.w900, color: e.value > 0 ? p.red : p.teal)),
                          if (office && e.value > 0.5)
                            TextButton(
                                onPressed: () async {
                                  if (await btMoney(context, Loc.t('${e.key} paid back', '${e.key} نے واپس کیا'),
                                      suggested: e.value, save: (a, m, n) => AgencyRepository.instance.recover(e.key, a, method: m, note: n))) {
                                    reload();
                                  }
                                },
                                child: Text(Loc.t('Receive', 'وصولی'))),
                        ]),
                      ),
                    if (closed.isNotEmpty) AgSection(Loc.t('Settled', 'حساب بند')),
                    for (final l in closed.take(60))
                      AgCard(
                        onTap: () => go(BtLoadScreen(id: l.id)),
                        child: Row(children: [
                          Icon(Icons.task_alt, color: p.textMuted, size: 20),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(l.salesman, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                              Text(slipDate(_at(l.at)), style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                            ]),
                          ),
                          if (l.short.isNotEmpty || l.cashShort > 0)
                            Text(Loc.t('SHORT', 'کمی'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: p.red))
                          else
                            Text(Loc.t('OK', 'ٹھیک'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: p.teal)),
                        ]),
                      ),
                  ], onRefresh: reload),
          );
        },
      );
}

/// Subah: gaari par kya charha.
class BtLoadFormScreen extends StatefulWidget {
  const BtLoadFormScreen({super.key, this.edit, this.prefill = const {}, this.routeId = ''});
  final BtLoad? edit;
  final Map<String, double> prefill;
  final String routeId;

  @override
  State<BtLoadFormScreen> createState() => _BtLoadFormScreenState();
}

class _BtLoadFormScreenState extends State<BtLoadFormScreen> {
  late final _man = TextEditingController(text: widget.edit?.salesman ?? '');
  late final _car = TextEditingController(text: widget.edit?.vehicle ?? '');
  late final Map<String, double> _qty = {...(widget.edit?.lines ?? widget.prefill)};
  late String _route = widget.edit?.routeId ?? widget.routeId;
  List<BtItem>? _items;
  List<BtRoute> _routes = const [];
  List<String> _men = const [];
  Map<String, double> _free = const {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await btTry(context, () async {
      final repo = AgencyRepository.instance;
      final items = await repo.items();
      final vans = await repo.onVans(except: widget.edit?.id);
      final gone = widget.edit == null ? const <String, double>{} : (await repo.view(widget.edit!)).sold;
      _routes = await repo.routes();
      _men = await btSalesmen();
      _free = {for (final i in items) i.code: i.product.stock - (vans[i.code] ?? 0) + (gone[i.code] ?? 0)};
      final r = _routes.where((r) => r.id == _route).firstOrNull;
      if (_man.text.isEmpty && r != null) _man.text = r.salesman;
      if (mounted) setState(() => _items = items);
    });
  }

  @override
  void dispose() {
    _man.dispose();
    _car.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await btTry(
        context,
        () => AgencyRepository.instance
            .saveLoad(id: widget.edit?.id, salesman: _man.text, vehicle: _car.text, routeId: _route, lines: _qty, note: widget.edit?.note ?? ''));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final items = _items;
    final map = {for (final i in items ?? const <BtItem>[]) i.code: i};
    final packs = _qty.entries.fold(0.0, (a, e) => a + e.value / (map[e.key]?.perPack ?? 1));
    final value = _qty.entries.fold(0.0, (a, e) => a + e.value / (map[e.key]?.perPack ?? 1) * (map[e.key]?.product.salePrice ?? 0));
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(widget.edit == null ? Loc.t('Load a Van', 'گاڑی لوڈ کریں') : Loc.t('Change Load', 'لوڈ بدلیں')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: _busy || items == null ? null : _save,
              icon: const Icon(Icons.local_shipping_outlined),
              label: FittedBox(child: Text('${Loc.t('Save load', 'لوڈ محفوظ کریں')}  •  ${btNum(packs)} ${Loc.t('pack', 'پیک')}  •  ${slipMoney(value)}'))),
        ),
      ),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : btBody([
              if (widget.edit == null)
                BtNameField(_man, Loc.t('Salesman *', 'سیلز مین *'), _men, onPick: () => setState(() {}))
              else
                Text(widget.edit!.salesman, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.textDark)),
              const SizedBox(height: 10),
              if (_routes.isNotEmpty) ...[
                btChoice(Loc.t('Route', 'روٹ'), [('', '—'), for (final r in _routes) (r.id, r.name)], _route, (v) {
                  setState(() {
                    _route = v;
                    final r = _routes.where((r) => r.id == v).firstOrNull;
                    if (widget.edit == null && _man.text.trim().isEmpty && r != null) _man.text = r.salesman;
                  });
                }),
                const SizedBox(height: 10),
              ],
              TextField(controller: _car, decoration: agDec(Loc.t('Vehicle (optional)', 'گاڑی (اختیاری)'), hint: 'Shehzore LES-1234')),
              const SizedBox(height: 12),
              if (items.isEmpty) AgEmpty(Loc.t('Add bottles first.', 'پہلے بوتلیں شامل کریں۔'), icon: Icons.local_drink_outlined),
              for (final i in items)
                AgCard(
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(i.product.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                        Text('${Loc.t('Godown', 'گودام')}: ${btText(_free[i.code] ?? 0, i)}',
                            style: TextStyle(fontSize: 12.5, color: (_qty[i.code] ?? 0) > (_free[i.code] ?? 0) + 1e-6 ? p.red : p.textMuted)),
                      ]),
                    ),
                    BtStepper(item: i, qty: _qty[i.code] ?? 0, onChanged: (v) => setState(() => v > 0 ? _qty[i.code] = v : _qty.remove(i.code))),
                  ]),
                ),
            ], padding: const EdgeInsets.all(12)),
    );
  }
}

/// Ek gaari: maal, bill, cash — aur shaam ka hisaab.
class BtLoadScreen extends StatelessWidget {
  const BtLoadScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => BtLoader(
        load: () async {
          final repo = AgencyRepository.instance;
          final l = await repo.load(id);
          if (l == null) throw StateError('Gaari nahi mili');
          final r = (await repo.routes(withDeleted: true)).where((r) => r.id == l.routeId).firstOrNull;
          return (await repo.view(l), await repo.tripMoney(await repo.trips(id)), r?.name ?? '');
        },
        builder: (context, d, reload) {
          final p = ThemeManager.palette;
          final (v, money, route) = d;
          final l = v.load;
          final office = Session.isAdminOrManager;
          Future<void> go(Widget w) async {
            await btPush(context, w);
            reload();
          }

          final items = [for (final i in v.items.values) if (v.codes.contains(i.code)) i];
          Widget kv(String k, double a, {bool strong = false, Color? c}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(child: Text(k, style: TextStyle(color: strong ? p.textDark : p.textMuted, fontWeight: strong ? FontWeight.w900 : FontWeight.w600))),
                  Text(slipMoney(a), style: TextStyle(fontSize: strong ? 17 : 14, fontWeight: strong ? FontWeight.w900 : FontWeight.w700, color: c ?? p.textDark)),
                ]),
              );
          Widget cell(String t, {bool head = false, Color? c}) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
              child: Text(t, textAlign: TextAlign.center, textDirection: head ? null : TextDirection.ltr,
                  style: TextStyle(fontSize: head ? 11.5 : 13.5, fontWeight: FontWeight.w800, color: c ?? (head ? p.textMuted : p.textDark))));
          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(l.salesman, actions: [
              if (office)
                PopupMenuButton<String>(
                  onSelected: (x) async {
                    if (x == 'edit') return go(BtLoadFormScreen(edit: l));
                    final del = x == 'delete';
                    final ok = await agConfirm(
                        context,
                        del ? Loc.t('Delete this load?', 'یہ لوڈ مٹائیں؟') : Loc.t('Open this account again?', 'حساب دوبارہ کھولیں؟'),
                        del
                            ? Loc.t('Only a load without bills can be deleted.', 'صرف بغیر بل والا لوڈ مٹ سکتا ہے۔')
                            : Loc.t('Short goods and short cash written at closing will be reversed.', 'بند کرتے وقت لکھی گئی کمی واپس ہو جائے گی۔'),
                        del ? Loc.t('Delete', 'مٹائیں') : Loc.t('Open', 'کھولیں'),
                        danger: del);
                    if (!ok || !context.mounted) return;
                    final done = await btTry(context, () => del ? AgencyRepository.instance.deleteLoad(l) : AgencyRepository.instance.reopenLoad(l.id));
                    if (done && del && context.mounted) return Navigator.pop(context);
                    reload();
                  },
                  itemBuilder: (_) => [
                    if (!l.closed) PopupMenuItem(value: 'edit', child: Text(Loc.t('Change load', 'لوڈ بدلیں'))),
                    if (!l.closed) PopupMenuItem(value: 'delete', child: Text(Loc.t('Delete load', 'لوڈ مٹائیں'))),
                    if (l.closed && Session.isAdmin) PopupMenuItem(value: 'open', child: Text(Loc.t('Open again', 'دوبارہ کھولیں'))),
                  ],
                ),
            ]),
            bottomNavigationBar: l.closed
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                      child: Row(children: [
                        Expanded(child: OutlinedButton(onPressed: () => _spend(context, l, reload), child: FittedBox(child: Text(Loc.t('Expense', 'خرچہ'))))),
                        const SizedBox(width: 8),
                        Expanded(child: OutlinedButton(onPressed: () => go(BtBillScreen(loadId: l.id, routeId: l.routeId)), child: FittedBox(child: Text(Loc.t('New Bill', 'نیا بل'))))),
                        if (office) ...[
                          const SizedBox(width: 8),
                          Expanded(flex: 2, child: FilledButton(onPressed: () => go(BtCloseScreen(view: v)), child: FittedBox(child: Text(Loc.t('Evening Settlement', 'شام کا حساب'))))),
                        ],
                      ]),
                    ),
                  ),
            body: btBody([
              Text([slipDateTime(_at(l.at)), if (route.isNotEmpty) route, if (l.vehicle.isNotEmpty) l.vehicle].join('  •  '), style: TextStyle(color: p.textMuted)),
              if (v.changedAfterClose)
                AgCard(
                    border: p.red,
                    child: Text(
                        Loc.t('A bill came to this van after it was settled. Admin should open it again and settle once more.',
                            'حساب بند ہونے کے بعد اس گاڑی کا بل آیا ہے۔ ایڈمن دوبارہ کھول کر حساب بند کرے۔'),
                        style: TextStyle(color: p.red, fontWeight: FontWeight.w800))),
              AgSection(Loc.t('Goods', 'مال')),
              AgCard(
                child: Table(
                  columnWidths: const {0: FlexColumnWidth(2.4)},
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: [
                    TableRow(children: [
                      const SizedBox(),
                      cell(Loc.t('Load', 'لوڈ'), head: true),
                      cell(Loc.t('Sold', 'بکا'), head: true),
                      cell(l.closed ? Loc.t('Back', 'واپس') : Loc.t('Left', 'باقی'), head: true),
                      if (l.closed) cell(Loc.t('Short', 'کمی'), head: true),
                    ]),
                    for (final i in items)
                      TableRow(decoration: BoxDecoration(border: Border(top: BorderSide(color: p.border))), children: [
                        Text(i.product.name, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.textDark)),
                        cell(btQty(l.lines[i.code] ?? 0, i.perPack)),
                        cell(btQty(v.sold[i.code] ?? 0, i.perPack)),
                        cell(btQty(l.closed ? (l.back[i.code] ?? 0) : v.left(i.code), i.perPack), c: !l.closed && v.left(i.code) < -1e-6 ? p.red : null),
                        if (l.closed) cell(btQty(l.short[i.code] ?? 0, i.perPack), c: (l.short[i.code] ?? 0) > 0 ? p.red : null),
                      ]),
                  ],
                ),
              ),
              Text(Loc.t('12 + 3 means 12 packs and 3 bottles.', '12 + 3 یعنی 12 پیک اور 3 بوتلیں۔'), style: TextStyle(fontSize: 12, color: p.textMuted)),
              AgSection(Loc.t('Cash', 'کیش')),
              AgCard(
                child: Column(children: [
                  kv(Loc.t('Total sale (${v.bills.length} bills)', 'کل سیل (${v.bills.length} بل)'), v.sale),
                  kv(Loc.t('Udhaar given', 'ادھار دیا'), v.credit),
                  if (v.saleBank + v.gotBank > 0) kv(Loc.t('Came in bank', 'بینک میں آیا'), v.saleBank + v.gotBank),
                  const Divider(),
                  kv(Loc.t('Cash from bills', 'بلوں کا نقد'), v.saleCash),
                  kv(Loc.t('Old udhaar received', 'پرانی وصولی'), v.gotCash),
                  kv(Loc.t('Expenses', 'خرچے'), -v.spent),
                  kv(Loc.t('Cash he should give', 'اتنا نقد دینا ہے'), v.cashDue, strong: true),
                  if (l.closed) kv(Loc.t('Cash given', 'نقد دیا'), l.cashGiven, strong: true),
                  if (l.closed && l.cashShort != 0) kv(l.cashShort > 0 ? Loc.t('Short', 'کمی') : Loc.t('Extra', 'زیادہ'), l.cashShort.abs(), strong: true, c: l.cashShort > 0 ? p.red : p.teal),
                ]),
              ),
              if (l.closed)
                Text([Loc.t('Settled by ${l.closedBy}', 'حساب بند کیا: ${l.closedBy}'), slipDateTime(_at(l.closedAt)), if (l.note.isNotEmpty) l.note].join('  •  '),
                    style: TextStyle(fontSize: 12.5, color: p.textMuted)),
              if (money.isNotEmpty) AgSection(Loc.t('Receipts & expenses', 'وصولی اور خرچے')),
              for (final m in money)
                AgCard(
                  child: Row(children: [
                    Icon(m.trip.kind == BtTrip.receipt ? Icons.south_west : Icons.north_east, size: 18, color: m.trip.kind == BtTrip.receipt ? p.teal : p.red),
                    const SizedBox(width: 10),
                    Expanded(child: Text(m.trip.label, style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark))),
                    Text(slipMoney(m.amount), style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
                  ]),
                ),
              if (v.bills.isNotEmpty) AgSection(Loc.t('Bills', 'بل')),
              for (final b in v.bills)
                AgCard(
                  child: Row(children: [
                    Expanded(child: Text(b.shop.isEmpty ? Loc.t('Cash customer', 'نقد گاہک') : b.shop, style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark))),
                    if (b.total - b.paid > 0.5) Text('${Loc.t('Due', 'باقی')} ${slipMoney(b.total - b.paid)}   ', style: TextStyle(fontSize: 12.5, color: p.red)),
                    Text(slipMoney(b.total), style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
                  ]),
                ),
            ], onRefresh: reload, padding: const EdgeInsets.all(12)),
          );
        },
      );

  Future<void> _spend(BuildContext context, BtLoad l, Future<void> Function() reload) async {
    final amount = TextEditingController(), note = TextEditingController();
    var cat = AgencyRepository.tripCategories.first;
    final ok = await btForm(
      context,
      title: Loc.t('Trip expense (cash)', 'راستے کا خرچہ (نقد)'),
      fields: (_, setD) => [
        btChoice(Loc.t('For', 'کس چیز کا'), [for (final c in AgencyRepository.tripCategories) (c, c)], cat, (v) => setD(() => cat = v)),
        AgNumField(amount, Loc.t('Amount (Rs)', 'رقم (روپے)'), autofocus: true),
        TextField(controller: note, decoration: agDec(Loc.t('Note (optional)', 'نوٹ (اختیاری)'))),
      ],
      save: () => AgencyRepository.instance.spend(l.id, category: cat, amount: agNum(amount), note: note.text),
    );
    if (ok) reload();
  }
}

/// Shaam: kitna maal wapas aaya, kitna cash mila; kami khud nikalti hai.
class BtCloseScreen extends StatefulWidget {
  const BtCloseScreen({super.key, required this.view});
  final BtLoadView view;

  @override
  State<BtCloseScreen> createState() => _BtCloseScreenState();
}

class _BtCloseScreenState extends State<BtCloseScreen> {
  BtLoadView get v => widget.view;
  late final Map<String, double> _back = {for (final c in v.codes) if (v.left(c) > 0) c: v.left(c)};
  final _cash = TextEditingController(), _note = TextEditingController();
  bool _charge = true, _busy = false;

  @override
  void dispose() {
    _cash.dispose();
    _note.dispose();
    super.dispose();
  }

  double _short(String c) => v.left(c) - (_back[c] ?? 0);

  Future<void> _save() async {
    if (_cash.text.trim().isEmpty) return agToast(context, Loc.t('Write how much cash he gave (0 if none)', 'لکھیں کتنا نقد دیا (کچھ نہیں تو 0)'));
    final diff = v.cashDue - agNum(_cash);
    final ok = await agConfirm(
        context,
        Loc.t('Close this account?', 'حساب بند کریں؟'),
        [
          '${Loc.t('Cash given', 'نقد دیا')}: ${slipMoney(agNum(_cash))}',
          if (diff > 0.5) Loc.t('Short ${slipMoney(diff)} goes on ${v.load.salesman}.', '${slipMoney(diff)} کی کمی ${v.load.salesman} کے ذمے لگے گی۔'),
          if (diff < -0.5) Loc.t('Extra ${slipMoney(-diff)} will be written in his favour.', '${slipMoney(-diff)} زیادہ، اس کے حق میں لکھا جائے گا۔'),
          if (v.codes.any((c) => _short(c) > 1e-6)) Loc.t('Short bottles will be removed from stock.', 'کم بوتلیں سٹاک سے نکل جائیں گی۔'),
        ].join('\n'),
        Loc.t('Close account', 'حساب بند کریں'));
    if (!ok || !mounted || _busy) return;
    setState(() => _busy = true);
    final done = await btTry(
        context, () => AgencyRepository.instance.closeLoad(v.load.id, back: _back, cashGiven: agNum(_cash), chargeGoods: _charge, note: _note.text));
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final items = [for (final i in v.items.values) if (v.codes.contains(i.code)) i];
    final value = items.fold(0.0, (a, i) => a + (_short(i.code) > 0 ? _short(i.code) / i.perPack * i.product.salePrice : 0));
    final diff = v.cashDue - agNum(_cash);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Evening Settlement', 'شام کا حساب')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: _busy ? null : _save,
              icon: const Icon(Icons.task_alt),
              label: Text(Loc.t('Close account', 'حساب بند کریں'))),
        ),
      ),
      body: btBody([
        Text(v.load.salesman, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.textDark)),
        AgSection(Loc.t('1. Bottles that came back', '1۔ واپس آئی بوتلیں')),
        for (final i in items)
          AgCard(
            border: _short(i.code) > 1e-6 ? p.red : null,
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.product.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                  Text('${Loc.t('Should be', 'ہونی چاہئیں')}: ${btText(v.left(i.code), i)}', style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                  if (_short(i.code) > 1e-6) Text('${Loc.t('Short', 'کمی')}: ${btText(_short(i.code), i)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: p.red)),
                  if (_short(i.code) < -1e-6) Text('${Loc.t('Extra', 'زیادہ')}: ${btText(-_short(i.code), i)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: p.flatAmberFg)),
                ]),
              ),
              BtStepper(item: i, qty: _back[i.code] ?? 0, onChanged: (x) => setState(() => _back[i.code] = x)),
            ]),
          ),
        if (value > 0.5)
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _charge,
              onChanged: (x) => setState(() => _charge = x),
              title: Text(Loc.t('Short bottles on salesman (${slipMoney(value)})', 'کم بوتلیں سیلز مین کے ذمے (${slipMoney(value)})')),
              subtitle: Text(_charge ? Loc.t('He will pay at shop rate.', 'دکان کے ریٹ پر وہ دے گا۔') : Loc.t('Written as agency loss.', 'ایجنسی کا نقصان لکھا جائے گا۔'))),
        AgSection(Loc.t('2. Cash', '2۔ نقد رقم')),
        AgCard(
          child: Row(children: [
            Expanded(child: Text(Loc.t('Cash he should give', 'اتنا نقد دینا ہے'), style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark))),
            Text(slipMoney(v.cashDue), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: p.teal)),
          ]),
        ),
        AgNumField(_cash, Loc.t('Cash he gave (Rs) *', 'نقد دیا (روپے) *'), onChanged: (_) => setState(() {})),
        if (_cash.text.trim().isNotEmpty && diff.abs() >= 0.5)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(diff > 0 ? '${Loc.t('Short', 'کمی')}: ${slipMoney(diff)}' : '${Loc.t('Extra', 'زیادہ')}: ${slipMoney(-diff)}',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: diff > 0 ? p.red : p.flatAmberFg)),
          ),
        const SizedBox(height: 12),
        TextField(controller: _note, decoration: agDec(Loc.t('Note (optional)', 'نوٹ (اختیاری)'))),
      ], padding: const EdgeInsets.all(12)),
    );
  }
}
