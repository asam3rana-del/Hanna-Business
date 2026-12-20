import 'dart:async';

import 'package:flutter/material.dart';

import '../db/cloth_repository.dart';
import '../db/product_repository.dart';
import '../models/cloth.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'cloth_article_form_screen.dart';
import 'cloth_article_screen.dart';
import 'cloth_stock_report_screen.dart';

/// Cloth Designs: har design (maslan "Gul Ahmed 1024") ek card — kitne rang, kul suit / gaz, khatam rang.
/// Tap = rangon ki list. "+ Naya Design" = ek hi form mein saare rang aur opening stock.
class ClothArticlesScreen extends StatefulWidget {
  const ClothArticlesScreen({super.key, this.initialKind = ''});

  /// '' = sab, [ClothKind.suit] ya [ClothKind.fabric].
  final String initialKind;

  @override
  State<ClothArticlesScreen> createState() => _ClothArticlesScreenState();
}

class _ClothArticlesScreenState extends State<ClothArticlesScreen> {
  List<ClothArticle>? _all;
  String? _error;
  String _query = '';
  late String _kind = widget.initialKind;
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
      final list = await ClothRepository.instance.articles();
      if (mounted) setState(() => _all = list);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _open(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    _load();
  }

  String _kindLabel(String k) => k.isEmpty ? Loc.t('All', 'سب') : Loc.t(ClothKind.english(k), ClothKind.urdu(k));

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _all;
    final shown = all == null
        ? const <ClothArticle>[]
        : all.where((a) => (_kind.isEmpty || a.kind == _kind) && a.matches(_query)).toList();
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(Loc.t('Cloth Designs', 'کپڑے کے ڈیزائن')),
        actions: [
          IconButton(
            tooltip: Loc.t('Cloth stock report', 'کپڑا سٹاک رپورٹ'),
            icon: const Icon(Icons.assessment_outlined),
            onPressed: () => _open(const ClothStockReportScreen()),
          ),
        ],
      ),
      floatingActionButton: Session.isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => _open(ClothArticleFormScreen(initialKind: _kind.isEmpty ? ClothKind.suit : _kind)),
              backgroundColor: p.navy,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: Text(Loc.t('New Design', 'نیا ڈیزائن')),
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
                            hintText: Loc.t('Search design, brand, fabric, color…', 'ڈیزائن، برانڈ، کپڑا، رنگ تلاش کریں…'),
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
                            for (final k in ['', ...ClothKind.all])
                              Padding(
                                padding: const EdgeInsetsDirectional.only(end: 6),
                                child: ChoiceChip(
                                  label: Text(_kindLabel(k)),
                                  selected: _kind == k,
                                  onSelected: (_) => setState(() => _kind = k),
                                ),
                              ),
                          ],
                        ),
                      ),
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

  Widget _summary(AppPalette p, List<ClothArticle> list) {
    final suits = list.where((a) => !a.isFabric).fold(0.0, (a, x) => a + x.totalStock);
    final gaz = list.where((a) => a.isFabric && a.unit != ClothUnit.meter).fold(0.0, (a, x) => a + x.totalStock);
    final meter = list.where((a) => a.isFabric && a.unit == ClothUnit.meter).fold(0.0, (a, x) => a + x.totalStock);
    final out = list.fold(0, (a, x) => a + x.outOfStock.length);
    Widget box(String label, String value, Color c) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: c)),
              ),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Row(children: [
        box(Loc.t('Suits', 'سوٹ'), fmtQty(suits), p.teal),
        const SizedBox(width: 8),
        box(meter > 0 && gaz == 0 ? Loc.t('Meter', 'میٹر') : Loc.t('Gaz', 'گز'),
            fmtQty(meter > 0 && gaz == 0 ? meter : gaz) + (meter > 0 && gaz > 0 ? ' + ${fmtQty(meter)}m' : ''), p.teal),
        const SizedBox(width: 8),
        box(Loc.t('Colors finished', 'ختم رنگ'), '$out', out > 0 ? p.red : p.textMuted),
      ]),
    );
  }

  Widget _empty(AppPalette p, bool none) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.checkroom_outlined, size: 54, color: p.textMuted),
            const SizedBox(height: 10),
            Text(
              none
                  ? Loc.t('No designs yet.\nTap "New Design" to add an unstitched suit or a than (gaz) with all its colors at once.',
                      'ابھی کوئی ڈیزائن نہیں۔\n"نیا ڈیزائن" دبائیں — ان سلا سوٹ یا تھان (گز)، سارے رنگ ایک ہی بار میں۔')
                  : Loc.t('Nothing matches.', 'کچھ نہیں ملا۔'),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textMuted),
            ),
          ]),
        ),
      );

  Widget _card(AppPalette p, ClothArticle a) {
    final out = a.outOfStock.length;
    final low = a.low.length;
    final nColors = a.colors.where((c) => c.isNotEmpty).length;
    return Card(
      color: p.cardWhite,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(ClothArticleScreen(articleKey: a.key)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                  color: a.isFabric ? p.flatBlueBg : p.flatTealBg, borderRadius: BorderRadius.circular(14)),
              child: Center(
                child: a.isFabric
                    ? Icon(Icons.straighten, size: 26, color: p.flatBlueFg)
                    : Icon(Icons.checkroom_outlined, size: 28, color: p.flatTealFg),
              ),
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
                    Loc.t(ClothKind.english(a.kind), ClothKind.urdu(a.kind)),
                    if (a.subtitle.isNotEmpty) a.subtitle,
                    if (nColors > 0) Loc.t('$nColors color(s)', '$nColors رنگ'),
                  ].join('  •  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
                if (out > 0 || low > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (out > 0) Loc.t('$out color(s) finished', '$out رنگ ختم'),
                      if (low > 0) Loc.t('$low low', '$low کم'),
                    ].join('  •  '),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: out > 0 ? p.red : p.amber),
                  ),
                ],
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(fmtQty(a.totalStock), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: p.teal)),
              Text(Loc.t(a.unit, ClothUnit.urdu(a.unit)), style: TextStyle(fontSize: 11, color: p.textMuted)),
              if (a.salePrice > 0)
                Text('Rs ${fmtQty(a.salePrice)}${a.priceVaries ? '+' : ''}${a.isFabric ? '/${a.unit}' : ''}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textDark)),
            ]),
          ]),
        ),
      ),
    );
  }
}
