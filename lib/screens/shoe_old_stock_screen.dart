import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/shoe_repository.dart';
import '../models/shoe.dart';
import '../models/sized_kind.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'shoe_article_screen.dart';

/// Purana stock aur munafa:
/// 1. **Purana stock** — jo sizes stock mein hain magar 60 / 90 / 180 din se nahi bike (article war, laagat par maaliyat).
///    Article kholein > menu > "Put on Sale" — purane maal par Sale (discount) lagti hai, asal rate yaad rehta hai.
/// 2. **Munafa** (Admin / Manager) — muddat ki bikri, laagat aur munafa; **Sale** (asal rate se kam par biki) wali bikri
///    ka munafa alag, taake pata chale purana maal nikaalne mein kitna kam kamaya.
class ShoeOldStockScreen extends StatefulWidget {
  const ShoeOldStockScreen({super.key});

  @override
  State<ShoeOldStockScreen> createState() => _ShoeOldStockScreenState();
}

class _ShoeOldStockScreenState extends State<ShoeOldStockScreen> {
  static final _d = DateFormat('d MMM yy');
  static final _money = NumberFormat('#,##0');

  int _days = 90;
  List<ShoeOldStock>? _old;

  int _period = 30; // 0 = aaj, 7, 30, -1 = is mahine
  List<ShoeProfit>? _profit;

  bool get _canProfit => Session.isAdminOrManager;

  @override
  void initState() {
    super.initState();
    _loadOld();
    if (_canProfit) _loadProfit();
  }

  Future<void> _loadOld() async {
    setState(() => _old = null);
    final v = await ShoeRepository.instance.oldStock(days: _days);
    if (mounted) setState(() => _old = v);
  }

  (DateTime, DateTime) _range() {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final end = today.add(const Duration(days: 1));
    return switch (_period) {
      0 => (today, end),
      -1 => (DateTime(n.year, n.month, 1), end),
      _ => (today.subtract(Duration(days: _period - 1)), end),
    };
  }

  Future<void> _loadProfit() async {
    setState(() => _profit = null);
    final (from, to) = _range();
    final v = await ShoeRepository.instance.profit(from: from, to: to);
    if (mounted) setState(() => _profit = v);
  }

  String _rs(double v) => 'Rs ${_money.format(v.round())}';

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return DefaultTabController(
      length: _canProfit ? 2 : 1,
      child: Scaffold(
        backgroundColor: p.bg,
        appBar: AppBar(
          backgroundColor: p.navy,
          foregroundColor: Colors.white,
          title: Text(Loc.t('Old Stock & Profit', 'پرانا سٹاک اور منافع')),
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: Loc.t('Old stock', 'پرانا سٹاک')),
              if (_canProfit) Tab(text: Loc.t('Profit', 'منافع')),
            ],
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: TabBarView(children: [
              _oldTab(p),
              if (_canProfit) _profitTab(p),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _chips<T>(List<(T, String)> items, T value, ValueChanged<T> on) => SizedBox(
        height: 46,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          children: [
            for (final (v, label) in items)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(label: Text(label), selected: v == value, onSelected: (_) => on(v)),
              ),
          ],
        ),
      );

  // ------------------------------------------------------------ purana stock

  Widget _oldTab(AppPalette p) {
    final list = _old;
    return Column(children: [
      _chips<int>([
        (60, Loc.t('Not sold 60 days', '60 دن سے نہیں بکا')),
        (90, Loc.t('90 days', '90 دن')),
        (180, Loc.t('180 days', '180 دن')),
      ], _days, (v) {
        _days = v;
        _loadOld();
      }),
      Expanded(
        child: list == null
            ? const Center(child: CircularProgressIndicator())
            : list.isEmpty
                ? Center(
                    child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(Loc.t('No old stock — everything sold in the last $_days days 👍', 'کوئی پرانا سٹاک نہیں 👍'),
                        textAlign: TextAlign.center, style: TextStyle(color: p.textMuted)),
                  ))
                : _oldList(p, list),
      ),
    ]);
  }

