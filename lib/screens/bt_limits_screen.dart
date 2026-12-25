import 'package:flutter/material.dart';

import '../db/agency_repository.dart';
import '../models/agency.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/ag_ui.dart';
import '../widgets/bt_ui.dart';

/// Malik: salesman (cashier login) rate, discount, udhaar aur gaari ke maal mein kahan tak ja sakta hai.
class BtLimitsScreen extends StatefulWidget {
  const BtLimitsScreen({super.key});

  @override
  State<BtLimitsScreen> createState() => _BtLimitsScreenState();
}

class _BtLimitsScreenState extends State<BtLimitsScreen> {
  final _disc = TextEditingController(), _due = TextEditingController();
  bool _rate = false, _over = false, _ready = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await AgencyRepository.instance.limits();
    if (!mounted) return;
    setState(() {
      _rate = l.rate;
      _over = l.overVan;
      _disc.text = btNum(l.discountPct);
      _due.text = btNum(l.maxDue);
      _ready = true;
    });
  }

  @override
  void dispose() {
    _disc.dispose();
    _due.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await btTry(context,
        () => AgencyRepository.instance.saveLimits(BtLimits(rate: _rate, discountPct: agNum(_disc), maxDue: agNum(_due), overVan: _over)));
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    agToast(context, Loc.t('Saved', 'محفوظ ہو گیا'));
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    Widget sw(String t, String s, bool v, ValueChanged<bool> f) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(t, style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark)),
          subtitle: Text(s, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
          value: v,
          onChanged: f,
        );
    Widget hint(String t) => Padding(padding: const EdgeInsets.only(top: 4, bottom: 14), child: Text(t, style: TextStyle(fontSize: 12.5, color: p.textMuted)));
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Salesman Limits', 'سیلز مین کی حد')),
      bottomNavigationBar: !_ready
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: _busy ? null : _save, child: Text(Loc.t('Save', 'محفوظ کریں'))),
              ),
            ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : btBody([
              Text(Loc.t('For staff with a cashier login. Owner and manager have no limit.', 'کیشیئر لاگ اِن والے عملے کے لیے۔ مالک اور مینیجر پر کوئی حد نہیں۔'),
                  style: TextStyle(color: p.textMuted)),
              const SizedBox(height: 10),
              AgCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  AgNumField(_due, Loc.t('Most udhaar for one shop (Rs)', 'ایک دکان کا زیادہ سے زیادہ ادھار (روپے)')),
                  hint(Loc.t('0 = no limit. A shop with its own credit limit uses that.', '0 = کوئی حد نہیں۔ جس دکان کی اپنی حد لکھی ہو وہاں وہی چلے گی۔')),
                  AgNumField(_disc, Loc.t('Most discount on a bill (%)', 'بل پر زیادہ سے زیادہ رعایت (%)')),
                  hint(Loc.t('0 = no discount.', '0 = رعایت نہیں دے سکتا۔')),
                  sw(Loc.t('May lower the rate', 'ریٹ کم کر سکتا ہے'), Loc.t('Never below cost', 'لاگت سے کم پھر بھی نہیں'), _rate, (v) => setState(() => _rate = v)),
                  sw(Loc.t('May sell more than the van load', 'گاڑی کے مال سے زیادہ بیچ سکتا ہے'), Loc.t('Off is safer', 'بند رکھنا بہتر ہے'), _over, (v) => setState(() => _over = v)),
                ]),
              ),
            ], padding: const EdgeInsets.all(12)),
    );
  }
}
