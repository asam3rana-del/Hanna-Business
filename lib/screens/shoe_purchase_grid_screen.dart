import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/purchase_repository.dart';
import '../db/shoe_repository.dart';
import '../models/shoe.dart';
import '../models/sized_kind.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'shoe_article_form_screen.dart';

/// Purchase mein "Article se add": article chunein, phir rang x size ke khano mein sirf qty (pairs) likhein —
/// saare sizes ek dafa mein bill ki lines ban jate hain. Wapas: [PurchaseLine] ki list (khali / cancel = null).
class ShoePurchaseGridScreen extends StatefulWidget {
  const ShoePurchaseGridScreen({super.key});

  static Future<List<PurchaseLine>?> open(BuildContext context) => Navigator.of(context)
      .push<List<PurchaseLine>>(MaterialPageRoute(builder: (_) => const ShoePurchaseGridScreen()));

  @override
  State<ShoePurchaseGridScreen> createState() => _ShoePurchaseGridScreenState();
}

class _ShoePurchaseGridScreenState extends State<ShoePurchaseGridScreen> {
  List<ShoeArticle>? _all;
  ShoeArticle? _a;
  String _query = '';
  final _cost = TextEditingController();
  final _sale = TextEditingController();
  final Map<String, TextEditingController> _cells = {};

  @override
  void initState() {
    super.initState();
    ShoeRepository.instance.articles().then((v) {
      if (mounted) setState(() => _all = v);
    });
  }

  @override
  void dispose() {
    for (final c in [_cost, _sale, ..._cells.values]) {
      c.dispose();
    }
    super.dispose();
  }

  String _fmt(double v) => v <= 0 ? '' : (v == v.roundToDouble() ? v.toInt().toString() : '$v');

  void _pick(ShoeArticle a) {
    for (final c in _cells.values) {
      c.dispose();
    }
    _cells.clear();
    setState(() {
      _a = a;
      _cost.text = _fmt(a.cost);
      _sale.text = _fmt(a.salePrice);
    });
  }

  TextEditingController _cell(ShoeVariant v) => _cells.putIfAbsent(v.product.barcode, TextEditingController.new);

  double get _pairs => _cells.values.fold(0.0, (s, c) => s + (double.tryParse(c.text.trim()) ?? 0));

  void _done() {
    final a = _a;
    if (a == null) return;
    final cost = double.tryParse(_cost.text.trim()) ?? 0;
    final sale = double.tryParse(_sale.text.trim()) ?? 0;
    if (cost <= 0) {
      _toast(SizedKind.t('Enter purchase rate (per pair)', 'خریداری ریٹ (فی جوڑا) لکھیں'));
      return;
    }
    // Sale rate badla ho to hi products ka sale rate update (0 = na badlo).
    final saleChanged = sale > 0 && (sale - a.salePrice).abs() > 0.001;
    final lines = <PurchaseLine>[];
    for (final v in a.variants) {
      final q = double.tryParse(_cells[v.product.barcode]?.text.trim() ?? '') ?? 0;
      if (q <= 0) continue;
      lines.add(PurchaseLine(
        itemName: v.product.name,
        barcode: v.product.barcode,
        qty: q,
        unit: v.product.unit,
        rate: cost,
        amount: q * cost,
        retailRate: saleChanged ? sale : 0.0,
      ));
    }
    if (lines.isEmpty) {
      _toast(SizedKind.t('Enter pairs in at least one size', 'کم از کم ایک سائز میں جوڑے لکھیں'));
      return;
    }
    Navigator.of(context).pop(lines);
  }

