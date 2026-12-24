import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/cloth_colors.dart';
import '../db/cloth_repository.dart';
import '../db/purchase_repository.dart';
import '../models/cloth.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// Naya design (ya maujooda design mein naye rang): ek hi form mein
/// * qism: Unstitched Suit (ginti) ya Than / Gaz (gaz-meter mein, adha gaz bhi),
/// * design no. / naam, brand, kapra (Lawn, Cotton…), 2/3 piece ya than ki lambai,
/// * rang, rate aur har rang ka opening stock (than ho to "than + gaz" mein).
/// Har rang ek alag item (apna barcode) banta hai.
class ClothArticleFormScreen extends StatefulWidget {
  const ClothArticleFormScreen(
      {super.key, this.existing, this.initialKind = ClothKind.suit, this.forPurchase = false, this.initialName = '', this.initialCost = 0, this.initialSale = 0});

  static Future<List<PurchaseLine>?> openForPurchase(BuildContext context, {String name = '', double cost = 0, double sale = 0}) =>
      Navigator.of(context).push<List<PurchaseLine>>(
          MaterialPageRoute(builder: (_) => ClothArticleFormScreen(forPurchase: true, initialName: name, initialCost: cost, initialSale: sale)));

  /// Purchase ke beech se: opening stock ki jagah khareede hue adad; wapas [PurchaseLine] ki list (stock bill save par barhta hai).
  /// Khali list = "Saada item" dabaya (rang / size ke baghair).
  final bool forPurchase;
  final String initialName;
  final double initialCost, initialSale;

  /// Diya ho to: naam / brand / qism band, sirf naye rang judte hain (purane rang nahi chhedte).
  final ClothArticle? existing;

  final String initialKind;

  @override
  State<ClothArticleFormScreen> createState() => _ClothArticleFormScreenState();
}

class _ClothArticleFormScreenState extends State<ClothArticleFormScreen> {
  final _design = TextEditingController();
  final _brand = TextEditingController();
  final _fabric = TextEditingController();
  final _colors = TextEditingController();
  final _thanLen = TextEditingController();
  final _cost = TextEditingController();
  final _sale = TextEditingController();
  final _wholesale = TextEditingController();
  final _reorder = TextEditingController();

  /// Rang -> opening (suit: ginti; fabric: than ginti aur alag se gaz).
  final Map<String, TextEditingController> _qty = {};
  final Map<String, TextEditingController> _thans = {};

  String _kind = ClothKind.suit;
  String _pieces = '3 Piece';
  String _unit = ClothUnit.gaz;
  bool _saving = false;

  ClothArticle? get _ex => widget.existing;
  bool get _fabricKind => _kind == ClothKind.fabric;

  /// Dukaan ke apne banaye hue rang ("+ Naya rang").
  List<String> _mine = const [];

  Future<void> _loadMine() async {
    final l = await ClothColors.list();
    if (mounted) setState(() => _mine = l);
  }

  @override
  void initState() {
    super.initState();
    _loadMine();
    _kind = ClothKind.normalize(widget.initialKind);
    if (widget.forPurchase) {
      _design.text = widget.initialName;
      _cost.text = _fmt(widget.initialCost);
      _sale.text = _fmt(widget.initialSale);
    }
    final a = _ex;
    if (a != null) {
      _kind = a.kind;
      _design.text = a.design;
      _brand.text = a.brand;
      _fabric.text = a.fabric;
      if (a.pieces.isNotEmpty) _pieces = a.pieces;
      if (a.isFabric) _unit = a.unit;
      _thanLen.text = _fmt(a.thanLength);
      _colors.text = a.colors.where((c) => c.isNotEmpty).join(', ');
      _cost.text = _fmt(a.cost);
      _sale.text = _fmt(a.salePrice);
      _wholesale.text = _fmt(a.variants.first.product.wholesalePrice);
      _reorder.text = _fmt(a.variants.first.product.reorderLevel);
    } else {
      _reorder.text = _fabricKind ? '5' : '1';
    }
  }

