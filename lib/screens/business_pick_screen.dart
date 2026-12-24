import 'package:flutter/material.dart';

import '../services/business_type.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/fm_ui.dart';
import '../widgets/hanna_business_logo.dart';

/// "Aap ka karobar kya hai?" — pehli dafa app khulne par (login se pehle), aur Settings se badalne par ([change]).
/// Save hote hi poori app nayi banti hai (main.dart: Business.notifier).
class BusinessPickScreen extends StatefulWidget {
  const BusinessPickScreen({super.key, this.change = false});
  final bool change;
  @override
  State<BusinessPickScreen> createState() => _BusinessPickScreenState();
}

class _BusinessPickScreenState extends State<BusinessPickScreen> {
  String _type = Business.current;
  bool _busy = false;

  static const _icons = {
    Business.hardware: Icons.hardware,
    Business.cloth: Icons.checkroom_outlined,
    Business.garments: Icons.dry_cleaning_outlined,
    Business.footwear: Icons.straighten,
    Business.mobile: Icons.phone_android,
    Business.pharmacy: Icons.medication_outlined,
    Business.agri: Icons.grass,
    Business.agency: Icons.local_shipping_outlined,
    Business.bakery: Icons.bakery_dining_outlined,
    Business.food: Icons.rice_bowl_outlined,
    Business.milk: Icons.water_drop_outlined,
    Business.foodMilk: Icons.storefront_outlined,
  };

  static String _about(String t) => switch (t) {
        Business.hardware => Loc.t('Sizes, quotations, site accounts, mistri commission', 'سائز، کوٹیشن، سائٹس کا حساب، مستری کمیشن'),
        Business.cloth => Loc.t('Unstitched suits, than by gaz, colors, exchange', 'ان سلے سوٹ، گز کا تھان، رنگ، تبدیلی'),
        Business.garments => Loc.t('Ready-made: S to 5XL, waist, kids sizes, colors, exchange', 'سلے کپڑے: S سے 5XL، کمر، بچوں کے سائز، رنگ، تبدیلی'),
        Business.footwear => Loc.t('Articles by size and color, size exchange', 'سائز اور رنگ وار آرٹیکل، سائز تبدیلی'),
        Business.mobile => Loc.t('IMEI stock, used phones, repairing, JazzCash / load', 'IMEI اسٹاک، پرانے فون، ریپیئرنگ، جیز کیش / لوڈ'),
        Business.pharmacy => Loc.t('Batch, expiry, formula search, prescriptions', 'بیچ، ایکسپائری، فارمولا سرچ، نسخہ'),
        Business.agri => Loc.t('Bags and bottles, fasal khata, batch expiry', 'بوری اور بوتل، فصل کھاتہ، بیچ ایکسپائری'),
        Business.agency => Loc.t('Routes, orders, van load, schemes, chillers, claims', 'روٹ، آرڈر، گاڑی لوڈ، سکیم، چلر، کلیم'),
        Business.bakery => Loc.t('Counter, cake orders, recipes, wastage', 'کاؤنٹر، کیک آرڈرز، ریسپی، ویسٹیج'),
        Business.food => Loc.t('Counter, full and half plate, daily cooking', 'کاؤنٹر، پوری اور آدھی پلیٹ، روز کی تیاری'),
        Business.milk => Loc.t('Home milk, gawala, dahi, khoya, ghee', 'گھر کا دودھ، گوالا، دہی، کھویا، گھی'),
        _ => Loc.t('Both in one shop and one bill', 'دونوں ایک دکان اور ایک بل میں'),
      };

  Future<void> _save() async {
    if (widget.change) {
      if (!Session.isAdmin) return fmToast(context, Loc.t('Only Admin can change this', 'یہ صرف ایڈمن بدل سکتا ہے'));
      if (_type == Business.current) return Navigator.pop(context);
      final ok = await fmConfirm(
          context,
          Loc.t('Change business type?', 'کاروبار کی قسم بدلیں؟'),
          Loc.t('The app will show the screens of ${Business.name(_type)}. Your bills, khata and stock stay as they are.',
              'ایپ ${Business.name(_type)} کی اسکرینیں دکھائے گی۔ آپ کے بل، کھاتے اور اسٹاک ویسے ہی رہیں گے۔'),
          ok: Loc.t('Change', 'بدلیں'));
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await Business.save(_type);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        fmToast(context, '$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: widget.change ? fmBar(Loc.t('Business type', 'کاروبار کی قسم')) : null,
      bottomNavigationBar: SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _type.isEmpty || _busy ? null : _save,
                child: Text(widget.change ? Loc.t('SAVE', 'محفوظ کریں') : Loc.t('START', 'شروع کریں')),
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(padding: const EdgeInsets.all(16), shrinkWrap: true, children: [
              if (!widget.change) ...[
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(
                    onPressed: () => Loc.setLanguage(Loc.isUrdu ? 'en' : 'ur'),
                    child: Text(Loc.isUrdu ? 'English' : 'اردو'),
                  ),
                ]),
                const Center(child: HannaBusinessLogo(size: 88)),
                const SizedBox(height: 16),
              ],
              Text(Loc.t('What is your business?', 'آپ کا کاروبار کیا ہے؟'),
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: p.textDark)),
              const SizedBox(height: 6),
              Text(Loc.t('You will only see what your shop needs.', 'آپ کو صرف وہی نظر آئے گا جو آپ کی دکان کو چاہیے۔'),
                  textAlign: TextAlign.center, style: TextStyle(color: p.textMuted)),
              const SizedBox(height: 18),
              for (final t in Business.all)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: _type == t ? p.savedHighlightBg : p.cardWhite,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: _type == t ? p.teal : p.border, width: _type == t ? 2 : 1)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _busy ? null : () => setState(() => _type = t),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(children: [
                          Icon(_icons[t], size: 30, color: p.teal),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(Business.name(t),
                                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.textDark)),
                              const SizedBox(height: 2),
                              Text(_about(t), style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                            ]),
                          ),
                          if (_type == t) Icon(Icons.check_circle, color: p.teal),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
