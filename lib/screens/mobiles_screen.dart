import 'dart:async';

import 'package:flutter/material.dart';

import '../db/mobile_repository.dart';
import '../db/product_repository.dart';
import '../models/mobile.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'mobile_buy_screen.dart';
import 'mobile_detail_screen.dart';

/// Mobile Stock / IMEI Search: har mobile ek card (model, IMEI, naya/purana, PTA, rate, stock ya bika).
/// Search IMEI 1 / IMEI 2 (sirf aakhri hindse bhi), model, rang, bechne wale ka naam / CNIC.
class MobilesScreen extends StatefulWidget {
  const MobilesScreen({super.key, this.initialFilter = MobileFilter.inStock, this.focusSearch = false});

  final String initialFilter;

  /// IMEI Search se khula: cursor seedha search par.
  final bool focusSearch;

  @override
  State<MobilesScreen> createState() => _MobilesScreenState();
}

class MobileFilter {
  MobileFilter._();
  static const inStock = 'stock';
  static const used = 'used';
  static const sold = 'sold';
  static const all = 'all';
  static const values = [inStock, used, sold, all];

  static String label(String f) => switch (f) {
        inStock => Loc.t('In stock', 'اسٹاک میں'),
        used => Loc.t('Used in stock', 'پرانے (اسٹاک)'),
        sold => Loc.t('Sold', 'بک گئے'),
        _ => Loc.t('All', 'سب'),
      };
}

class _MobilesScreenState extends State<MobilesScreen> {
  List<MobileUnit>? _all;
  String? _error;
  String _query = '';
  late String _filter = widget.initialFilter;
  StreamSubscription<Object?>? _sub;

