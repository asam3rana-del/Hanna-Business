import 'package:flutter/material.dart';

import '../db/agency_repository.dart';
import '../models/agency.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipMoney;
import '../widgets/ag_ui.dart';
import '../widgets/bt_ui.dart';
import 'bt_bill_screen.dart';
import 'party_transaction_screen.dart';

/// Saare route: aaj wale upar.
class BtRoutesScreen extends StatelessWidget {
  const BtRoutesScreen({super.key});

  static Future<bool> edit(BuildContext context, [BtRoute? r]) async {
    final men = await btSalesmen();
    if (!context.mounted) return false;
    final name = TextEditingController(text: r?.name ?? ''), man = TextEditingController(text: r?.salesman ?? '');
    final days = {...?r?.days};
    return btForm(
      context,
      title: r == null ? Loc.t('New Route', 'نیا روٹ') : Loc.t('Edit Route', 'روٹ بدلیں'),
      fields: (_, setD) => [
        TextField(controller: name, autofocus: r == null, textCapitalization: TextCapitalization.words, decoration: agDec(Loc.t('Route name *', 'روٹ کا نام *'), hint: 'Bhikhi Adda')),
        Text(Loc.t('Which days?', 'کن دنوں میں؟'), style: TextStyle(color: ThemeManager.palette.textMuted)),
        Wrap(spacing: 6, children: [
          for (var d = 1; d <= 7; d++)
            FilterChip(label: Text(btDay(d)), selected: days.contains(d), onSelected: (v) => setD(() => v ? days.add(d) : days.remove(d))),
        ]),
        BtNameField(man, Loc.t('Salesman', 'سیلز مین'), men, onPick: () => setD(() {})),
      ],
      save: () => AgencyRepository.instance.saveRoute(id: r?.id, name: name.text, days: days.toList(), salesman: man.text),
    );
  }

  @override
  Widget build(BuildContext context) => BtLoader(
        load: () async {
          final repo = AgencyRepository.instance;
          return (await repo.routes(), await repo.shops(), await repo.visitsToday());
        },
        builder: (context, d, reload) {
          final p = ThemeManager.palette;
          final (routes, shops, visits) = d;
          final today = DateTime.now().weekday;
          final sorted = [...routes]..sort((a, b) => (a.days.contains(today) ? 0 : 1).compareTo(b.days.contains(today) ? 0 : 1));
          final loose = shops.where((s) => s.shop.routeId.isEmpty).length;
          Widget card(BtRoute r) {
            final mine = shops.where((s) => s.shop.routeId == r.id).toList();
            final done = mine.where((s) => visits.containsKey(s.key)).length;
            final due = mine.fold(0.0, (a, s) => a + (s.due > 0 ? s.due : 0));
            final now = r.days.contains(today);
            return AgCard(
              border: now ? p.teal : null,
              onTap: () async {
                await btPush(context, BtRouteScreen(route: r));
                reload();
              },
              child: Row(children: [
                CircleAvatar(backgroundColor: now ? p.flatTealBg : p.flatBlueBg, child: Icon(Icons.route_outlined, color: now ? p.flatTealFg : p.flatBlueFg)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.textDark)),
                    Text(
                        [
                          if (now) Loc.t('TODAY', 'آج'),
                          if (r.days.isNotEmpty) r.days.map(btDay).join(' '),
                          if (r.salesman.isNotEmpty) r.salesman,
                        ].join('  •  '),
                        style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                  ]),
                ),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('$done / ${mine.length}', textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
                  if (due > 0.5) Text(slipMoney(due), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.red)),
                ]),
              ]),
            );
          }

          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(Loc.t('Routes & Shops', 'روٹ اور دکانیں')),
            floatingActionButton: Session.isAdminOrManager
                ? FloatingActionButton.extended(
                    onPressed: () async {
                      if (await edit(context)) reload();
                    },
                    icon: const Icon(Icons.add),
                    label: Text(Loc.t('New Route', 'نیا روٹ')))
                : null,
            body: routes.isEmpty && loose == 0
                ? AgEmpty(Loc.t('No route yet.\nMake one, then add its shops.', 'ابھی کوئی روٹ نہیں۔\nروٹ بنائیں، پھر اس کی دکانیں شامل کریں۔'), icon: Icons.route_outlined)
                : btBody([
                    for (final r in sorted) card(r),
                    if (loose > 0)
                      AgCard(
                        onTap: () async {
                          await btPush(context, const BtRouteScreen());
                          reload();
                        },
                        child: Row(children: [
                          Icon(Icons.storefront_outlined, color: p.textMuted),
                          const SizedBox(width: 14),
                          Expanded(child: Text(Loc.t('Shops without a route', 'بغیر روٹ والی دکانیں'), style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark))),
                          Text('$loose', style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
                        ]),
                      ),
                  ], onRefresh: reload),
          );
        },
      );
}

