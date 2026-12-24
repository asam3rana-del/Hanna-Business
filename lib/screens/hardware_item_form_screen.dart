import 'package:flutter/material.dart';

import '../db/hardware_repository.dart';
import '../db/purchase_repository.dart';
import '../models/hardware.dart';
import '../models/product.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/hw_ui.dart';

/// Naya item: naam, company, shoba, unit (aur bara pack: 1 coil = 90 meter), phir har size ka apna
/// rate (cost / parchoon / thok / thekedar) aur opening stock. Paint ho to shade bhi (har shade x size ek item).
/// [existing] diya ho to sirf naye size judte hain.
class HardwareItemFormScreen extends StatefulWidget {
  const HardwareItemFormScreen(
      {super.key, this.existing, this.initialGroup = HwGroup.hardware, this.forPurchase = false, this.initialName = '', this.initialCost = 0, this.initialSale = 0});

  static Future<List<PurchaseLine>?> openForPurchase(BuildContext context, {String name = '', double cost = 0, double sale = 0}) =>
      Navigator.of(context).push<List<PurchaseLine>>(MaterialPageRoute(
          builder: (_) => HardwareItemFormScreen(forPurchase: true, initialName: name, initialCost: cost, initialSale: sale)));

  /// Purchase ke beech se: "Stock now" ki jagah khareedi hui miqdaar; wapas [PurchaseLine] ki list (stock bill save par barhta hai).
  /// Khali list = "Saada item" dabaya.
  final bool forPurchase;
  final String initialName;
  final double initialCost, initialSale;

  final HwItem? existing;
  final String initialGroup;

  @override
  State<HardwareItemFormScreen> createState() => _HardwareItemFormScreenState();
}

class _Row {
  final cost = TextEditingController();
  final retail = TextEditingController();
  final wholesale = TextEditingController();
  final contractor = TextEditingController();
  final opening = TextEditingController();
  final pack = TextEditingController();
  List<TextEditingController> get all => [cost, retail, wholesale, contractor, opening, pack];
}

class _HardwareItemFormScreenState extends State<HardwareItemFormScreen> {
  final _item = TextEditingController();
  final _company = TextEditingController();
  final _sizes = TextEditingController();
  final _shades = TextEditingController();
  final _packQty = TextEditingController();
  final _reorder = TextEditingController();
  final Map<String, _Row> _rows = {};

  late String _group = HwGroup.normalize(widget.initialGroup);
  String _unit = HwUnit.pcs;
  String _pack = '';
  bool _saving = false;
  List<String> _companies = const [];
  List<HwVariant> _all = const []; // pehle se bane items: un ke size / shade chips mein

  HwItem? get _ex => widget.existing;

