import 'package:flutter/material.dart';

import '../db/hardware_repository.dart';
import '../models/hardware.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/hw_ui.dart';
import 'company_rates_screen.dart';
import 'hardware_item_form_screen.dart';
import 'label_print_screen.dart';
import 'product_screen.dart';

/// Ek item ke saare size: har size ka stock aur teeno rate. Tap = qeemat ka hisaab, sticker, edit.
class HardwareItemScreen extends StatefulWidget {
  const HardwareItemScreen({super.key, required this.itemKey});
  final String itemKey;

  @override
  State<HardwareItemScreen> createState() => _HardwareItemScreenState();
}

class _HardwareItemScreenState extends State<HardwareItemScreen> {
  late String _key = widget.itemKey;
  HwItem? _a;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final a = await HardwareRepository.instance.item(_key);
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

  /// Har size ka ek sticker (rack / dabbe par lagane ke liye).
  void _labels(HwItem a, [HwVariant? only]) => _push(LabelPrintScreen(
        initialCopies: {for (final v in only == null ? a.variants : [only]) v.product.barcode: 1},
        initialQuery: only?.product.name ?? a.item,
      ));

  Future<void> _rename(HwItem a) async {
    final item = TextEditingController(text: a.item);
    final company = TextEditingController(text: a.company);
    var group = a.group;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(Loc.t('Item details', 'آئٹم کی تفصیل')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: item, decoration: hwDec(Loc.t('Item name', 'آئٹم کا نام'))),
              const SizedBox(height: 10),
              TextField(controller: company, decoration: hwDec(Loc.t('Company / brand', 'کمپنی / برانڈ'))),
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final g in HwGroup.all)
                  ChoiceChip(label: Text(hwG(g)), selected: group == g, onSelected: (_) => setD(() => group = g)),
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
      await HardwareRepository.instance.rename(a, item: item.text, company: company.text.trim(), group: group);
      _key = hwItemKey(item.text, company.text);
      _load();
    } catch (e) {
      if (mounted) hwToast(context, hwError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final a = _a;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: hwBar(a?.title ?? '', actions: [
        if (a != null) ...[
          IconButton(
              tooltip: Loc.t('Print stickers', 'سٹیکر پرنٹ'),
              icon: const Icon(Icons.qr_code_2),
              onPressed: () => _labels(a)),
          if (Session.isAdmin)
            PopupMenuButton<String>(
              onSelected: (v) => switch (v) {
                'add' => _push(HardwareItemFormScreen(existing: a)),
                'rate' => _push(CompanyRatesScreen(itemKey: a.key)),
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
              ? HwEmpty(Loc.t('Item not found', 'آئٹم نہیں ملا'))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: ListView(padding: const EdgeInsets.all(14), children: [
                        HwFigures([
                          (Loc.t('Sizes', 'سائز'), '${a.variants.length}', null),
                          (Loc.t('Finished', 'ختم'), '${a.outOfStock.length}', a.outOfStock.isEmpty ? p.textMuted : p.red),
                          if (Session.isAdminOrManager)
                            (Loc.t('Value at cost', 'لاگت پر مالیت'), 'Rs ${fmtRs(a.stockValue.roundToDouble())}', null),
                        ]),
                        const SizedBox(height: 12),
                        for (final v in a.variants) _row(p, a, v),
                      ]),
                    ),
                  ),
                ),
    );
  }

  Widget _row(AppPalette p, HwItem a, HwVariant v) {
    final c = v.isOut ? p.red : (v.isLow ? p.amber : p.teal);
    Widget rate(String l, double r) => Text.rich(TextSpan(children: [
          TextSpan(text: '$l ', style: TextStyle(color: p.textMuted, fontSize: 12)),
          TextSpan(
              text: r > 0 ? fmtRs(r) : '—',
              style: TextStyle(color: p.textDark, fontSize: 13.5, fontWeight: FontWeight.w800)),
        ]));
    return HwCard(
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
              rate(Loc.t('Retail', 'پرچون'), v.retail),
              rate(Loc.t('Thok', 'تھوک'), v.wholesale),
              rate(Loc.t('Contractor', 'ٹھیکیدار'), v.contractor),
            ]),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(fmtQty(v.stock), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: c)),
          Text(hwU(v.unit), style: TextStyle(fontSize: 11.5, color: p.textMuted)),
          if (v.hasPack && v.stock >= v.product.secondaryUnitQty)
            Text(v.stockLabel(), style: TextStyle(fontSize: 11, color: p.textMuted)),
        ]),
      ]),
    );
  }

  Future<void> _sheet(AppPalette p, HwItem a, HwVariant v) async {
    final q = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final n = hwNum(q);
        String amt(double r) => r > 0 ? 'Rs ${fmtRs((n * r).roundToDouble())}' : '—';
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(v.product.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(
                [
                  '${Loc.t('Stock', 'سٹاک')}: ${v.stockLabel()}',
                  if (v.hasPack) '1 ${hwU(v.product.unit)} = ${fmtQty(v.product.secondaryUnitQty)} ${hwU(v.unit)}',
                  if (Session.isAdminOrManager) '${Loc.t('Cost', 'لاگت')}: Rs ${fmtRs(v.costPerUnit)}/${hwU(v.unit)}',
                  '${Loc.t('Barcode', 'بارکوڈ')}: ${v.product.barcode}',
                ].join('\n'),
                style: TextStyle(color: p.textMuted, height: 1.5),
              ),
              const SizedBox(height: 12),
              HwNumField(q, Loc.t('Price check: how many ${v.unit}?', 'قیمت دیکھیں: کتنے ${HwUnit.urdu(v.unit)}؟'),
                  suffix: hwU(v.unit), onChanged: (_) => setS(() {})),
              if (n > 0) ...[
                const SizedBox(height: 10),
                HwFigures([
                  (Loc.t('Retail', 'پرچون'), amt(v.retail), null),
                  (Loc.t('Thok', 'تھوک'), amt(v.wholesale), null),
                  (Loc.t('Contractor', 'ٹھیکیدار'), amt(v.contractor > 0 ? v.contractor : v.wholesale), null),
                ]),
              ],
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
