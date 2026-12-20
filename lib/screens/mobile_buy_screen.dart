import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/mobile_repository.dart';
import '../db/supplier_repository.dart';
import '../models/mobile.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// Mobile Khareed — ek asal Purchase bill:
///  * **Naya (dealer se):** model / rang / rate ek dafa, phir har piece ka IMEI scan (ek bill mein 10 bhi).
///  * **Purana (customer se):** bechne wale ka naam, mobile no, CNIC + ek mobile.
/// Supplier ka khata (udhaar), stock, cash-out, Day Book aur Cloud Sync sab Purchase ke raste se.
class MobileBuyScreen extends StatefulWidget {
  const MobileBuyScreen({super.key, this.initialUsed = false});

  final bool initialUsed;

  @override
  State<MobileBuyScreen> createState() => _MobileBuyScreenState();
}

class _ImeiRow {
  _ImeiRow() : imei1 = TextEditingController(), imei2 = TextEditingController();
  final TextEditingController imei1;
  final TextEditingController imei2;
  void dispose() {
    imei1.dispose();
    imei2.dispose();
  }
}

class _MobileBuyScreenState extends State<MobileBuyScreen> {
  late String _condition = widget.initialUsed ? MobileCondition.used : MobileCondition.fresh;
  String _pta = MobilePta.approved;

  final _supplier = TextEditingController();
  final _sellerPhone = TextEditingController();
  final _sellerCnic = TextEditingController();
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _storage = TextEditingController();
  final _color = TextEditingController();
  final _cost = TextEditingController();
  final _sale = TextEditingController();
  final _warranty = TextEditingController();
  final _notes = TextEditingController();
  final _paid = TextEditingController();
  bool _paidTouched = false;
  final _rows = <_ImeiRow>[_ImeiRow()];
  List<String> _suppliers = const [];
  bool _saving = false;

  bool get _used => _condition == MobileCondition.used;

  @override
  void initState() {
    super.initState();
    SupplierRepository.instance.listAll().then((l) {
      if (mounted) setState(() => _suppliers = [for (final s in l) s.name]);
    });
  }

