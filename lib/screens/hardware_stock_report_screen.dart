import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../db/hardware_repository.dart';
import '../models/hardware.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/hw_ui.dart';
import 'hardware_item_screen.dart';

/// (1) Mangwane ki list (khatam / kam size, company ke hisaab se — WhatsApp par bhejne wali),
/// (2) shobe ke hisaab se maal ki qeemat, (3) 30 din mein zyada bikne wale.
class HardwareStockReportScreen extends StatefulWidget {
  const HardwareStockReportScreen({super.key});

  @override
  State<HardwareStockReportScreen> createState() => _HardwareStockReportScreenState();
}

/// Supplier ko bhejne wali list (PURE). Company war, har size ke saath bacha hua maal.
String orderListText(List<HwItem> items) {
  final b = StringBuffer('Order list\n');
  final by = <String, List<HwItem>>{};
  for (final i in items.where((i) => i.needsOrder)) {
    (by[i.company.isEmpty ? 'Other' : i.company] ??= []).add(i);
  }
  for (final c in by.keys.toList()..sort()) {
    b.writeln('\n*$c*');
    for (final i in by[c]!) {
      for (final v in [...i.outOfStock, ...i.low]) {
        b.writeln('- ${hwName(i.item, size: v.size, shade: v.shade)}${v.isOut ? '' : '  (${v.stockLabel()} left)'}');
      }
    }
  }
  return b.toString().trimRight();
}

class _HardwareStockReportScreenState extends State<HardwareStockReportScreen> {
  List<HwItem>? _all;
  List<HwSales> _sales = const [];
  String _group = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await HardwareRepository.instance.items();
    var sales = const <HwSales>[];
    try {
      sales = await HardwareRepository.instance.sales();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _all = items;
        _sales = sales;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _all;
    final list = [for (final a in all ?? const <HwItem>[]) if (_group.isEmpty || a.group == _group) a];
    final order = list.where((a) => a.needsOrder).toList()
      ..sort((a, b) => b.outOfStock.length.compareTo(a.outOfStock.length));
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: p.bg,
        appBar: hwBar(
          Loc.t('Stock Report', 'سٹاک رپورٹ'),
          actions: [
            if (order.isNotEmpty)
              IconButton(
                tooltip: Loc.t('Share order list', 'منگوانے کی لسٹ بھیجیں'),
                icon: const Icon(Icons.share_outlined),
                onPressed: () => Share.share(orderListText(list)),
              ),
          ],
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: ThemeManager.gold,
            tabs: [
              Tab(text: Loc.t('To order', 'منگوانا ہے')),
              Tab(text: Loc.t('Value', 'مالیت')),
              Tab(text: Loc.t('Best sellers', 'زیادہ بکنے والے')),
            ],
          ),
        ),
        body: all == null
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                const SizedBox(height: 4),
                HwChips<String>(
                  options: [('', Loc.t('All', 'سب')), for (final g in HwGroup.all) (g, hwG(g))],
                  selected: _group,
                  onTap: (g) => setState(() => _group = g),
                ),
                Expanded(child: TabBarView(children: [_order(p, all, order), _value(p, list), _best(p)])),
              ]),
      ),
    );
  }

  Widget _order(AppPalette p, List<HwItem> all, List<HwItem> order) => order.isEmpty
      ? HwEmpty(all.isEmpty ? Loc.t('No items yet', 'ابھی کوئی آئٹم نہیں') : Loc.t('All sizes are in stock', 'سب سائز موجود ہیں'))
      : ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 24), children: [
          for (final a in order)
            HwCard(
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => HardwareItemScreen(itemKey: a.key)));
                _load();
              },
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textDark)),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final v in [...a.outOfStock, ...a.low]) _chip(p, v),
                ]),
              ]),
            ),
        ]);

  Widget _chip(AppPalette p, HwVariant v) {
    final c = v.isOut ? p.red : p.amber;
    final l = v.label.isEmpty ? (v.isOut ? Loc.t('Finished', 'ختم') : '') : v.label;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withValues(alpha: 0.5)),
      ),
      child: Text([if (l.isNotEmpty) l, if (!v.isOut) '(${v.stockLabel()})'].join(' '),
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c)),
    );
  }

  Widget _value(AppPalette p, List<HwItem> list) {
    final m = <String, ({int sizes, double value})>{};
    for (final a in list) {
      final o = m[a.group];
      m[a.group] = (sizes: (o?.sizes ?? 0) + a.variants.length, value: (o?.value ?? 0) + a.stockValue);
    }
    if (m.isEmpty) return HwEmpty(Loc.t('No items yet', 'ابھی کوئی آئٹم نہیں'));
    final show = Session.isAdminOrManager;
    final max = m.values.fold(0.0, (a, x) => x.value > a ? x.value : a);
    final total = m.values.fold(0.0, (a, x) => a + x.value);
    final keys = m.keys.toList()..sort((a, b) => m[b]!.value.compareTo(m[a]!.value));
    return ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 24), children: [
      if (show) ...[
        HwFigures([(Loc.t('Total stock at cost', 'کل مال لاگت پر'), 'Rs ${fmtRs(total.roundToDouble())}', null)]),
        const SizedBox(height: 10),
      ],
      for (final g in keys)
        HwCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(hwIcon(g), size: 20, color: p.teal),
              const SizedBox(width: 10),
              Expanded(child: Text(hwG(g), style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark))),
              Text(show ? 'Rs ${fmtRs(m[g]!.value.roundToDouble())}' : Loc.t('${m[g]!.sizes} sizes', '${m[g]!.sizes} سائز'),
                  style: TextStyle(fontWeight: FontWeight.w900, color: p.teal)),
            ]),
            if (show) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                    value: max <= 0 ? 0 : m[g]!.value / max, minHeight: 8, backgroundColor: p.fieldFill, color: p.teal),
              ),
            ],
          ]),
        ),
    ]);
  }

  Widget _best(AppPalette p) {
    final l = [for (final s in _sales) if (_group.isEmpty || s.variant.group == _group) s];
    if (l.isEmpty) return HwEmpty(Loc.t('No sales in the last 30 days', 'پچھلے 30 دن میں کوئی سیل نہیں'));
    return ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 24), children: [
      for (final (i, s) in l.take(60).indexed)
        HwCard(
          child: Row(children: [
            SizedBox(width: 30, child: Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w900, color: p.textMuted))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.variant.product.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                Text('${fmtQty(s.qty)} ${hwU(s.variant.unit)}', style: TextStyle(fontSize: 12.5, color: p.textMuted)),
              ]),
            ),
            Text('Rs ${fmtRs(s.amount.roundToDouble())}', style: TextStyle(fontWeight: FontWeight.w900, color: p.teal)),
          ]),
        ),
    ]);
  }
}
