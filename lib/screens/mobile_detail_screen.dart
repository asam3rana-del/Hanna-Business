import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/mobile_repository.dart';
import '../models/mobile.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'repair_form_screen.dart';
import 'sale_screen.dart';

/// Ek mobile (IMEI) ki poori tafseel: maloomat, warranty, aur kahani — kab kis se khareeda, kab kis ko becha.
class MobileDetailScreen extends StatefulWidget {
  const MobileDetailScreen({super.key, required this.imei});
  final String imei;

  @override
  State<MobileDetailScreen> createState() => _MobileDetailScreenState();
}

class _MobileDetailScreenState extends State<MobileDetailScreen> {
  MobileUnit? _u;
  List<ImeiEvent> _history = const [];
  WarrantyInfo? _warranty;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final u = await MobileRepository.instance.find(widget.imei);
    final h = u == null ? const <ImeiEvent>[] : await MobileRepository.instance.history(u.imei1);
    final w = u == null ? null : await MobileRepository.instance.warranty(u);
    if (!mounted) return;
    setState(() {
      _u = u;
      _history = h;
      _warranty = w;
      _loaded = true;
    });
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

  Future<void> _edit(MobileUnit u) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => MobileEditScreen(unit: u)));
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final u = _u;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(u?.title ?? 'IMEI'),
        actions: [
          if (u != null && Session.isAdminOrManager)
            IconButton(tooltip: Loc.t('Edit', 'تبدیل'), icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(u)),
        ],
      ),
      floatingActionButton: u != null && u.inStock
          ? FloatingActionButton.extended(
              backgroundColor: p.navy,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.point_of_sale),
              label: Text(Loc.t('Sell', 'بیچیں')),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SaleScreen(initialBarcode: u.imei1)));
                _load();
              },
            )
          : null,
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : u == null
              ? Center(child: Text(Loc.t('This IMEI is not in the shop record.', 'یہ IMEI دکان کے ریکارڈ میں نہیں۔')))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
                      _infoCard(p, u),
                      if (_warranty != null) _warrantyCard(p, _warranty!),
                      _historyCard(p),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => RepairFormScreen(initialDevice: u.title, initialImei: u.imei1))),
                        icon: const Icon(Icons.build_outlined),
                        label: Text(Loc.t('New repair job for this phone', 'اس فون کا نیا ریپیئر جاب')),
                      ),
                    ]),
                  ),
                ),
    );
  }

  Widget _card(AppPalette p, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(18), border: Border.all(color: p.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _row(AppPalette p, String label, String value, {bool bold = false, bool copy = false}) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 130, child: Text(label, style: TextStyle(color: p.textMuted))),
        Expanded(
          child: Text(value,
              style: TextStyle(color: p.textDark, fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
        ),
        if (copy)
          InkWell(
            onTap: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('Copied', 'کاپی ہو گیا'))));
            },
            child: Icon(Icons.copy, size: 16, color: p.textMuted),
          ),
      ]),
    );
  }

  Widget _infoCard(AppPalette p, MobileUnit u) {
    final t = u.tag;
    final showCost = Session.isAdminOrManager;
    return _card(p, [
      Row(children: [
        Icon(Icons.phone_android, size: 22, color: p.teal),
        const SizedBox(width: 12),
        Expanded(child: Text(u.title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.textDark))),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: u.inStock ? p.flatTealBg : p.flatCoralBg, borderRadius: BorderRadius.circular(12)),
          child: Text(u.inStock ? Loc.t('In stock', 'اسٹاک میں') : Loc.t('Sold', 'بک گیا'),
              style: TextStyle(fontWeight: FontWeight.w800, color: u.inStock ? p.flatTealFg : p.flatCoralFg)),
        ),
      ]),
      const Divider(height: 22),
      _row(p, 'IMEI 1', u.imei1, bold: true, copy: true),
      _row(p, 'IMEI 2', u.imei2, copy: true),
      _row(p, Loc.t('Condition', 'حالت'), Loc.t(MobileCondition.english(t.condition), MobileCondition.urdu(t.condition))),
      _row(p, 'PTA', Loc.t(MobilePta.english(t.pta), MobilePta.urdu(t.pta))),
      _row(p, Loc.t('Sale rate', 'سیل ریٹ'), fmtRs(u.product.salePrice), bold: true),
      if (showCost) _row(p, Loc.t('Purchase rate', 'خرید ریٹ'), fmtRs(u.product.cost)),
      _row(p, Loc.t('Warranty', 'وارنٹی'), t.warrantyDays > 0 ? Loc.t('${t.warrantyDays} days', '${t.warrantyDays} دن') : ''),
      _row(p, Loc.t('Bought from', 'جس سے خریدا'), t.sellerName),
      _row(p, Loc.t('Seller mobile', 'اس کا موبائل'), t.sellerPhone, copy: true),
      _row(p, Loc.t('Seller CNIC', 'اس کا شناختی کارڈ'), t.sellerCnic, copy: true),
      _row(p, Loc.t('Notes', 'نوٹ'), t.notes),
      if (!isValidImei(u.imei1))
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(Loc.t('IMEI 1 does not pass the 15-digit check — please verify on the phone (*#06#).',
                  'IMEI 1 درست نہیں لگتا — فون پر *#06# سے ملا لیں۔'),
              style: TextStyle(color: p.amber, fontWeight: FontWeight.w700)),
        ),
    ]);
  }

  Widget _warrantyCard(AppPalette p, WarrantyInfo w) => _card(p, [
        Row(children: [
          Icon(w.active ? Icons.verified_outlined : Icons.gpp_bad_outlined, color: w.active ? p.flatTealFg : p.red),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              w.active
                  ? Loc.t('Warranty valid till ${_date(w.endsAt)} (${w.daysLeft} days left)',
                      'وارنٹی ${_date(w.endsAt)} تک (${w.daysLeft} دن باقی)')
                  : Loc.t('Warranty ended on ${_date(w.endsAt)}', 'وارنٹی ${_date(w.endsAt)} کو ختم'),
              style: TextStyle(fontWeight: FontWeight.w800, color: w.active ? p.flatTealFg : p.red),
            ),
          ),
        ]),
      ]);

  Widget _historyCard(AppPalette p) => _card(p, [
        Text(Loc.t('History of this IMEI', 'اس IMEI کی تاریخ'),
            style: TextStyle(fontWeight: FontWeight.w900, color: p.teal, letterSpacing: 0.4)),
        const SizedBox(height: 8),
        if (_history.isEmpty) Text(Loc.t('No bills yet.', 'ابھی کوئی بل نہیں۔'), style: TextStyle(color: p.textMuted)),
        for (final e in _history)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: CircleAvatar(
              radius: 16,
              backgroundColor: e.isSale ? p.flatTealBg : p.flatBlueBg,
              child: Icon(e.isSale ? Icons.sell_outlined : Icons.shopping_bag_outlined,
                  size: 16, color: e.isSale ? p.flatTealFg : p.flatBlueFg),
            ),
            title: Text(
              '${e.isSale ? Loc.t('Sold', 'بیچا') : Loc.t('Bought', 'خریدا')} — ${_date(e.at)}'
              '${e.isReturned ? Loc.t(' (returned)', ' (واپس)') : ''}',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: p.textDark,
                decoration: e.isReturned ? TextDecoration.lineThrough : null,
              ),
            ),
            subtitle: Text(
              [
                e.isSale ? 'Invoice ${e.reference}' : 'Bill ${e.reference}',
                if (e.party.isNotEmpty) e.party,
                if (e.partyPhone.isNotEmpty) e.partyPhone,
              ].join('  •  '),
              style: TextStyle(color: p.textMuted),
            ),
            trailing: (e.isSale || Session.isAdminOrManager)
                ? Text(fmtRs(e.amount), style: TextStyle(fontWeight: FontWeight.w800, color: p.navyInk))
                : null,
          ),
      ]);
}