  @override
  void dispose() {
    for (final c in [_supplier, _sellerPhone, _sellerCnic, _brand, _model, _storage, _color, _cost, _sale, _warranty, _notes, _paid]) {
      c.dispose();
    }
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  /// Hatayi row ke controllers agle frame ke baad band (TextField abhi isi frame mein unhein chhor raha hota hai).
  void _disposeLater(List<_ImeiRow> rows) => WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final r in rows) {
          r.dispose();
        }
      });

  double _num(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  List<_ImeiRow> get _filled => _rows.where((r) => normalizeImei(r.imei1.text).isNotEmpty).toList();

  double get _total => _num(_cost) * _filled.length;

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<bool> _confirmBadImeis() async {
    final bad = <String>[
      for (final r in _filled) ...[
        if (!isValidImei(normalizeImei(r.imei1.text))) normalizeImei(r.imei1.text),
        if (normalizeImei(r.imei2.text).isNotEmpty && !isValidImei(normalizeImei(r.imei2.text))) normalizeImei(r.imei2.text),
      ],
    ];
    if (bad.isEmpty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(Loc.t('Check IMEI', 'IMEI چیک کریں')),
        content: Text(Loc.t(
          'These do not look like valid 15-digit IMEIs:\n${bad.join('\n')}\n\nSave anyway?',
          'یہ درست 15 ہندسوں والے IMEI نہیں لگتے:\n${bad.join('\n')}\n\nپھر بھی محفوظ کریں؟',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(Loc.t('Fix', 'ٹھیک کریں'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(Loc.t('Save anyway', 'پھر بھی محفوظ'))),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_model.text.trim().isEmpty) return _snack(Loc.t('Write the model', 'ماڈل لکھیں'));
    if (_filled.isEmpty) return _snack(Loc.t('Scan or type at least one IMEI', 'کم از کم ایک IMEI لکھیں'));
    if (_used && _supplier.text.trim().isEmpty) {
      return _snack(Loc.t("Write the seller's name", 'بیچنے والے کا نام لکھیں'));
    }
    if (_num(_cost) <= 0) return _snack(Loc.t('Write the purchase rate', 'خرید ریٹ لکھیں'));
    if (!await _confirmBadImeis()) return;
    final drafts = [
      for (final r in _filled)
        MobileDraft(
          imei1: normalizeImei(r.imei1.text),
          cost: _num(_cost),
          salePrice: _num(_sale),
          tag: MobileTag(
            brand: _brand.text,
            model: _model.text,
            storage: _storage.text,
            color: _color.text,
            imei2: normalizeImei(r.imei2.text),
            condition: _condition,
            pta: _pta,
            warrantyDays: _num(_warranty).round(),
            sellerName: _used ? _supplier.text : '',
            sellerCnic: _used ? _sellerCnic.text : '',
            sellerPhone: _used ? _sellerPhone.text : '',
            notes: _notes.text,
          ),
        ),
    ];
    final paid = _paidTouched ? _num(_paid) : _total;
    setState(() => _saving = true);
    try {
      final bill = await MobileRepository.instance.buy(
        mobiles: drafts,
        supplierName: _supplier.text.trim().isEmpty ? 'Dealer' : _supplier.text.trim(),
        amountPaid: paid,
      );
      if (!mounted) return;
      _snack(Loc.t('Saved — purchase bill $bill (${drafts.length} mobile)', 'محفوظ — خرید بل $bill (${drafts.length} موبائل)'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _snack('$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final remaining = _total - (_paidTouched ? _num(_paid) : _total);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(Loc.t('Buy Mobile', 'موبائل خریدیں')),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
            children: [
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                      value: MobileCondition.fresh,
                      icon: const Icon(Icons.storefront_outlined),
                      label: Text(Loc.t('New (dealer)', 'نیا (ڈیلر)'))),
                  ButtonSegment(
                      value: MobileCondition.used,
                      icon: const Icon(Icons.person_outline),
                      label: Text(Loc.t('Used (customer)', 'پرانا (کسٹمر)'))),
                ],
                selected: {_condition},
                onSelectionChanged: (s) => setState(() {
                  _condition = s.first;
                  if (_used && _rows.length > 1) {
                    final gone = _rows.sublist(1);
                    _rows.removeRange(1, _rows.length);
                    _disposeLater(gone);
                  }
                }),
              ),
              _section(p, _used ? Loc.t('Seller (customer)', 'بیچنے والا (کسٹمر)') : Loc.t('Dealer / supplier', 'ڈیلر / سپلائر')),
              Autocomplete<String>(
                optionsBuilder: (v) {
                  final q = v.text.trim().toLowerCase();
                  if (q.isEmpty) return const Iterable<String>.empty();
                  return _suppliers.where((s) => s.toLowerCase().contains(q)).take(8);
                },
                onSelected: (s) => _supplier.text = s,
                fieldViewBuilder: (ctx, c, f, onSubmit) {
                  return _field(p, c, _used ? Loc.t('Seller name *', 'بیچنے والے کا نام *') : Loc.t('Dealer name', 'ڈیلر کا نام'),
                      focus: f, onChanged: (v) => _supplier.text = v);
                },
              ),
              if (_used)
                Row(children: [
                  Expanded(child: _field(p, _sellerPhone, Loc.t('Mobile no', 'موبائل نمبر'), digits: true)),
                  const SizedBox(width: 8),
                  Expanded(child: _field(p, _sellerCnic, Loc.t('CNIC', 'شناختی کارڈ'), digits: true, allowDash: true)),
                ]),
              _section(p, Loc.t('Mobile', 'موبائل')),
              Row(children: [
                Expanded(child: _field(p, _brand, Loc.t('Company (Samsung, Vivo…)', 'کمپنی (سام سنگ، ویوو…)'))),
                const SizedBox(width: 8),
                Expanded(child: _field(p, _model, Loc.t('Model *', 'ماڈل *'))),
              ]),
              Row(children: [
                Expanded(child: _field(p, _storage, Loc.t('RAM/Storage (8/128)', 'ریم/اسٹوریج (8/128)'))),
                const SizedBox(width: 8),
                Expanded(child: _field(p, _color, Loc.t('Color', 'رنگ'))),
              ]),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final v in MobilePta.all)
                  ChoiceChip(
                    label: Text(Loc.t(MobilePta.english(v), MobilePta.urdu(v))),
                    selected: _pta == v,
                    onSelected: (_) => setState(() => _pta = v),
                  ),
              ]),
              _section(p, Loc.t('Rates', 'ریٹ')),
              Row(children: [
                Expanded(child: _field(p, _cost, Loc.t('Purchase rate (each) *', 'خرید ریٹ (فی پیس) *'), digits: true, onChanged: (_) => setState(() {}))),
                const SizedBox(width: 8),
                Expanded(child: _field(p, _sale, Loc.t('Sale rate', 'سیل ریٹ'), digits: true)),
                const SizedBox(width: 8),
                SizedBox(width: 110, child: _field(p, _warranty, Loc.t('Warranty days', 'وارنٹی دن'), digits: true)),
              ]),
              _section(p, _used ? 'IMEI' : Loc.t('IMEI of each piece (scan)', 'ہر پیس کا IMEI (اسکین)')),
              for (var i = 0; i < _rows.length; i++) _imeiRow(p, i),
              if (!_used)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _rows.add(_ImeiRow())),
                    icon: const Icon(Icons.add),
                    label: Text(Loc.t('Add another piece', 'ایک اور پیس')),
                  ),
                ),
              _field(p, _notes, Loc.t('Notes (box, charger, scratches, battery health…)', 'نوٹ (ڈبہ، چارجر، خراش، بیٹری…)'), lines: 2),
              _section(p, Loc.t('Payment', 'ادائیگی')),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text('${_filled.length} ${Loc.t('mobile', 'موبائل')}', style: TextStyle(color: p.textMuted))),
                    Text(fmtRs(_total), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: p.navyInk)),
                  ]),
                  const SizedBox(height: 8),
                  _field(p, _paid, Loc.t('Paid now (blank = full)', 'ابھی ادا (خالی = پورا)'), digits: true, onChanged: (v) {
                    setState(() => _paidTouched = v.trim().isNotEmpty);
                  }),
                  if (remaining > 0.5)
                    Text(Loc.t('Remaining ${fmtRs(remaining)} goes to ${_used ? 'seller' : 'dealer'} account (udhaar)',
                            'باقی ${fmtRs(remaining)} ${_used ? 'بیچنے والے' : 'ڈیلر'} کے کھاتے میں (ادھار)'),
                        style: TextStyle(color: p.amber, fontWeight: FontWeight.w700)),
                ]),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: p.navy, minimumSize: const Size.fromHeight(52)),
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_outlined),
            label: Text(Loc.t('Save purchase', 'خرید محفوظ کریں'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      ),
    );
  }

  Widget _imeiRow(AppPalette p, int i) {
    final r = _rows[i];
    return Row(children: [
      if (!_used)
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: CircleAvatar(radius: 13, backgroundColor: p.fieldFill, child: Text('${i + 1}', style: TextStyle(fontSize: 12, color: p.textMuted))),
        ),
      Expanded(
        child: _field(p, r.imei1, 'IMEI 1 *', digits: true, onChanged: (_) => setState(() {}), onSubmitted: (_) {
          // Scanner Enter dabata hai: dealer wale bill mein agla khaana khud.
          if (!_used && i == _rows.length - 1 && r.imei1.text.trim().isNotEmpty) setState(() => _rows.add(_ImeiRow()));
        }),
      ),
      const SizedBox(width: 8),
      Expanded(child: _field(p, r.imei2, 'IMEI 2', digits: true)),
      if (_rows.length > 1)
        IconButton(
          tooltip: Loc.t('Remove', 'ہٹائیں'),
          icon: Icon(Icons.close, color: p.red),
          onPressed: () => setState(() => _disposeLater([_rows.removeAt(i)])),
        ),
    ]);
  }

  Widget _section(AppPalette p, String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t.toUpperCase(),
            style: TextStyle(fontSize: 12, letterSpacing: 1.1, fontWeight: FontWeight.w900, color: p.teal)),
      );

  Widget _field(
    AppPalette p,
    TextEditingController c,
    String label, {
    bool digits = false,
    bool allowDash = false,
    int lines = 1,
    FocusNode? focus,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: TextField(
          controller: c,
          focusNode: focus,
          maxLines: lines,
          keyboardType: digits ? TextInputType.number : null,
          inputFormatters: digits ? [FilteringTextInputFormatter.allow(allowDash ? RegExp(r'[0-9-]') : RegExp(r'[0-9.]'))] : null,
          textInputAction: lines > 1 ? TextInputAction.newline : TextInputAction.next,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            filled: true,
            fillColor: p.fieldFill,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      );
}
