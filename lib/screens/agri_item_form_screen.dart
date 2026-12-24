import 'package:flutter/material.dart';

import '../db/agri_repository.dart';
import '../db/purchase_repository.dart';
import '../models/agri.dart';
import '../models/product.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/ag_ui.dart';

/// Naya item: shoba, naam, company, formula, packing (1 bori = 50 kg), phir har size ka rate (nakad / thok /
/// fasal udhaar), mojooda stock, aur spray / beej ho to batch + expiry. Beej mein kism (variety) bhi.
/// [existing] diya ho to sirf naye size judte hain.
class AgriItemFormScreen extends StatefulWidget {
  const AgriItemFormScreen(
      {super.key, this.existing, this.initialGroup = AgGroup.khad, this.forPurchase = false, this.initialName = '', this.initialCost = 0, this.initialSale = 0});

  static Future<List<PurchaseLine>?> openForPurchase(BuildContext context, {String name = '', double cost = 0, double sale = 0}) =>
      Navigator.of(context).push<List<PurchaseLine>>(MaterialPageRoute(
          builder: (_) => AgriItemFormScreen(forPurchase: true, initialName: name, initialCost: cost, initialSale: sale)));

  /// Purchase ke beech se: "Stock now" ki jagah khareedi hui miqdaar; wapas [PurchaseLine] ki list (stock bill save par barhta hai).
  /// Khali list = "Saada item" dabaya.
  final bool forPurchase;
  final String initialName;
  final double initialCost, initialSale;

  final AgItem? existing;
  final String initialGroup;

  @override
  State<AgriItemFormScreen> createState() => _AgriItemFormScreenState();
}

class _Row {
  final cost = TextEditingController();
  final retail = TextEditingController();
  final wholesale = TextEditingController();
  final fasal = TextEditingController();
  final opening = TextEditingController();
  final pack = TextEditingController();
  final batch = TextEditingController();
  String expiry = '';
  List<TextEditingController> get all => [cost, retail, wholesale, fasal, opening, pack, batch];
}

class _AgriItemFormScreenState extends State<AgriItemFormScreen> {
  final _item = TextEditingController();
  final _company = TextEditingController();
  final _sizes = TextEditingController();
  final _varieties = TextEditingController();
  final _formula = TextEditingController();
  final _use = TextEditingController();
  final _packQty = TextEditingController();
  final _reorder = TextEditingController();
  final Map<String, _Row> _rows = {};

  late String _group = AgGroup.normalize(widget.initialGroup);
  String _unit = AgUnit.bottle;
  bool _byPack = false; // rate aur stock bori / carton par
  String _pack = '';
  bool _saving = false;
  List<String> _companies = const [];
  List<AgVariant> _all = const []; // pehle se bane items: un ke size / variety chips mein

  AgItem? get _ex => widget.existing;