  Widget _oldList(AppPalette p, List<ShoeOldStock> list) {
    final groups = <String, List<ShoeOldStock>>{};
    for (final x in list) {
      (groups[x.variant.articleKey] ??= []).add(x);
    }
    double pairsOf(List<ShoeOldStock> g) => g.fold(0.0, (s, x) => s + x.variant.stock);
    double valueOf(List<ShoeOldStock> g) => g.fold(0.0, (s, x) => s + x.variant.stock * x.variant.product.cost);
    final arts = groups.values.toList()..sort((a, b) => valueOf(b).compareTo(valueOf(a)));
    final totalPairs = list.fold(0.0, (s, x) => s + x.variant.stock);
    final totalValue = list.fold(0.0, (s, x) => s + x.variant.stock * x.variant.product.cost);
    return RefreshIndicator(
      onRefresh: _loadOld,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 24), children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
          child: Row(children: [
            Expanded(child: _fig(p, SizedKind.t('Old pairs', 'پرانے جوڑے'), '${totalPairs.round()}', p.amber)),
            if (_canProfit) Expanded(child: _fig(p, Loc.t('Stuck money (cost)', 'پھنسی رقم (لاگت)'), _rs(totalValue), p.red)),
            Expanded(child: _fig(p, Loc.t('Articles', 'آرٹیکل'), '${arts.length}', p.textDark)),
          ]),
        ),
        const SizedBox(height: 8),
        Text(
            Loc.t('Tap an article › menu ⋮ › "Put on Sale" to clear old stock at a discount.',
                'آرٹیکل کھولیں › مینو ⋮ › "سیل لگائیں" — پرانا مال ڈسکاؤنٹ پر نکالیں۔'),
            style: TextStyle(fontSize: 12, color: p.textMuted)),
        const SizedBox(height: 10),
        for (final g in arts)
          Card(
            elevation: 0,
            color: p.cardWhite,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                await Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => ShoeArticleScreen(articleKey: g.first.variant.articleKey)));
                _loadOld();
              },
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(_title(g.first.variant), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: p.textDark)),
                    ),
                    if (g.any((x) => x.variant.onSale))
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: p.red, borderRadius: BorderRadius.circular(6)),
                        child: const Text('SALE', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
                      ),
                    const SizedBox(width: 8),
                    Text('${pairsOf(g).round()} ${SizedKind.t('pairs', 'جوڑے')}',
                        style: TextStyle(fontWeight: FontWeight.w900, color: p.amber)),
                  ]),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final x in (g.toList()..sort((a, b) => compareSizes(a.variant.size, b.variant.size))))
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: p.fieldFill, borderRadius: BorderRadius.circular(8)),
                        child: Text(
                            '${x.variant.color.isEmpty ? '' : '${x.variant.color} '}${SizedKind.current.sizeLabel(x.variant.size)}: ${x.variant.stock.round()}',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textDark)),
                      ),
                  ]),
                  const SizedBox(height: 6),
                  Text(_lastLine(g), style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  String _title(ShoeVariant v) => v.brand.isEmpty ? v.article : '${v.brand} ${v.article}';

  String _lastLine(List<ShoeOldStock> g) {
    DateTime? sold, bought;
    for (final x in g) {
      if (x.lastSold != null && (sold == null || x.lastSold!.isAfter(sold))) sold = x.lastSold;
      if (x.lastBought != null && (bought == null || x.lastBought!.isAfter(bought))) bought = x.lastBought;
    }
    return [
      sold == null ? Loc.t('Never sold', 'کبھی نہیں بکا') : '${Loc.t('Last sold', 'آخری بکری')}: ${_d.format(sold)}',
      if (bought != null) '${Loc.t('Last bought', 'آخری خریداری')}: ${_d.format(bought)}',
    ].join('   •   ');
  }

  // ------------------------------------------------------------ munafa

  Widget _profitTab(AppPalette p) {
    final list = _profit;
    return Column(children: [
      _chips<int>([
        (0, Loc.t('Today', 'آج')),
        (7, Loc.t('7 days', '7 دن')),
        (30, Loc.t('30 days', '30 دن')),
        (-1, Loc.t('This month', 'اس مہینے')),
      ], _period, (v) {
        _period = v;
        _loadProfit();
      }),
      Expanded(
        child: list == null
            ? const Center(child: CircularProgressIndicator())
            : list.isEmpty
                ? Center(child: Text(SizedKind.t('No shoe sales in this period', 'اس مدت میں جوتوں کی کوئی سیل نہیں'), style: TextStyle(color: p.textMuted)))
                : _profitList(p, list),
      ),
    ]);
  }

  Widget _profitList(AppPalette p, List<ShoeProfit> list) {
    double sum(double Function(ShoeProfit) f) => list.fold(0.0, (s, x) => s + f(x));
    final revenue = sum((x) => x.revenue), cost = sum((x) => x.cost), profit = revenue - cost;
    final sRev = sum((x) => x.saleRevenue), sProfit = sum((x) => x.saleProfit), sPairs = sum((x) => x.salePairs);
    final pairs = sum((x) => x.pairs);
    return RefreshIndicator(
      onRefresh: _loadProfit,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 24), children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
          child: Column(children: [
            Row(children: [
              Expanded(child: _fig(p, Loc.t('Sales', 'بکری'), _rs(revenue), p.textDark)),
              Expanded(child: _fig(p, Loc.t('Cost', 'لاگت'), _rs(cost), p.textMuted)),
              Expanded(child: _fig(p, Loc.t('Profit', 'منافع'), _rs(profit), profit >= 0 ? p.teal : p.red)),
            ]),
            const Divider(height: 22),
            Row(children: [
              Expanded(
                  child: _fig(p, SizedKind.t('Normal rate: ${(pairs - sPairs).round()} pairs', 'اصل ریٹ: ${(pairs - sPairs).round()} جوڑے'),
                      _rs(profit - sProfit), p.teal)),
              Expanded(
                  child: _fig(p, SizedKind.t('On Sale / discount: ${sPairs.round()} pairs', 'سیل / ڈسکاؤنٹ: ${sPairs.round()} جوڑے'),
                      _rs(sProfit), sProfit >= 0 ? p.amber : p.red)),
            ]),
            if (sRev > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  SizedKind.t('Sale/discount pairs earned Rs ${_money.format(sRev.round())}; profit on them is shown separately.',
                      'سیل / ڈسکاؤنٹ والے جوڑوں سے Rs ${_money.format(sRev.round())} آئے؛ ان کا منافع الگ دکھایا ہے۔'),
                  style: TextStyle(fontSize: 11.5, color: p.textMuted),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        for (final x in list)
          Card(
            elevation: 0,
            color: p.cardWhite,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(x.title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: p.textDark))),
                  Text(_rs(x.profit), style: TextStyle(fontWeight: FontWeight.w900, color: x.profit >= 0 ? p.teal : p.red)),
                ]),
                const SizedBox(height: 4),
                Text(
                  '${x.pairs.round()} ${SizedKind.t('pairs', 'جوڑے')} • ${Loc.t('sales', 'بکری')} ${_rs(x.revenue)} • '
                  '${Loc.t('cost', 'لاگت')} ${_rs(x.cost)} • ${x.margin.toStringAsFixed(0)}%',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
                if (x.salePairs > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      SizedKind.t('On Sale: ${x.salePairs.round()} pairs, profit ${_rs(x.saleProfit)}',
                          'سیل پر: ${x.salePairs.round()} جوڑے، منافع ${_rs(x.saleProfit)}'),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: x.saleProfit >= 0 ? p.amber : p.red),
                    ),
                  ),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _fig(AppPalette p, String label, String value, Color c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: c)),
      ]);
}
