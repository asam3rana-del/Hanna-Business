import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/rx_repository.dart';
import '../services/slip_pdf_service.dart';
import '../services/whatsapp_sender.dart' show loadShopHeader;
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/medical_expiry.dart';
import '../utils/slip_pdf_data.dart';

/// Hanna Pharmacy POS: Controlled / Schedule B-D drugs register (Punjab Drugs Rules 2007, rule 20(1)(f)):
/// S. No., tareekh, doctor, patient, dawai, manufacturer, miqdar, batch, qualified person, kharid aur baqi.
/// Inspector ko dikhane ke liye PDF.
class RxRegisterScreen extends StatefulWidget {
  const RxRegisterScreen({super.key});

  @override
  State<RxRegisterScreen> createState() => _RxRegisterScreenState();
}

class _RxRegisterScreenState extends State<RxRegisterScreen> {
  int _range = 30; // din; 0 = aaj, -1 = sab
  final _queryCtrl = TextEditingController();
  List<RxRegisterRow>? _rows;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    int? from;
    if (_range == 0) from = today.millisecondsSinceEpoch;
    if (_range > 0) from = today.subtract(Duration(days: _range)).millisecondsSinceEpoch;
    try {
      final rows = await RxRepository.instance.register(fromMillis: from, query: _queryCtrl.text);
      if (mounted) {
        setState(() {
          _rows = rows;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  String _date(int ms) => DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.fromMillisecondsSinceEpoch(ms));

  String get _rangeLabel => switch (_range) { 0 => 'Today', 7 => 'Last 7 days', 30 => 'Last 30 days', _ => 'All' };

  Future<void> _pdf() async {
    final rows = _rows ?? const <RxRegisterRow>[];
    if (rows.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final shop = await loadShopHeader();
      final blocks = <SlipBlock>[
        for (final r in rows)
          SlipBlock(
            heading: 'S. No. ${r.rx.serialNo}  •  ${_date(r.saleDate)}${r.status == 'active' ? '' : '  (${r.status})'}',
            lines: [
              SlipKv('Patient', r.rx.patientPhone.isEmpty ? r.rx.patientName : '${r.rx.patientName} (${r.rx.patientPhone})'),
              SlipKv('Doctor', r.rx.doctorName),
              if (r.rx.prescriptionNo.isNotEmpty) SlipKv('Prescription No.', r.rx.prescriptionNo),
              SlipKv('Qualified person', r.rx.qualifiedPerson.isEmpty ? '—' : r.rx.qualifiedPerson),
              SlipKv('Bill', r.rx.invoice),
            ],
            headers: const ['Medicine', 'Company', 'Batch / Exp', 'Qty'],
            weights: const [3, 2, 2, 1.4],
            rightFrom: 3,
            rows: [
              for (final l in r.lines)
                [
                  l.product,
                  l.manufacturer.isEmpty ? '—' : l.manufacturer,
                  [if (l.batch.isNotEmpty) l.batch, if (l.expiry.isNotEmpty) MedicalExpiry.display(l.expiry)].join(' / '),
                  l.qtyText,
                ],
            ],
          ),
      ];
      // Har dawai ka kul kharid / baqi (ek dafa, aakhir mein).
      final balances = <String, String>{};
      for (final r in rows) {
        for (final l in r.lines) {
          final b = r.balances[l.barcode];
          if (b != null && b.isNotEmpty) balances[l.product] = b;
        }
      }
      if (balances.isNotEmpty) {
        blocks.add(SlipBlock(heading: 'Purchased and remaining stock', lines: [for (final e in balances.entries) SlipKv(e.key, e.value)]));
      }
      await SlipPdfService.share(
        SlipPdfData(
          title: 'RX REGISTER',
          shopName: shop.name,
          shopPhone: shop.phone,
          partyName: 'Controlled / Schedule B-D drugs',
          meta: [SlipKv('Period', _rangeLabel), SlipKv('Entries', '${rows.length}')],
          blocks: blocks,
          footer: '',
        ),
        fileBase: 'Rx_Register',
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('PDF was not made: $e', 'PDF نہیں بنی: $e'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final rows = _rows;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(Loc.t('℞ Prescription Register', '℞ نسخہ رجسٹر')),
        actions: [
          IconButton(
            icon: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.picture_as_pdf_outlined),
            tooltip: 'PDF',
            onPressed: _pdf,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final f in [(0, Loc.t('Today', 'آج')), (7, Loc.t('7 days', '7 دن')), (30, Loc.t('30 days', '30 دن')), (-1, Loc.t('All', 'سب'))])
              ChoiceChip(
                label: Text(f.$2),
                selected: _range == f.$1,
                onSelected: (_) {
                  setState(() => _range = f.$1);
                  _load();
                },
              ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _queryCtrl,
            onChanged: (_) => _load(),
            decoration: InputDecoration(
              hintText: Loc.t('S. No., patient, doctor, medicine or batch…', 'نمبر، مریض، ڈاکٹر، دوائی یا بیچ…'),
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: p.fieldFill,
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.border)),
            ),
          ),
          const SizedBox(height: 12),
          if (_error != null)
            Text(_error!, style: TextStyle(color: p.red))
          else if (rows == null)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  Loc.t('No record yet.\nTurn on "℞ Controlled" on a product, or choose Schedule B / D. Its sale will then ask for the prescription.', 'ابھی کوئی ریکارڈ نہیں۔\nپروڈکٹ پر "℞ کنٹرولڈ" آن کریں یا Schedule B / D چنیں، پھر سیل پر نسخہ پوچھا جائے گا۔'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.textMuted),
                ),
              ),
            )
          else ...[
            Text('${rows.length} entries', style: TextStyle(fontSize: 12, color: p.textMuted)),
            const SizedBox(height: 8),
            for (final r in rows) _card(r),
          ],
        ]),
      ),
    );
  }

  Widget _card(RxRegisterRow r) {
    final p = ThemeManager.palette;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: p.navyInk.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
            child: Text('S. No. ${r.rx.serialNo}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: p.navyInk)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(r.rx.patientName, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: p.textDark)),
          ),
          if (r.status != 'active') Text(r.status, style: TextStyle(fontSize: 11.5, color: p.red, fontWeight: FontWeight.bold)),
        ]),
        if (r.rx.patientPhone.isNotEmpty) Text(r.rx.patientPhone, style: TextStyle(fontSize: 12, color: p.textMuted)),
        const SizedBox(height: 4),
        Text('Dr. ${r.rx.doctorName}${r.rx.prescriptionNo.isEmpty ? '' : '  •  Rx No. ${r.rx.prescriptionNo}'}',
            style: TextStyle(fontSize: 13, color: p.navyInk)),
        const SizedBox(height: 4),
        for (final l in r.lines) ...[
          Text('℞ ${l.product} × ${l.qtyText}', style: TextStyle(fontSize: 13, color: p.red, fontWeight: FontWeight.w600)),
          Text(
            [
              if (l.manufacturer.isNotEmpty) l.manufacturer,
              if (l.batch.isNotEmpty) 'Batch ${l.batch}',
              if (l.expiry.isNotEmpty) 'Exp ${MedicalExpiry.display(l.expiry)}',
            ].join('  •  '),
            style: TextStyle(fontSize: 11.5, color: p.textMuted),
          ),
          if ((r.balances[l.barcode] ?? '').isNotEmpty)
            Text(r.balances[l.barcode]!, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
        ],
        const SizedBox(height: 4),
        Text(
          '${_date(r.saleDate)}  •  Bill ${r.rx.invoice}${r.rx.qualifiedPerson.isEmpty ? '' : '  •  ${r.rx.qualifiedPerson}'}',
          style: TextStyle(fontSize: 11.5, color: p.textMuted),
        ),
      ]),
    );
  }
}
