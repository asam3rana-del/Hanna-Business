import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/article_options.dart';
import '../db/purchase_repository.dart';
import '../db/shoe_repository.dart';
import '../models/shoe.dart';
import '../models/sized_kind.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// Naya article (ya maujooda article mein naye size / color): ek hi form mein article, brand, Gents/Ladies/Kids,
/// colors, size run, rate aur har color x size ka opening stock. Har khana ek alag item (apna barcode) banta hai.
class ShoeArticleFormScreen extends StatefulWidget {
  const ShoeArticleFormScreen(
      {super.key, this.existing, this.forPurchase = false, this.initialName = '', this.initialCost = 0, this.initialSale = 0});

  static Future<List<PurchaseLine>?> openForPurchase(BuildContext context, {String name = '', double cost = 0, double sale = 0}) =>
      Navigator.of(context).push<List<PurchaseLine>>(MaterialPageRoute(
          builder: (_) => ShoeArticleFormScreen(forPurchase: true, initialName: name, initialCost: cost, initialSale: sale)));

  /// Purchase ke beech se: opening stock ki jagah khareede hue adad; wapas [PurchaseLine] ki list (stock bill save par barhta hai).
  /// Khali list = "Saada item" dabaya (rang / size ke baghair).
  final bool forPurchase;
  final String initialName;
  final double initialCost, initialSale;

  /// Diya ho to: naam / brand band, sirf naye sizes / colors judte hain (purane khane nahi chhedte).
  final ShoeArticle? existing;

  @override
  State<ShoeArticleFormScreen> createState() => _ShoeArticleFormScreenState();
}

List<String> get _categories => SizedKind.current.categories;

class _ShoeArticleFormScreenState extends State<ShoeArticleFormScreen> {
  final _article = TextEditingController();
  final _brand = TextEditingController();
  final _category = TextEditingController();
  final _colors = TextEditingController();
  final _sizes = TextEditingController();
  final _cost = TextEditingController();
  final _sale = TextEditingController();
  final _wholesale = TextEditingController();
  final _reorder = TextEditingController(text: '1');
  final Map<String, TextEditingController> _cells = {};
  String _gender = ShoeGender.gents;
  bool _saving = false;

  ShoeArticle? get _ex => widget.existing;

  /// Chips: aam qismen + dukaan ki apni banayi hui (Items / pehle articles se).
  List<String> _catChips = List.of(_categories);

  /// Dukaan ke apne banaye hue rang / size ("+ Naya rang", "+ Naya size").
  List<String> _myColors = const [];
  List<String> _mySizes = const [];

  Future<void> _loadMine() async {
    final c = await ArticleOptions.list(ArticleOptions.color);
    final s = await ArticleOptions.list(ArticleOptions.size);
    if (!mounted) return;
    setState(() {
      _myColors = c;
      _mySizes = s;
    });
  }

  @override
  void initState() {
    super.initState();
    _loadMine();
    ShoeRepository.instance.categories().then((mine) {
      if (!mounted) return;
      final all = List.of(_categories);
      for (final c in mine) {
        if (!all.any((x) => x.toLowerCase() == c.toLowerCase())) all.add(c);
      }
      setState(() => _catChips = all);
    });
    if (widget.forPurchase) {
      _article.text = widget.initialName;
      _cost.text = _fmt(widget.initialCost);
      _sale.text = _fmt(widget.initialSale);
    }
    final a = _ex;
    if (a != null) {
      _article.text = a.article;
      _brand.text = a.brand;
      _category.text = a.category;
      _gender = a.gender.isEmpty ? ShoeGender.gents : a.gender;
      _colors.text = a.colors.where((c) => c.isNotEmpty).join(', ');
      _sizes.text = a.sizes.join(', ');
      _cost.text = _fmt(a.cost);
      _sale.text = _fmt(a.salePrice);
      _wholesale.text = _fmt(a.variants.first.product.wholesalePrice);
      _reorder.text = _fmt(a.variants.first.product.reorderLevel);
    }
  }

