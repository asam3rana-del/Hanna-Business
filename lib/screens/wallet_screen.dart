import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/wallet_repository.dart';
import '../models/mobile.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// JazzCash / Easypaisa / Load / Bank: rozana ki entries + commission. Sab kuch asal Cash Book mein jata hai
/// (Day Book, Cash Register, Reports aur Cloud Sync khud shamil) — commission "income" ginta hai.
class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  DateTime _day = DateTime.now();
  WalletDaySummary? _s;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await WalletRepository.instance.day(_day);
    if (mounted) setState(() => _s = s);
  }

  bool get _isToday {
    final n = DateTime.now();
    return _day.year == n.year && _day.month == n.month && _day.day == n.day;
  }

  Future<void> _pickDay() async {
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDate: _day,
    );
    if (d != null) {
      setState(() => _day = d);
      _load();
    }
  }

  Future<void> _add([String service = WalletService.jazzcash]) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ThemeManager.palette.cardWhite,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _EntrySheet(initialService: service),
    );
    if (ok == true) {
      setState(() => _day = DateTime.now());
      _load();
    }
  }

  String _time(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final s = _s;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(Loc.t('JazzCash / Easypaisa / Load', 'جیز کیش / ایزی پیسہ / لوڈ')),
        actions: [
          TextButton.icon(
            onPressed: _pickDay,
            icon: const Icon(Icons.calendar_today, color: Colors.white, size: 18),
            label: Text(_isToday ? Loc.t('Today', 'آج') : '${_day.day}-${_day.month}-${_day.year}',
                style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(),
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: Text(Loc.t('New entry', 'نئی انٹری')),
      ),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: const LinearGradient(colors: [ThemeManager.heroTop, ThemeManager.heroBottom]),
                      ),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(Loc.t('Commission earned', 'کمیشن کمایا'), style: const TextStyle(color: ThemeManager.goldSoft)),
                            Text(fmtRs(s.commission()),
                                style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
                          ]),
                        ),
                        Text('${s.entries.where((e) => !e.isCommission).length} ${Loc.t('entries', 'انٹریاں')}',
                            style: const TextStyle(color: ThemeManager.cream)),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    GridView.count(
                      crossAxisCount: MediaQuery.sizeOf(context).width > 700 ? 4 : 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 1.45,
                      children: [for (final sv in WalletService.all) _serviceCard(p, s, sv)],
                    ),
                    const SizedBox(height: 12),
                    if (s.entries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(Loc.t('No entries on this day.', 'اس دن کوئی انٹری نہیں۔'),
                            textAlign: TextAlign.center, style: TextStyle(color: p.textMuted)),
                      ),
                    for (final e in s.entries)
                      Card(
                        color: p.cardWhite,
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
                        child: ListTile(
                          leading: Icon(
                            e.isCommission
                                ? Icons.add_card_outlined
                                : e.action == WalletAction.withdraw
                                    ? Icons.north_east
                                    : Icons.south_west,
                            color: e.isCommission
                                ? p.amber
                                : e.action == WalletAction.withdraw
                                    ? p.red
                                    : p.flatTealFg,
                          ),
                          title: Text(
                            e.isCommission
                                ? '${Loc.t('Commission', 'کمیشن')} — ${e.service}'
                                : '${e.service} — ${Loc.t(WalletAction.english(e.service, e.action), WalletAction.urdu(e.service, e.action))}',
                            style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark),
                          ),
                          subtitle: Text([_time(e.at), if (e.note.isNotEmpty) e.note].join('  •  '),
                              style: TextStyle(color: p.textMuted)),
                          trailing: Text(
                            '${e.isCommission || e.action == WalletAction.send ? '+' : '-'}${fmtRs(e.amount)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              color: e.isCommission
                                  ? p.amber
                                  : e.action == WalletAction.withdraw
                                      ? p.red
                                      : p.flatTealFg,
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        Loc.t('Entries also appear in Day Book / Cash. To undo one, add the opposite entry.',
                            'انٹریاں ڈے بک / کیش میں بھی آتی ہیں۔ غلطی ہو تو الٹی انٹری کریں۔'),
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
    );
  }

  Widget _serviceCard(AppPalette p, WalletDaySummary s, String sv) {
    final color = switch (sv) {
      WalletService.jazzcash => const Color(0xFFD7262F),
      WalletService.easypaisa => const Color(0xFF1FA35B),
      WalletService.load => p.teal,
      _ => p.blue,
    };
    return Material(
      color: p.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _add(sv),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(child: Text(sv, style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark))),
              Icon(Icons.add_circle_outline, size: 18, color: p.textMuted),
            ]),
            const Spacer(),
            Text('${Loc.t('In', 'آیا')} ${fmtRs(s.cashIn(sv))}', style: TextStyle(fontSize: 12.5, color: p.flatTealFg)),
            Text('${Loc.t('Out', 'گیا')} ${fmtRs(s.cashOut(sv))}', style: TextStyle(fontSize: 12.5, color: p.red)),
            Text('${Loc.t('Comm.', 'کمیشن')} ${fmtRs(s.commission(sv))}',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.amber)),
          ]),
        ),
      ),
    );
  }
}

class _EntrySheet extends StatefulWidget {
  const _EntrySheet({required this.initialService});
  final String initialService;

  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  late String _service = widget.initialService;
  String _action = WalletAction.send;
  final _amount = TextEditingController();
  final _commission = TextEditingController();
  final _note = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _commission.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('Write the amount', 'رقم لکھیں'))));
      return;
    }
    setState(() => _saving = true);
    try {
      await WalletRepository.instance.record(
        service: _service,
        action: _action,
        amount: amount,
        commission: double.tryParse(_commission.text.trim()) ?? 0,
        note: _note.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  InputDecoration _dec(AppPalette p, String label) => InputDecoration(
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: p.fieldFill,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      );

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(Loc.t('New entry', 'نئی انٹری'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.textDark)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, children: [
            for (final s in WalletService.all)
              ChoiceChip(
                label: Text(Loc.t(s, WalletService.urdu(s))),
                selected: _service == s,
                onSelected: (_) => setState(() {
                  _service = s;
                  if (s == WalletService.load) _action = WalletAction.send;
                }),
              ),
          ]),
          const SizedBox(height: 8),
          if (_service != WalletService.load)
            SegmentedButton<String>(
              segments: [
                for (final a in WalletAction.all)
                  ButtonSegment(value: a, label: Text(Loc.t(WalletAction.english(_service, a), WalletAction.urdu(_service, a)))),
              ],
              selected: {_action},
              onSelectionChanged: (v) => setState(() => _action = v.first),
            ),
          const SizedBox(height: 10),
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: _dec(p, Loc.t('Amount *', 'رقم *')),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _commission,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: _dec(p, Loc.t('Commission / profit', 'کمیشن / منافع')),
          ),
          const SizedBox(height: 8),
          TextField(controller: _note, decoration: _dec(p, Loc.t('Number / name / TID', 'نمبر / نام / TID'))),
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: p.navy, minimumSize: const Size.fromHeight(50)),
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(Loc.t('Save', 'محفوظ کریں'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    );
  }
}
