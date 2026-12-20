import 'package:flutter/material.dart';

import '../db/agri_repository.dart';
import '../models/agri.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/ag_ui.dart';
import '../widgets/role_guard.dart';

/// Company ne rate barhaya: us ke saare items ka rate ek saath % ya Rs se. Pehle preview, phir tasdeeq.
/// [itemKey] diya ho to sirf us item ke saare size.
class AgCompanyRatesScreen extends StatelessWidget {
  const AgCompanyRatesScreen({super.key, this.itemKey = ''});
  final String itemKey;

  @override
  Widget build(BuildContext context) => RoleGuard(allowed: const {'admin'}, child: _Body(itemKey));
}

class _Body extends StatefulWidget {
  const _Body(this.itemKey);
  final String itemKey;

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _value = TextEditingController();
  List<AgVariant>? _all;
  String _company = ''; // '' = abhi chuni nahi
  String _group = '';
  bool _percent = true;
  bool _up = true;
  bool _withCost = false;
  double _step = 1;
  bool _saving = false;

  static const _none = '\u0000'; // "bina company" wale items

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final v = await AgriRepository.instance.variants();
    if (mounted) setState(() => _all = v);
  }

  bool get _oneItem => widget.itemKey.isNotEmpty;

  List<AgVariant> get _scope {
    final all = _all ?? const <AgVariant>[];
    if (_oneItem) return [for (final v in all) if (v.itemKey == widget.itemKey) v];
    if (_company.isEmpty) return const [];
    return [
      for (final v in all)
        if ((_company == _none ? v.company.isEmpty : v.company.toLowerCase() == _company) &&
            (_group.isEmpty || v.group == _group))
          v,
    ];
  }

  List<AgRateRow> get _plan => planAgRates(
        _scope,
        value: agNum(_value) * (_up ? 1 : -1),
        percent: _percent,
        kinds: {AgRateKind.retail, AgRateKind.wholesale, AgRateKind.fasal, if (_withCost) AgRateKind.cost},
        step: _step,
      );

  Future<void> _apply(List<AgRateRow> rows) async {
    final loss = rows.where((r) => r.belowCost).length;
    final ok = await agConfirm(
        context,
        Loc.t('Change rates?', 'ریٹ بدلیں؟'),
        Loc.t(
            'Rate of ${rows.length} items will change on all devices.${loss > 0 ? '\n\n⚠ $loss will be below cost.' : ''}',
            '${rows.length} آئٹمز کا ریٹ سب ڈیوائسز پر بدل جائے گا۔${loss > 0 ? '\n\n⚠ $loss لاگت سے کم ہوں گے۔' : ''}'),
        Loc.t('Change', 'بدلیں'));
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      final n = await AgriRepository.instance.applyRates(rows);
      _value.clear(); // dobara dabane se do dafa na barhe
      await _load();
      if (mounted) agToast(context, Loc.t('$n items updated', '$n آئٹم اپڈیٹ'));
    } catch (e) {
      if (mounted) agToast(context, agError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _all;
    final companies = <String, (String, int)>{};
    for (final v in all ?? const <AgVariant>[]) {
      final k = v.company.isEmpty ? _none : v.company.toLowerCase();
      final old = companies[k];
      companies[k] = (old?.$1 ?? (v.company.isEmpty ? Loc.t('No company', 'بغیر کمپنی') : v.company), (old?.$2 ?? 0) + 1);
    }
    final keys = companies.keys.toList()..sort((a, b) => a == _none ? 1 : (b == _none ? -1 : a.compareTo(b)));
    final scope = _scope;
    final rows = _plan;
    final title = _oneItem && scope.isNotEmpty
        ? agName(scope.first.item, company: scope.first.company)
        : Loc.t('Company Rate Update', 'کمپنی ریٹ اپڈیٹ');
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(title),
      bottomNavigationBar: rows.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: _saving ? null : () => _apply(rows),
                  icon: const Icon(Icons.price_change_outlined),
                  label: Text(Loc.t('Change rate of ${rows.length} items', '${rows.length} آئٹمز کا ریٹ بدلیں')),
                ),
              ),
            ),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty
              ? AgEmpty(Loc.t('Add items first.', 'پہلے آئٹم شامل کریں۔'))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: ListView(padding: const EdgeInsets.all(16), children: [
                      if (!_oneItem) ...[
                        AgSection(Loc.t('Which company?', 'کون سی کمپنی؟')),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          for (final k in keys)
                            ChoiceChip(
                              label: Text('${companies[k]!.$1} (${companies[k]!.$2})'),
                              selected: _company == k,
                              onSelected: (_) => setState(() => _company = _company == k ? '' : k),
                            ),
                        ]),
                        if (_company.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Wrap(spacing: 6, runSpacing: 6, children: [
                            ChoiceChip(
                                label: Text(Loc.t('All departments', 'سب شعبے')),
                                selected: _group.isEmpty,
                                onSelected: (_) => setState(() => _group = '')),
                            for (final g in AgGroup.all)
                              if (all.any((v) =>
                                  v.group == g &&
                                  (_company == _none ? v.company.isEmpty : v.company.toLowerCase() == _company)))
                                ChoiceChip(
                                    label: Text(agG(g)),
                                    selected: _group == g,
                                    onSelected: (_) => setState(() => _group = g)),
                          ]),
                        ],
                      ],
                      AgSection(Loc.t('How much?', 'کتنا؟')),
                      Wrap(spacing: 12, runSpacing: 10, children: [
                        SegmentedButton<bool>(
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment(value: true, label: Text(Loc.t('Increase', 'بڑھائیں')), icon: const Icon(Icons.north)),
                            ButtonSegment(value: false, label: Text(Loc.t('Decrease', 'گھٹائیں')), icon: const Icon(Icons.south)),
                          ],
                          selected: {_up},
                          onSelectionChanged: (s) => setState(() => _up = s.first),
                        ),
                        SegmentedButton<bool>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: true, label: Text('%')),
                            ButtonSegment(value: false, label: Text('Rs')),
                          ],
                          selected: {_percent},
                          onSelectionChanged: (s) => setState(() => _percent = s.first),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      AgNumField(_value, _percent ? Loc.t('Percent', 'فیصد') : Loc.t('Rupees (per selling unit)', 'روپے (بکنے والی یونٹ پر)'),
                          suffix: _percent ? '%' : 'Rs', onChanged: (_) => setState(() {})),
                      const SizedBox(height: 12),
                      Text(Loc.t('Round to nearest', 'کہاں تک گول کریں'), style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, children: [
                        for (final (v, l) in [(1.0, 'Rs 1'), (5.0, 'Rs 5'), (10.0, 'Rs 10'), (0.0, Loc.t('No rounding', 'گول نہیں'))])
                          ChoiceChip(label: Text(l), selected: _step == v, onSelected: (_) => setState(() => _step = v)),
                      ]),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(Loc.t('Change cost too', 'لاگت بھی بدلیں')),
                        subtitle: Text(
                            Loc.t('Usually OFF: new cost comes by itself with your next purchase, and old stock keeps its real profit.',
                                'عام طور پر بند رکھیں: نئی لاگت اگلی خریداری سے خود آ جاتی ہے، اور پرانے مال کا منافع درست رہتا ہے۔'),
                            style: TextStyle(fontSize: 12, color: p.textMuted)),
                        value: _withCost,
                        onChanged: (v) => setState(() => _withCost = v),
                      ),
                      if (rows.isNotEmpty) ...[
                        AgSection(Loc.t('Preview', 'پہلے دیکھ لیں')),
                        for (final r in rows.take(100)) _preview(p, r),
                        if (rows.length > 100)
                          Text(Loc.t('+ ${rows.length - 100} more', '+ ${rows.length - 100} مزید'),
                              style: TextStyle(color: p.textMuted)),
                      ] else if (agNum(_value) > 0 && (_oneItem || _company.isNotEmpty))
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(Loc.t('No rate changes with this amount.', 'اتنی رقم سے کوئی ریٹ نہیں بدلتا۔'),
                              style: TextStyle(color: p.textMuted)),
                        ),
                    ]),
                  ),
                ),
    );
  }

  Widget _preview(AppPalette p, AgRateRow r) {
    Widget line(String l, AgRateKind k) => Text('$l  ${fmtRs(r.oldPer(k))}  →  ${fmtRs(r.newPer(k))}',
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.textMuted));
    return AgCard(
      border: r.belowCost ? p.red : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(r.variant.product.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
        const SizedBox(height: 4),
        Wrap(spacing: 16, runSpacing: 2, children: [
          if (r.newRates.containsKey(AgRateKind.retail)) line(Loc.t('Cash', 'نقد'), AgRateKind.retail),
          if (r.newRates.containsKey(AgRateKind.wholesale)) line(Loc.t('Dealer', 'ڈیلر'), AgRateKind.wholesale),
          if (r.newRates.containsKey(AgRateKind.fasal)) line(Loc.t('Udhaar', 'ادھار'), AgRateKind.fasal),
          if (r.newRates.containsKey(AgRateKind.cost)) line(Loc.t('Cost', 'لاگت'), AgRateKind.cost),
        ]),
        if (r.belowCost)
          Text('⚠ ${Loc.t('below cost', 'لاگت سے کم')}',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.red)),
      ]),
    );
  }
}