  @override
  void dispose() {
    for (final c in [_article, _brand, _category, _colors, _sizes, _cost, _sale, _wholesale, _reorder, ..._cells.values]) {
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

  List<String> get _sizeList => parseSizes(_sizes.text);

  bool _hasColor(String c) => parseColors(_colors.text).any((x) => x.toLowerCase() == c.toLowerCase());

  void _toggleColor(String c) {
    final list = parseColors(_colors.text);
    final i = list.indexWhere((x) => x.toLowerCase() == c.toLowerCase());
    if (i >= 0) {
      list.removeAt(i);
    } else {
      list.add(c);
    }
    setState(() => _colors.text = list.join(', '));
  }

  bool _hasSize(String s) => _sizeList.any((x) => x.toLowerCase() == s.toLowerCase());

  void _toggleSize(String s) {
    final list = _sizeList;
    _hasSize(s) ? list.removeWhere((x) => x.toLowerCase() == s.toLowerCase()) : list.add(s);
    setState(() => _sizes.text = (list..sort(compareSizes)).join(', '));
  }

  /// Chips: tayyar rang (naam -> Urdu), phir apne, phir form mein likhe hue.
  Map<String, String> get _colorChips {
    final out = Map.of(shoeColorPresets);
    for (final c in [..._myColors, ...parseColors(_colors.text)]) {
      if (!out.keys.any((x) => x.toLowerCase() == c.toLowerCase())) out[c] = c;
    }
    return out;
  }

  /// Chips: apne size + is article ke chune hue.
  List<String> get _sizeChips {
    final out = [..._mySizes];
    for (final s in _sizeList) {
      if (!out.any((x) => x.toLowerCase() == s.toLowerCase())) out.add(s);
    }
    return out..sort(compareSizes);
  }

  Future<void> _addNew(String kind) async {
    final isColor = kind == ArticleOptions.color;
    final text = await showDialog<String>(context: context, builder: (_) => _NewOptionDialog(isColor: isColor));
    final names = ArticleOptions.parse(kind, text ?? '');
    if (names.isEmpty || !mounted) return;
    setState(() {
      if (isColor) {
        _colors.text = parseColors([_colors.text, ...names].join(',')).join(', ');
      } else {
        _sizes.text = parseSizes([_sizes.text, ...names].join(',')).join(', ');
      }
    });
    // Tayyar rang dobara yaad karne ki zaroorat nahi.
    await ArticleOptions.add(
        kind, isColor ? [for (final n in names) if (!shoeColorPresets.keys.any((x) => x.toLowerCase() == n.toLowerCase())) n] : names);
    await _loadMine();
  }

  Future<void> _forget(String kind, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Remove "$name"?', '"$name" ہٹا دیں؟')),
        content: Text(Loc.t('It leaves this list only. Saved articles stay as they are.', 'صرف اس لسٹ سے ہٹے گا۔ بنے ہوئے آرٹیکل ویسے ہی رہیں گے۔')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Remove', 'ہٹائیں'))),
        ],
      ),
    );
    if (ok != true) return;
    await ArticleOptions.remove(kind, name);
    await _loadMine();
  }

