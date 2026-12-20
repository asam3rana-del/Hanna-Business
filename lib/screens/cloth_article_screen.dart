import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/cloth_repository.dart';
import '../models/cloth.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'cloth_article_form_screen.dart';
import 'label_print_screen.dart';
import 'product_screen.dart';

/// Ek design ke saare rang: har rang ka stock (laal = khatam, peela = kam).
/// Rang dabayein: barcode, rate, sticker print, item edit; than ho to "kitne gaz = kitne paise" hisaab.
/// Upar: saare rangon ka rate ek saath, naye rang, sab ke sticker.
class ClothArticleScreen extends StatefulWidget {
  const ClothArticleScreen({super.key, required this.articleKey});

  final String articleKey;

  @override
  State<ClothArticleScreen> createState() => _ClothArticleScreenState();
}

class _ClothArticleScreenState extends State<ClothArticleScreen> {
  ClothArticle? _a;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = await ClothRepository.instance.article(widget.articleKey);
    if (mounted) {
      setState(() {
        _a = a;
        _loading = false;
      });
    }
  }

  Future<void> _push(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    _load();
  }

  /// Suit: har suit ka ek sticker. Than: har rang ka ek sticker (than par lagane ke liye).
  void _labels(ClothArticle a, {ClothVariant? only}) {
    final copies = <String, int>{
      for (final v in only == null ? a.variants : [only])
        v.product.barcode: only != null || a.isFabric ? 1 : (v.stock > 0 ? v.stock.round() : 0),
    }..removeWhere((_, n) => n <= 0);
    _push(LabelPrintScreen(initialCopies: copies, initialQuery: only?.product.name ?? a.design));
  }

  Future<void> _editPrices(ClothArticle a) async {
    final cost = TextEditingController(text: _fmt(a.cost));
    final sale = TextEditingController(text: _fmt(a.salePrice));
    final wholesale = TextEditingController(text: _fmt(a.variants.first.product.wholesalePrice));
    final reorder = TextEditingController(text: _fmt(a.variants.first.product.reorderLevel));
    final per = a.isFabric ? Loc.t('per ${a.unit}', 'فی ${ClothUnit.urdu(a.unit)}') : Loc.t('per suit', 'فی سوٹ');
    Widget f(TextEditingController c, String l) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: InputDecoration(labelText: l, isDense: true, border: const OutlineInputBorder()),
          ),
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Rate for all colors', 'سب رنگوں کا ریٹ')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            f(cost, '${Loc.t('Cost', 'لاگت')} ($per)'),
            f(sale, '${Loc.t('Sale rate', 'سیل ریٹ')} ($per)'),
            f(wholesale, '${Loc.t('Wholesale', 'ہول سیل')} ($per)'),
            f(reorder, '${Loc.t('Low alert at', 'کم ہونے کی وارننگ')} (${Loc.t(a.unit, ClothUnit.urdu(a.unit))})'),
            Text(Loc.t('Applies to every color of ${a.title}.', '${a.title} کے ہر رنگ پر لگے گا۔'),
                style: const TextStyle(fontSize: 12)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Apply', 'لگائیں'))),
        ],
      ),
    );
    final c = double.tryParse(cost.text.trim());
    final s = double.tryParse(sale.text.trim());
    final w = double.tryParse(wholesale.text.trim());
    final r = double.tryParse(reorder.text.trim());
    // Controllers dispose nahi: dialog band hone ki animation abhi inhein istemal kar rahi hoti hai.
    if (ok != true) return;
    final n = await ClothRepository.instance.updatePrices(a, cost: c, salePrice: s, wholesalePrice: w, reorderLevel: r);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('$n items updated', '$n آئٹم اپڈیٹ'))));
    _load();
  }

  /// Design ka naam / brand / kapra / piece / than ki lambai (sab rangon par). Qism aur unit nahi badalti.
  Future<void> _editInfo(ClothArticle a) async {
    final design = TextEditingController(text: a.design);
    final brand = TextEditingController(text: a.brand);
    final fabric = TextEditingController(text: a.fabric);
    final than = TextEditingController(text: _fmt(a.thanLength));
    var pieces = a.pieces.isEmpty ? clothPieces[1] : a.pieces;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(Loc.t('Design details', 'ڈیزائن کی تفصیل')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                  controller: design,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: Loc.t('Design no. / name', 'ڈیزائن نمبر / نام'))),
              TextField(
                  controller: brand,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: Loc.t('Brand / mill', 'برانڈ / مل'))),
              TextField(
                  controller: fabric,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: Loc.t('Fabric', 'کپڑا'))),
              const SizedBox(height: 10),
              if (a.isFabric)
                TextField(
                  controller: than,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: InputDecoration(
                      labelText: Loc.t('1 than =', '1 تھان ='), suffixText: Loc.t(a.unit, ClothUnit.urdu(a.unit))),
                )
              else
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final pc in clothPieces)
                    ChoiceChip(label: Text(pc), selected: pieces == pc, onSelected: (_) => setD(() => pieces = pc)),
                ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Save', 'محفوظ کریں'))),
          ],
        ),
      ),
    );
    final d = design.text.trim(), b = brand.text.trim(), f = fabric.text.trim();
    final len = double.tryParse(than.text.trim()) ?? 0;
    // Controllers dispose nahi: dialog band hone ki animation abhi inhein istemal kar rahi hoti hai.
    if (ok != true || !mounted) return;
    try {
      final n = await ClothRepository.instance
          .updateArticleInfo(a, design: d, brand: b, fabric: f, pieces: pieces, thanLength: len);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('$n items updated', '$n آئٹم اپڈیٹ'))));
      final key = clothArticleKey(d, b);
      if (key != widget.articleKey) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => ClothArticleScreen(articleKey: key)));
      } else {
        _load();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final a = _a;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(a?.title ?? Loc.t('Design', 'ڈیزائن')),
        actions: [
          if (a != null) ...[
            IconButton(
              tooltip: Loc.t('Print stickers', 'سٹیکر پرنٹ'),
              icon: const Icon(Icons.qr_code_2),
              onPressed: () => _labels(a),
            ),
            if (Session.isAdmin)
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'rate') _editPrices(a);
                  if (v == 'info') _editInfo(a);
                  if (v == 'add') _push(ClothArticleFormScreen(existing: a));
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'rate', child: Text(Loc.t('Rate for all colors', 'سب رنگوں کا ریٹ'))),
                  PopupMenuItem(
                      value: 'info', child: Text(Loc.t('Edit name / brand / fabric', 'نام / برانڈ / کپڑا تبدیل کریں'))),
                  PopupMenuItem(value: 'add', child: Text(Loc.t('Add colors', 'رنگ شامل کریں'))),
                ],
              ),
          ],
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : a == null
              ? Center(child: Text(Loc.t('Design not found', 'ڈیزائن نہیں ملا')))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: ListView(padding: const EdgeInsets.all(16), children: [
                        _header(p, a),
                        const SizedBox(height: 14),
                        for (final c in a.colors)
                          if (a.cell(c) case final v?) _row(p, a, v),
                        const SizedBox(height: 10),
                        Wrap(spacing: 14, runSpacing: 6, children: [
                          _legend(p.red, Loc.t('Finished', 'ختم')),
                          _legend(p.amber, Loc.t('Low', 'کم')),
                          _legend(p.teal, Loc.t('In stock', 'موجود')),
                        ]),
                        const SizedBox(height: 8),
                        Text(
                          a.isFabric
                              ? Loc.t('Sale: search "${a.design}" and type the ${a.unit} (2.5 is fine). New than: Purchase screen.',
                                  'سیل: "${a.design}" تلاش کریں اور ${ClothUnit.urdu(a.unit)} لکھیں (2.5 بھی)۔ نیا تھان: خریداری سکرین۔')
                              : Loc.t('Tap a color for barcode, sticker and edit. New stock: Purchase screen (scan the sticker or search "${a.design}").',
                                  'رنگ دبائیں: بارکوڈ، سٹیکر، ترمیم۔ نیا سٹاک: خریداری سکرین (سٹیکر سکین کریں یا "${a.design}" تلاش کریں)۔'),
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                      ]),
                    ),
                  ),
                ),
    );
  }

  Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 5),
        Text(t, style: const TextStyle(fontSize: 12)),
      ]);

  Widget _header(AppPalette p, ClothArticle a) {
    final showCost = Session.isAdminOrManager;
    Widget fig(String label, String value, Color c) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: c)),
            ),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          [
            Loc.t(ClothKind.english(a.kind), ClothKind.urdu(a.kind)),
            if (a.subtitle.isNotEmpty) a.subtitle,
            Loc.t('${a.variants.length} color item(s)', '${a.variants.length} رنگ آئٹم'),
          ].join('  •  '),
          style: TextStyle(fontSize: 12.5, color: p.textMuted),
        ),
        const SizedBox(height: 10),
        Row(children: [
          fig(Loc.t('Stock', 'سٹاک'), a.stockLabel(), p.teal),
          fig(Loc.t('Sale rate', 'سیل ریٹ'),
              'Rs ${fmtQty(a.salePrice)}${a.priceVaries ? '+' : ''}${a.isFabric ? '/${a.unit}' : ''}', p.textDark),
          if (showCost) fig(Loc.t('Stock value (cost)', 'سٹاک مالیت (لاگت)'), 'Rs ${fmtQty(a.stockValue.roundToDouble())}', p.textDark),
          fig(Loc.t('Finished', 'ختم'), '${a.outOfStock.length}', a.outOfStock.isEmpty ? p.textMuted : p.red),
        ]),
      ]),
    );
  }

  Widget _row(AppPalette p, ClothArticle a, ClothVariant v) {
    final color = v.isOut ? p.red : (v.isLow ? p.amber : p.teal);
    return Card(
      color: p.cardWhite,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _sheet(p, a, v),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Container(
              width: 10,
              height: 38,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.color.isEmpty ? Loc.t('(single color)', '(ایک رنگ)') : v.color,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: p.textDark)),
                Text(
                  '${v.product.barcode}   •   Rs ${fmtQty(v.product.salePrice)}${a.isFabric ? '/${v.unit}' : ''}',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(fmtQty(v.stock), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: color)),
              Text(
                a.isFabric && v.thanLength > 0 && v.stock >= v.thanLength
                    ? thanBreakdown(v.stock, v.thanLength, v.unit)
                    : Loc.t(v.unit, ClothUnit.urdu(v.unit)),
                style: TextStyle(fontSize: 11, color: p.textMuted),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Future<void> _sheet(AppPalette p, ClothArticle a, ClothVariant v) async {
    final cut = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final q = double.tryParse(cut.text.trim()) ?? 0;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(ctx).viewInsets.bottom),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.product.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Text(
                  '${Loc.t('Barcode', 'بارکوڈ')}: ${v.product.barcode}\n'
                  '${Loc.t('Stock', 'سٹاک')}: ${a.isFabric ? thanBreakdown(v.stock, v.thanLength, v.unit) : '${fmtQty(v.stock)} suit'}   •   '
                  '${Loc.t('Sale', 'سیل')}: Rs ${fmtQty(v.product.salePrice)}'
                  '${Session.isAdminOrManager ? '   •   ${Loc.t('Cost', 'لاگت')}: Rs ${fmtQty(v.product.cost)}' : ''}',
                  style: TextStyle(color: p.textMuted, height: 1.5),
                ),
                if (a.isFabric) ...[
                  const SizedBox(height: 12),
                  // Gahak ko foran batane ke liye: kitne gaz = kitne paise (sale screen par bhi yahi hisaab).
                  TextField(
                    controller: cut,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    decoration: InputDecoration(
                      labelText: Loc.t('Price check: how many ${v.unit}?', 'قیمت دیکھیں: کتنے ${ClothUnit.urdu(v.unit)}؟'),
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixText: q > 0 ? '= Rs ${fmtQty((q * v.product.salePrice).roundToDouble())}' : null,
                    ),
                    onChanged: (_) => setSheet(() {}),
                  ),
                ],
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.qr_code_2),
                      label: Text(Loc.t('Sticker', 'سٹیکر')),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _labels(a, only: v);
                      },
                    ),
                  ),
                  if (Session.isAdmin) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(Loc.t('Edit item', 'آئٹم ترمیم')),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _push(ProductScreen(editBarcode: v.product.barcode));
                        },
                      ),
                    ),
                  ],
                ]),
              ]),
            ),
          );
        },
      ),
    );
    // Sheet ki band hone wali animation khatam hone do, phir controller chhoro.
    Future<void>.delayed(const Duration(milliseconds: 500), cut.dispose);
  }
}

String _fmt(double v) => v <= 0 ? '' : (v == v.roundToDouble() ? v.toInt().toString() : '$v');
