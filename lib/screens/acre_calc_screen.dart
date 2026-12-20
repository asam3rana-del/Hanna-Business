import 'package:flutter/material.dart';

import '../models/agri.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/ag_ui.dart';

/// Zameen x fi acre miqdar = kitni boriyan / botlein aur kitne paise. Miqdar kisan ya label batata hai —
/// app koi dose khud nahi batati.
class AcreCalcScreen extends StatefulWidget {
  const AcreCalcScreen({super.key});

  @override
  State<AcreCalcScreen> createState() => _AcreCalcScreenState();
}

class _AcreCalcScreenState extends State<AcreCalcScreen> {
  String _land = 'acre';
  String _unit = 'kg';
  final _area = TextEditingController();
  final _per = TextEditingController();
  final _pack = TextEditingController(text: '50');
  final _rate = TextEditingController();
  final _tanks = TextEditingController();

  static const _packsOf = {
    'kg': [10.0, 25.0, 40.0, 50.0],
    'ml': [100.0, 250.0, 500.0, 1000.0],
    'g': [100.0, 250.0, 500.0, 1000.0],
  };

  @override
  void dispose() {
    for (final c in [_area, _per, _pack, _rate, _tanks]) {
      c.dispose();
    }
    super.dispose();
  }

  String _landName(String l) => Loc.t(l, const {'acre': 'ایکڑ', 'kanal': 'کنال', 'marla': 'مرلہ', 'murabba': 'مربع'}[l]!);

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    void redraw(String _) => setState(() {});
    final acres = agNum(_area) * agLandUnits[_land]!;
    final r = acreNeed(acres: acres, perAcre: agNum(_per), pack: agNum(_pack));
    final big = _unit != 'kg' && r.total >= 1000;
    final total = big ? '${fmtQty(r.total / 1000)} ${_unit == 'ml' ? 'litre' : 'kg'}' : '${fmtQty(r.total)} $_unit';
    final tanks = agNum(_tanks);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Acre Calculator', 'ایکڑ کا حساب')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            AgSection(Loc.t('Land', 'زمین')),
            AgNumField(_area, Loc.t('How much land?', 'کتنی زمین؟'), suffix: _landName(_land), onChanged: redraw),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final l in agLandUnits.keys)
                ChoiceChip(label: Text(_landName(l)), selected: _land == l, onSelected: (_) => setState(() => _land = l)),
            ]),
            if (_land != 'acre' && acres > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('= ${fmtQty(acres)} ${_landName('acre')}', style: TextStyle(color: p.textMuted)),
              ),
            AgSection(Loc.t('Quantity per acre', 'فی ایکڑ مقدار')),
            Wrap(spacing: 6, children: [
              for (final u in _packsOf.keys)
                ChoiceChip(
                  label: Text(u),
                  selected: _unit == u,
                  onSelected: (_) => setState(() {
                    _unit = u;
                    _pack.text = fmtQty(_packsOf[u]!.last);
                  }),
                ),
            ]),
            const SizedBox(height: 8),
            AgNumField(_per, Loc.t('As written on the label / advised', 'جو لیبل پر لکھی ہے / ماہر نے بتائی'),
                suffix: '$_unit / ${_landName('acre')}', onChanged: redraw),
            AgSection(Loc.t('Packing', 'پیکنگ')),
            AgNumField(_pack, Loc.t('One bag / bottle holds', 'ایک بوری / بوتل میں'), suffix: _unit, onChanged: redraw),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final s in _packsOf[_unit]!)
                ActionChip(label: Text('${fmtQty(s)} $_unit'), onPressed: () => setState(() => _pack.text = fmtQty(s))),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: AgNumField(_rate, Loc.t('Rate of one', 'ایک کا ریٹ'), suffix: 'Rs', onChanged: redraw)),
              const SizedBox(width: 10),
              Expanded(
                  child: AgNumField(_tanks, Loc.t('Tanks per acre (spray)', 'فی ایکڑ ٹینکیاں (سپرے)'), onChanged: redraw)),
            ]),
            const SizedBox(height: 18),
            AgFigures([
              (Loc.t('Total needed', 'کل چاہیے'), total, null),
              (Loc.t('Bags / bottles', 'بوری / بوتل'), '${r.packs}', null),
              if (agNum(_rate) > 0) (Loc.t('Price', 'قیمت'), 'Rs ${fmtRs((r.packs * agNum(_rate)).roundToDouble())}', null),
            ]),
            if (tanks > 0 && agNum(_per) > 0) ...[
              const SizedBox(height: 10),
              Text(
                  Loc.t('In one tank: ${fmtQty(agNum(_per) / tanks)} $_unit  •  Total tanks: ${fmtQty(acres * tanks)}',
                      'ایک ٹینکی میں: ${fmtQty(agNum(_per) / tanks)} $_unit  •  کل ٹینکیاں: ${fmtQty(acres * tanks)}'),
                  style: TextStyle(fontWeight: FontWeight.w800, color: p.teal)),
            ],
            const SizedBox(height: 16),
            Text(
                Loc.t('This only does the counting. Take the quantity from the product label or an agriculture officer.',
                    'یہ صرف گنتی کرتا ہے۔ مقدار دوا کے لیبل یا محکمہ زراعت کے افسر سے لیں۔'),
                style: TextStyle(fontSize: 12.5, color: p.textMuted)),
          ]),
        ),
      ),
    );
  }
}
