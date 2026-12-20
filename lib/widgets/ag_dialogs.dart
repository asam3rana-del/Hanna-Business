import 'package:flutter/material.dart';

import '../db/ag_lots_repository.dart';
import '../db/ag_records_repository.dart';
import '../models/ag_lots.dart';
import '../models/ag_records.dart';
import '../models/agri.dart' show fmtQty;
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipDate;
import 'contact_pick_button.dart';
import 'ag_ui.dart';

/// Naya fasal khata / edit. Save hone par khata, warna null.
Future<AgKhata?> showKhataDialog(BuildContext context, {required String customer, AgKhata? edit}) {
  final season = agSeason(DateTime.now());
  final name = TextEditingController(text: edit?.name ?? season);
  final address = TextEditingController(text: edit?.address ?? '');
  final acres = TextEditingController(text: (edit?.acres ?? 0) > 0 ? fmtQty(edit!.acres) : '');
  var crop = edit?.crop ?? '';
  var due = edit?.dueAt ?? 0;
  return _form<AgKhata>(
    context,
    title: edit == null
        ? Loc.t('New fasal khata — $customer', 'نیا فصل کھاتہ — $customer')
        : Loc.t('Edit fasal khata', 'فصل کھاتہ تبدیل کریں'),
    fields: (setD) => [
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (final c in agCrops)
          ChoiceChip(
            label: Text(c),
            visualDensity: VisualDensity.compact,
            selected: crop == c,
            onSelected: (_) => setD(() {
              // Naam khud bana ho to fasal badalne par badle; dukandar ka apna likha naam na chhera jaye.
              if (edit == null && (name.text == season || name.text == '$crop $season')) name.text = '$c $season';
              crop = c;
            }),
          ),
      ]),
      TextField(
          controller: name,
          textCapitalization: TextCapitalization.words,
          decoration: agDec(Loc.t('Khata name *', 'کھاتے کا نام *'), hint: 'Gandum $season')),
      Row(children: [
        Expanded(child: AgNumField(acres, Loc.t('Land', 'زمین'), suffix: Loc.t('acre', 'ایکڑ'))),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.event, size: 18),
            label: Text(due > 0
                ? slipDate(DateTime.fromMillisecondsSinceEpoch(due))
                : Loc.t('Payment date', 'ادائیگی کی تاریخ')),
            onPressed: () async {
              final now = DateTime.now();
              final x = await showDatePicker(
                context: context,
                initialDate: due > 0 ? DateTime.fromMillisecondsSinceEpoch(due) : now.add(const Duration(days: 150)),
                firstDate: DateTime(now.year - 2),
                lastDate: DateTime(now.year + 3),
                helpText: Loc.t('When will he pay? (harvest)', 'کب ادا کرے گا؟ (فصل اٹھنے پر)'),
              );
              if (x != null) setD(() => due = x.millisecondsSinceEpoch);
            },
          ),
        ),
      ]),
      TextField(controller: address, decoration: agDec(Loc.t('Village / note', 'گاؤں / نوٹ'))),
    ],
    save: () async {
      final r = AgRecordsRepository.instance;
      if (edit == null) {
        return r.addKhata(
            customer: customer, name: name.text, address: address.text, crop: crop, acres: agNum(acres), dueAt: due);
      }
      if (name.text.trim().isEmpty) throw ArgumentError('Fasal khate ka naam likhein');
      final s = edit.copyWith(
          name: name.text.trim(), address: address.text.trim(), crop: crop, acres: agNum(acres), dueAt: due);
      await r.saveKhata(s);
      return s;
    },
  );
}

/// Batch haath se likho / theek karo. Save hone par true.
Future<bool> showLotDialog(BuildContext context, {required String barcode, required String unit, AgLot? edit}) async {
  final batch = TextEditingController(text: edit?.batch ?? '');
  final qty = TextEditingController(text: edit == null ? '' : fmtQty(edit.qty));
  var expiry = edit?.expiry ?? '';
  return await _form<bool>(
        context,
        title: edit == null ? Loc.t('Add batch', 'بیچ شامل کریں') : Loc.t('Edit batch', 'بیچ درست کریں'),
        fields: (setD) => [
          TextField(
              controller: batch,
              textCapitalization: TextCapitalization.characters,
              decoration: agDec(Loc.t('Batch no.', 'بیچ نمبر'))),
          AgExpiryField(expiry, (v) => setD(() => expiry = v)),
          AgNumField(qty, Loc.t('Quantity received', 'کتنا آیا تھا'), suffix: agU(unit)),
          Text(Loc.t('This does not change stock, only says which batch it is.', 'اس سے سٹاک نہیں بدلتا، صرف بیچ لکھا جاتا ہے۔'),
              style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted)),
        ],
        save: () async {
          final r = AgLotsRepository.instance;
          if (edit == null) {
            await r.add(barcode: barcode, qty: agNum(qty), batch: batch.text, expiry: expiry);
          } else {
            await r.save(edit.copyWith(qty: agNum(qty), batch: batch.text.trim(), expiry: expiry));
          }
          return true;
        },
      ) ==
      true;
}

