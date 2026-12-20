import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/repair_repository.dart';
import '../models/mobile.dart';
import '../models/repair.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'repairs_screen.dart' show printRepairSlip;

/// Naya repairing job (ya purane ki tabdeeli). Advance likha to foran Cash Book mein (Repair Income).
class RepairFormScreen extends StatefulWidget {
  const RepairFormScreen({super.key, this.job, this.initialDevice = '', this.initialImei = ''});

  /// null = naya job.
  final RepairJob? job;
  final String initialDevice;
  final String initialImei;

  @override
  State<RepairFormScreen> createState() => _RepairFormScreenState();
}

class _RepairFormScreenState extends State<RepairFormScreen> {
  late final RepairJob? j = widget.job;
  late final _name = TextEditingController(text: j?.customerName ?? '');
  late final _phone = TextEditingController(text: j?.customerPhone ?? '');
  late final _device = TextEditingController(text: j?.device ?? widget.initialDevice);
  late final _imei = TextEditingController(text: j?.imei ?? widget.initialImei);
  late final _problem = TextEditingController(text: j?.problem ?? '');
  late final _acc = TextEditingController(text: j?.accessories ?? '');
  late final _tech = TextEditingController(text: j?.technician ?? '');
  late final _estimate = TextEditingController(text: j == null || j!.estimate == 0 ? '' : fmtQty(j!.estimate));
  late final _advance = TextEditingController(text: j == null || j!.advance == 0 ? '' : fmtQty(j!.advance));
  late final _notes = TextEditingController(text: j?.notes ?? '');
  late DateTime? _promised = j == null || j!.promisedAt == 0 ? null : DateTime.fromMillisecondsSinceEpoch(j!.promisedAt);
  bool _saving = false;

  static const _quickProblems = [
    'Screen / LCD', 'Touch', 'Charging jack', 'Battery', 'Dead', 'Software / flash', 'Speaker / mic',
    'Camera', 'Network / signal', 'Water damage', 'Back glass', 'FRP / lock',
  ];

  @override
  void dispose() {
    for (final c in [_name, _phone, _device, _imei, _problem, _acc, _tech, _estimate, _advance, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  double _num(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1),
      initialDate: _promised ?? now.add(const Duration(days: 1)),
    );
    if (d != null) setState(() => _promised = DateTime(d.year, d.month, d.day, 20));
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final repo = RepairRepository.instance;
      if (j == null) {
        final job = await repo.create(
          customerName: _name.text,
          customerPhone: _phone.text,
          device: _device.text,
          imei: normalizeImei(_imei.text),
          problem: _problem.text,
          accessories: _acc.text,
          technician: _tech.text,
          estimate: _num(_estimate),
          advance: _num(_advance),
          promisedAt: _promised?.millisecondsSinceEpoch ?? 0,
          notes: _notes.text,
        );
        if (!mounted) return;
        final doSlip = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(Loc.t('Job ${job.jobLabel} saved', 'جاب ${job.jobLabel} محفوظ')),
            content: Text(Loc.t('Share the job slip with the customer?', 'کسٹمر کو جاب سلپ دیں؟')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(Loc.t('No', 'نہیں'))),
              FilledButton.icon(
                onPressed: () => Navigator.pop(c, true),
                icon: const Icon(Icons.share_outlined),
                label: Text(Loc.t('Slip', 'سلپ')),
              ),
            ],
          ),
        );
        if (doSlip == true && mounted) await printRepairSlip(context, job);
      } else {
        await repo.update(j!.copyWith(
          customerName: _name.text.trim(),
          customerPhone: _phone.text.trim(),
          device: _device.text.trim(),
          imei: normalizeImei(_imei.text),
          problem: _problem.text.trim(),
          accessories: _acc.text.trim(),
          technician: _tech.text.trim(),
          estimate: _num(_estimate),
          advance: _num(_advance),
          promisedAt: _promised?.millisecondsSinceEpoch ?? 0,
          notes: _notes.text.trim(),
        ));
      }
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
          inputFormatters: digits ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : null,
          textInputAction: lines > 1 ? TextInputAction.newline : TextInputAction.next,
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            filled: true,
            fillColor: p.fieldFill,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      );

  Widget _section(AppPalette p, String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Text(t.toUpperCase(),
            style: TextStyle(fontSize: 12, letterSpacing: 1.1, fontWeight: FontWeight.w900, color: p.teal)),
      );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final d = _promised;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(j == null ? Loc.t('New Repair Job', 'نیا ریپیئر جاب') : '${Loc.t('Edit', 'تبدیل')} ${j!.jobLabel}'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 100), children: [
            _section(p, Loc.t('Customer', 'کسٹمر')),
            Row(children: [
              Expanded(child: _f(p, _name, Loc.t('Name *', 'نام *'))),
              const SizedBox(width: 8),
              Expanded(child: _f(p, _phone, Loc.t('Mobile no', 'موبائل نمبر'), digits: true)),
            ]),
            _section(p, Loc.t('Phone & problem', 'فون اور خرابی')),
            Row(children: [
              Expanded(child: _f(p, _device, Loc.t('Device (e.g. Oppo A57) *', 'ڈیوائس (مثلاً Oppo A57) *'))),
              const SizedBox(width: 8),
              Expanded(child: _f(p, _imei, 'IMEI', digits: true)),
            ]),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final q in _quickProblems)
                ActionChip(
                  label: Text(q, style: const TextStyle(fontSize: 12)),
                  onPressed: () => setState(() {
                    final t = _problem.text.trim();
                    _problem.text = t.isEmpty ? q : '$t, $q';
                  }),
                ),
            ]),
            _f(p, _problem, Loc.t('Problem', 'خرابی'), lines: 2),
            _f(p, _acc, Loc.t('Left with phone (SIM, card, cover, charger)', 'ساتھ چھوڑا (سم، کارڈ، کور، چارجر)')),
            _f(p, _tech, Loc.t('Technician', 'ٹیکنیشن')),
            _section(p, Loc.t('Money & delivery', 'رقم اور واپسی')),
            Row(children: [
              Expanded(child: _f(p, _estimate, Loc.t('Estimated charges', 'اندازاً چارجز'), digits: true)),
              const SizedBox(width: 8),
              Expanded(child: _f(p, _advance, Loc.t('Advance received', 'ایڈوانس لیا'), digits: true)),
            ]),
            if (j != null)
              Text(
                Loc.t('Changing advance records only the difference in the cash book.', 'ایڈوانس بدلنے پر صرف فرق کیش بک میں جاتا ہے۔'),
                style: TextStyle(fontSize: 12, color: p.textMuted),
              ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.event_outlined),
              label: Text(d == null
                  ? Loc.t('Promised delivery date (optional)', 'واپسی کی تاریخ (اختیاری)')
                  : '${Loc.t('Promised', 'وعدہ')}: ${d.day}-${d.month}-${d.year}'),
            ),
            _f(p, _notes, Loc.t('Notes (password / pattern, condition…)', 'نوٹ (پاس ورڈ / پیٹرن، حالت…)'), lines: 2),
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
            label: Text(Loc.t('Save job', 'جاب محفوظ کریں'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      ),
    );
  }
}
