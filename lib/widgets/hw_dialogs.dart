import 'package:flutter/material.dart';

import '../db/hw_records_repository.dart';
import '../models/hw_records.dart';
import '../models/hardware.dart' show fmtQty;
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'contact_pick_button.dart';
import 'hw_ui.dart';

/// Nayi site / edit. Save hone par site, warna null.
Future<HwSite?> showSiteDialog(BuildContext context, {required String customer, HwSite? edit}) {
  final name = TextEditingController(text: edit?.name ?? '');
  final address = TextEditingController(text: edit?.address ?? '');
  return _form<HwSite>(
    context,
    title: edit == null ? Loc.t('New site — $customer', 'نئی سائٹ — $customer') : Loc.t('Edit site', 'سائٹ تبدیل کریں'),
    fields: (setD) => [
      TextField(
          controller: name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: hwDec(Loc.t('Site name *', 'سائٹ کا نام *'), hint: 'DHA Phase 5, Ali Villa')),
      TextField(controller: address, decoration: hwDec(Loc.t('Address / note', 'پتہ / نوٹ'))),
    ],
    save: () async {
      final r = HwRecordsRepository.instance;
      if (edit == null) return r.addSite(customer: customer, name: name.text, address: address.text);
      if (name.text.trim().isEmpty) throw ArgumentError('Site ka naam likhein');
      final s = edit.copyWith(name: name.text.trim(), address: address.text.trim());
      await r.saveSite(s);
      return s;
    },
  );
}

Future<HwMistri?> showMistriDialog(BuildContext context, {HwMistri? edit}) {
  final name = TextEditingController(text: edit?.name ?? '');
  final phone = TextEditingController(text: edit?.phone ?? '');
  final pct = TextEditingController(text: (edit?.percent ?? 0) > 0 ? fmtQty(edit!.percent) : '');
  var trade = edit?.trade ?? hwTrades.first;
  return _form<HwMistri>(
    context,
    title: edit == null ? Loc.t('New mistri', 'نیا مستری') : Loc.t('Edit mistri', 'مستری تبدیل کریں'),
    fields: (setD) => [
      TextField(
          controller: name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: hwDec(Loc.t('Name *', 'نام *'))),
      TextField(
        controller: phone,
        keyboardType: TextInputType.phone,
        decoration: hwDec(Loc.t('Phone', 'فون')).copyWith(suffixIcon: ContactPickButton(phone: phone, name: name)),
      ),
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (final t in hwTrades)
          ChoiceChip(
              label: Text(t), visualDensity: VisualDensity.compact, selected: trade == t, onSelected: (_) => setD(() => trade = t)),
      ]),
      HwNumField(pct, Loc.t('Commission on bill', 'بل پر کمیشن'), suffix: '%'),
    ],
    save: () async {
      final r = HwRecordsRepository.instance;
      if (edit == null) return r.addMistri(name: name.text, phone: phone.text, trade: trade, percent: hwNum(pct));
      final m = edit.copyWith(name: name.text.trim(), phone: phone.text.trim(), trade: trade, percent: hwNum(pct));
      await r.saveMistri(m);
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
          HwNumField(amount, Loc.t('Amount', 'رقم'), suffix: 'Rs', autofocus: true),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(Loc.t('Cash', 'نقد'))),
              ButtonSegment(value: true, label: Text(Loc.t('Bank', 'بینک'))),
            ],
            selected: {bank},
            onSelectionChanged: (s) => setD(() => bank = s.first),
          ),
          TextField(controller: note, decoration: hwDec(Loc.t('Note', 'نوٹ'))),
        ],
        save: () async {
          await save(hwNum(amount), bank ? 'Bank' : 'Cash', note.text.trim());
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
                          err = hwError(e);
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