  @override
  void initState() {
    super.initState();
    final a = _ex;
    if (a != null) {
      _item.text = a.item;
      _company.text = a.company;
      _group = a.group;
      _unit = a.unit;
      final v = a.variants.first;
      if (v.hasPack) {
        _pack = v.product.unit;
        _packQty.text = fmtQty(v.product.secondaryUnitQty);
      }
      if (v.product.reorderLevel > 0) _reorder.text = fmtQty(v.product.reorderLevel);
    } else {
      _unit = _usualUnit(_group);
    }
    if (widget.forPurchase) {
      _item.text = widget.initialName;
      final r = _row(hwSizeKey('', ''));
      if (widget.initialCost > 0) r.cost.text = fmtQty(widget.initialCost);
      if (widget.initialSale > 0) r.retail.text = fmtQty(widget.initialSale);
    }
    HardwareRepository.instance.variants().then((l) {
      if (mounted) setState(() => _all = l);
    }).catchError((_) {});
    HardwareRepository.instance.companies().then((c) {
      if (mounted) setState(() => _companies = c);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    for (final c in [_item, _company, _sizes, _shades, _packQty, _reorder, for (final r in _rows.values) ...r.all]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _usualUnit(String g) => switch (g) {
        HwGroup.sanitary => HwUnit.feet,
        HwGroup.electric => HwUnit.meter,
        HwGroup.building => HwUnit.kg,
        _ => HwUnit.pcs,
      };

  bool get _packed => _pack.isNotEmpty && hwNum(_packQty) > 0;

  /// Har (shade, size) jo banega; kuch na likha ho to ek hi sada item.
  List<({String shade, String size})> get _cells {
    final sizes = parseHwList(_sizes.text);
    final shades = _group == HwGroup.paint ? parseHwList(_shades.text) : const <String>[];
    return [
      for (final sh in shades.isEmpty ? const [''] : shades)
        for (final s in sizes.isEmpty ? const [''] : sizes) (shade: sh, size: s),
    ];
  }

  bool _exists(String key) => _ex?.variants.any((v) => v.sizeKey == key) ?? false;

  _Row _row(String key) => _rows.putIfAbsent(key, _Row.new);

  void _setPack(String p) => setState(() {
        _pack = _pack == p ? '' : p;
        final q = HwUnit.usualQty(_pack, _unit);
        _packQty.text = q > 0 ? fmtQty(q) : '';
      });

  /// Tayyar size + is shobe mein dukaan ke pehle se istemal hue + abhi likhe hue.
  List<String> _sizeChips(List<String> presets) => _merge(presets, [for (final v in _all) if (v.group == _group) v.size], _sizes.text);
  List<String> get _shadeChips => _merge(const [], [for (final v in _all) if (v.group == _group) v.shade], _shades.text);

  List<String> _merge(List<String> presets, List<String> used, String typed) {
    final out = [...presets];
    for (final s in [...used, ...parseHwList(typed)]) {
      if (s.isNotEmpty && out.length < 60 && !out.any((x) => x.toLowerCase() == s.toLowerCase())) out.add(s);
    }
    return out;
  }

  Future<void> _addNew(TextEditingController c, String title, String hint) async {
    final text = await showDialog<String>(context: context, builder: (_) => _NewNameDialog(title: title, hint: hint));
    if (text == null || !mounted) return;
    setState(() {
      final list = parseHwList([c.text, text].where((x) => x.trim().isNotEmpty).join(', '));
      if (c == _sizes) list.sort(compareHwSizes);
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

  void _toggleShade(String s) => setState(() {
        final list = parseHwList(_shades.text);
        final i = list.indexWhere((x) => x.toLowerCase() == s.toLowerCase());
        i >= 0 ? list.removeAt(i) : list.add(s);
        _shades.text = list.join(', ');
      });

  /// Khareede hue size -> bill ki lines. Rate primary unit par (PurchaseLine ka qaida); 0 = na badlo.
  Future<List<PurchaseLine>> _purchaseLines(List<HwSizeDraft> bought) async {
    final key = hwItemKey(_item.text.trim(), _company.text.trim());
    final want = {for (final d in bought) d.key: d};
    final lines = <PurchaseLine>[];
    for (final v in await HardwareRepository.instance.variants()) {
      final d = v.itemKey == key ? want[v.sizeKey] : null;
      if (d == null) continue;
      final pr = v.product;
      if (!pr.unitLadder().any((t) => t.unit.trim().toLowerCase() == _unit.toLowerCase())) {
        throw StateError('"${pr.name}" pehle se ${v.unit} mein hai — isi unit mein likhein');
      }
      double rate(double typed, double now) {
        final n = pr.toPrimaryUnitRate(typed, _unit);
        return typed > 0 && (n - now).abs() > 0.01 ? n : 0;
      }
      lines.add(PurchaseLine(
        itemName: pr.name,
        barcode: pr.barcode,
        qty: d.opening,
        unit: _unit,
        rate: d.cost,
        amount: d.opening * d.cost,
        retailRate: rate(d.retail, pr.salePrice),
        wholesaleRate: rate(d.wholesale, pr.wholesalePrice),
        shopkeeperRate: rate(d.contractor, pr.shopkeeperPrice),
      ));
    }
    return lines;
  }

  void _toggleSize(String s) => setState(() {
        final list = parseHwList(_sizes.text);
        final i = list.indexWhere((x) => x.toLowerCase() == s.toLowerCase());
        i >= 0 ? list.removeAt(i) : list.add(s);
        list.sort(compareHwSizes);
        _sizes.text = list.join(', ');
      });

  /// Pehli bhari hui line ke rate baqi khali lines mein.
  void _copyRates() {
    final keys = [for (final c in _cells) hwSizeKey(c.size, c.shade)].where((k) => !_exists(k)).toList();
    final src = keys.map(_row).where((r) => hwNum(r.retail) > 0).firstOrNull;
    if (src == null) return hwToast(context, Loc.t('First fill the rates of one size', 'پہلے ایک سائز کے ریٹ لکھیں'));
    setState(() {
      for (final k in keys) {
        final r = _row(k);
        for (final (a, b) in [
          (src.cost, r.cost), (src.retail, r.retail), (src.wholesale, r.wholesale), (src.contractor, r.contractor),
        ]) {
          if (b.text.trim().isEmpty) b.text = a.text;
        }
      }
    });
  }

  Future<void> _save() async {
    final cells = _cells;
    final all = <HwSizeDraft>[
      for (final c in cells)
        if (!_exists(hwSizeKey(c.size, c.shade)))
          if (_row(hwSizeKey(c.size, c.shade)) case final r)
            HwSizeDraft(
              size: c.size,
              shade: c.shade,
              cost: hwNum(r.cost),
              retail: hwNum(r.retail),
              wholesale: hwNum(r.wholesale),
              contractor: hwNum(r.contractor),
              opening: hwNum(r.opening),
              packQty: _packed ? hwNum(r.pack) : 0,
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
    } else if (_pack.isNotEmpty && hwNum(_packQty) <= 0) {
      err = Loc.t('How many $_unit in 1 $_pack?', '1 ${HwUnit.urdu(_pack)} میں کتنے ${HwUnit.urdu(_unit)}؟');
    } else if (drafts.where((d) => d.retail <= 0).firstOrNull case final d?) {
      err = Loc.t('Enter retail rate${d.size.isEmpty ? '' : ' of ${d.size}'}',
          'پرچون ریٹ لکھیں${d.size.isEmpty ? '' : ' — ${d.size}'}');
    }
    if (err != null) return hwToast(context, err);

    final loss = drafts.where((d) =>
        d.cost > 0 && [d.retail, d.wholesale, d.contractor].any((r) => r > 0 && r < d.cost)).length;
    if (loss > 0 &&
        !await hwConfirm(
            context,
            Loc.t('Rate below cost', 'ریٹ لاگت سے کم'),
            Loc.t('$loss size(s) have a rate lower than cost. Save anyway?', '$loss سائز کا ریٹ لاگت سے کم ہے۔ پھر بھی محفوظ کریں؟'),
            Loc.t('Save', 'محفوظ کریں'))) {
      return;
    }
    setState(() => _saving = true);
    try {
      final made = await HardwareRepository.instance.create(HwItemDraft(
        item: _item.text.trim(),
        company: _company.text.trim(),
        group: _group,
        unit: _unit,
        pack: _packed ? _pack : '',
        packQty: _packed ? hwNum(_packQty) : 0,
        reorder: hwNum(_reorder),
        sizes: !widget.forPurchase
            ? drafts
            : [
                // Stock (aur batch) bill se aata hai, opening se nahi.
                for (final d in drafts)
                  HwSizeDraft(
                      size: d.size, shade: d.shade, cost: d.cost, retail: d.retail, wholesale: d.wholesale, contractor: d.contractor, packQty: d.packQty),
              ],
      ));
      if (widget.forPurchase) {
        final lines = await _purchaseLines(drafts);
        if (mounted) Navigator.of(context).pop(lines);
        return;
      }
      if (!mounted) return;
      hwToast(
          context,
          made == 0
              ? Loc.t('Nothing new — these sizes already exist', 'کچھ نیا نہیں — یہ سائز پہلے سے ہیں')
              : Loc.t('$made item(s) saved', '$made آئٹم محفوظ'));
      if (made > 0) return Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) hwToast(context, hwError(e));
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final editing = _ex != null;
    final presets = hwSizePresets[_group] ?? const <String>[];
    final chosen = {for (final s in parseHwList(_sizes.text)) s.toLowerCase()};
    return Scaffold(
      backgroundColor: p.bg,
      appBar: hwBar(editing ? Loc.t('Add sizes', 'سائز شامل کریں') : Loc.t('New Item', 'نیا آئٹم')),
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
                for (final g in HwGroup.all)
                  ChoiceChip(
                    avatar: Icon(hwIcon(g), size: 16),
                    label: Text(hwG(g)),
                    selected: _group == g,
                    onSelected: (_) => setState(() {
                      _group = g;
                      _unit = _usualUnit(g);
                      _pack = '';
                      _packQty.clear();
                    }),
                  ),
              ]),
            HwSection(Loc.t('Item', 'آئٹم')),
            TextField(
              controller: _item,
              enabled: !editing,
              textCapitalization: TextCapitalization.words,
              decoration: hwDec(Loc.t('Item name *', 'آئٹم کا نام *'), hint: _hint()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _company,
              enabled: !editing,
              textCapitalization: TextCapitalization.words,
              decoration: hwDec(Loc.t('Company / brand', 'کمپنی / برانڈ'), hint: Loc.t('optional', 'اختیاری')),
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
            HwSection(Loc.t('Sold by', 'کس حساب سے بکتا ہے')),
            if (editing)
              Text('${hwU(_unit)}${_packed ? '   •   1 ${hwU(_pack)} = ${_packQty.text} ${hwU(_unit)}' : ''}',
                  style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark))
            else ...[
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final u in HwUnit.base)
                  ChoiceChip(
                    label: Text(hwU(u)),
                    selected: _unit == u,
                    onSelected: (_) => setState(() {
                      _unit = u;
                      if (_pack.isNotEmpty) {
                        final q = HwUnit.usualQty(_pack, u);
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
                for (final u in HwUnit.packs)
                  ChoiceChip(
                    label: Text(hwU(u), style: const TextStyle(fontSize: 12.5)),
                    visualDensity: VisualDensity.compact,
                    selected: _pack == u,
                    onSelected: (_) => _setPack(u),
                  ),
              ]),
              if (_pack.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: 240,
                  child: HwNumField(_packQty, '1 ${hwU(_pack)} =', suffix: hwU(_unit), onChanged: (_) => setState(() {})),
                ),
              ],
            ],
            if (_group == HwGroup.paint) ...[
              HwSection(Loc.t('Shades', 'شیڈ')),
              TextField(
                controller: _shades,
                textCapitalization: TextCapitalization.words,
                decoration: hwDec(Loc.t('Shade name / no. (comma separated)', 'شیڈ کا نام / نمبر (کاما سے الگ)'),
                    hint: 'White 101, Off White, Sky 220'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 2, children: [
                _newChip(p, Loc.t('New shade', 'نیا شیڈ'), () => _addNew(_shades, Loc.t('New shade', 'نیا شیڈ'), '')),
                for (final s in _shadeChips)
                  FilterChip(
                    label: Text(s, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    selected: parseHwList(_shades.text).any((x) => x.toLowerCase() == s.toLowerCase()),
                    onSelected: (_) => _toggleShade(s),
                  ),
              ]),
            ],
            HwSection(Loc.t('Sizes', 'سائز')),
            TextField(
              controller: _sizes,
              decoration: hwDec(Loc.t('Sizes (comma separated)', 'سائز (کاما سے الگ)'), hint: presets.take(3).join(', ')),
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
              Expanded(child: HwSection(Loc.t('Rate per $_unit + stock', 'ریٹ فی ${HwUnit.urdu(_unit)} + سٹاک'))),
              if (_cells.length > 1)
                TextButton.icon(
                  onPressed: _copyRates,
                  icon: const Icon(Icons.copy_all, size: 18),
                  label: Text(Loc.t('Same rate for all', 'سب پر یہی ریٹ')),
                ),
            ]),
            for (final c in _cells) _sizeCard(p, c.shade, c.size),
            SizedBox(
              width: 240,
              child: HwNumField(_reorder, Loc.t('Low stock alert at', 'کم ہونے کی وارننگ'), suffix: hwU(_unit)),
            ),
            const SizedBox(height: 10),
            Text(
              Loc.t(
                  'Each size becomes its own item with its own barcode and stock. Thok and Contractor rates are optional; empty Contractor rate = Thok rate.',
                  'ہر سائز الگ آئٹم بنتا ہے (اپنا بارکوڈ اور سٹاک)۔ تھوک اور ٹھیکیدار ریٹ اختیاری ہیں؛ ٹھیکیدار ریٹ خالی ہو تو تھوک ریٹ لگے گا۔'),
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
          ]),
        ),
      ),
    );
  }

  String _hint() => switch (_group) {
        HwGroup.sanitary => 'PVC Pipe',
        HwGroup.electric => 'Copper Wire',
        HwGroup.paint => 'Weather Shield',
        HwGroup.building => 'Sariya Grade 60',
        HwGroup.tools => 'Pipe Wrench',
        _ => 'Keel (Nails)',
      };

  Widget _sizeCard(AppPalette p, String shade, String size) {
    final key = hwSizeKey(size, shade);
    final label = [if (shade.isNotEmpty) shade, if (size.isNotEmpty) size].join(' • ');
    if (_exists(key)) {
      return HwCard(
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
      HwNumField(r.cost, widget.forPurchase ? Loc.t('Purchase rate *', 'خریداری ریٹ *') : Loc.t('Cost', 'لاگت')),
      HwNumField(r.retail, Loc.t('Retail *', 'پرچون *'), onChanged: (_) => setState(() {})),
      HwNumField(r.wholesale, Loc.t('Thok', 'تھوک')),
      HwNumField(r.contractor, Loc.t('Contractor', 'ٹھیکیدار')),
      HwNumField(r.opening, widget.forPurchase ? Loc.t('Quantity bought', 'خریدی ہوئی مقدار') : Loc.t('Stock now', 'موجودہ سٹاک'), suffix: hwU(_unit), onChanged: (_) => setState(() {})),
      if (_packed)
        HwNumField(r.pack, '1 ${hwU(_pack)} =', hint: _packQty.text, suffix: hwU(_unit), onChanged: (_) => setState(() {})),
    ];
    final q = hwNum(r.pack) > 0 ? hwNum(r.pack) : hwNum(_packQty);
    return HwCard(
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
        if (_packed && q > 0 && hwNum(r.retail) > 0) ...[
          const SizedBox(height: 8),
          Text(
            '1 ${hwU(_pack)} = Rs ${fmtRs(hwNum(r.retail) * q)}'
            '${!widget.forPurchase && hwNum(r.opening) >= q ? '   •   ${fmtQty((hwNum(r.opening) / q).floorToDouble())} ${hwU(_pack)} ${Loc.t('in stock', 'سٹاک میں')}' : ''}',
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
