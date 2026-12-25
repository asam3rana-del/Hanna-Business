import 'dart:async';

import 'package:flutter/material.dart';

import '../db/agency_repository.dart';
import '../db/product_repository.dart';
import '../models/agency.dart';
import '../models/product.dart' show ProductSearch;
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipMoney;
import '../widgets/ag_ui.dart';
import '../widgets/bt_ui.dart';
import 'product_screen.dart';

/// Bottlein: size ke hisaab se, godown aur gaari par kitni, rate.
class BtItemsScreen extends StatefulWidget {
  const BtItemsScreen({super.key, this.lowOnly = false});
  final bool lowOnly;

  @override
  State<BtItemsScreen> createState() => _BtItemsScreenState();
}

class _BtItemsScreenState extends State<BtItemsScreen> {
  List<BtItem>? _items;
  Map<String, double> _vans = const {};
  String _query = '';
  late bool _low = widget.lowOnly;
  StreamSubscription<Object?>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = ProductRepository.instance.watchAll().listen((_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    await btTry(context, () async {
      final i = await AgencyRepository.instance.items();
      final v = await AgencyRepository.instance.onVans();
      if (mounted) {
        setState(() {
          _items = i;
          _vans = v;
        });
      }
    });
  }

  static bool low(BtItem i) => i.product.stock <= i.product.reorderLevel;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _items;
    final office = Session.isAdminOrManager;
    final show = [for (final i in all ?? const <BtItem>[]) if ((!_low || low(i)) && (_query.isEmpty || i.product.matchesQuery(_query))) i];
    final sizes = <String, List<BtItem>>{};
    for (final i in show) {
      (sizes[i.size] ??= []).add(i);
    }
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Bottles & Rates', 'بوتلیں اور ریٹ')),
      floatingActionButton: Session.isAdmin
          ? FloatingActionButton.extended(
              onPressed: () async {
                await btPush(context, const BtItemFormScreen());
                _load();
              },
              icon: const Icon(Icons.add),
              label: Text(Loc.t('New Bottles', 'نئی بوتلیں')))
          : null,
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty
              ? AgEmpty(Loc.t('No bottles yet.\nWrite the company, flavours and sizes once — all items are made together.', 'ابھی کوئی بوتل نہیں۔\nکمپنی، فلیور اور سائز ایک دفعہ لکھیں، سب آئٹم اکٹھے بن جائیں گے۔'),
                  icon: Icons.local_drink_outlined)
              : btBody([
                  AgFigures([
                    (Loc.t('Packs in all', 'کل پیک'), btNum(all.fold(0.0, (a, i) => a + i.product.stock / i.perPack).roundToDouble()), null),
                    (Loc.t('On vans', 'گاڑیوں پر'), btNum(all.fold(0.0, (a, i) => a + (_vans[i.code] ?? 0) / i.perPack).roundToDouble()), null),
                    if (office) (Loc.t('Value at cost', 'لاگت پر مالیت'), slipMoney(all.fold(0.0, (a, i) => a + i.product.stock / i.perPack * i.product.cost)), null),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: TextField(decoration: agDec(Loc.t('Search bottle', 'بوتل تلاش کریں'), icon: Icons.search), onChanged: (v) => setState(() => _query = v.trim()))),
                    const SizedBox(width: 8),
                    FilterChip(label: Text(Loc.t('Low', 'کم')), selected: _low, onSelected: (v) => setState(() => _low = v)),
                  ]),
                  if (show.isEmpty) AgEmpty(Loc.t('Nothing here', 'یہاں کچھ نہیں'), icon: Icons.check_circle_outline),
                  for (final e in sizes.entries) ...[
                    AgSection(e.key),
                    for (final i in e.value)
                      AgCard(
                        border: low(i) ? p.red.withValues(alpha: 0.5) : null,
                        onTap: Session.isAdmin
                            ? () async {
                                await btPush(context, ProductScreen(editBarcode: i.code));
                                _load();
                              }
                            : null,
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(i.product.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                              Text(
                                  [
                                    '${Loc.t('Rate', 'ریٹ')} ${slipMoney(i.product.salePrice)}',
                                    if (office) '${Loc.t('Cost', 'لاگت')} ${slipMoney(i.product.cost)}',
                                    if (i.perPack > 1) '1 ${Loc.t('pack', 'پیک')} = ${btNum(i.perPack)}',
                                  ].join('  •  '),
                                  style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                              if ((_vans[i.code] ?? 0) > 0) Text('${Loc.t('On vans', 'گاڑیوں پر')}: ${btText(_vans[i.code]!, i)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.flatPurpleFg)),
                            ]),
                          ),
                          const SizedBox(width: 8),
                          Text(btText(i.product.stock, i), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: low(i) ? p.red : p.teal)),
                        ]),
                      ),
                  ],
                ], onRefresh: _load),
    );
  }
}

class _SizeRow {
  _SizeRow([String s = '', String n = ''])
      : size = TextEditingController(text: s),
        pack = TextEditingController(text: n);
  final TextEditingController size, pack;
  final cost = TextEditingController(), rate = TextEditingController(), whole = TextEditingController(), stock = TextEditingController();
  void dispose() {
    for (final c in [size, pack, cost, rate, whole, stock]) {
      c.dispose();
    }
  }
}

/// Ek dafa: company + flavour + size => saare item.
class BtItemFormScreen extends StatefulWidget {
  const BtItemFormScreen({super.key});

  @override
  State<BtItemFormScreen> createState() => _BtItemFormScreenState();
}

class _BtItemFormScreenState extends State<BtItemFormScreen> {
  final _brand = TextEditingController(text: 'Next'), _flavour = TextEditingController();
  final List<String> _flavours = [];
  final List<_SizeRow> _sizes = [_SizeRow()];
  bool _busy = false;

