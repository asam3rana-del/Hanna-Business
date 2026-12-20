import 'dart:async';

import 'package:flutter/material.dart';

import '../db/agri_repository.dart';
import '../db/product_repository.dart';
import '../models/agri.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/ag_ui.dart';
import 'ag_company_rates_screen.dart';
import 'agri_item_form_screen.dart';
import 'agri_item_screen.dart';
import 'agri_stock_report_screen.dart';

/// Maal ki list: har item (maslan "Bayer Confidor") ek card — kitne size, rate, khatam size.
class AgriItemsScreen extends StatefulWidget {
  const AgriItemsScreen({super.key, this.initialGroup = ''});

  /// '' = sab.
  final String initialGroup;

  @override
  State<AgriItemsScreen> createState() => _AgriItemsScreenState();
}

class _AgriItemsScreenState extends State<AgriItemsScreen> {
  List<AgItem>? _all;
  String? _error;
  String _query = '';
  late String _group = widget.initialGroup;
  StreamSubscription<Object?>? _sub;

  @override
  void initState() {
    super.initState();
    // Sale / Purchase / doosre phone se stock badle to list taza (pehla event = shuru ki load).
    _sub = ProductRepository.instance.watchAll().listen((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await AgriRepository.instance.items();
      if (mounted) setState(() => _all = l);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _open(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _all;
    final shown = [
      for (final a in all ?? const <AgItem>[])
        if ((_group.isEmpty || a.group == _group) && a.matches(_query)) a,
    ];
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Items & Sizes', 'مال اور سائز'), actions: [
        if (Session.isAdmin)
          IconButton(
            tooltip: Loc.t('Company rate update', 'کمپنی ریٹ اپڈیٹ'),
            icon: const Icon(Icons.price_change_outlined),
            onPressed: () => _open(const AgCompanyRatesScreen()),
          ),
        IconButton(
          tooltip: Loc.t('Stock report', 'سٹاک رپورٹ'),
          icon: const Icon(Icons.assessment_outlined),
          onPressed: () => _open(const AgriStockReportScreen()),
        ),
      ]),
      floatingActionButton: Session.isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => _open(AgriItemFormScreen(initialGroup: _group.isEmpty ? AgGroup.khad : _group)),
              icon: const Icon(Icons.add),
              label: Text(Loc.t('New Item', 'نیا آئٹم')),
            )
          : null,
      body: _error != null
          ? AgEmpty(_error!, icon: Icons.error_outline)
          : all == null
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: Column(children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                        child: TextField(
                          decoration: agDec(Loc.t('Search name, company, formula, crop', 'نام، کمپنی، فارمولا، فصل تلاش کریں'),
                              icon: Icons.search),
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                      AgChips<String>(
                        options: [('', Loc.t('All', 'سب')), for (final g in AgGroup.all) (g, agG(g))],
                        selected: _group,
                        onTap: (g) => setState(() => _group = g),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                        child: AgFigures([
                          (Loc.t('Items', 'آئٹم'), '${shown.length}', null),
                          (Loc.t('Sizes', 'سائز'), '${shown.fold(0, (a, x) => a + x.variants.length)}', null),
                          if (shown.fold(0, (a, x) => a + x.outOfStock.length) case final n)
                            (Loc.t('Finished', 'ختم'), '$n', n > 0 ? p.red : p.textMuted),
                        ]),
                      ),
                      Expanded(
                        child: shown.isEmpty
                            ? AgEmpty(all.isEmpty
                                ? Loc.t('No items yet.\nTap "New Item" to add an item with all its sizes and rates at once.',
                                    'ابھی کوئی آئٹم نہیں۔\n"نیا آئٹم" دبائیں — سارے سائز اور ریٹ ایک ہی بار میں۔')
                                : Loc.t('Nothing matches.', 'کچھ نہیں ملا۔'))
                            : RefreshIndicator(
                                onRefresh: _load,
                                child: ListView.builder(
                                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                                  itemCount: shown.length,
                                  itemBuilder: (_, i) => _card(p, shown[i]),
                                ),
                              ),
                      ),
                    ]),
                  ),
                ),
    );
  }

  Widget _card(AppPalette p, AgItem a) {
    final labels = [for (final v in a.variants) if (v.label.isNotEmpty) v.label];
    final out = a.outOfStock.length, low = a.low.length;
    return AgCard(
      onTap: () => _open(AgriItemScreen(itemKey: a.key)),
      child: Row(children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: p.flatBlueBg, borderRadius: BorderRadius.circular(12)),
          child: Icon(agIcon(a.group), color: p.flatBlueFg, size: 21),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.textDark)),
            const SizedBox(height: 2),
            Text(labels.isEmpty ? a.variants.first.stockLabel() : labels.join(', '),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
            const SizedBox(height: 4),
            Text('${a.rateRange()} / ${agU(a.rateUnit)}',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.teal)),
          ]),
        ),
        if (out + low > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
                color: (out > 0 ? p.red : p.amber).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
            child: Text(out > 0 ? Loc.t('$out finished', '$out ختم') : Loc.t('$low low', '$low کم'),
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: out > 0 ? p.red : p.amber)),
          ),
        Icon(Icons.chevron_right, color: p.textMuted),
      ]),
    );
  }
}