Future<AgAgent?> showAgentDialog(BuildContext context, {AgAgent? edit}) {
  final name = TextEditingController(text: edit?.name ?? '');
  final phone = TextEditingController(text: edit?.phone ?? '');
  final pct = TextEditingController(text: (edit?.percent ?? 0) > 0 ? fmtQty(edit!.percent) : '');
  var trade = edit?.trade ?? agTrades.first;
  return _form<AgAgent>(
    context,
    title: edit == null ? Loc.t('New agent', 'نیا ایجنٹ') : Loc.t('Edit agent', 'ایجنٹ تبدیل کریں'),
    fields: (setD) => [
      TextField(
          controller: name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: agDec(Loc.t('Name *', 'نام *'))),
      TextField(
        controller: phone,
        keyboardType: TextInputType.phone,
        decoration: agDec(Loc.t('Phone', 'فون')).copyWith(suffixIcon: ContactPickButton(phone: phone, name: name)),
      ),
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (final t in agTrades)
          ChoiceChip(
              label: Text(t), visualDensity: VisualDensity.compact, selected: trade == t, onSelected: (_) => setD(() => trade = t)),
      ]),
      AgNumField(pct, Loc.t('Commission on bill', 'بل پر کمیشن'), suffix: '%'),
    ],
    save: () async {
      final r = AgRecordsRepository.instance;
      if (edit == null) return r.addAgent(name: name.text, phone: phone.text, trade: trade, percent: agNum(pct));
      final m = edit.copyWith(name: name.text.trim(), phone: phone.text.trim(), trade: trade, percent: agNum(pct));
      await r.saveAgent(m);
      return m;
    },
  );
}

/// Raqam + Cash/Bank + note. [save] kamyab ho to true.
Future<bool> showMoneyDialog(
  BuildContext context, {
  required String title,
  required String message,
  required double suggested,
  required Future<void> Function(double amount, String method, String note) save,
}) async {
  final amount = TextEditingController(text: suggested > 0 ? fmtQty(suggested.roundToDouble()) : '');
  final note = TextEditingController();
  var bank = false;
  return await _form<bool>(
        context,
        title: title,
        fields: (setD) => [
          if (message.isNotEmpty) Text(message, style: TextStyle(fontSize: 13, color: ThemeManager.palette.textMuted)),
          AgNumField(amount, Loc.t('Amount', 'رقم'), suffix: 'Rs', autofocus: true),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(Loc.t('Cash', 'نقد'))),
              ButtonSegment(value: true, label: Text(Loc.t('Bank', 'بینک'))),
            ],
            selected: {bank},
            onSelectionChanged: (s) => setD(() => bank = s.first),
          ),
          TextField(controller: note, decoration: agDec(Loc.t('Note', 'نوٹ'))),
        ],
        save: () async {
          await save(agNum(amount), bank ? 'Bank' : 'Cash', note.text.trim());
          return true;
        },
      ) ==
      true;
}

/// Ghalti (jaise naam khali) dialog ke andar hi dikhti hai — likha hua gum nahi hota.
Future<T?> _form<T>(
  BuildContext context, {
  required String title,
  required List<Widget> Function(void Function(VoidCallback) setD) fields,
  required Future<T> Function() save,
}) {
  String? err;
  var busy = false;
  return showDialog<T>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SizedBox(height: 4),
              for (final f in fields(setD)) Padding(padding: const EdgeInsets.only(bottom: 12), child: f),
              if (err != null)
                Text(err!, style: TextStyle(color: ThemeManager.palette.red, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setD(() {
                      busy = true;
                      err = null;
                    });
                    try {
                      final v = await save();
                      if (ctx.mounted) Navigator.pop(ctx, v);
                    } catch (e) {
                      if (ctx.mounted) {
                        setD(() {
                          busy = false;
                          err = agError(e);
                        });
                      }
                    }
                  },
            child: Text(Loc.t('Save', 'محفوظ کریں')),
          ),
        ],
      ),
    ),
  );
}
