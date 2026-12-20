import 'package:flutter/material.dart';

import '../models/hardware.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/hw_ui.dart';

/// Sariya ka hisaab: sutar + lambai + adad = kitne kilo, kitne paise. Sirf andaza — bill tol kar banta hai.
class SariyaCalcScreen extends StatefulWidget {
  const SariyaCalcScreen({super.key});

  @override
  State<SariyaCalcScreen> createState() => _SariyaCalcScreenState();
}

class _SariyaCalcScreenState extends State<SariyaCalcScreen> {
  double _sutar = 4;
  final _feet = TextEditingController(text: '40');
  final _count = TextEditingController(text: '1');
  final _rate = TextEditingController();

  @override
  void dispose() {
    _feet.dispose();
    _count.dispose();
    _rate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final one = sariyaKg(mm: sutarToMm(_sutar), feet: hwNum(_feet));
    final kg = one * hwNum(_count);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: hwBar(Loc.t('Sariya Weight', 'سریا کا وزن')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final s in const [2.0, 3.0, 4.0, 5.0, 6.0, 8.0])
                ChoiceChip(
                  label: Text(Loc.t('${fmtQty(s)} sutar (${sutarToMm(s).round()} mm)', '${fmtQty(s)} سوتر (${sutarToMm(s).round()} mm)')),
                  selected: _sutar == s,
                  onSelected: (_) => setState(() => _sutar = s),
                ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: HwNumField(_feet, Loc.t('Length', 'لمبائی'), suffix: 'feet', onChanged: (_) => setState(() {}))),
              const SizedBox(width: 10),
              Expanded(child: HwNumField(_count, Loc.t('Bars', 'کتنے سریے'), onChanged: (_) => setState(() {}))),
            ]),
            const SizedBox(height: 10),
            HwNumField(_rate, Loc.t('Rate per kg', 'ریٹ فی کلو'), suffix: 'Rs', onChanged: (_) => setState(() {})),
            const SizedBox(height: 16),
            HwFigures([
              (Loc.t('One bar', 'ایک سریا'), '${fmtQty(one)} kg', null),
              (Loc.t('Total weight', 'کل وزن'), '${fmtQty(kg)} kg', null),
              if (hwNum(_rate) > 0) (Loc.t('Price', 'قیمت'), 'Rs ${fmtRs((kg * hwNum(_rate)).roundToDouble())}', null),
            ]),
            const SizedBox(height: 14),
            Text(
                Loc.t('This is a formula estimate. Real weight can differ a little — make the bill by weighing.',
                    'یہ فارمولے کا اندازہ ہے۔ اصل وزن تھوڑا مختلف ہو سکتا ہے — بل تول کر بنائیں۔'),
                style: TextStyle(fontSize: 12.5, color: p.textMuted)),
          ]),
        ),
      ),
    );
  }
}
