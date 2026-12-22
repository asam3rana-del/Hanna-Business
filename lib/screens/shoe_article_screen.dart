import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/shoe_repository.dart';
import '../models/shoe.dart';
import '../models/sized_kind.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'label_print_screen.dart';
import 'product_screen.dart';
import 'shoe_article_form_screen.dart';

/// Ek article ka size x color chart: har khane mein pairs (laal = khatam, peela = kam).
/// Khana dabayein: barcode, rate, sticker print, item edit. Upar: saare rate ek saath, naye size / color, sab ke sticker.
class ShoeArticleScreen extends StatefulWidget {
  const ShoeArticleScreen({super.key, required this.articleKey});

  final String articleKey;

  @override
  State<ShoeArticleScreen> createState() => _ShoeArticleScreenState();
}

class _ShoeArticleScreenState extends State<ShoeArticleScreen> {
  ShoeArticle? _a;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = await ShoeRepository.instance.article(widget.articleKey);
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

  void _labels(ShoeArticle a, {ShoeVariant? only}) {
    final copies = <String, int>{
      for (final v in only == null ? a.variants : [only])
        v.product.barcode: only != null ? 1 : (v.stock > 0 ? v.stock.round() : 0),
    }..removeWhere((_, n) => n <= 0);
    _push(LabelPrintScreen(initialCopies: copies, initialQuery: only?.product.name ?? a.article));
  }