  @override
  void initState() {
    super.initState();
    // Sale / Purchase / doosre device se stock badle to list taza (pehla event = shuru ki load).
    _sub = ProductRepository.instance.watchAll().listen((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await MobileRepository.instance.units();
      if (mounted) setState(() => _all = list);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _open(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    _load();
  }

  bool _keep(MobileUnit u) => switch (_filter) {
        MobileFilter.inStock => u.inStock,
        MobileFilter.used => u.inStock && u.tag.isUsed,
        MobileFilter.sold => !u.inStock,
        _ => true,
      };

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _all;
    // IMEI likha ho to filter ki parwah nahi — bika hua bhi mile.
    final imeiSearch = normalizeImei(_query).length >= 4 && normalizeImei(_query).length == _query.trim().length;
    final shown = all == null
        ? const <MobileUnit>[]
        : all.where((u) => (imeiSearch || _keep(u)) && u.matches(_query)).toList();
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(Loc.t('Mobile Stock / IMEI', 'موبائل اسٹاک / IMEI')),
      ),
      floatingActionButton: Session.isAdminOrManager
          ? FloatingActionButton.extended(
              onPressed: () => _open(const MobileBuyScreen()),
              backgroundColor: p.navy,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: Text(Loc.t('Buy Mobile', 'موبائل خریدیں')),
            )
          : null,
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : all == null
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: Column(children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                        child: TextField(
                          autofocus: widget.focusSearch,
                          decoration: InputDecoration(
                            hintText: Loc.t('IMEI (or last digits), model, color, seller…', 'IMEI (یا آخری ہندسے)، ماڈل، رنگ، بیچنے والا…'),
                            prefixIcon: const Icon(Icons.qr_code_scanner),
                            isDense: true,
                            filled: true,
                            fillColor: p.fieldFill,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                      SizedBox(
                        height: 44,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          children: [
                            for (final f in MobileFilter.values)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(end: 6),
                                child: ChoiceChip(
                                  label: Text(MobileFilter.label(f)),
                                  selected: _filter == f,
                                  onSelected: (_) => setState(() => _filter = f),
                                ),
                              ),
                          ],
                        ),
                      ),
                      _summary(p, all),
                      Expanded(
                        child: shown.isEmpty
                            ? _empty(p, all.isEmpty)
                            : RefreshIndicator(
                                onRefresh: _load,
                                child: ListView.builder(
                                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                                  itemCount: shown.length,
                                  itemBuilder: (_, i) => _card(p, shown[i]),
                                ),
                              ),
                      ),
                    ]),
                  ),
                ),
    );
  }

  Widget _summary(AppPalette p, List<MobileUnit> list) {
    final s = MobileRepository.instance.summarize(list);
    final showCost = Session.isAdminOrManager;
    Widget box(String label, String value, Color c) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: c)),
              ),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Row(children: [
        box(Loc.t('In stock', 'اسٹاک میں'), '${s.inStock}', p.teal),
        const SizedBox(width: 8),
        box(Loc.t('New / Used', 'نئے / پرانے'), '${s.newInStock} / ${s.usedInStock}', p.navyInk),
        const SizedBox(width: 8),
        showCost
            ? box(Loc.t('Stock value (cost)', 'اسٹاک مالیت (لاگت)'), fmtRs(s.stockValue), p.textDark)
            : box(Loc.t('Stock value (sale)', 'اسٹاک مالیت (سیل)'), fmtRs(s.saleValue), p.textDark),
      ]),
    );
  }

  Widget _empty(AppPalette p, bool none) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.phone_android, size: 34, color: p.textMuted),
            const SizedBox(height: 10),
            Text(
              none
                  ? Loc.t('No mobiles yet.\nTap "Buy Mobile" to add new (dealer) or used (customer) phones with their IMEI.',
                      'ابھی کوئی موبائل نہیں۔\n"موبائل خریدیں" دبائیں — نیا (ڈیلر سے) یا پرانا (کسٹمر سے)، IMEI کے ساتھ۔')
                  : Loc.t('Nothing matches.', 'کچھ نہیں ملا۔'),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textMuted),
            ),
          ]),
        ),
      );

  Widget _card(AppPalette p, MobileUnit u) {
    final used = u.tag.isUsed;
    final nonPta = u.tag.pta == MobilePta.non;
    Widget chip(String t, Color bg, Color fg) => Container(
          margin: const EdgeInsetsDirectional.only(end: 6, top: 6),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
          child: Text(t, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
        );
    return Card(
      color: p.cardWhite,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(MobileDetailScreen(imei: u.imei1)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 44,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: u.inStock ? p.teal.withValues(alpha: 0.12) : p.fieldFill,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.phone_android, size: 20, color: u.inStock ? p.teal : p.textMuted),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(u.title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: p.textDark)),
                const SizedBox(height: 2),
                Text('IMEI ${u.imei1}${u.imei2.isEmpty ? '' : '  •  ${u.imei2}'}',
                    style: TextStyle(fontSize: 12.5, color: p.textMuted, fontFeatures: const [FontFeature.tabularFigures()])),
                Wrap(children: [
                  if (used)
                    chip(Loc.t('Used', 'پرانا'), p.flatAmberBg, p.flatAmberFg)
                  else
                    chip(Loc.t('New', 'نیا'), p.flatBlueBg, p.flatBlueFg),
                  if (nonPta) chip(Loc.t('Non-PTA', 'نان پی ٹی اے'), p.flatCoralBg, p.flatCoralFg),
                  if (u.tag.warrantyDays > 0)
                    chip(Loc.t('${u.tag.warrantyDays}d warranty', '${u.tag.warrantyDays} دن وارنٹی'), p.flatTealBg, p.flatTealFg),
                  if (used && u.tag.sellerName.isNotEmpty) chip(u.tag.sellerName, p.fieldFill, p.textMuted),
                ]),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(fmtRs(u.product.salePrice), style: TextStyle(fontWeight: FontWeight.w900, color: p.navyInk)),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: u.inStock ? p.flatTealBg : p.flatCoralBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(u.inStock ? Loc.t('In stock', 'اسٹاک') : Loc.t('Sold', 'بک گیا'),
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: u.inStock ? p.flatTealFg : p.flatCoralFg)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