  Widget _newChip(AppPalette p, String kind, String label) => ActionChip(
        avatar: Icon(Icons.add, size: 18, color: p.teal),
        label: Text(label),
        visualDensity: VisualDensity.compact,
        backgroundColor: p.cardWhite,
        side: BorderSide(color: p.teal),
        labelStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.teal),
        onPressed: () => _addNew(kind),
      );

  TextEditingController _cell(String color, String size) => _cells.putIfAbsent('$color|$size', TextEditingController.new);

  bool _exists(String color, String size) => _ex?.cell(color, size) != null;

  Future<void> _save() async {
    final article = _article.text.trim();
    final sizes = _sizeList;
    String? err;
    if (!Session.isAdmin && !widget.forPurchase) {
      err = Loc.t('Only Admin can add articles', 'صرف ایڈمن آرٹیکل بنا سکتا ہے');
    } else if (article.isEmpty) {
      err = Loc.t('Enter article name / number', 'آرٹیکل کا نام / نمبر لکھیں');
    } else if (sizes.isEmpty) {
      err = SizedKind.current.isGarments ? Loc.t('Enter sizes (e.g. S-XL)', 'سائز لکھیں (جیسے S-XL)') : Loc.t('Enter sizes (e.g. 6-11)', 'سائز لکھیں (جیسے 6-11)');
    } else if (widget.forPurchase && _num(_cost) <= 0) {
      err = Loc.t('Enter purchase rate', 'خریداری ریٹ لکھیں');
    } else if (_num(_sale) <= 0) {
      err = Loc.t('Enter sale price', 'سیل ریٹ لکھیں');
    } else if (_colorList.length * sizes.length > 300) {
      err = Loc.t('Too many sizes x colors (max 300)', 'بہت زیادہ سائز x رنگ (زیادہ سے زیادہ 300)');
    }
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    var draft = ShoeArticleDraft(
      article: article,
      brand: _brand.text.trim(),
      gender: _gender,
      category: _category.text.trim(),
      colors: _colorList,
      sizes: sizes,
      cost: _num(_cost),
      salePrice: _num(_sale),
      wholesalePrice: _num(_wholesale),
      reorderLevel: _num(_reorder),
    );
    // Sirf abhi dikhne wale khane (size/rang baad mein hataya ho to us ka likha number na gine).
    final shown = {for (final c in _colorList) for (final s in sizes) '$c|$s'};
    final opening = <String, double>{
      for (final e in _cells.entries)
        if (shown.contains(e.key) && (double.tryParse(e.value.text.trim()) ?? 0) > 0) e.key: double.parse(e.value.text.trim()),
    };
    if (widget.forPurchase && opening.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(SizedKind.t('Enter pairs in at least one size', 'کم از کم ایک سائز میں جوڑے لکھیں'))));
      return;
    }
    if (_ex == null) {
      final dup = await ShoeRepository.instance.existing(draft.article, draft.brand);
      if (!mounted) return;
      if (dup != null) {
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(Loc.t('Article already exists', 'آرٹیکل پہلے سے موجود ہے')),
            content: Text(Loc.t(
                '"${dup.title}" already has sizes ${dup.sizes.join(', ')}. Only the NEW sizes/colors will be added to it — existing sizes and their stock stay as they are (no duplicates).',
                '"${dup.title}" میں پہلے سے سائز ${dup.sizes.join('، ')} ہیں۔ صرف نئے سائز/رنگ اسی میں شامل ہوں گے — پرانے سائز اور سٹاک ویسے ہی رہیں گے (ڈبل نہیں بنیں گے)۔')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Add new sizes', 'نئے سائز شامل کریں'))),
            ],
          ),
        );
        if (go != true || !mounted) return;
        // Usi article mein (us ka asal naam / brand / qism) — brand mukhtalif likha ho to bhi naya article na bane.
        draft = ShoeArticleDraft(
          article: dup.article,
          brand: dup.brand,
          gender: dup.gender,
          category: dup.category,
          colors: draft.colors,
          sizes: draft.sizes,
          cost: draft.cost,
          salePrice: draft.salePrice,
          wholesalePrice: draft.wholesalePrice,
          reorderLevel: draft.reorderLevel,
        );
      }
    }
    setState(() => _saving = true);
    try {
      // Sirf woh sizes / rang bante hain jin mein jore likhe (maslan 39-44 mein se sirf 40, 42) — baqi khali
      // sizes faltu items nahi bante. Koi khana na bhara ho to saare naye sizes ban jate hain.
      final made = await ShoeRepository.instance
          .createArticle(draft, opening: widget.forPurchase ? const {} : opening, only: opening.keys.toSet());
      if (widget.forPurchase) {
        final a = await ShoeRepository.instance.article(draft.key);
        if (!mounted) return;
        Navigator.of(context).pop(_purchaseLines(a, opening));
        return;
      }
      if (!mounted) return;
      final pairs = opening.values.fold(0.0, (a, b) => a + b);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(made == 0
            ? Loc.t('Nothing new — all these sizes already exist', 'کچھ نیا نہیں — یہ سب سائز پہلے سے ہیں')
            : SizedKind.t('$made size/color items saved • ${pairs.round()} pairs opening stock',
                '$made سائز/رنگ محفوظ • ${pairs.round()} جوڑے اوپننگ سٹاک')),
      ));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${Loc.t('Could not save', 'محفوظ نہیں ہوا')}: $e')));
      }
    }
  }

  /// Khareede hue khane -> bill ki lines (naye aur pehle se maujood dono size).
  List<PurchaseLine> _purchaseLines(ShoeArticle? a, Map<String, double> bought) {
    final cost = _num(_cost), sale = _num(_sale);
    final want = {for (final e in bought.entries) shoeCellKey(e.key.split('|').first, e.key.split('|').last): e.value};
    return [
      for (final v in a?.variants ?? const <ShoeVariant>[])
        if (want[shoeCellKey(v.color, v.size)] case final q?)
          PurchaseLine(
            itemName: v.product.name,
            barcode: v.product.barcode,
            qty: q,
            unit: v.product.unit,
            rate: cost,
            amount: q * cost,
            // Pehle se maujood size ka sale rate badla ho to hi bill se update (0 = na badlo).
            retailRate: (sale - v.product.salePrice).abs() > 0.001 ? sale : 0.0,
          ),
    ];
  }

  InputDecoration _dec(AppPalette p, String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        filled: true,
        fillColor: p.fieldFill,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  Widget _numField(AppPalette p, TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: _dec(p, label),
        textInputAction: TextInputAction.next,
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
        title: Text(editing ? Loc.t('Add sizes / colors', 'سائز / رنگ شامل کریں') : Loc.t('New Article', 'نیا آرٹیکل')),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          // Keyboard khula ho (khano mein number likhte waqt) to bhi button keyboard ke upar nazar aaye.
          padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), // rang theme se (dark mode mein bhi parhne layak)
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_outlined),
            label: Text(widget.forPurchase ? Loc.t('Add to bill', 'بل میں ڈالیں') : Loc.t('Save article', 'آرٹیکل محفوظ کریں')),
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
                  label: Text(Loc.t('Simple item without size', 'سادہ آئٹم، سائز کے بغیر')),
                ),
              ),
            _section(p, Loc.t('Article', 'آرٹیکل')),
            Row(children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _article,
                  enabled: !editing,
                  textCapitalization: TextCapitalization.words,
                  decoration: _dec(p, Loc.t('Article no. / name *', 'آرٹیکل نمبر / نام *'), hint: SizedKind.current.articleHint),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _brand,
                  enabled: !editing,
                  textCapitalization: TextCapitalization.words,
                  decoration: _dec(p, Loc.t('Brand', 'برانڈ'), hint: SizedKind.current.brandHint),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final g in ShoeGender.all)
                ChoiceChip(
                  label: Text(Loc.t(g, ShoeGender.urdu(g))),
                  selected: _gender == g,
                  onSelected: editing ? null : (_) => setState(() => _gender = g),
                ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: _category,
              textCapitalization: TextCapitalization.words,
              decoration: _dec(p, Loc.t('Type / category', 'قسم')),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final c in _catChips)
                ChoiceChip(
                  label: Text(c, style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  selected: _category.text.trim().toLowerCase() == c.toLowerCase(),
                  onSelected: (_) => setState(() => _category.text = c),
                ),
            ]),
            _section(p, Loc.t('Colors & sizes', 'رنگ اور سائز')),
            TextField(
              controller: _colors,
              textCapitalization: TextCapitalization.words,
              decoration: _dec(p, Loc.t('Colors (comma separated)', 'رنگ (کاما سے الگ)'), hint: 'Black, Brown, Tan'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            // Rang ek tap mein: dabane se judta, dobara dabane se hat-ta (khud likhna bhi chalta hai).
            Wrap(spacing: 6, runSpacing: 4, children: [
              _newChip(p, ArticleOptions.color, Loc.t('New color', 'نیا رنگ')),
              for (final e in _colorChips.entries)
                GestureDetector(
                  onLongPress: _myColors.contains(e.key) ? () => _forget(ArticleOptions.color, e.key) : null,
                  child: FilterChip(
                  label: Text(Loc.t(e.key, e.value), style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  selected: _hasColor(e.key),
                  // Purane article ke maujood rang hataye nahi ja sakte (un ka stock hai).
                  onSelected: (editing && _ex!.colors.contains(e.key)) ? null : (_) => _toggleColor(e.key),
                )),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: _sizes,
              decoration: _dec(p, Loc.t('Sizes *', 'سائز *'), hint: SizedKind.current.sizeHint),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final e in SizedKind.current.sizePresets.entries)
                ActionChip(
                  label: Text(e.key, style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    final cur = _sizes.text.trim();
                    _sizes.text = editing && cur.isNotEmpty ? '$cur, ${e.value}' : e.value;
                  }),
                ),
            ]),
            const SizedBox(height: 8),
            // Ek ek size: dabane se judta / hat-ta. Naya size yahin se banta hai aur aage ke liye yaad rehta hai.
            Wrap(spacing: 6, runSpacing: 4, children: [
              _newChip(p, ArticleOptions.size, Loc.t('New size', 'نیا سائز')),
              for (final s in _sizeChips)
                GestureDetector(
                  onLongPress: _mySizes.contains(s) ? () => _forget(ArticleOptions.size, s) : null,
                  child: FilterChip(
                    label: Text(s, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    selected: _hasSize(s),
                    onSelected: (editing && _ex!.sizes.contains(s)) ? null : (_) => _toggleSize(s),
                  ),
                ),
            ]),
            if (_myColors.isNotEmpty || _mySizes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(Loc.t('Press and hold your own color / size to remove it from the list', 'اپنا بنایا رنگ / سائز لسٹ سے ہٹانے کے لیے دیر تک دبائیں'),
                    style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              ),
            _section(p, SizedKind.t('Rate (per pair)', 'ریٹ (فی جوڑا)')),
            Row(children: [
              Expanded(child: _numField(p, _cost, widget.forPurchase ? Loc.t('Purchase rate *', 'خریداری ریٹ *') : Loc.t('Cost', 'لاگت'))),
              const SizedBox(width: 10),
              Expanded(child: _numField(p, _sale, Loc.t('Sale price *', 'سیل ریٹ *'))),
            ]),
            const SizedBox(height: 10),
            _numField(p, _reorder, SizedKind.t('Low alert at (pairs)', 'کم ہونے کی وارننگ (جوڑے)')),
            _section(p, widget.forPurchase ? SizedKind.t('Pairs bought', 'خریدے ہوئے جوڑے') : SizedKind.t('Opening stock (pairs)', 'اوپننگ سٹاک (جوڑے)')),
            _grid(p),
            const SizedBox(height: 8),
            Text(
              widget.forPurchase
                  ? SizedKind.t('Write how many pairs you bought in each size. Empty boxes are skipped. Stock goes up when you save the purchase bill.',
                      'ہر سائز میں کتنے جوڑے خریدے، وہ لکھیں۔ خالی خانے چھوڑ دیے جائیں گے۔ سٹاک خریداری بل محفوظ کرنے پر بڑھے گا۔')
                  : SizedKind.t('Only the sizes where you enter pairs are saved (empty boxes are skipped). If you leave all boxes empty, every size is saved with 0 stock. Each size/color gets its own barcode. More sizes later: Purchase > By article > + Size.',
                  'صرف وہی سائز بنیں گے جن میں جوڑے لکھے (خالی خانے چھوڑ دیے جائیں گے)۔ سب خانے خالی ہوں تو سارے سائز 0 سٹاک کے ساتھ بنیں گے۔ ہر سائز/رنگ کا اپنا بارکوڈ۔ بعد میں نیا سائز: خریداری > By article > + سائز۔'),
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

  Widget _grid(AppPalette p) {
    final sizes = _sizeList;
    final colors = _colorList;
    if (sizes.isEmpty) {
      return Text(Loc.t('Enter sizes above to fill stock.', 'سٹاک بھرنے کے لیے اوپر سائز لکھیں۔'),
          style: TextStyle(color: p.textMuted));
    }
    const cellW = 58.0;
    Widget head(String t) => SizedBox(
          width: cellW,
          child: Text(t, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
        );
    return Container(
      decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
      padding: const EdgeInsets.all(10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SizedBox(width: 92, child: Text(Loc.t('Color \\ Size', 'رنگ \\ سائز'), style: TextStyle(fontSize: 11, color: p.textMuted))),
            for (final s in sizes) head(s),
          ]),
          const SizedBox(height: 6),
          for (final c in colors)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                SizedBox(
                  width: 92,
                  child: Text(c.isEmpty ? '—' : c,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                for (final s in sizes)
                  SizedBox(
                    width: cellW,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: _exists(c, s)
                          ? Container(
                              height: 40,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(color: p.fieldFill, borderRadius: BorderRadius.circular(8)),
                              child: Icon(Icons.check, size: 16, color: p.textMuted),
                            )
                          : TextField(
                              controller: _cell(c, s),
                              textAlign: TextAlign.center,
                              keyboardType: TextInputType.number,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                hintText: '0',
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                                filled: true,
                                fillColor: p.fieldFill,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                    ),
                  ),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _NewOptionDialog extends StatefulWidget {
  const _NewOptionDialog({required this.isColor});
  final bool isColor;
  @override
  State<_NewOptionDialog> createState() => _NewOptionDialogState();
}

class _NewOptionDialogState extends State<_NewOptionDialog> {
  final _name = TextEditingController();
  bool _empty = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _ok() {
    if (ArticleOptions.parse(widget.isColor ? ArticleOptions.color : ArticleOptions.size, _name.text).isEmpty) {
      setState(() => _empty = true);
      return;
    }
    Navigator.pop(context, _name.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.isColor ? Loc.t('New color', 'نیا رنگ') : Loc.t('New size', 'نیا سائز')),
        content: TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => _ok(),
          decoration: InputDecoration(
            labelText: widget.isColor ? Loc.t('Color name', 'رنگ کا نام') : Loc.t('Size', 'سائز'),
            hintText: widget.isColor ? 'Sky Blue, Peach' : SizedKind.current.isGarments ? '6XL, Free Size' : '45, 46',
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
