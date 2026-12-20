import 'package:flutter/material.dart';

import '../db/ag_lots_repository.dart';
import '../db/agri_repository.dart';
import '../models/ag_lots.dart';
import '../models/agri.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipDate;
import '../widgets/ag_dialogs.dart';
import '../widgets/ag_ui.dart';
import 'ag_company_rates_screen.dart';
import 'agri_item_form_screen.dart';
import 'label_print_screen.dart';
import 'product_screen.dart';

/// Ek item ke saare size: har size ka stock aur teeno rate. Tap = qeemat ka hisaab, sticker, edit.
class AgriItemScreen extends StatefulWidget {
  const AgriItemScreen({super.key, required this.itemKey});
  final String itemKey;

  @override
  State<AgriItemScreen> createState() => _AgriItemScreenState();
}

class _AgriItemScreenState extends State<AgriItemScreen> {
  late String _key = widget.itemKey;
  AgItem? _a;
  List<AgItem> _same = const []; // isi formule ki doosri companies
  Map<String, AgLotStock> _lots = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await AgriRepository.instance.items();
    final a = all.where((x) => x.key == _key).firstOrNull;
    final lots = await AgLotsRepository.instance.stock();
    if (mounted) {
      setState(() {
        _a = a;
        _same = a == null ? const [] : sameFormula(a, all);
        _lots = lots;
        _loading = false;
      });
    }
  }

  Future<void> _push(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    _load();
  }

  /// Har size ka ek sticker (rack / dabbe par lagane ke liye).
  void _labels(AgItem a, [AgVariant? only]) => _push(LabelPrintScreen(
        initialCopies: {for (final v in only == null ? a.variants : [only]) v.product.barcode: 1},
        initialQuery: only?.product.name ?? a.item,
      ));

  Future<void> _rename(AgItem a) async {
    final item = TextEditingController(text: a.item);
    final company = TextEditingController(text: a.company);
    final formula = TextEditingController(text: a.formula);
    final use = TextEditingController(text: a.use);
    var group = a.group;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(Loc.t('Item details', 'آئٹم کی تفصیل')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: item, decoration: agDec(Loc.t('Item name', 'آئٹم کا نام'))),
              const SizedBox(height: 10),
              TextField(controller: company, decoration: agDec(Loc.t('Company / brand', 'کمپنی / برانڈ'))),
              const SizedBox(height: 10),
              TextField(controller: formula, decoration: agDec(Loc.t('Formula / grade', 'فارمولا / گریڈ'))),
              const SizedBox(height: 10),
              TextField(controller: use, decoration: agDec(Loc.t('For which crop / pest', 'کس فصل / کیڑے کے لیے'))),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final g in AgGroup.all)
                  ChoiceChip(label: Text(agG(g)), selected: group == g, onSelected: (_) => setD(() => group = g)),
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
    if (ok != true || !mounted) return;
    try {
      await AgriRepository.instance.rename(a, item: item.text, company: company.text.trim(), group: group, formula: formula.text, use: use.text);
      _key = agItemKey(item.text, company.text);
      _load();
    } catch (e) {
      if (mounted) agToast(context, agError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final a = _a;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(a?.title ?? '', actions: [
        if (a != null) ...[
          IconButton(
              tooltip: Loc.t('Print stickers', 'سٹیکر پرنٹ'),
              icon: const Icon(Icons.qr_code_2),
              onPressed: () => _labels(a)),
          if (Session.isAdmin)
            PopupMenuButton<String>(
              onSelected: (v) => switch (v) {
                'add' => _push(AgriItemFormScreen(existing: a)),
                'rate' => _push(AgCompanyRatesScreen(itemKey: a.key)),
                _ => _rename(a),
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'add', child: Text(Loc.t('Add sizes', 'سائز شامل کریں'))),
                PopupMenuItem(value: 'rate', child: Text(Loc.t('Change rate of all sizes', 'سب سائز کا ریٹ بدلیں'))),
                PopupMenuItem(value: 'info', child: Text(Loc.t('Edit name / company', 'نام / کمپنی تبدیل کریں'))),
              ],
            ),
        ],
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : a == null
              ? AgEmpty(Loc.t('Item not found', 'آئٹم نہیں ملا'))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: ListView(padding: const EdgeInsets.all(14), children: [
                        AgFigures([
                          (Loc.t('Sizes', 'سائز'), '${a.variants.length}', null),
                          (Loc.t('Finished', 'ختم'), '${a.outOfStock.length}', a.outOfStock.isEmpty ? p.textMuted : p.red),
                          if (Session.isAdminOrManager)
                            (Loc.t('Value at cost', 'لاگت پر مالیت'), 'Rs ${fmtRs(a.stockValue.roundToDouble())}', null),
                        ]),
                        const SizedBox(height: 12),
                        if (a.formula.isNotEmpty || a.use.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text([a.formula, a.use].where((x) => x.isNotEmpty).join('  •  '),
                                style: TextStyle(color: p.textMuted, fontWeight: FontWeight.w700)),
                          ),
                        for (final v in a.variants) _row(p, a, v),
                        if (_same.isNotEmpty) ...[
                          AgSection(Loc.t('Same formula, other companies', 'یہی فارمولا، دوسری کمپنیاں')),
                          for (final x in _same)
                            AgCard(
                              onTap: () => _push(AgriItemScreen(itemKey: x.key)),
                              child: Row(children: [
                                Expanded(
                                    child: Text(x.title,
                                        style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark))),
                                if (_sellable(x))
                                  Text(x.rateRange(), style: TextStyle(fontWeight: FontWeight.w900, color: p.teal))
                                else
                                  Text(x.totalStock > 0 ? Loc.t('Expired', 'ایکسپائر') : Loc.t('Finished', 'ختم'),
                                      style: TextStyle(fontWeight: FontWeight.w900, color: p.red)),
                              ]),
                            ),
                        ],
                      ]),
                    ),
                  ),
                ),
    );
  }

  Widget _row(AppPalette p, AgItem a, AgVariant v) {
    final c = v.isOut ? p.red : (v.isLow ? p.amber : p.teal);
    Widget rate(String l, double r) => Text.rich(TextSpan(children: [
          TextSpan(text: '$l ', style: TextStyle(color: p.textMuted, fontSize: 12)),
          TextSpan(
              text: r > 0 ? fmtRs(r) : '—',
              style: TextStyle(color: p.textDark, fontSize: 13.5, fontWeight: FontWeight.w800)),
        ]));
    return AgCard(
      onTap: () => _sheet(p, a, v),
      child: Row(children: [
        Container(width: 8, height: 44, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(6))),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v.label.isEmpty ? a.title : v.label,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: p.textDark)),
            const SizedBox(height: 5),
            Wrap(spacing: 14, runSpacing: 2, children: [
              rate(Loc.t('Cash', 'نقد'), v.retail),
              rate(Loc.t('Dealer', 'ڈیلر'), v.wholesale),
              rate(Loc.t('Udhaar', 'ادھار'), v.fasal),
            ]),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(fmtQty(v.stockInRateUnit), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: c)),
          Text(agU(v.rateUnit), style: TextStyle(fontSize: 11.5, color: p.textMuted)),
          if (v.hasPack && v.rateUnit == v.unit && v.stock >= v.product.secondaryUnitQty)
            Text(v.stockLabel(), style: TextStyle(fontSize: 11, color: p.textMuted)),
        ]),
      ]),
    );
  }

  /// Kuch maal hai jo expire nahi?
  bool _sellable(AgItem x) {
    final now = DateTime.now();
    return x.variants.any((v) => v.stock - (_lots[v.product.barcode]?.expiredQty(now) ?? 0) > 0.0001);
  }

  /// Is size ke mojooda batch: pehle expire hone wala upar.
  List<Widget> _batches(AppPalette p, BuildContext ctx, AgVariant v) {
    final s = _lots[v.product.barcode];
    final now = DateTime.now();
    final can = Session.isAdminOrManager;
    Future<void> edit([AgLot? l]) async {
      Navigator.pop(ctx);
      if (await showLotDialog(context, barcode: v.product.barcode, unit: v.unit, edit: l)) _load();
    }

    return [
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: Text(Loc.t('Batches', 'بیچ'), style: const TextStyle(fontWeight: FontWeight.w900))),
        if (can) TextButton.icon(onPressed: edit, icon: const Icon(Icons.add, size: 18), label: Text(Loc.t('Add', 'شامل کریں'))),
      ]),
      if (s == null || s.rows.isEmpty)
        Text(Loc.t('No batch written', 'کوئی بیچ نہیں لکھا'), style: TextStyle(color: p.textMuted)),
      for (final r in s?.rows ?? const <({AgLot lot, double left})>[])
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          onTap: can ? () => edit(r.lot) : null,
          title: Text(r.lot.batch.isEmpty ? '—' : r.lot.batch, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(r.lot.expiryDate == null ? Loc.t('no expiry', 'ایکسپائری نہیں') : slipDate(r.lot.expiryDate!),
              style: TextStyle(color: r.lot.expired(now) ? p.red : p.textMuted)),
          trailing: Text('${fmtQty(r.left)} ${agU(v.unit)}',
              style: TextStyle(fontWeight: FontWeight.w900, color: r.lot.expired(now) ? p.red : p.teal)),
        ),
      if (s != null && s.rows.isNotEmpty && s.loose > 0.001)
        Text(Loc.t('Without batch: ${fmtQty(s.loose)} ${v.unit}', 'بغیر بیچ: ${fmtQty(s.loose)} ${AgUnit.urdu(v.unit)}'),
            style: TextStyle(fontSize: 12.5, color: p.textMuted)),
    ];
  }

  Future<void> _sheet(AppPalette p, AgItem a, AgVariant v) async {
    final q = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final n = agNum(q);
        String amt(double r) => r > 0 ? 'Rs ${fmtRs((n * r).roundToDouble())}' : '—';
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(v.product.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(
                [
                  '${Loc.t('Stock', 'سٹاک')}: ${v.stockLabel()}',
                  if (v.hasPack) '1 ${agU(v.product.unit)} = ${fmtQty(v.product.secondaryUnitQty)} ${agU(v.unit)}',
                  if (Session.isAdminOrManager) '${Loc.t('Cost', 'لاگت')}: Rs ${fmtRs(v.costPerUnit)}/${agU(v.rateUnit)}',
                  '${Loc.t('Barcode', 'بارکوڈ')}: ${v.product.barcode}',
                ].join('\n'),
                style: TextStyle(color: p.textMuted, height: 1.5),
              ),
              const SizedBox(height: 12),
              AgNumField(q, Loc.t('Price check: how many ${v.rateUnit}?', 'قیمت دیکھیں: کتنے ${AgUnit.urdu(v.rateUnit)}؟'),
                  suffix: agU(v.rateUnit), onChanged: (_) => setS(() {})),
              if (n > 0) ...[
                const SizedBox(height: 10),
                AgFigures([
                  (Loc.t('Cash', 'نقد'), amt(v.retail), null),
                  (Loc.t('Dealer', 'ڈیلر'), amt(v.wholesale), null),
                  (Loc.t('Udhaar', 'ادھار'), amt(v.fasalOrCash), null),
                ]),
              ],
              if (AgGroup.hasBatch(a.group)) ..._batches(p, ctx, v),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.qr_code_2),
                    label: Text(Loc.t('Sticker', 'سٹیکر')),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _labels(a, v);
                    },
                  ),
                ),
                if (Session.isAdmin) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(Loc.t('Edit', 'ترمیم')),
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
      }),
    );
  }
}
