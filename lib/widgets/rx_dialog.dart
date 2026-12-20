import 'package:flutter/material.dart';

import '../db/rx_repository.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// Hanna Pharmacy POS: Controlled (℞) dawai bechne se pehle patient / doctor / parchi number.
/// Patient aur Doctor ka naam zaroori. null = cashier ne Cancel kiya (bill save nahi hona chahiye).
/// Lautaya hua record ka `invoice` khali hota hai — caller save ke baad lagata hai.
Future<RxRecord?> askRxDetails(BuildContext context, {required List<String> medicines, RxRecord? initial}) {
  return showDialog<RxRecord>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RxDialog(medicines: medicines, initial: initial),
  );
}

class _RxDialog extends StatefulWidget {
  const _RxDialog({required this.medicines, this.initial});
  final List<String> medicines;
  final RxRecord? initial;

  @override
  State<_RxDialog> createState() => _RxDialogState();
}

class _RxDialogState extends State<_RxDialog> {
  late final _patient = TextEditingController(text: widget.initial?.patientName ?? '');
  late final _phone = TextEditingController(text: widget.initial?.patientPhone ?? '');
  late final _doctor = TextEditingController(text: widget.initial?.doctorName ?? '');
  late final _rxNo = TextEditingController(text: widget.initial?.prescriptionNo ?? '');
  late final _qp = TextEditingController(text: widget.initial?.qualifiedPerson ?? '');
  String? _error;

  @override
  void initState() {
    super.initState();
    // Qualified person (pharmacist): pichli dafa wala naam khud bhar do.
    if (_qp.text.isEmpty) {
      RxRepository.instance.lastQualifiedPerson().then((v) {
        if (mounted && _qp.text.isEmpty && v.isNotEmpty) setState(() => _qp.text = v);
      });
    }
  }

  @override
  void dispose() {
    _patient.dispose();
    _phone.dispose();
    _doctor.dispose();
    _rxNo.dispose();
    _qp.dispose();
    super.dispose();
  }

  void _ok() {
    final patient = _patient.text.trim();
    final doctor = _doctor.text.trim();
    if (patient.isEmpty || doctor.isEmpty) {
      setState(() => _error = Loc.t('Patient and doctor names are required', 'مریض اور ڈاکٹر کا نام ضروری ہے'));
      return;
    }
    Navigator.of(context).pop(RxRecord(
      invoice: '',
      patientName: patient,
      patientPhone: _phone.text.trim(),
      doctorName: doctor,
      prescriptionNo: _rxNo.text.trim(),
      createdAt: widget.initial?.createdAt ?? DateTime.now().millisecondsSinceEpoch,
      serialNo: widget.initial?.serialNo ?? 0,
      qualifiedPerson: _qp.text.trim(),
    ));
  }

  Widget _field(TextEditingController c, String label, {TextInputType? type, bool last = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          keyboardType: type,
          textCapitalization: TextCapitalization.words,
          textInputAction: last ? TextInputAction.done : TextInputAction.next,
          onSubmitted: last ? (_) => _ok() : null,
          decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return AlertDialog(
      title: Text(Loc.t('℞ Prescription details', '℞ نسخے کی تفصیل')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${Loc.t('Prescription medicine', 'نسخے والی دوائی')}: ${widget.medicines.join(', ')}', style: TextStyle(fontSize: 12.5, color: p.red)),
          const SizedBox(height: 12),
          _field(_patient, Loc.t('Patient name *', 'مریض کا نام *')),
          _field(_phone, Loc.t('Patient phone (optional)', 'مریض کا فون (اختیاری)'), type: TextInputType.phone),
          _field(_doctor, Loc.t('Doctor name *', 'ڈاکٹر کا نام *')),
          _field(_rxNo, Loc.t('Prescription No. (optional)', 'نسخہ نمبر (اختیاری)')),
          _field(_qp, Loc.t('Qualified person / Pharmacist', 'کوالیفائیڈ پرسن / فارماسسٹ'), last: true),
          Text(Loc.t('Keep the original prescription at the shop (Drugs Rules). The register S. No. appears after saving — write it on the prescription.', 'اصل نسخہ دکان پر رکھیں (ڈرگ رولز)۔ رجسٹر نمبر محفوظ کرنے کے بعد ملے گا، نسخے پر لکھیں۔'),
              style: TextStyle(fontSize: 11.5, color: p.textMuted)),
          if (_error != null) Text(_error!, style: TextStyle(color: p.red, fontSize: 12.5)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(Loc.t('Cancel', 'منسوخ'))),
        FilledButton(onPressed: _ok, child: Text(Loc.t('Save', 'محفوظ کریں'))),
      ],
    );
  }
}