  Future<void> _editPrices(ShoeArticle a) async {
    final cost = TextEditingController(text: _fmt(a.cost));
    final sale = TextEditingController(text: _fmt(a.salePrice));
    final reorder = TextEditingController(text: _fmt(a.variants.first.product.reorderLevel));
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
        title: Text(Loc.t('Rate for all sizes', 'سب سائز کا ریٹ')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          f(cost, Loc.t('Cost', 'لاگت')),
          f(sale, Loc.t('Sale price', 'سیل ریٹ')),
          f(reorder, SizedKind.t('Low alert at (pairs)', 'کم ہونے کی وارننگ (جوڑے)')),
          Text(Loc.t('Applies to every size and color of ${a.title}.', '${a.title} کے ہر سائز اور رنگ پر لگے گا۔'),
              style: const TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Apply', 'لگائیں'))),
        ],
      ),
    );
    final c = double.tryParse(cost.text.trim());
    final s = double.tryParse(sale.text.trim());
    final r = double.tryParse(reorder.text.trim());
    // Controllers dispose nahi: dialog band hone ki animation abhi inhein istemal kar rahi hoti hai.
    if (ok != true) return;
    final n = await ShoeRepository.instance.updatePrices(a, cost: c, salePrice: s, reorderLevel: r);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('$n items updated', '$n آئٹم اپڈیٹ'))));
    _load();
  }

  /// Purane stock par Sale: discount % (ya seedha rate). Asal rate yaad rehta hai — "End Sale" par wapas.
  Future<void> _startSale(ShoeArticle a) async {
    final pct = TextEditingController(text: '20');
    final price = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Sale on ${a.title}', '${a.title} پر سیل')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${Loc.t('Normal rate', 'اصل ریٹ')}: Rs ${_fmt0(a.normalPrice)}', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          TextField(
            controller: pct,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: Loc.t('Discount %', 'ڈسکاؤنٹ %'), isDense: true, border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          Text(Loc.t('— or —', '— یا —'), style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 10),
          TextField(
            controller: price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: InputDecoration(
                labelText: SizedKind.t('Sale rate per pair (Rs)', 'سیل ریٹ فی جوڑا (روپے)'), isDense: true, border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          Text(
              Loc.t('All sizes get the sale rate. Profit report shows these sales separately.',
                  'سب سائز پر سیل ریٹ لگے گا۔ منافع رپورٹ میں یہ بکری الگ نظر آئے گی۔'),
              style: const TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Put on Sale', 'سیل لگائیں'))),
        ],
      ),
    );
    final pv = double.tryParse(price.text.trim()) ?? 0;
    final pc = double.tryParse(pct.text.trim()) ?? 0;
    if (ok != true || !mounted) return;
    try {
      final n = await ShoeRepository.instance.startSale(a, percent: pv > 0 ? 0 : pc, price: pv);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('Sale on $n sizes', '$n سائز پر سیل'))));
      _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _removeEmpty(ShoeArticle a) async {
    final list = await ShoeRepository.instance.unusedEmptySizes(a);
    if (!mounted) return;
    if (list.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(Loc.t('No extra sizes — every size has stock or history', 'کوئی فالتو سائز نہیں — ہر سائز کا سٹاک یا ریکارڈ ہے'))));
      return;
    }
    final names = list.map((v) => v.color.isEmpty ? SizedKind.current.sizeLabel(v.size) : '${v.color} ${SizedKind.current.sizeLabel(v.size)}').join(', ');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Remove empty sizes?', 'خالی سائز ہٹائیں؟')),
        content: Text(Loc.t(
            'These ${list.length} sizes have 0 stock and were never bought, sold or returned:\n\n$names\n\nThey go to the Recycle Bin. Sizes with stock or any history are not touched.',
            'ان ${list.length} سائز کا سٹاک 0 ہے اور کبھی خریدے، بیچے یا واپس نہیں ہوئے:\n\n$names\n\nیہ Recycle Bin میں چلے جائیں گے۔ جن سائز کا سٹاک یا ریکارڈ ہے وہ نہیں چھیڑے جائیں گے۔')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Remove', 'ہٹائیں'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final (removed, blocked) = await ShoeRepository.instance.removeUnusedEmptySizes(a);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(blocked == 0
            ? Loc.t('$removed empty sizes removed', '$removed خالی سائز ہٹا دیے')
            : Loc.t('$removed removed • $blocked waiting for sync — turn on internet and try again',
                '$removed ہٹا دیے • $blocked سنک باقی — انٹرنیٹ آن کر کے دوبارہ کریں')),
      ));
      _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _endSale(ShoeArticle a) async {
    final n = await ShoeRepository.instance.endSale(a);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Loc.t('Sale ended — normal rate back on $n sizes', 'سیل ختم — $n سائز پر اصل ریٹ واپس'))));
    _load();
  }

  Future<void> _editInfo(ShoeArticle a) async {
    final art = TextEditingController(text: a.article);
    final brand = TextEditingController(text: a.brand);
    final cat = TextEditingController(text: a.category);
    var gender = a.gender.isEmpty ? ShoeGender.gents : a.gender;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(Loc.t('Article details', 'آرٹیکل کی تفصیل')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: art,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: Loc.t('Article no. / name', 'آرٹیکل نمبر / نام'))),
              TextField(
                  controller: brand,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: Loc.t('Brand', 'برانڈ'))),
              TextField(
                  controller: cat,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: Loc.t('Type / category', 'قسم'))),
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final g in ShoeGender.all)
                  ChoiceChip(
                    label: Text(Loc.t(g, ShoeGender.urdu(g))),
                    selected: gender == g,
                    onSelected: (_) => setD(() => gender = g),
                  ),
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
    final name = art.text.trim(), b = brand.text.trim(), c = cat.text.trim();
    // Controllers dispose nahi: dialog band hone ki animation abhi inhein istemal kar rahi hoti hai.
    if (ok != true || !mounted) return;
    try {
      final n = await ShoeRepository.instance.updateArticleInfo(a, article: name, brand: b, gender: gender, category: c);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('$n items updated', '$n آئٹم اپڈیٹ'))));
      final key = shoeArticleKey(name, b);
      if (key != widget.articleKey) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => ShoeArticleScreen(articleKey: key)));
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
        title: Text(a?.title ?? Loc.t('Article', 'آرٹیکل')),
        actions: [
          if (a != null) ...[
            IconButton(
              tooltip: Loc.t('Print stickers (all stock)', 'سٹیکر پرنٹ (سارا سٹاک)'),
              icon: const Icon(Icons.qr_code_2),
              onPressed: () => _labels(a),
            ),
            if (Session.isAdmin)
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'rate') _editPrices(a);
                  if (v == 'info') _editInfo(a);
                  if (v == 'sale') _startSale(a);
                  if (v == 'endsale') _endSale(a);
                  if (v == 'add') _push(ShoeArticleFormScreen(existing: a));
                  if (v == 'empty') _removeEmpty(a);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'rate', child: Text(Loc.t('Rate for all sizes', 'سب سائز کا ریٹ'))),
                  PopupMenuItem(value: 'info', child: Text(Loc.t('Edit name / brand / type', 'نام / برانڈ / قسم تبدیل کریں'))),
                  if (!a.onSale)
                    PopupMenuItem(value: 'sale', child: Text(Loc.t('Put on Sale (old stock)', 'سیل لگائیں (پرانا سٹاک)'))),
                  if (a.onSale)
                    PopupMenuItem(value: 'endsale', child: Text(Loc.t('End Sale (normal rate back)', 'سیل ختم (اصل ریٹ واپس)'))),
                  PopupMenuItem(value: 'add', child: Text(Loc.t('Add sizes / colors', 'سائز / رنگ شامل کریں'))),
                  PopupMenuItem(value: 'empty', child: Text(Loc.t('Remove empty sizes', 'خالی سائز ہٹائیں'))),
                ],
              ),
          ],
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : a == null
              ? Center(child: Text(Loc.t('Article not found', 'آرٹیکل نہیں ملا')))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    _header(p, a),
                    const SizedBox(height: 14),
                    _matrix(p, a),
                    const SizedBox(height: 10),
                    Wrap(spacing: 14, runSpacing: 6, children: [
                      _legend(p.red, Loc.t('Finished', 'ختم')),
                      _legend(p.amber, Loc.t('Low', 'کم')),
                      _legend(p.teal, Loc.t('In stock', 'موجود')),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      Loc.t('Tap a box for barcode, sticker and edit. New stock: Purchase screen (scan the sticker or search "${a.article} ${a.sizes.last}").',
                          'خانہ دبائیں: بارکوڈ، سٹیکر، ترمیم۔ نیا سٹاک: خریداری سکرین (سٹیکر سکین کریں یا "${a.article} ${a.sizes.last}" تلاش کریں)۔'),
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ]),
                ),
    );
  }

  Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 5),
        Text(t, style: const TextStyle(fontSize: 12)),
      ]);

  Widget _header(AppPalette p, ShoeArticle a) {
    final showCost = Session.isAdminOrManager;
    Widget fig(String label, String value, Color c) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
            const SizedBox(height: 2),
            Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: c)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          [
            if (a.gender.isNotEmpty) Loc.t(a.gender, ShoeGender.urdu(a.gender)),
            if (a.category.isNotEmpty) a.category,
            Loc.t('${a.variants.length} size/color items', '${a.variants.length} سائز/رنگ آئٹم'),
          ].join('  •  '),
          style: TextStyle(fontSize: 12.5, color: p.textMuted),
        ),
        const SizedBox(height: 10),
        Row(children: [
          fig(SizedKind.t('Pairs', 'جوڑے'), _fmt0(a.totalPairs), p.teal),
          fig(
              a.onSale ? Loc.t('SALE −${a.salePercent}% (was ${_fmt0(a.normalPrice)})', 'سیل −${a.salePercent}٪ (اصل ${_fmt0(a.normalPrice)})') : Loc.t('Sale rate', 'سیل ریٹ'),
              'Rs ${_fmt0(a.salePrice)}${a.priceVaries ? '+' : ''}',
              a.onSale ? p.red : p.textDark),
          if (showCost) fig(Loc.t('Stock value (cost)', 'سٹاک مالیت (لاگت)'), 'Rs ${_fmt0(a.stockValue)}', p.textDark),
          fig(Loc.t('Finished', 'ختم'), '${a.outOfStock.length}', a.outOfStock.isEmpty ? p.textMuted : p.red),
        ]),
      ]),
    );
  }

  Widget _matrix(AppPalette p, ShoeArticle a) {
    final sizes = a.sizes;
    final colors = a.colors;
    const w = 54.0;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.border)),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SizedBox(width: 90, child: Text(Loc.t('Size →', 'سائز →'), style: TextStyle(fontSize: 11, color: p.textMuted))),
            for (final s in sizes)
              SizedBox(
                width: w,
                child: Text(s, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
              ),
            SizedBox(
              width: w,
              child: Text(Loc.t('Total', 'کل'),
                  textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, color: p.textMuted)),
            ),
          ]),
          const SizedBox(height: 6),
          for (final c in colors)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                SizedBox(
                  width: 90,
                  child: Text(c.isEmpty ? '—' : c,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                for (final s in sizes) SizedBox(width: w, child: _cell(p, a, a.cell(c, s))),
                SizedBox(
                  width: w,
                  child: Text(
                    _fmt0(a.variants.where((v) => v.color == c && v.stock > 0).fold(0.0, (x, v) => x + v.stock)),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w800, color: p.textMuted),
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _cell(AppPalette p, ShoeArticle a, ShoeVariant? v) {
    if (v == null) {
      return Center(child: Text('·', style: TextStyle(color: p.textMuted)));
    }
    final st = v.stock;
    final low = st > 0 && v.product.reorderLevel > 0 && st <= v.product.reorderLevel;
    final color = st <= 0 ? p.red : (low ? p.amber : p.teal);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _cellSheet(p, a, v),
          child: Container(
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: color.withValues(alpha: 0.55)),
            ),
            child: Text(_fmt0(st), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: color)),
          ),
        ),
      ),
    );
  }

  Future<void> _cellSheet(AppPalette p, ShoeArticle a, ShoeVariant v) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v.product.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(
              '${Loc.t('Barcode', 'بارکوڈ')}: ${v.product.barcode}\n'
              '${Loc.t('Stock', 'سٹاک')}: ${_fmt0(v.stock)} ${SizedKind.t('pairs', 'جوڑے')}   •   '
              '${Loc.t('Sale', 'سیل')}: Rs ${_fmt0(v.product.salePrice)}'
              '${Session.isAdminOrManager ? '   •   ${Loc.t('Cost', 'لاگت')}: Rs ${_fmt0(v.product.cost)}' : ''}',
              style: TextStyle(color: p.textMuted, height: 1.5),
            ),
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
      ),
    );
  }
}

String _fmt(double v) => v <= 0 ? '' : (v == v.roundToDouble() ? v.toInt().toString() : '$v');
String _fmt0(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