  @override
  void initState() {
    super.initState();
    final a = _ex;
    if (a != null) {
      _item.text = a.item;
      _company.text = a.company;
      _group = a.group;
      _unit = a.unit;
      _formula.text = a.formula;
      _use.text = a.use;
      final v = a.variants.first;
      if (v.hasPack) {
        _pack = v.product.unit;
        _byPack = v.rateUnit == v.product.unit;
        _packQty.text = fmtQty(v.product.secondaryUnitQty);
      }
      if (v.product.reorderLevel > 0) {
        _reorder.text = fmtQty(v.product.reorderLevel / (_byPack ? v.product.secondaryUnitQty : 1));
      }
    } else {
      _defaults(_group);
    }
    if (widget.forPurchase) {
      _item.text = widget.initialName;
      final r = _row(agSizeKey('', ''));
      if (widget.initialCost > 0) r.cost.text = fmtQty(widget.initialCost);
      if (widget.initialSale > 0) r.retail.text = fmtQty(widget.initialSale);
    }
    AgriRepository.instance.variants().then((l) {
      if (mounted) setState(() => _all = l);
    }).catchError((_) {});
    AgriRepository.instance.companies().then((c) {
      if (mounted) setState(() => _companies = c);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    for (final c in [_item, _company, _sizes, _varieties, _formula, _use, _packQty, _reorder, for (final r in _rows.values) ...r.all]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Shobe ke hisaab se aam tareeqa: khad bori par (khula kilo bhi), spray botal par, beej bori par.
  void _defaults(String g) {
    _pack = g == AgGroup.khad ? AgUnit.bag : '';
    _packQty.text = g == AgGroup.khad ? '50' : '';
    _byPack = g == AgGroup.khad;
    _unit = switch (g) {
      AgGroup.khad => AgUnit.kg,
      AgGroup.seed => AgUnit.bag,
      AgGroup.micro => AgUnit.packet,
      AgGroup.other => AgUnit.pcs,
      _ => AgUnit.bottle,
    };
  }

  /// Rate aur stock jis unit par likhe ja rahe hain.
  String get _rateUnit => _packed && _byPack ? _pack : _unit;

  /// "25 kg" size => bori mein 25 kilo (khud likha ho to wahi).
  double _packOf(_Row r, String size) {
    final own = agNum(r.pack);
    if (own > 0) return own;
    return (_unit == AgUnit.kg && _pack == AgUnit.bag ? agKgOf(size) : null) ?? agNum(_packQty);
  }

  bool get _packed => _pack.isNotEmpty && agNum(_packQty) > 0;

  /// Har (variety, size) jo banega; kuch na likha ho to ek hi sada item.
  List<({String variety, String size})> get _cells {
    final sizes = parseAgList(_sizes.text);
    final varietys = _group == AgGroup.seed ? parseAgList(_varieties.text) : const <String>[];
    return [
      for (final sh in varietys.isEmpty ? const [''] : varietys)
        for (final s in sizes.isEmpty ? const [''] : sizes) (variety: sh, size: s),
    ];
  }

  bool _exists(String key) => _ex?.variants.any((v) => v.sizeKey == key) ?? false;

  _Row _row(String key) => _rows.putIfAbsent(key, _Row.new);

  void _setPack(String p) => setState(() {
        _pack = _pack == p ? '' : p;
        _byPack = _pack == AgUnit.bag;
        final q = AgUnit.usualQty(_pack, _unit);
        _packQty.text = q > 0 ? fmtQty(q) : '';
      });

  /// Tayyar size + is shobe mein dukaan ke pehle se istemal hue + abhi likhe hue.
  List<String> _sizeChips(List<String> presets) => _merge(presets, [for (final v in _all) if (v.group == _group) v.size], _sizes.text);
  List<String> get _varietyChips => _merge(const [], [for (final v in _all) if (v.group == _group) v.variety], _varieties.text);

  List<String> _merge(List<String> presets, List<String> used, String typed) {
    final out = [...presets];
    for (final s in [...used, ...parseAgList(typed)]) {
      if (s.isNotEmpty && out.length < 60 && !out.any((x) => x.toLowerCase() == s.toLowerCase())) out.add(s);
    }
    return out;
  }

  Future<void> _addNew(TextEditingController c, String title, String hint) async {
    final text = await showDialog<String>(context: context, builder: (_) => _NewNameDialog(title: title, hint: hint));
    if (text == null || !mounted) return;
    setState(() {
      final list = parseAgList([c.text, text].where((x) => x.trim().isNotEmpty).join(', '));
      if (c == _sizes) list.sort(compareAgSizes);
      c.text = list.join(', ');
    });
  }

  Widget _newChip(AppPalette p, String label, VoidCallback onTap) => ActionChip(
        avatar: Icon(Icons.add, size: 18, color: p.teal),
        label: Text(label),
        visualDensity: VisualDensity.compact,
        backgroundColor: p.cardWhite,
        side: BorderSide(color: p.teal),
        labelStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.teal),
        onPressed: onTap,
      );

  void _toggleVariety(String s) => setState(() {
        final list = parseAgList(_varieties.text);
        final i = list.indexWhere((x) => x.toLowerCase() == s.toLowerCase());
        i >= 0 ? list.removeAt(i) : list.add(s);
        _varieties.text = list.join(', ');
      });

  /// Khareede hue size -> bill ki lines. Rate primary unit par (PurchaseLine ka qaida); 0 = na badlo.
  Future<List<PurchaseLine>> _purchaseLines(List<AgSizeDraft> bought) async {
    final key = agItemKey(_item.text.trim(), _company.text.trim());
    final want = {for (final d in bought) d.key: d};
    final lines = <PurchaseLine>[];
    for (final v in await AgriRepository.instance.variants()) {
      final d = v.itemKey == key ? want[v.sizeKey] : null;
      if (d == null) continue;
      final pr = v.product;
      if (!pr.unitLadder().any((t) => t.unit.trim().toLowerCase() == _rateUnit.toLowerCase())) {
        throw StateError('"${pr.name}" pehle se ${v.unit} mein hai — isi unit mein likhein');
      }
      double rate(double typed, double now) {
        final n = pr.toPrimaryUnitRate(typed, _rateUnit);
        return typed > 0 && (n - now).abs() > 0.01 ? n : 0;
      }
      lines.add(PurchaseLine(
        itemName: pr.name,
        barcode: pr.barcode,
        qty: d.opening,
        unit: _rateUnit,
        rate: d.cost,
        amount: d.opening * d.cost,
        retailRate: rate(d.retail, pr.salePrice),
        wholesaleRate: rate(d.wholesale, pr.wholesalePrice),
        shopkeeperRate: rate(d.fasal, pr.shopkeeperPrice),
      ));
    }
    return lines;
  }

  void _toggleSize(String s) => setState(() {
        final list = parseAgList(_sizes.text);
        final i = list.indexWhere((x) => x.toLowerCase() == s.toLowerCase());
        i >= 0 ? list.removeAt(i) : list.add(s);
        list.sort(compareAgSizes);
        _sizes.text = list.join(', ');
      });

  /// Pehli bhari hui line ke rate baqi khali lines mein.
  void _copyRates() {
    final keys = [for (final c in _cells) agSizeKey(c.size, c.variety)].where((k) => !_exists(k)).toList();
    final src = keys.map(_row).where((r) => agNum(r.retail) > 0).firstOrNull;
    if (src == null) return agToast(context, Loc.t('First fill the rates of one size', 'پہلے ایک سائز کے ریٹ لکھیں'));
    setState(() {
      for (final k in keys) {
        final r = _row(k);
        for (final (a, b) in [
          (src.cost, r.cost), (src.retail, r.retail), (src.wholesale, r.wholesale), (src.fasal, r.fasal),
        ]) {
          if (b.text.trim().isEmpty) b.text = a.text;
        }
      }
    });
  }

  Future<void> _save() async {
    final cells = _cells;
    final all = <AgSizeDraft>[
      for (final c in cells)
        if (!_exists(agSizeKey(c.size, c.variety)))
          if (_row(agSizeKey(c.size, c.variety)) case final r)
            AgSizeDraft(
              size: c.size,
              variety: c.variety,
              cost: agNum(r.cost),
              retail: agNum(r.retail),
              wholesale: agNum(r.wholesale),
              fasal: agNum(r.fasal),
              opening: agNum(r.opening),
              packQty: _packed ? _packOf(r, c.size) : 0,
              batch: AgGroup.hasBatch(_group) ? r.batch.text.trim() : '',
              expiry: AgGroup.hasBatch(_group) ? r.expiry : '',
            ),
    ];
    // Khareedari: sirf woh size jin mein miqdaar likhi (baqi khali size faltu items nahi bante).
    final drafts = widget.forPurchase ? [for (final d in all) if (d.opening > 0) d] : all;
    String? err;
    if (!Session.isAdmin) {
      err = Loc.t('Only Admin can add items', 'صرف ایڈمن آئٹم بنا سکتا ہے');
    } else if (_item.text.trim().isEmpty) {
      err = Loc.t('Enter item name', 'آئٹم کا نام لکھیں');
    } else if (widget.forPurchase && drafts.isEmpty) {
      err = Loc.t('Enter quantity bought in at least one size', 'کم از کم ایک سائز میں خریدی ہوئی مقدار لکھیں');
    } else if (widget.forPurchase && drafts.any((d) => d.cost <= 0)) {
      err = Loc.t('Enter purchase rate', 'خریداری ریٹ لکھیں');
    } else if (drafts.isEmpty) {
      err = Loc.t('Add at least one new size', 'کم از کم ایک نیا سائز لکھیں');
    } else if (drafts.length > 150) {
      err = Loc.t('Too many sizes at once (max 150)', 'ایک بار میں بہت زیادہ سائز (زیادہ سے زیادہ 150)');
    } else if (_pack.isNotEmpty && agNum(_packQty) <= 0) {
      err = Loc.t('How many $_unit in 1 $_pack?', '1 ${AgUnit.urdu(_pack)} میں کتنے ${AgUnit.urdu(_unit)}؟');
    } else if (drafts.where((d) => d.retail <= 0).firstOrNull case final d?) {
      err = Loc.t('Enter cash rate${d.size.isEmpty ? '' : ' of ${d.size}'}',
          'نقد ریٹ لکھیں${d.size.isEmpty ? '' : ' — ${d.size}'}');
    }
    final noStock = drafts.where((d) => d.opening <= 0 && (d.batch.isNotEmpty || d.expiry.isNotEmpty)).firstOrNull;
    if (err == null && noStock != null) {
      err = Loc.t('Batch needs "Stock now" — or leave batch empty', 'بیچ کے ساتھ موجودہ سٹاک لکھیں — یا بیچ خالی چھوڑیں');
    }
    if (err != null) return agToast(context, err);

    final loss = drafts.where((d) =>
        d.cost > 0 && [d.retail, d.wholesale, d.fasal].any((r) => r > 0 && r < d.cost)).length;
    if (loss > 0 &&
        !await agConfirm(
            context,
            Loc.t('Rate below cost', 'ریٹ لاگت سے کم'),
            Loc.t('$loss size(s) have a rate lower than cost. Save anyway?', '$loss سائز کا ریٹ لاگت سے کم ہے۔ پھر بھی محفوظ کریں؟'),
            Loc.t('Save', 'محفوظ کریں'))) {
      return;
    }
    setState(() => _saving = true);
    try {
      final made = await AgriRepository.instance.create(AgItemDraft(
        item: _item.text.trim(),
        company: _company.text.trim(),
        group: _group,
        unit: _unit,
        pack: _packed ? _pack : '',
        packQty: _packed ? agNum(_packQty) : 0,
        reorder: agNum(_reorder),
        ratePerPack: _packed && _byPack,
        formula: _formula.text.trim(),
        use: _use.text.trim(),
        sizes: !widget.forPurchase
            ? drafts
            : [
                // Stock (aur batch) bill se aata hai, opening se nahi.
                for (final d in drafts)
                  AgSizeDraft(
                      size: d.size, variety: d.variety, cost: d.cost, retail: d.retail, wholesale: d.wholesale, fasal: d.fasal, packQty: d.packQty),
              ],
      ));
      if (widget.forPurchase) {
        final lines = await _purchaseLines(drafts);
        if (mounted) Navigator.of(context).pop(lines);
        return;
      }
      if (!mounted) return;
      agToast(
          context,
          made == 0
              ? Loc.t('Nothing new — these sizes already exist', 'کچھ نیا نہیں — یہ سائز پہلے سے ہیں')
              : Loc.t('$made item(s) saved', '$made آئٹم محفوظ'));
      if (made > 0) return Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) agToast(context, agError(e));
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final editing = _ex != null;
    final presets = agSizePresets[_group] ?? const <String>[];
    final chosen = {for (final s in parseAgList(_sizes.text)) s.toLowerCase()};
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(editing ? Loc.t('Add sizes', 'سائز شامل کریں') : Loc.t('New Item', 'نیا آئٹم')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save_outlined),
            label: Text(widget.forPurchase ? Loc.t('Add to bill', 'بل میں ڈالیں') : Loc.t('Save', 'محفوظ کریں')),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (widget.forPurchase)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).pop(const <PurchaseLine>[]),
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: Text(Loc.t('Simple item (short form)', 'سادہ آئٹم (چھوٹا فارم)')),
                ),
              ),
            if (!editing)
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final g in AgGroup.all)
                  ChoiceChip(
                    avatar: Icon(agIcon(g), size: 16),
                    label: Text(agG(g)),
                    selected: _group == g,
                    onSelected: (_) => setState(() {
                      _group = g;
                      _defaults(g);
                    }),
                  ),
              ]),
            AgSection(Loc.t('Item', 'آئٹم')),
            TextField(
              controller: _item,
              enabled: !editing,
              textCapitalization: TextCapitalization.words,
              decoration: agDec(Loc.t('Item name *', 'آئٹم کا نام *'), hint: _hint()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _company,
              enabled: !editing,
              textCapitalization: TextCapitalization.words,
              decoration: agDec(Loc.t('Company / brand', 'کمپنی / برانڈ'), hint: Loc.t('optional', 'اختیاری')),
            ),
            if (!editing && _companies.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 2, children: [
                for (final c in _companies.take(12))
                  ActionChip(
                    label: Text(c, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _company.text = c),
                  ),
              ]),
            ],
            if (_group != AgGroup.seed && _group != AgGroup.other) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _formula,
                enabled: !editing,
                decoration: _group == AgGroup.khad
                    ? agDec(Loc.t('Grade (N-P-K)', 'گریڈ (N-P-K)'), hint: '18-46-0')
                    : agDec(Loc.t('Formula / active ingredient', 'فارمولا / اصل جز'), hint: 'Imidacloprid 25% WP'),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _use,
              enabled: !editing,
              decoration: agDec(Loc.t('For which crop / pest', 'کس فصل / کیڑے کے لیے'), hint: 'Kapas, safed makhi'),
            ),
            AgSection(Loc.t('Sold by', 'کس حساب سے بکتا ہے')),
            if (editing)
              Text('${agU(_unit)}${_packed ? '   •   1 ${agU(_pack)} = ${_packQty.text} ${agU(_unit)}' : ''}',
                  style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark))
            else ...[
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final u in AgUnit.base)
                  ChoiceChip(
                    label: Text(agU(u)),
                    selected: _unit == u,
                    onSelected: (_) => setState(() {
                      _unit = u;
                      if (_pack == u) _pack = ''; // 1 bori = kitni bori — bemani
                      if (_pack.isNotEmpty) {
                        final q = AgUnit.usualQty(_pack, u);
                        _packQty.text = q > 0 ? fmtQty(q) : '';
                      }
                    }),
                  ),
              ]),
              const SizedBox(height: 12),
              Text(Loc.t('Also comes in a bigger pack? (optional)', 'بڑی پیکنگ بھی ہے؟ (اختیاری)'),
                  style: TextStyle(fontSize: 12.5, color: p.textMuted)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final u in AgUnit.packs)
                  ChoiceChip(
                    label: Text(agU(u), style: const TextStyle(fontSize: 12.5)),
                    visualDensity: VisualDensity.compact,
                    selected: _pack == u,
                    onSelected: (_) => u == _unit ? null : _setPack(u),
                  ),
              ]),
              if (_pack.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: 240,
                  child: AgNumField(_packQty, '1 ${agU(_pack)} =', suffix: agU(_unit), onChanged: (_) => setState(() {})),
                ),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: true, label: Text(Loc.t('Rate per $_pack', 'ریٹ فی ${AgUnit.urdu(_pack)}'))),
                    ButtonSegment(value: false, label: Text(Loc.t('Rate per $_unit', 'ریٹ فی ${AgUnit.urdu(_unit)}'))),
                  ],
                  selected: {_byPack},
                  onSelectionChanged: (s) => setState(() => _byPack = s.first),
                ),
              ],
            ],
            if (_group == AgGroup.seed) ...[
              AgSection(Loc.t('Varieties', 'اقسام')),
              TextField(
                controller: _varieties,
                textCapitalization: TextCapitalization.words,
                decoration: agDec(Loc.t('Variety (comma separated)', 'قسم (کاما سے الگ)'), hint: 'Akbar 2019, Dilkash 2020'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 2, children: [
                _newChip(p, Loc.t('New variety', 'نئی قسم'), () => _addNew(_varieties, Loc.t('New variety', 'نئی قسم'), '')),
                for (final s in _varietyChips)
                  FilterChip(
                    label: Text(s, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    selected: parseAgList(_varieties.text).any((x) => x.toLowerCase() == s.toLowerCase()),
                    onSelected: (_) => _toggleVariety(s),
                  ),
              ]),
            ],
            AgSection(Loc.t('Sizes', 'سائز')),
            TextField(
              controller: _sizes,
              decoration: agDec(Loc.t('Sizes (comma separated)', 'سائز (کاما سے الگ)'), hint: presets.take(3).join(', ')),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 2, children: [
              _newChip(p, Loc.t('New size', 'نیا سائز'), () => _addNew(_sizes, Loc.t('New size', 'نیا سائز'), presets.take(2).join(', '))),
              for (final s in _sizeChips(presets))
                FilterChip(
                  label: Text(s, style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  selected: chosen.contains(s.toLowerCase()),
                  onSelected: (_) => _toggleSize(s),
                ),
            ]),
            const SizedBox(height: 4),
            Text(Loc.t('Leave empty if there is only one size.', 'ایک ہی سائز ہو تو خالی چھوڑ دیں۔'),
                style: TextStyle(fontSize: 11.5, color: p.textMuted)),
            Row(children: [
              Expanded(child: AgSection(Loc.t('Rate per $_rateUnit + stock', 'ریٹ فی ${AgUnit.urdu(_rateUnit)} + سٹاک'))),
              if (_cells.length > 1)
                TextButton.icon(
                  onPressed: _copyRates,
                  icon: const Icon(Icons.copy_all, size: 18),
                  label: Text(Loc.t('Same rate for all', 'سب پر یہی ریٹ')),
                ),
            ]),
            for (final c in _cells) _sizeCard(p, c.variety, c.size),
            SizedBox(
              width: 240,
              child: AgNumField(_reorder, Loc.t('Low stock alert at', 'کم ہونے کی وارننگ'), suffix: agU(_rateUnit)),
            ),
            const SizedBox(height: 10),
            Text(
              Loc.t(
                  'Each size becomes its own item with its own barcode and stock. Dealer and Udhaar rates are optional; empty Udhaar rate = Cash rate.',
                  'ہر سائز الگ آئٹم بنتا ہے (اپنا بارکوڈ اور سٹاک)۔ ڈیلر اور ادھار ریٹ اختیاری ہیں؛ ادھار ریٹ خالی ہو تو نقد ریٹ لگے گا۔'),
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
          ]),
        ),
      ),
    );
  }

  String _hint() => switch (_group) {
        AgGroup.khad => 'Urea',
        AgGroup.insect => 'Confidor',
        AgGroup.weed => 'Round Up',
        AgGroup.fungus => 'Ridomil Gold',
        AgGroup.seed => 'Gandum Beej',
        AgGroup.micro => 'Zinc Sulphate 33%',
        _ => 'Spray Machine',
      };

  Widget _sizeCard(AppPalette p, String variety, String size) {
    final key = agSizeKey(size, variety);
    final label = [if (variety.isNotEmpty) variety, if (size.isNotEmpty) size].join(' • ');
    if (_exists(key)) {
      return AgCard(
        child: Row(children: [
          Expanded(child: Text(label.isEmpty ? '—' : label, style: const TextStyle(fontWeight: FontWeight.w800))),
          Icon(Icons.check, size: 16, color: p.textMuted),
          const SizedBox(width: 4),
          Text(Loc.t('already added', 'پہلے سے ہے'), style: TextStyle(fontSize: 12, color: p.textMuted)),
        ]),
      );
    }
    final r = _row(key);
    final fields = <Widget>[
      AgNumField(r.cost, widget.forPurchase ? Loc.t('Purchase rate *', 'خریداری ریٹ *') : Loc.t('Cost', 'لاگت')),
      AgNumField(r.retail, Loc.t('Cash *', 'نقد *'), onChanged: (_) => setState(() {})),
      AgNumField(r.wholesale, Loc.t('Dealer', 'ڈیلر')),
      AgNumField(r.fasal, Loc.t('Udhaar (fasal)', 'ادھار (فصل)')),
      AgNumField(r.opening, widget.forPurchase ? Loc.t('Quantity bought', 'خریدی ہوئی مقدار') : Loc.t('Stock now', 'موجودہ سٹاک'), suffix: agU(_rateUnit), onChanged: (_) => setState(() {})),
      if (_packed)
        AgNumField(r.pack, '1 ${agU(_pack)} =', hint: fmtQty(_packOf(r, size)), suffix: agU(_unit), onChanged: (_) => setState(() {})),
    ];
    final q = _packOf(r, size);
    return AgCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (label.isNotEmpty) ...[
          Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: p.textDark)),
          const SizedBox(height: 10),
        ],
        LayoutBuilder(builder: (_, c) {
          final n = c.maxWidth > 620 ? 3 : 2;
          final w = (c.maxWidth - (n - 1) * 10) / n;
          return Wrap(spacing: 10, runSpacing: 10, children: [for (final f in fields) SizedBox(width: w, child: f)]);
        }),
        if (AgGroup.hasBatch(_group) && !widget.forPurchase) ...[ // khareedari: batch bill save hone par poocha jata hai
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: r.batch,
                    textCapitalization: TextCapitalization.characters,
                    decoration: agDec(Loc.t('Batch no.', 'بیچ نمبر')))),
            const SizedBox(width: 10),
            Expanded(child: AgExpiryField(r.expiry, (v) => setState(() => r.expiry = v))),
          ]),
        ],
        if (_packed && q > 0 && agNum(r.retail) > 0) ...[
          const SizedBox(height: 8),
          Text(
            _byPack
                ? '1 ${agU(_unit)} = Rs ${fmtRs(agNum(r.retail) / q)}'
                : '1 ${agU(_pack)} = Rs ${fmtRs(agNum(r.retail) * q)}',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.teal),
          ),
        ],
      ]),
    );
  }
}

class _NewNameDialog extends StatefulWidget {
  const _NewNameDialog({required this.title, required this.hint});
  final String title, hint;
  @override
  State<_NewNameDialog> createState() => _NewNameDialogState();
}

class _NewNameDialogState extends State<_NewNameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _ok() => Navigator.pop(context, _name.text.trim().isEmpty ? null : _name.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => _ok(),
          decoration: InputDecoration(
            hintText: widget.hint,
            helperText: Loc.t('More than one: separate with a comma', 'ایک سے زیادہ ہوں تو کاما لگائیں'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: _ok, child: Text(Loc.t('Add', 'شامل کریں'))),
        ],
      );
}
