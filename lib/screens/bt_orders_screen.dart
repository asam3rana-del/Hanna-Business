import 'package:flutter/material.dart';

import '../db/agency_repository.dart';
import '../models/agency.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipDate, slipMoney;
import '../widgets/ag_ui.dart';
import '../widgets/bt_ui.dart';
import 'bt_bill_screen.dart';
import 'bt_double_screen.dart';
import 'bt_loads_screen.dart';

/// Booking: kis dukaan ko kya aur kab pohanchana hai. "Maal ki list" se seedha gaari load.
class BtOrdersScreen extends StatefulWidget {
  const BtOrdersScreen({super.key});

  @override
  State<BtOrdersScreen> createState() => _BtOrdersScreenState();
}

class _BtOrdersScreenState extends State<BtOrdersScreen> {
  String _route = '';

  static double _amount(BtOrder o, Map<String, BtItem> map) =>
      o.lines.fold(0.0, (a, l) => a + l.qty / (map[l.code]?.perPack ?? 1) * l.rate) - o.discount;

  @override
  Widget build(BuildContext context) => BtLoader(
        load: () async {
          final repo = AgencyRepository.instance;
          return (await repo.orders(), {for (final r in await repo.routes()) r.id: r.name}, await repo.itemMap(),
              Session.isAdminOrManager ? await repo.doubleBills() : const <BtDouble>[]);
        },
        builder: (context, d, reload) {
          final p = ThemeManager.palette;
          final (all, routes, map, twice) = d;
          final used = {for (final o in all) if (routes.containsKey(o.routeId)) o.routeId};
          final route = used.contains(_route) ? _route : '';
          final list = [for (final o in all) if (route.isEmpty || o.routeId == route) o];
          final today = AgencyRepository.dayStart();
          final days = <int, List<BtOrder>>{};
          for (final o in list) {
            (days[o.day] ??= []).add(o);
          }
          Future<void> go(Widget w) async {
            await btPush(context, w);
            reload();
          }

          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(Loc.t('Orders', 'آرڈرز')),
            floatingActionButton: FloatingActionButton.extended(
                onPressed: () => go(const BtBillScreen(orderFirst: true)), icon: const Icon(Icons.add), label: Text(Loc.t('New Order', 'نیا آرڈر'))),
            body: all.isEmpty && twice.isEmpty
                ? AgEmpty(Loc.t('No pending orders.', 'کوئی آرڈر باقی نہیں۔'), icon: Icons.event_available_outlined)
                : btBody([
                    if (twice.isNotEmpty) BtDoubleBanner(twice, onTap: () => go(const BtDoubleScreen())),
                    AgFigures([
                      (Loc.t('Pending', 'باقی'), '${list.length}', null),
                      (Loc.t('Amount', 'رقم'), slipMoney(list.fold(0.0, (a, o) => a + _amount(o, map))), null),
                    ]),
                    const SizedBox(height: 8),
                    if (used.length > 1)
                      AgChips<String>(options: [('', Loc.t('All routes', 'سب روٹ')), for (final r in used) (r, routes[r]!)], selected: route, onTap: (v) => setState(() => _route = v)),
                    for (final e in days.entries) ...[
                      Row(children: [
                        Expanded(
                            child: AgSection(e.key < today
                                ? Loc.t('LATE — ${slipDate(DateTime.fromMillisecondsSinceEpoch(e.key))}', 'لیٹ — ${slipDate(DateTime.fromMillisecondsSinceEpoch(e.key))}')
                                : e.key == today
                                    ? Loc.t('Today', 'آج')
                                    : slipDate(DateTime.fromMillisecondsSinceEpoch(e.key)))),
                        Flexible(
                            child: TextButton.icon(
                            onPressed: () => _need(context, e.value, map, route, reload),
                            icon: const Icon(Icons.local_shipping_outlined, size: 18),
                            label: Text(Loc.t('Goods needed', 'کتنا مال چاہیے'), overflow: TextOverflow.ellipsis))),
                      ]),
                      for (final o in e.value)
                        AgCard(
                          border: e.key < today ? p.red.withValues(alpha: 0.5) : null,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text(o.shop, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.textDark))),
                              Text(slipMoney(_amount(o, map)), style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
                            ]),
                            Text([if (routes[o.routeId] != null) routes[o.routeId]!, if (o.by.isNotEmpty) o.by].join('  •  '), style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                            const SizedBox(height: 4),
                            for (final l in o.lines)
                              Text('${l.name}  —  ${map[l.code] == null ? btNum(l.qty) : btText(l.qty, map[l.code]!)}', style: TextStyle(fontSize: 13.5, color: p.textDark)),
                            if (o.note.isNotEmpty) Text(o.note, style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: p.flatAmberFg)),
                            const SizedBox(height: 6),
                            Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 4, spacing: 8, children: [
                              TextButton(
                                  onPressed: () async {
                                    if (await agConfirm(context, Loc.t('Cancel this order?', 'آرڈر منسوخ کریں؟'), o.shop, Loc.t('Cancel order', 'آرڈر منسوخ'), danger: true) &&
                                        context.mounted) {
                                      await btTry(context, () => AgencyRepository.instance.cancelOrder(o));
                                      reload();
                                    }
                                  },
                                  child: Text(Loc.t('Cancel order', 'آرڈر منسوخ'), style: TextStyle(color: p.red))),
                              FilledButton.icon(onPressed: () => go(BtBillScreen(order: o)), icon: const Icon(Icons.receipt_long, size: 18), label: Text(Loc.t('Deliver', 'مال دیں'))),
                            ]),
                          ]),
                        ),
                    ],
                  ], onRefresh: reload),
          );
        },
      );

  Future<void> _need(BuildContext context, List<BtOrder> l, Map<String, BtItem> map, String route, Future<void> Function() reload) async {
    final need = await AgencyRepository.instance.needFor(l);
    if (!context.mounted) return;
    final items = [for (final i in map.values) if ((need[i.code] ?? 0) > 0) i];
    final routes = {for (final o in l) o.routeId};
    final load = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(Loc.t('Goods for ${l.length} orders', '${l.length} آرڈرز کا مال')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final i in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [Expanded(child: Text(i.product.name)), Text(btText(need[i.code]!, i), style: const TextStyle(fontWeight: FontWeight.w800))]),
              ),
            const SizedBox(height: 6),
            Text(Loc.t('Scheme free bottles are included.', 'سکیم کی مفت بوتلیں شامل ہیں۔'), style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(Loc.t('Close', 'بند کریں'))),
          if (Session.isAdminOrManager) FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(Loc.t('Load a van', 'گاڑی لوڈ کریں'))),
        ],
      ),
    );
    if (load == true && context.mounted) {
      await btPush(context, BtLoadFormScreen(prefill: need, routeId: routes.length == 1 ? routes.single : route));
      reload();
    }
  }
}
