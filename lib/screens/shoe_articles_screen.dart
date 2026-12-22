import 'dart:async';

import 'package:flutter/material.dart';

import '../db/product_repository.dart';
import '../db/shoe_repository.dart';
import '../models/shoe.dart';
import '../models/sized_kind.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'shoe_article_form_screen.dart';
import 'shoe_article_screen.dart';
import 'shoe_old_stock_screen.dart';
import 'shoe_size_report_screen.dart';

/// Shoe Articles: har article (maslan "Bata 821") ek card — kitne colors / sizes, kul pairs, khatam sizes.
/// Tap = size x color chart. "+ Naya Article" = ek hi form mein saare sizes / colors aur opening stock.
class ShoeArticlesScreen extends StatefulWidget {
  const ShoeArticlesScreen({super.key});

  @override
  State<ShoeArticlesScreen> createState() => _ShoeArticlesScreenState();
}

class _ShoeArticlesScreenState extends State<ShoeArticlesScreen> {
  List<ShoeArticle>? _all;
  String? _error;
  String _query = '';
  String _gender = '';
  bool _onSaleOnly = false;
  String _cat = '';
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
      final list = await ShoeRepository.instance.articles();
      if (mounted) setState(() => _all = list);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Qism (category) se filter — sirf wo qismen jin ke articles hain.
  Widget _categoryBar(List<ShoeArticle> all) {
    final cats = <String>[];
    for (final a in all) {
      final c = a.category.trim();
      if (c.isNotEmpty && !cats.any((x) => x.toLowerCase() == c.toLowerCase())) cats.add(c);
    }
    if (cats.isEmpty) return const SizedBox.shrink();
    cats.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        children: [
          for (final c in ['', ...cats])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(
                avatar: c.isEmpty ? const Icon(Icons.category_outlined, size: 16) : null,
                label: Text(c.isEmpty ? Loc.t('All types', 'سب اقسام') : c),
                selected: _cat.toLowerCase() == c.toLowerCase(),
                onSelected: (_) => setState(() => _cat = c),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _open(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _all;
    final shown = all == null
        ? const <ShoeArticle>[]
        : all
            .where((a) =>
                (_gender.isEmpty || a.gender == _gender) &&
                (_cat.isEmpty || a.category.toLowerCase() == _cat.toLowerCase()) &&
                (!_onSaleOnly || a.onSale) &&
                a.matches(_query))
            .toList();
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(SizedKind.t('Shoe Articles', 'جوتوں کے آرٹیکل')),
        actions: [
          IconButton(
            tooltip: Loc.t('Old stock & profit', 'پرانا سٹاک اور منافع'),
            icon: const Icon(Icons.history_toggle_off),
            onPressed: () => _open(const ShoeOldStockScreen()),
          ),
          IconButton(
            tooltip: Loc.t('Size stock report', 'سائز سٹاک رپورٹ'),
            icon: const Icon(Icons.straighten),
            onPressed: () => _open(const ShoeSizeReportScreen()),
          ),
        ],
      ),
      floatingActionButton: Session.isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => _open(const ShoeArticleFormScreen()),
              backgroundColor: p.navy,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: Text(Loc.t('New Article', 'نیا آرٹیکل')),
            )
          : null,
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : all == null
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: Column(children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                        child: TextField(
                          decoration: InputDecoration(
                            hintText: Loc.t('Search article, brand, color, size…', 'آرٹیکل، برانڈ، رنگ، سائز تلاش کریں…'),
                            prefixIcon: const Icon(Icons.search),
                            isDense: true,
                            filled: true,
                            fillColor: p.fieldFill,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                      SizedBox(
                        height: 44,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          children: [
                            for (final g in ['', ...ShoeGender.all])
                              Padding(
                                padding: const EdgeInsetsDirectional.only(end: 6),
                                child: ChoiceChip(
                                  label: Text(g.isEmpty ? Loc.t('All', 'سب') : Loc.t(g, ShoeGender.urdu(g))),
                                  selected: _gender == g,
                                  onSelected: (_) => setState(() => _gender = g),
                                ),
                              ),
                            // Sirf wo articles jin par Sale (purana stock) lagi hai.
                            FilterChip(
                              label: Text(Loc.t('On Sale', 'سیل پر')),
                              selected: _onSaleOnly,
                              onSelected: (v) => setState(() => _onSaleOnly = v),
                            ),
                          ],
                        ),
                      ),
                      _categoryBar(all),
                      _summary(p, shown),
                      Expanded(
                        child: shown.isEmpty
                            ? _empty(p, all.isEmpty)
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

  Widget _summary(AppPalette p, List<ShoeArticle> list) {
    final pairs = list.fold(0.0, (a, x) => a + x.totalPairs);
    final out = list.fold(0, (a, x) => a + x.outOfStock.length);
    Widget box(String label, String value, Color c) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: c)),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Row(children: [
        box(Loc.t('Articles', 'آرٹیکل'), '${list.length}', p.textDark),
        const SizedBox(width: 8),
        box(SizedKind.t('Pairs in stock', 'سٹاک میں جوڑے'), _n(pairs), p.teal),
        const SizedBox(width: 8),
        box(Loc.t('Sizes finished', 'ختم سائز'), '$out', out > 0 ? p.red : p.textMuted),
      ]),
    );
  }

  Widget _empty(AppPalette p, bool none) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.inventory_2_outlined, size: 54, color: p.textMuted),
            const SizedBox(height: 10),
            Text(
              none
                  ? SizedKind.t('No shoe articles yet.\nTap "New Article" to add an article with all its sizes and colors at once.',
                      'ابھی کوئی آرٹیکل نہیں۔\n"نیا آرٹیکل" دبائیں — ایک ہی بار میں سارے سائز اور رنگ۔')
                  : Loc.t('Nothing matches.', 'کچھ نہیں ملا۔'),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textMuted),
            ),
          ]),
        ),
      );

  Widget _card(AppPalette p, ShoeArticle a) {
    final out = a.outOfStock.length;
    final low = a.low.length;
    final sizes = a.sizes;
    return Card(
      color: p.cardWhite,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(ShoeArticleScreen(articleKey: a.key)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: p.flatTealBg, borderRadius: BorderRadius.circular(14)),
              child: Center(child: Icon(Icons.straighten, size: 30, color: p.flatTealFg)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: p.textDark)),
                const SizedBox(height: 2),
                Text(
                  [
                    if (a.gender.isNotEmpty) Loc.t(a.gender, ShoeGender.urdu(a.gender)),
                    if (a.category.isNotEmpty) a.category,
                    Loc.t('Size ${sizes.first}–${sizes.last}', 'سائز ${sizes.first}–${sizes.last}'),
                    Loc.t('${a.colors.where((c) => c.isNotEmpty).length} color(s)', '${a.colors.where((c) => c.isNotEmpty).length} رنگ'),
                  ].join('  •  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
                if (out > 0 || low > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (out > 0) Loc.t('$out size(s) finished', '$out سائز ختم'),
                      if (low > 0) Loc.t('$low low', '$low کم'),
                    ].join('  •  '),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: out > 0 ? p.red : p.amber),
                  ),
                ],
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(_n(a.totalPairs), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: p.teal)),
              Text(SizedKind.t('pairs', 'جوڑے'), style: TextStyle(fontSize: 11, color: p.textMuted)),
              if (a.salePrice > 0)
                Text('Rs ${_n(a.salePrice)}${a.priceVaries ? '+' : ''}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: a.onSale ? p.red : p.textDark)),
              if (a.onSale)
                Container(
                  margin: const EdgeInsets.only(top: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: p.red, borderRadius: BorderRadius.circular(6)),
                  child: Text('SALE −${a.salePercent}%',
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

String _n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