  @override
  void dispose() {
    for (final c in [
      _design, _brand, _fabric, _colors, _thanLen, _cost, _sale, _wholesale, _reorder, ..._qty.values, ..._thans.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _fmt(double v) => v <= 0 ? '' : (v == v.roundToDouble() ? v.toInt().toString() : '$v');
  double _num(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  List<String> get _colorList {
    final c = parseColors(_colors.text);
    return c.isEmpty ? const [''] : c;
  }

  bool _hasColor(String c) => parseColors(_colors.text).any((x) => x.toLowerCase() == c.toLowerCase());

  void _toggleColor(String c) {
    final l = parseColors(_colors.text);
    _hasColor(c) ? l.removeWhere((x) => x.toLowerCase() == c.toLowerCase()) : l.add(c);
    setState(() => _colors.text = l.join(', '));
  }

  /// Chips: tayyar rang (naam -> Urdu), phir apne, phir form mein likhe hue.
  Map<String, String> get _colorChips {
    final out = Map.of(clothColorPresets);
    for (final c in [..._mine, ...parseColors(_colors.text)]) {
      if (!out.keys.any((x) => x.toLowerCase() == c.toLowerCase())) out[c] = c;
    }
    return out;
  }

  Future<void> _addColor() async {
    final text = await showDialog<String>(context: context, builder: (_) => const _NewColorDialog());
    final names = ClothColors.parse(text ?? '');
    if (names.isEmpty || !mounted) return;
    setState(() => _colors.text = parseColors([_colors.text, ...names].join(',')).join(', '));
    await ClothColors.add(names);
    await _loadMine();
  }

  Future<void> _forget(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Remove "$name"?', '"$name" ہٹا دیں؟')),
        content: Text(Loc.t('It leaves this list only. Saved designs stay as they are.', 'صرف اس لسٹ سے ہٹے گا۔ بنے ہوئے ڈیزائن ویسے ہی رہیں گے۔')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Remove', 'ہٹائیں'))),
        ],
      ),
    );
    if (ok != true) return;
    await ClothColors.remove(name);
    await _loadMine();
  }

  TextEditingController _qtyCtrl(String color) => _qty.putIfAbsent(color, TextEditingController.new);
  TextEditingController _thanCtrl(String color) => _thans.putIfAbsent(color, TextEditingController.new);

  bool _exists(String color) => _ex?.colors.any((c) => c.toLowerCase() == color.toLowerCase()) ?? false;

  String get _u => _fabricKind ? _unit : ClothUnit.suit;
  String _uLabel() => Loc.t(_u, ClothUnit.urdu(_u));

  /// Ek rang ka opening: suit = ginti; fabric = than x lambai + alag se gaz.
  double _openingFor(String color) {
    final extra = double.tryParse(_qty[color]?.text.trim() ?? '') ?? 0;
    if (!_fabricKind) return extra;
    final thans = double.tryParse(_thans[color]?.text.trim() ?? '') ?? 0;
    return thans * _num(_thanLen) + extra;
  }

  Future<void> _save() async {
    final design = _design.text.trim();
    String? err;
    if (!Session.isAdmin && !widget.forPurchase) {
      err = Loc.t('Only Admin can add designs', 'صرف ایڈمن ڈیزائن بنا سکتا ہے');
    } else if (design.isEmpty) {
      err = Loc.t('Enter design no. / name', 'ڈیزائن نمبر / نام لکھیں');
    } else if (widget.forPurchase && _num(_cost) <= 0) {
      err = Loc.t('Enter purchase rate', 'خریداری ریٹ لکھیں');
    } else if (_num(_sale) <= 0) {
      err = _fabricKind
          ? Loc.t('Enter sale rate per $_unit', 'فی ${ClothUnit.urdu(_unit)} سیل ریٹ لکھیں')
          : Loc.t('Enter sale rate per suit', 'فی سوٹ سیل ریٹ لکھیں');
    } else if (_colorList.length > 120) {
      err = Loc.t('Too many colors (max 120)', 'بہت زیادہ رنگ (زیادہ سے زیادہ 120)');
    } else if (_fabricKind &&
        _num(_thanLen) <= 0 &&
        _thans.values.any((c) => (double.tryParse(c.text.trim()) ?? 0) > 0)) {
      err = Loc.t('Enter than length to use than count', 'تھان کی گنتی کے لیے تھان کی لمبائی لکھیں');
    }
    if (err == null && widget.forPurchase && !_colorList.any((c) => _openingFor(c) > 0)) {
      err = Loc.t('Enter quantity bought in at least one color', 'کم از کم ایک رنگ میں خریدی ہوئی مقدار لکھیں');
    }
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    final draft = ClothArticleDraft(
      design: design,
      kind: _kind,
      brand: _brand.text.trim(),
      fabric: _fabric.text.trim(),
      pieces: _fabricKind ? '' : _pieces,
      unit: _unit,
      thanLength: _fabricKind ? _num(_thanLen) : 0,
      colors: widget.forPurchase ? [for (final c in _colorList) if (_openingFor(c) > 0) c] : _colorList,
      cost: _num(_cost),
      salePrice: _num(_sale),
      wholesalePrice: _num(_wholesale),
      reorderLevel: _num(_reorder),
    );
    final opening = <String, double>{
      for (final c in _colorList)
        if (!_exists(c) && _openingFor(c) > 0) c: _openingFor(c),
    };
    if (_ex == null) {
      final dup = await ClothRepository.instance.existing(draft.design, draft.brand);
      if (!mounted) return;
      if (dup != null) {
        if (dup.kind != draft.kind) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(Loc.t(
                  '"${dup.title}" already exists as ${ClothKind.english(dup.kind)} — use another design no.',
                  '"${dup.title}" پہلے سے ${ClothKind.urdu(dup.kind)} ہے — دوسرا ڈیزائن نمبر رکھیں'))));
          return;
        }
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(Loc.t('Design already exists', 'ڈیزائن پہلے سے موجود ہے')),
            content: Text(Loc.t(
                '"${dup.title}" already has ${dup.variants.length} color item(s). Add only the NEW colors to it? (Existing colors and their stock stay as they are.)',
                '"${dup.title}" میں پہلے سے ${dup.variants.length} رنگ ہیں۔ صرف نئے رنگ اس میں شامل کریں؟ (پرانے رنگ اور ان کا سٹاک ویسا ہی رہے گا۔)')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Add new colors', 'نئے رنگ شامل کریں'))),
            ],
          ),
        );
        if (go != true || !mounted) return;
      }
    }
    setState(() => _saving = true);
    try {
      final made = await ClothRepository.instance.createArticle(draft, opening: widget.forPurchase ? const {} : opening);
      if (widget.forPurchase) {
        final all = await ClothRepository.instance.articles();
        if (!mounted) return;
        final cost = _num(_cost), sale = _num(_sale);
        final want = {for (final e in opening.entries) e.key.toLowerCase(): e.value};
        Navigator.of(context).pop(<PurchaseLine>[
          for (final a in all)
            if (a.key == draft.key)
              for (final v in a.variants)
                if (want[v.color.toLowerCase()] case final q?)
                  PurchaseLine(
                    itemName: v.product.name,
                    barcode: v.product.barcode,
                    qty: q,
                    unit: v.product.unit,
                    rate: cost,
                    amount: q * cost,
                    // Pehle se maujood rang ka sale rate badla ho to hi bill se update (0 = na badlo).
                    retailRate: (sale - v.product.salePrice).abs() > 0.001 ? sale : 0.0,
                  ),
        ]);
        return;
      }
      if (!mounted) return;
      final total = opening.values.fold(0.0, (a, b) => a + b);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(made == 0
            ? Loc.t('Nothing new — all these colors already exist', 'کچھ نیا نہیں — یہ سب رنگ پہلے سے ہیں')
            : Loc.t('$made color item(s) saved • ${fmtQty(total)} $_u opening stock',
                '$made رنگ محفوظ • ${fmtQty(total)} ${ClothUnit.urdu(_u)} اوپننگ سٹاک')),
      ));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${Loc.t('Could not save', 'محفوظ نہیں ہوا')}: $e')));
      }
    }
  }

  InputDecoration _dec(AppPalette p, String label, {String? hint, String? suffix}) => InputDecoration(
        labelText: label,
        hintText: hint,
        suffixText: suffix,
        isDense: true,
        filled: true,
        fillColor: p.fieldFill,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  Widget _numField(AppPalette p, TextEditingController c, String label, {String? suffix}) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: _dec(p, label, suffix: suffix),
        textInputAction: TextInputAction.next,
        onChanged: (_) => setState(() {}),
      );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final editing = _ex != null;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(editing ? Loc.t('Add colors', 'رنگ شامل کریں') : Loc.t('New Design', 'نیا ڈیزائن')),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: p.navy),
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_outlined),
            label: Text(widget.forPurchase ? Loc.t('Add to bill', 'بل میں ڈالیں') : Loc.t('Save design', 'ڈیزائن محفوظ کریں')),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (widget.forPurchase)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).pop(const <PurchaseLine>[]),
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: Text(Loc.t('Simple item, no design (thread, buttons…)', 'سادہ آئٹم، ڈیزائن کے بغیر (دھاگہ، بٹن…)')),
                ),
              ),
            _section(p, Loc.t('What are you adding?', 'کیا شامل کر رہے ہیں؟')),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: ClothKind.suit,
                  icon: const Icon(Icons.checkroom_outlined),
                  label: Text(Loc.t('Unstitched Suit', 'ان سلا سوٹ')),
                ),
                ButtonSegment(
                  value: ClothKind.fabric,
                  icon: const Icon(Icons.straighten),
                  label: Text(Loc.t('Than / Gaz', 'تھان / گز')),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: editing
                  ? null
                  : (s) => setState(() {
                        _kind = s.first;
                        if (_reorder.text.trim().isEmpty || _reorder.text.trim() == '1' || _reorder.text.trim() == '5') {
                          _reorder.text = _fabricKind ? '5' : '1';
                        }
                      }),
            ),
            const SizedBox(height: 6),
            Text(
              _fabricKind
                  ? Loc.t('Sold by $_unit (half $_unit too). Stock is kept in $_unit; than count is just a helper.',
                      '${ClothUnit.urdu(_unit)} کے حساب سے بکتا ہے (آدھا بھی)۔ سٹاک ${ClothUnit.urdu(_unit)} میں؛ تھان صرف حساب کے لیے۔')
                  : Loc.t('Sold per suit (2 / 3 piece). Each color is its own item.',
                      'فی سوٹ بکتا ہے (2 / 3 پیس)۔ ہر رنگ الگ آئٹم۔'),
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
            _section(p, Loc.t('Design', 'ڈیزائن')),
            Row(children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _design,
                  enabled: !editing,
                  textCapitalization: TextCapitalization.words,
                  decoration: _dec(p, Loc.t('Design no. / name *', 'ڈیزائن نمبر / نام *'),
                      hint: _fabricKind ? 'e.g. Wash & Wear 990' : 'e.g. 1024 Summer'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _brand,
                  enabled: !editing,
                  textCapitalization: TextCapitalization.words,
                  decoration: _dec(p, Loc.t('Brand / mill', 'برانڈ / مل'), hint: 'Gul Ahmed…'),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: _fabric,
              enabled: !editing,
              textCapitalization: TextCapitalization.words,
              decoration: _dec(p, Loc.t('Fabric', 'کپڑا')),
              onChanged: (_) => setState(() {}),
            ),
            if (!editing) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final c in clothFabrics)
                  ChoiceChip(
                    label: Text(c, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    selected: _fabric.text.trim() == c,
                    onSelected: (_) => setState(() => _fabric.text = c),
                  ),
              ]),
            ],
            const SizedBox(height: 12),
            if (!_fabricKind)
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final pc in clothPieces)
                  ChoiceChip(
                    label: Text(pc),
                    selected: _pieces == pc,
                    onSelected: editing ? null : (_) => setState(() => _pieces = pc),
                  ),
              ])
            else
              Row(children: [
                Expanded(
                  child: SegmentedButton<String>(
                    segments: [
                      for (final u in ClothUnit.fabricUnits)
                        ButtonSegment(value: u, label: Text(Loc.t(u == ClothUnit.gaz ? 'Gaz (yard)' : 'Meter', ClothUnit.urdu(u)))),
                    ],
                    selected: {_unit},
                    onSelectionChanged: editing ? null : (s) => setState(() => _unit = s.first),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 150,
                  child: TextField(
                    controller: _thanLen,
                    enabled: !editing,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    decoration: _dec(p, Loc.t('1 than =', '1 تھان ='), hint: '40', suffix: _uLabel()),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ]),
            _section(p, Loc.t('Colors', 'رنگ')),
            TextField(
              controller: _colors,
              textCapitalization: TextCapitalization.words,
              decoration: _dec(p, Loc.t('Colors (comma separated)', 'رنگ (کاما سے الگ)'),
                  hint: 'Maroon, Sky Blue, Black, White'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 4, children: [
              ActionChip(
                avatar: Icon(Icons.add, size: 18, color: p.teal),
                label: Text(Loc.t('New color', 'نیا رنگ')),
                visualDensity: VisualDensity.compact,
                backgroundColor: p.cardWhite,
                side: BorderSide(color: p.teal),
                labelStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.teal),
                onPressed: _addColor,
              ),
              for (final e in _colorChips.entries)
                GestureDetector(
                  onLongPress: _mine.contains(e.key) ? () => _forget(e.key) : null,
                  child: FilterChip(
                    label: Text(Loc.t(e.key, e.value), style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    selected: _hasColor(e.key),
                    onSelected: _exists(e.key) ? null : (_) => _toggleColor(e.key),
                  ),
                ),
            ]),
            if (_mine.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(Loc.t('Press and hold your own color to remove it from the list', 'اپنا بنایا رنگ لسٹ سے ہٹانے کے لیے دیر تک دبائیں'),
                    style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              ),
            const SizedBox(height: 4),
            Text(Loc.t('Leave empty if the design has only one color.', 'ایک ہی رنگ ہو تو خالی چھوڑ دیں۔'),
                style: TextStyle(fontSize: 11.5, color: p.textMuted)),
            _section(p, _fabricKind ? Loc.t('Rate (per $_unit)', 'ریٹ (فی ${ClothUnit.urdu(_unit)})') : Loc.t('Rate (per suit)', 'ریٹ (فی سوٹ)')),
            Row(children: [
              Expanded(child: _numField(p, _cost, widget.forPurchase ? Loc.t('Purchase rate *', 'خریداری ریٹ *') : Loc.t('Cost', 'لاگت'))),
              const SizedBox(width: 10),
              Expanded(child: _numField(p, _sale, Loc.t('Sale rate *', 'سیل ریٹ *'))),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _numField(p, _wholesale, Loc.t('Wholesale', 'ہول سیل'))),
              const SizedBox(width: 10),
              Expanded(child: _numField(p, _reorder, Loc.t('Low alert at', 'کم ہونے کی وارننگ'), suffix: _uLabel())),
            ]),
            if (_fabricKind && _num(_sale) > 0 && _num(_thanLen) > 0) ...[
              const SizedBox(height: 6),
              Text(
                Loc.t('1 than = Rs ${fmtQty(_num(_sale) * _num(_thanLen))} at sale rate',
                    '1 تھان = Rs ${fmtQty(_num(_sale) * _num(_thanLen))} سیل ریٹ پر'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.teal),
              ),
            ],
            _section(p, widget.forPurchase ? Loc.t('Quantity bought', 'خریدی ہوئی مقدار') : Loc.t('Opening stock', 'اوپننگ سٹاک')),
            _openingList(p),
            const SizedBox(height: 8),
            Text(
              widget.forPurchase
                  ? Loc.t('Write the quantity bought in each color. Empty colors are skipped. Stock goes up when you save the purchase bill.',
                      'ہر رنگ میں خریدی ہوئی مقدار لکھیں۔ خالی رنگ چھوڑ دیے جائیں گے۔ سٹاک خریداری بل محفوظ کرنے پر بڑھے گا۔')
                  : Loc.t('Each color becomes its own item with its own barcode — sell, purchase, return and print labels as usual. Later stock comes through Purchase.',
                  'ہر رنگ الگ آئٹم بنتا ہے (اپنا بارکوڈ) — سیل، خریداری، واپسی اور لیبل پرنٹ عام طریقے سے۔ بعد کا سٹاک خریداری سے آئے گا۔'),
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _section(AppPalette p, String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t.toUpperCase(),
            style: TextStyle(fontSize: 12, letterSpacing: 1.1, fontWeight: FontWeight.w900, color: p.teal)),
      );

  Widget _box(AppPalette p, TextEditingController c, String hint, {bool decimal = true}) => SizedBox(
        width: 84,
        child: TextField(
          controller: c,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.numberWithOptions(decimal: decimal),
          inputFormatters: [FilteringTextInputFormatter.allow(decimal ? RegExp(r'[0-9.]') : RegExp(r'[0-9]'))],
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: hint,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
            filled: true,
            fillColor: p.fieldFill,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
        ),
      );

  Widget _openingList(AppPalette p) {
    final colors = _colorList;
    final useThan = _fabricKind && _num(_thanLen) > 0;
    return Container(
      decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
      padding: const EdgeInsets.all(10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(Loc.t('Color', 'رنگ'), style: TextStyle(fontSize: 11, color: p.textMuted))),
          if (useThan)
            SizedBox(
                width: 84,
                child: Text(Loc.t('Than', 'تھان'),
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: p.textMuted))),
          if (useThan) const SizedBox(width: 8),
          SizedBox(
              width: 84,
              child: Text(useThan ? Loc.t('+ $_u', '+ ${ClothUnit.urdu(_u)}') : _uLabel(),
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: p.textMuted))),
          if (_fabricKind) const SizedBox(width: 70),
        ]),
        const SizedBox(height: 6),
        for (final c in colors)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Expanded(
                child: Text(c.isEmpty ? '—' : c,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              if (_exists(c))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.check, size: 16, color: p.textMuted),
                    const SizedBox(width: 4),
                    Text(Loc.t('already added', 'پہلے سے ہے'), style: TextStyle(fontSize: 12, color: p.textMuted)),
                  ]),
                )
              else ...[
                if (useThan) _box(p, _thanCtrl(c), '0', decimal: false),
                if (useThan) const SizedBox(width: 8),
                _box(p, _qtyCtrl(c), '0', decimal: _fabricKind),
                if (_fabricKind)
                  SizedBox(
                    width: 70,
                    child: Text(
                      _openingFor(c) > 0 ? '= ${fmtQty(_openingFor(c))}' : '',
                      textAlign: TextAlign.end,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.teal),
                    ),
                  ),
              ],
            ]),
          ),
      ]),
    );
  }
}

class _NewColorDialog extends StatefulWidget {
  const _NewColorDialog();
  @override
  State<_NewColorDialog> createState() => _NewColorDialogState();
}

class _NewColorDialogState extends State<_NewColorDialog> {
  final _name = TextEditingController();
  bool _empty = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _ok() {
    if (ClothColors.parse(_name.text).isEmpty) {
      setState(() => _empty = true);
      return;
    }
    Navigator.pop(context, _name.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(Loc.t('New color', 'نیا رنگ')),
        content: TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => _ok(),
          decoration: InputDecoration(
            labelText: Loc.t('Color name', 'رنگ کا نام'),
            hintText: 'Sea Green, Rust',
            helperText: Loc.t('More than one: separate with a comma', 'ایک سے زیادہ ہوں تو کاما لگائیں'),
            errorText: _empty ? Loc.t('Write something', 'کچھ لکھیں') : null,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: _ok, child: Text(Loc.t('Add', 'شامل کریں'))),
        ],
      );
}