/// Mobile ki maloomat badalna (IMEI 1 ke ilawa sab).
class MobileEditScreen extends StatefulWidget {
  const MobileEditScreen({super.key, required this.unit});
  final MobileUnit unit;

  @override
  State<MobileEditScreen> createState() => _MobileEditScreenState();
}

class _MobileEditScreenState extends State<MobileEditScreen> {
  late final MobileTag t = widget.unit.tag;
  late final _brand = TextEditingController(text: t.brand);
  late final _model = TextEditingController(text: t.model);
  late final _storage = TextEditingController(text: t.storage);
  late final _color = TextEditingController(text: t.color);
  late final _imei2 = TextEditingController(text: t.imei2);
  late final _sale = TextEditingController(text: fmtQty(widget.unit.product.salePrice));
  late final _warranty = TextEditingController(text: t.warrantyDays > 0 ? '${t.warrantyDays}' : '');
  late final _seller = TextEditingController(text: t.sellerName);
  late final _sellerPhone = TextEditingController(text: t.sellerPhone);
  late final _cnic = TextEditingController(text: t.sellerCnic);
  late final _notes = TextEditingController(text: t.notes);
  late String _condition = t.condition;
  late String _pta = t.pta;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_brand, _model, _storage, _color, _imei2, _sale, _warranty, _seller, _sellerPhone, _cnic, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_model.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('Write the model', 'ماڈل لکھیں'))));
      return;
    }
    setState(() => _saving = true);
    try {
      await MobileRepository.instance.updateDetails(
        widget.unit,
        MobileTag(
          brand: _brand.text,
          model: _model.text,
          storage: _storage.text,
          color: _color.text,
          imei2: normalizeImei(_imei2.text),
          condition: _condition,
          pta: _pta,
          warrantyDays: int.tryParse(_warranty.text.trim()) ?? 0,
          sellerName: _seller.text,
          sellerPhone: _sellerPhone.text,
          sellerCnic: _cnic.text,
          notes: _notes.text,
        ),
        salePrice: double.tryParse(_sale.text.trim()) ?? 0,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Widget _f(AppPalette p, TextEditingController c, String label, {bool digits = false, int lines = 1}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: TextField(
          controller: c,
          maxLines: lines,
          keyboardType: digits ? TextInputType.number : null,
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            filled: true,
            fillColor: p.fieldFill,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text('IMEI ${widget.unit.imei1}'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 100), children: [
            Row(children: [
              Expanded(child: _f(p, _brand, Loc.t('Company', 'کمپنی'))),
              const SizedBox(width: 8),
              Expanded(child: _f(p, _model, Loc.t('Model *', 'ماڈل *'))),
            ]),
            Row(children: [
              Expanded(child: _f(p, _storage, Loc.t('RAM/Storage', 'ریم/اسٹوریج'))),
              const SizedBox(width: 8),
              Expanded(child: _f(p, _color, Loc.t('Color', 'رنگ'))),
            ]),
            _f(p, _imei2, 'IMEI 2', digits: true),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final v in MobileCondition.all)
                ChoiceChip(
                  label: Text(Loc.t(MobileCondition.english(v), MobileCondition.urdu(v))),
                  selected: _condition == v,
                  onSelected: (_) => setState(() => _condition = v),
                ),
              for (final v in MobilePta.all)
                ChoiceChip(
                  label: Text(Loc.t(MobilePta.english(v), MobilePta.urdu(v))),
                  selected: _pta == v,
                  onSelected: (_) => setState(() => _pta = v),
                ),
            ]),
            Row(children: [
              Expanded(child: _f(p, _sale, Loc.t('Sale rate', 'سیل ریٹ'), digits: true)),
              const SizedBox(width: 8),
              Expanded(child: _f(p, _warranty, Loc.t('Warranty days', 'وارنٹی دن'), digits: true)),
            ]),
            _f(p, _seller, Loc.t('Bought from (name)', 'جس سے خریدا (نام)')),
            Row(children: [
              Expanded(child: _f(p, _sellerPhone, Loc.t('Seller mobile', 'اس کا موبائل'), digits: true)),
              const SizedBox(width: 8),
              Expanded(child: _f(p, _cnic, Loc.t('Seller CNIC', 'شناختی کارڈ'), digits: true)),
            ]),
            _f(p, _notes, Loc.t('Notes', 'نوٹ'), lines: 2),
          ]),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: p.navy, minimumSize: const Size.fromHeight(52)),
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(Loc.t('Save', 'محفوظ کریں'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      ),
    );
  }
}