  /// Garments aksar set mein aate hain (S1 M2 L2 XL1): set likho, har rang ke saare khane khud bhar jate hain.
  Future<void> _fillSet(ShoeArticle a) async {
    final sets = TextEditingController(text: '1');
    final per = {for (final s in a.sizes) s: TextEditingController(text: '1')};
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Fill by set', 'سیٹ سے بھریں')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(Loc.t('Pieces of each size in one set', 'ایک سیٹ میں ہر سائز کے پیس')),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 10, children: [
              for (final e in per.entries)
                SizedBox(
                  width: 62,
                  child: TextField(
                    key: ValueKey('set_${e.key}'),
                    controller: e.value,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: digits,
                    decoration: InputDecoration(labelText: e.key, isDense: true, border: const OutlineInputBorder()),
                  ),
                ),
            ]),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('set_count'),
              controller: sets,
              keyboardType: TextInputType.number,
              inputFormatters: digits,
              decoration: InputDecoration(
                  labelText: Loc.t('Sets of each color', 'ہر رنگ کے کتنے سیٹ'), isDense: true, border: const OutlineInputBorder()),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Fill', 'بھریں'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final n = int.tryParse(sets.text) ?? 0;
    setState(() {
      for (final v in a.variants) {
        final q = n * (int.tryParse(per[v.size]?.text ?? '') ?? 0);
        _cell(v).text = q > 0 ? '$q' : '';
      }
    });
  }

  /// Grid ke andar hi naya size / rang: sirf wahi khane bante hain (baqi sizes dobara / duplicate nahi).
  Future<void> _addSize(ShoeArticle a) async {
    final sizeCtrl = TextEditingController();
    final colorCtrl = TextEditingController(text: a.colors.where((c) => c.isNotEmpty).length == 1 ? a.colors.firstWhere((c) => c.isNotEmpty) : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Add size / color', 'سائز / رنگ شامل کریں')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: sizeCtrl,
            autofocus: true,
            decoration: InputDecoration(labelText: Loc.t('Size(s) *', 'سائز *'), hintText: SizedKind.current.isGarments ? 'XL   or   S, M, L' : '45   or   40, 41'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: colorCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: Loc.t('Color (empty = all colors of this article)', 'رنگ (خالی = اس آرٹیکل کے سب رنگ)'),
              hintText: a.colors.where((c) => c.isNotEmpty).join(', '),
            ),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Add', 'شامل کریں'))),
        ],
      ),
    );
    final sizes = parseSizes(sizeCtrl.text);
    final colors = parseColors(colorCtrl.text);
    // Controllers dispose nahi: dialog band hone ki animation abhi inhein istemal kar rahi hoti hai.
    if (ok != true || !mounted || sizes.isEmpty) return;
    try {
      final made = await ShoeRepository.instance.addCells(a, sizes: sizes, colors: colors);
      final fresh = await ShoeRepository.instance.article(a.key);
      if (!mounted) return;
      setState(() {
        _a = fresh ?? a;
        _all = null;
      });
      ShoeRepository.instance.articles().then((v) {
        if (mounted) setState(() => _all = v);
      });
      _toast(made == 0
          ? Loc.t('These sizes already exist', 'یہ سائز پہلے سے موجود ہیں')
          : SizedKind.t('$made new size/color added — now enter pairs', '$made نیا سائز/رنگ شامل — اب جوڑے لکھیں'));
    } catch (e) {
      if (mounted) _toast('${Loc.t('Could not add', 'شامل نہیں ہوا')}: $e');
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final a = _a;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(a == null ? Loc.t('Purchase by article', 'آرٹیکل سے خریداری') : a.title),
        leading: a == null
            ? null
            : IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => _a = null)),
      ),
      bottomNavigationBar: a == null
          ? null
          : SafeArea(
              child: Padding(
                // Keyboard khula ho (khano mein number likhte waqt) to bhi button keyboard ke upar nazar aaye.
          padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), // rang theme se (dark mode mein bhi parhne layak)
                  onPressed: _done,
                  icon: const Icon(Icons.playlist_add),
                  label: Text(SizedKind.t('Add ${_pairs.round()} pairs to bill', '${_pairs.round()} جوڑے بل میں ڈالیں')),
                ),
              ),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: a == null ? _list(p) : _grid(p, a),
        ),
      ),
    );
  }

  /// Article abhi bana hi nahi: yahin rang / size ke saath bana kar seedha bill mein.
  Future<void> _newArticle() async {
    final lines = await ShoeArticleFormScreen.openForPurchase(context, name: _query.trim());
    if (lines != null && lines.isNotEmpty && mounted) Navigator.of(context).pop(lines);
  }

  Widget _list(AppPalette p) {
    final all = _all;
    if (all == null) return const Center(child: CircularProgressIndicator());
    final shown = all.where((x) => x.matches(_query)).toList();
    return ListView(padding: const EdgeInsets.all(12), children: [
      TextField(
        autofocus: true,
        decoration: InputDecoration(
          hintText: Loc.t('Search article / brand…', 'آرٹیکل / برانڈ تلاش کریں…'),
          prefixIcon: const Icon(Icons.search),
          isDense: true,
          filled: true,
          fillColor: p.fieldFill,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onChanged: (v) => setState(() => _query = v),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), foregroundColor: p.teal, side: BorderSide(color: p.teal, width: 1.4)),
        onPressed: _newArticle,
        icon: const Icon(Icons.add),
        label: Text(Loc.t('New article (colors & sizes)', 'نیا آرٹیکل (رنگ اور سائز)'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      const SizedBox(height: 10),
      if (all.isEmpty)
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
              SizedKind.t('No shoe articles yet — first make one in Shoe Articles > New Article.',
                  'ابھی کوئی آرٹیکل نہیں — پہلے Shoe Articles > New Article سے بنائیں۔'),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textMuted)),
        ),
      for (final x in shown)
        Card(
          elevation: 0,
          color: p.cardWhite,
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
          child: ListTile(
            title: Text(x.title, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text([
              Loc.t('Size ${x.sizes.first}–${x.sizes.last}', 'سائز ${x.sizes.first}–${x.sizes.last}'),
              if (x.colors.any((c) => c.isNotEmpty)) x.colors.where((c) => c.isNotEmpty).join(', '),
            ].join('  •  ')),
            trailing: Text('${x.totalPairs.round()} ${Loc.t('in stock', 'موجود')}', style: TextStyle(color: p.textMuted)),
            onTap: () => _pick(x),
          ),
        ),
    ]);
  }

  Widget _grid(AppPalette p, ShoeArticle a) {
    final sizes = a.sizes;
    const w = 58.0;
    InputDecoration dec(String label) => InputDecoration(
          labelText: label,
          isDense: true,
          filled: true,
          fillColor: p.fieldFill,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        );
    final numFmt = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _cost,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: numFmt,
            decoration: dec(SizedKind.t('Purchase rate / pair', 'خریداری ریٹ / جوڑا')),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: _sale,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: numFmt,
            decoration: dec(SizedKind.t('Sale rate / pair', 'سیل ریٹ / جوڑا')),
          ),
        ),
      ]),
      const SizedBox(height: 16),
      Text(SizedKind.t('PAIRS PER SIZE', 'ہر سائز کے جوڑے'),
          style: TextStyle(fontSize: 12, letterSpacing: 1.1, fontWeight: FontWeight.w900, color: p.teal)),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              SizedBox(width: 90, child: Text(Loc.t('Color \\ Size', 'رنگ \\ سائز'), style: TextStyle(fontSize: 11, color: p.textMuted))),
              for (final s in sizes)
                SizedBox(
                  width: w,
                  child: Text(s, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
                ),
            ]),
            const SizedBox(height: 6),
            for (final c in a.colors)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  SizedBox(
                    width: 90,
                    child: Text(c.isEmpty ? '—' : c,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  for (final s in sizes)
                    SizedBox(
                      width: w,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: switch (a.cell(c, s)) {
                          null => Center(child: Text('·', style: TextStyle(color: p.textMuted))),
                          final ShoeVariant v => TextField(
                              controller: _cell(v),
                              textAlign: TextAlign.center,
                              keyboardType: TextInputType.number,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                              textInputAction: TextInputAction.next,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                hintText: '0',
                                helperText: '${v.stock.round()}',
                                helperStyle: TextStyle(fontSize: 9, color: v.stock <= 0 ? p.red : p.textMuted),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                                filled: true,
                                fillColor: p.fieldFill,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                        },
                      ),
                    ),
                ]),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Wrap(spacing: 8, runSpacing: 4, children: [
          if (SizedKind.current.isGarments)
            FilledButton.tonalIcon(
              onPressed: () => _fillSet(a),
              icon: const Icon(Icons.inventory_2_outlined),
              label: Text(Loc.t('Fill by set', 'سیٹ سے بھریں')),
            ),
          OutlinedButton.icon(
            onPressed: () => _addSize(a),
            icon: const Icon(Icons.add),
            label: Text(Loc.t('Size / color', 'سائز / رنگ')),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Text(
        SizedKind.t('Small number under each box = pairs in stock now. Empty boxes are skipped. Size not in the list? Tap "+ Size / color" — only that size is added.',
            'ہر خانے کے نیچے چھوٹا نمبر = ابھی سٹاک۔ خالی خانے چھوڑ دیے جاتے ہیں۔ سائز لسٹ میں نہیں؟ "+ سائز / رنگ" دبائیں — صرف وہی سائز بنے گا۔'),
        style: TextStyle(fontSize: 12, color: p.textMuted),
      ),
    ]);
  }
}