/// Ek route ki dukaanein, jis tarteeb se gaari jati hai. [route] null = bina route wali.
class BtRouteScreen extends StatefulWidget {
  const BtRouteScreen({super.key, this.route});
  final BtRoute? route;

  @override
  State<BtRouteScreen> createState() => _BtRouteScreenState();
}

class _BtRouteScreenState extends State<BtRouteScreen> {
  String _query = '';
  bool _sorting = false;
  late BtRoute? _route = widget.route;

  @override
  Widget build(BuildContext context) => BtLoader(
        load: () async {
          final repo = AgencyRepository.instance;
          final load = await repo.openLoadOf(AgencyRepository.me());
          return (await repo.shops(routeId: _route?.id ?? ''), await repo.visitsToday(), load);
        },
        builder: (context, d, reload) {
          final p = ThemeManager.palette;
          final (shops, visits, load) = d;
          final office = Session.isAdminOrManager;
          final q = _query.toLowerCase();
          final show = [for (final s in shops) if (q.isEmpty || '${s.name} ${s.shop.area}'.toLowerCase().contains(q)) s];
          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(_route?.name ?? Loc.t('Shops without a route', 'بغیر روٹ والی دکانیں'), actions: [
              if (_route != null && shops.length > 1)
                IconButton(
                    tooltip: Loc.t('Change order', 'ترتیب بدلیں'),
                    onPressed: () => setState(() => _sorting = !_sorting),
                    icon: Icon(_sorting ? Icons.check : Icons.swap_vert)),
              if (office && _route != null)
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'edit') {
                      if (await BtRoutesScreen.edit(context, _route)) {
                        _route = (await AgencyRepository.instance.routes()).where((r) => r.id == _route!.id).firstOrNull ?? _route;
                        reload();
                      }
                    } else if (await agConfirm(context, Loc.t('Remove this route?', 'روٹ ہٹائیں؟'),
                        Loc.t('Its shops stay, without a route.', 'اس کی دکانیں رہیں گی، بغیر روٹ کے۔'), Loc.t('Remove', 'ہٹائیں'), danger: true)) {
                      if (context.mounted && await btTry(context, () => AgencyRepository.instance.deleteRoute(_route!)) && context.mounted) Navigator.pop(context);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'edit', child: Text(Loc.t('Edit', 'ترمیم'))),
                    PopupMenuItem(value: 'delete', child: Text(Loc.t('Remove', 'ہٹائیں'))),
                  ],
                ),
            ]),
            floatingActionButton: _sorting
                ? null
                : FloatingActionButton.extended(
                    onPressed: () async {
                      final s = await btPickShop(context, routeId: '', title: Loc.t('Add shop', 'دکان شامل کریں'));
                      if (s == null || !context.mounted) return;
                      if (_route != null && s.shop.routeId != _route!.id) {
                        await btTry(context, () => AgencyRepository.instance.setShop(s, routeId: _route!.id, seq: shops.length + 1));
                      }
                      reload();
                    },
                    icon: const Icon(Icons.add_business_outlined),
                    label: Text(Loc.t('Add Shop', 'دکان شامل کریں'))),
            body: _sorting
                ? ReorderableListView(
                    padding: const EdgeInsets.all(12),
                    header: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(Loc.t('Hold and drag shops into the order the van goes.', 'دکان کو دبا کر گاڑی کی ترتیب میں رکھیں۔'), style: TextStyle(color: p.textMuted))),
                    onReorderItem: (a, b) async {
                      final l = [...shops];
                      l.insert(b, l.removeAt(a));
                      await btTry(context, () => AgencyRepository.instance.reorder(l));
                      reload();
                    },
                    children: [
                      for (final (i, s) in shops.indexed)
                        Card(key: ValueKey(s.key), color: p.cardWhite, child: ListTile(leading: Text('${i + 1}'), title: Text(s.name), trailing: const Icon(Icons.drag_handle))),
                    ],
                  )
                : shops.isEmpty
                    ? AgEmpty(Loc.t('No shops on this route yet.', 'اس روٹ پر ابھی کوئی دکان نہیں۔'), icon: Icons.storefront_outlined)
                    : btBody([
                        AgFigures([
                          (Loc.t('Shops', 'دکانیں'), '${shops.length}', null),
                          (Loc.t('Done today', 'آج ہو گئیں'), '${shops.where((s) => visits.containsKey(s.key)).length}', null),
                          (Loc.t('Udhaar', 'ادھار'), slipMoney(shops.fold(0.0, (a, s) => a + (s.due > 0 ? s.due : 0))), p.red),
                        ]),
                        const SizedBox(height: 10),
                        if (shops.length > 8) ...[
                          TextField(decoration: agDec(Loc.t('Search shop', 'دکان تلاش کریں'), icon: Icons.search), onChanged: (v) => setState(() => _query = v.trim())),
                          const SizedBox(height: 10),
                        ],
                        for (final s in show) _card(context, p, s, visits[s.key] ?? BtVisit.none, load, reload),
                      ], onRefresh: reload),
          );
        },
      );

  Widget _card(BuildContext context, AppPalette p, BtShopRow s, BtVisit v, BtLoad? load, Future<void> Function() reload) {
    Widget b(IconData i, String t, VoidCallback f, Color c) => Expanded(
          child: TextButton(
            style: TextButton.styleFrom(foregroundColor: c, padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2)),
            onPressed: f,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(i, size: 21),
              const SizedBox(height: 2),
              FittedBox(child: Text(t, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800))),
            ]),
          ),
        );
    Future<void> go(Widget w) async {
      await btPush(context, w);
      reload();
    }

    return AgCard(
      border: v == BtVisit.none ? null : p.teal.withValues(alpha: 0.6),
      onTap: () => go(PartyTransactionScreen(partyId: s.customer.id!, partyName: s.name, isCustomer: true)),
      child: Column(children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.textDark)),
              if (s.shop.area.isNotEmpty) Text(s.shop.area, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
              if (v != BtVisit.none)
                Text(v == BtVisit.bill ? Loc.t('Billed today', 'آج بل ہو گیا') : Loc.t('Order taken today', 'آج آرڈر لیا'),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.teal)),
            ]),
          ),
          Text(slipMoney(s.due), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: s.due > 0.5 ? p.red : p.teal)),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          b(Icons.receipt_long, Loc.t('Bill', 'بل'), () => go(BtBillScreen(shop: s, routeId: _route?.id ?? '')), p.teal),
          b(Icons.event_note_outlined, Loc.t('Order', 'آرڈر'), () => go(BtBillScreen(shop: s, routeId: _route?.id ?? '', orderFirst: true)), p.flatPurpleFg),
          b(Icons.south_west, Loc.t('Receive', 'وصولی'), () async {
            final ok = await btMoney(context, '${Loc.t('Receive from', 'وصولی')}: ${s.name}',
                suggested: s.due,
                hint: load == null ? null : Loc.t('Counts in your van cash.', 'آپ کی گاڑی کے کیش میں گنا جائے گا۔'),
                save: (a, m, n) => AgencyRepository.instance.receive(s, a, method: m, note: n, loadId: load?.id ?? ''));
            if (ok) reload();
          }, p.flatAmberFg),
          if (s.customer.phone.isNotEmpty) b(Icons.call_outlined, Loc.t('Call', 'کال'), () => btCall(s.customer.phone), p.flatBlueFg),
        ]),
      ]),
    );
  }
}