  static const _quickFlavours = ['Cola', 'Lemon Lime', 'Orange', 'Mango', 'Apple', 'Water'];

  /// Size aur aam packing (pack ki ginti badli ja sakti hai).
  static const _quickSizes = [('250 ml', '24'), ('345 ml', '12'), ('500 ml', '12'), ('1 L', '6'), ('1.5 L', '6'), ('2.25 L', '4')];

  @override
  void dispose() {
    _brand.dispose();
    _flavour.dispose();
    for (final s in _sizes) {
      s.dispose();
    }
    super.dispose();
  }

  void _addFlavour(String t) {
    for (final x in t.split(RegExp(r'[,،\n]'))) {
      final v = x.trim();
      if (v.isNotEmpty && !_flavours.any((f) => f.toLowerCase() == v.toLowerCase())) _flavours.add(v);
    }
    _flavour.clear();
    setState(() {});
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_flavour.text.trim().isNotEmpty) _addFlavour(_flavour.text);
    setState(() => _busy = true);
    var made = 0;
    final ok = await btTry(context, () async {
      made = await AgencyRepository.instance.createItems(brand: _brand.text, flavours: _flavours, sizes: [
        for (final s in _sizes)
          BtSizeDraft(size: s.size.text, perPack: agNum(s.pack), cost: agNum(s.cost), rate: agNum(s.rate), wholesale: agNum(s.whole), opening: agNum(s.stock)),
      ]);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    agToast(context, made == 0 ? Loc.t('These bottles are already in the list', 'یہ بوتلیں پہلے سے لسٹ میں ہیں') : Loc.t('$made items added', '$made آئٹم بن گئے'));
    if (made > 0) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final n = (_flavours.isEmpty ? 1 : _flavours.length) * _sizes.length;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('New Bottles', 'نئی بوتلیں')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: _busy ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(Loc.t(n == 1 ? 'Make 1 item' : 'Make $n items', '$n آئٹم بنائیں'))),
        ),
      ),
      body: btBody([
        TextField(controller: _brand, textCapitalization: TextCapitalization.words, decoration: agDec(Loc.t('Company / brand *', 'کمپنی / برانڈ *'))),
        AgSection(Loc.t('Flavours', 'فلیور')),
        Wrap(spacing: 6, runSpacing: 2, children: [
          for (final f in _flavours) InputChip(label: Text(f), onDeleted: () => setState(() => _flavours.remove(f))),
          for (final f in _quickFlavours)
            if (!_flavours.contains(f)) ActionChip(avatar: const Icon(Icons.add, size: 16), label: Text(f), onPressed: () => _addFlavour(f)),
        ]),
        const SizedBox(height: 6),
        TextField(
            controller: _flavour,
            textCapitalization: TextCapitalization.words,
            onSubmitted: _addFlavour,
            decoration: agDec(Loc.t('Other flavour', 'اور فلیور')).copyWith(suffixIcon: IconButton(icon: const Icon(Icons.add), onPressed: () => _addFlavour(_flavour.text)))),
        AgSection(Loc.t('Sizes (rates per pack)', 'سائز (ریٹ فی پیک)')),
        for (final (k, s) in _sizes.indexed)
          AgCard(
            child: Column(children: [
              if (s.size.text.isEmpty)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(spacing: 6, children: [
                    for (final (a, b) in _quickSizes)
                      if (!_sizes.any((x) => x.size.text == a))
                        ActionChip(
                            label: Text(a, textDirection: TextDirection.ltr),
                            onPressed: () => setState(() {
                                  s.size.text = a;
                                  s.pack.text = b;
                                })),
                  ]),
                ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: s.size, onChanged: (_) => setState(() {}), decoration: agDec(Loc.t('Size *', 'سائز *'), hint: '1.5 L'))),
                const SizedBox(width: 10),
                Expanded(child: AgNumField(s.pack, Loc.t('Bottles in pack *', 'پیک میں بوتلیں *'))),
                if (_sizes.length > 1)
                  IconButton(
                      tooltip: Loc.t('Remove', 'ہٹائیں'),
                      onPressed: () => setState(() => _sizes.removeAt(k).dispose()),
                      icon: Icon(Icons.close, color: p.red)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: AgNumField(s.cost, Loc.t('Company rate', 'کمپنی ریٹ'))),
                const SizedBox(width: 10),
                Expanded(child: AgNumField(s.rate, Loc.t('Shop rate', 'دکان کا ریٹ'))),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: AgNumField(s.whole, Loc.t('Wholesale rate', 'ہول سیل ریٹ'))),
                const SizedBox(width: 10),
                Expanded(child: AgNumField(s.stock, Loc.t('Packs in godown', 'گودام میں پیک'))),
              ]),
            ]),
          ),
        OutlinedButton.icon(onPressed: () => setState(() => _sizes.add(_SizeRow())), icon: const Icon(Icons.add), label: Text(Loc.t('Another size', 'اور سائز'))),
        const SizedBox(height: 8),
        Text(Loc.t('Packing differs by company — check bottles in a pack. Every flavour gets every size. Packs in godown: how many you have today, for each flavour.', 'پیکنگ کمپنی کے حساب سے مختلف ہوتی ہے، پیک کی بوتلیں دیکھ لیں۔ ہر فلیور میں ہر سائز بنے گا۔ گودام میں پیک: آج ہر فلیور کے کتنے پیک موجود ہیں۔'),
            style: TextStyle(fontSize: 12.5, color: p.textMuted)),
      ], padding: const EdgeInsets.all(12)),
    );
  }
}
