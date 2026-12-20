import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/repair_repository.dart';
import '../db/user_repository.dart';
import '../models/mobile.dart';
import '../models/repair.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart';
import '../widgets/slip_share.dart';
import 'repair_form_screen.dart';

String _d(int ms) {
  if (ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
}

/// Job slip (aate waqt) / delivery slip (jate waqt) — PDF share (WhatsApp customer ke number par).
Future<void> printRepairSlip(BuildContext context, RepairJob j) async {
  final repo = UserRepository.instance;
  final closed = j.isClosed;
  final data = SlipPdfData(
    title: closed ? 'REPAIR DELIVERY' : 'REPAIR JOB SLIP',
    shopName: (await repo.getSetting('shop_name')) ?? '',
    shopPhone: (await repo.getSetting('shop_phone')) ?? '',
    partyName: j.customerName,
    meta: [
      SlipKv('Job #', j.jobLabel, bold: true),
      SlipKv('Date', _d(j.createdAt)),
      if (j.customerPhone.isNotEmpty) SlipKv('Mobile', j.customerPhone),
      if (j.promisedAt > 0 && !closed) SlipKv('Delivery', _d(j.promisedAt)),
      if (closed) SlipKv('Delivered', _d(j.deliveredAt)),
    ],
    blocks: [
      SlipBlock(heading: 'Device', lines: [
        SlipKv('Device', j.device, bold: true),
        if (j.imei.isNotEmpty) SlipKv('IMEI', j.imei),
        if (j.problem.isNotEmpty) SlipKv('Problem', j.problem),
        if (j.accessories.isNotEmpty) SlipKv('With phone', j.accessories),
        if (j.status == RepairStatus.returned) const SlipKv('Result', 'Returned without repair'),
      ]),
      SlipBlock(heading: 'Charges', lines: [
        SlipKv(closed ? 'Charges' : 'Estimated', slipMoney(j.charge), bold: true),
        if (j.advance > 0) SlipKv('Advance', slipMoney(j.advance)),
        if (j.paidOnDelivery > 0) SlipKv('Paid', slipMoney(j.paidOnDelivery)),
        SlipKv(j.balance < 0 ? 'Refund' : 'Balance', slipMoney(j.balance.abs()), bold: true),
      ]),
      if (!closed)
        const SlipBlock(lines: [
          SlipKv('Note', 'Bring this slip to collect your phone. Phones not collected within 30 days are not the shop\'s responsibility.'),
        ]),
    ],
  );
  if (!context.mounted) return;
  await shareSlip(context, data, fileBase: 'Repair_${j.jobLabel}', whatsappPhone: j.customerPhone);
}

/// Repairing: tabs (Pending / Ready / Delivered / Sab), search (job no, naam, mobile no, IMEI), upar aaj ka hisaab.
class RepairsScreen extends StatefulWidget {
  const RepairsScreen({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  State<RepairsScreen> createState() => _RepairsScreenState();
}

class _RepairsScreenState extends State<RepairsScreen> {
  List<RepairJob>? _all;
  String _q = '';
  late int _tab = widget.initialTab;

  static const _tabs = [RepairStatus.pending, RepairStatus.ready, 'closed', 'all'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await RepairRepository.instance.all();
    if (mounted) setState(() => _all = l);
  }

  Future<void> _open(Widget w) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    _load();
  }

  bool _keep(RepairJob j) => switch (_tabs[_tab]) {
        RepairStatus.pending => j.status == RepairStatus.pending,
        RepairStatus.ready => j.status == RepairStatus.ready,
        'closed' => j.isClosed,
        _ => true,
      };

  String _tabLabel(int i, List<RepairJob> all) {
    int n(bool Function(RepairJob) f) => all.where(f).length;
    return switch (i) {
      0 => '${Loc.t('Pending', 'زیرِ مرمت')} (${n((j) => j.status == RepairStatus.pending)})',
      1 => '${Loc.t('Ready', 'تیار')} (${n((j) => j.status == RepairStatus.ready)})',
      2 => Loc.t('Delivered', 'دے دیے'),
      _ => Loc.t('All', 'سب'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _all;
    final shown = all == null ? const <RepairJob>[] : all.where((j) => _keep(j) && j.matches(_q)).toList();
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(Loc.t('Repairing', 'ریپیئرنگ')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(const RepairFormScreen()),
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: Text(Loc.t('New Job', 'نیا جاب')),
      ),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: Loc.t('Job no, name, mobile no, IMEI, device…', 'جاب نمبر، نام، موبائل نمبر، IMEI…'),
                        prefixIcon: const Icon(Icons.search),
                        isDense: true,
                        filled: true,
                        fillColor: p.fieldFill,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onChanged: (v) => setState(() => _q = v),
                    ),
                  ),
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      children: [
                        for (var i = 0; i < _tabs.length; i++)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              label: Text(_tabLabel(i, all)),
                              selected: _tab == i,
                              onSelected: (_) => setState(() => _tab = i),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _summary(p, all),
                  Expanded(
                    child: shown.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Text(
                                all.isEmpty
                                    ? Loc.t('No repair jobs yet.\nTap "New Job" when a customer leaves a phone.',
                                        'ابھی کوئی جاب نہیں۔\nکسٹمر فون چھوڑے تو "نیا جاب" دبائیں۔')
                                    : Loc.t('Nothing here.', 'یہاں کچھ نہیں۔'),
                                textAlign: TextAlign.center,
                                style: TextStyle(color: p.textMuted),
                              ),
                            ),
                          )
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

  Widget _summary(AppPalette p, List<RepairJob> all) {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
    final month = all.where((j) => j.isClosed && j.deliveredAt >= start);
    final income = month.fold(0.0, (a, j) => a + j.finalCharge);
    final profit = month.fold(0.0, (a, j) => a + j.profit);
    final due = all.where((j) => j.isClosed && j.balance > 0.5).fold(0.0, (a, j) => a + j.balance);
    Widget box(String label, String value, Color c) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: c)),
              ),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Row(children: [
        box(Loc.t('This month charges', 'اس ماہ چارجز'), fmtRs(income), p.teal),
        const SizedBox(width: 8),
        if (Session.isAdminOrManager) ...[
          box(Loc.t('This month profit', 'اس ماہ منافع'), fmtRs(profit), p.navyInk),
          const SizedBox(width: 8),
        ],
        box(Loc.t('To collect', 'وصولی باقی'), fmtRs(due), due > 0 ? p.red : p.textMuted),
      ]),
    );
  }

  Widget _card(AppPalette p, RepairJob j) {
    final (bg, fg) = switch (j.status) {
      RepairStatus.ready => (p.flatTealBg, p.flatTealFg),
      RepairStatus.delivered => (p.fieldFill, p.textMuted),
      RepairStatus.returned => (p.flatCoralBg, p.flatCoralFg),
      _ => (p.flatAmberBg, p.flatAmberFg),
    };
    return Card(
      color: p.cardWhite,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: j.overdue ? p.red : p.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(RepairDetailScreen(id: j.id)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 58,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
              child: Column(children: [
                Icon(Icons.build_outlined, size: 18, color: fg),
                const SizedBox(height: 2),
                Text(j.jobLabel, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: fg)),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${j.customerName} — ${j.device}',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: p.textDark)),
                if (j.problem.isNotEmpty)
                  Text(j.problem, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.textMuted)),
                const SizedBox(height: 4),
                Text(
                  [
                    _d(j.createdAt),
                    if (j.technician.isNotEmpty) j.technician,
                    if (j.promisedAt > 0 && j.isOpen) '${Loc.t('due', 'وعدہ')} ${_d(j.promisedAt)}',
                  ].join('  •  '),
                  style: TextStyle(fontSize: 12, color: j.overdue ? p.red : p.textMuted, fontWeight: j.overdue ? FontWeight.w800 : null),
                ),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(fmtRs(j.charge), style: TextStyle(fontWeight: FontWeight.w900, color: p.navyInk)),
              const SizedBox(height: 4),
              Text(Loc.t(RepairStatus.english(j.status), RepairStatus.urdu(j.status)),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: fg)),
              if (j.isClosed && j.balance > 0.5)
                Text('${Loc.t('due', 'باقی')} ${fmtRs(j.balance)}', style: TextStyle(fontSize: 12, color: p.red, fontWeight: FontWeight.w700)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Ek job: tafseel + kaam (Ready, Deliver, bina theek kiye wapas, baaqi wusooli, slip, WhatsApp, cancel).
class RepairDetailScreen extends StatefulWidget {
  const RepairDetailScreen({super.key, required this.id});
  final String id;

  @override
  State<RepairDetailScreen> createState() => _RepairDetailScreenState();
}

class _RepairDetailScreenState extends State<RepairDetailScreen> {
  RepairJob? _j;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final j = await RepairRepository.instance.byId(widget.id);
    if (mounted) setState(() => _j = j);
  }

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(Future<RepairJob?> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await f();
      if (r != null && mounted) setState(() => _j = r);
    } catch (e) {
      if (mounted) _snack('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<List<double>?> _amounts(String title, List<(String, double)> fields) async {
    final ctrls = [for (final f in fields) TextEditingController(text: f.$2 == 0 ? '' : fmtQty(f.$2))];
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < fields.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: TextField(
                  controller: ctrls[i],
                  autofocus: i == 0,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: fields[i].$1, border: const OutlineInputBorder(), isDense: true),
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(Loc.t('OK', 'ٹھیک'))),
        ],
      ),
    );
    final vals = [for (final c in ctrls) double.tryParse(c.text.trim()) ?? 0.0];
    for (final c in ctrls) {
      c.dispose();
    }
    return ok == true ? vals : null;
  }

  Future<void> _deliver(RepairJob j) async {
    final due = (j.estimate - j.advance).clamp(0, double.infinity).toDouble();
    final v = await _amounts(Loc.t('Deliver to customer', 'کسٹمر کو دیں'), [
      (Loc.t('Total charges', 'کل چارجز'), j.estimate),
      (Loc.t('Parts cost (shop expense)', 'پارٹس کا خرچ (دکان)'), j.partsCost),
      (Loc.t('Received now (advance ${fmtRs(j.advance)} already)', 'ابھی وصول (ایڈوانس ${fmtRs(j.advance)} پہلے)'), due),
    ]);
    if (v == null) return;
    await _run(() => RepairRepository.instance.deliver(j, finalCharge: v[0], partsCost: v[1], paidNow: v[2]));
    final r = _j;
    if (r != null && r.isClosed && mounted) await printRepairSlip(context, r);
  }

  Future<void> _returnUnfixed(RepairJob j) async {
    final v = await _amounts(Loc.t('Return without repair', 'بغیر مرمت واپس'), [
      (Loc.t('Checking fee (0 = none)', 'چیکنگ فیس (0 = نہیں)'), 0.0),
    ]);
    if (v == null) return;
    await _run(() => RepairRepository.instance.returnUnfixed(j, checkingFee: v[0]));
  }

  Future<void> _receive(RepairJob j) async {
    final v = await _amounts(Loc.t('Receive balance', 'باقی وصول'), [(Loc.t('Amount', 'رقم'), j.balance)]);
    if (v == null) return;
    await _run(() => RepairRepository.instance.receive(j, v[0]));
  }

  Future<void> _cancel(RepairJob j) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(Loc.t('Cancel job ${j.jobLabel}?', 'جاب ${j.jobLabel} منسوخ؟')),
        content: Text(j.received > 0
            ? Loc.t('${fmtRs(j.received)} will be recorded as refunded (cash out).', '${fmtRs(j.received)} واپس (کیش آؤٹ) لکھا جائے گا۔')
            : Loc.t('The job will be hidden from the list.', 'جاب لسٹ سے ہٹ جائے گا۔')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(Loc.t('No', 'نہیں'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(Loc.t('Cancel job', 'منسوخ کریں'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await RepairRepository.instance.cancel(j);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _whatsappReady(RepairJob j) async {
    final digits = j.customerPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 10) return _snack(Loc.t('No valid mobile number', 'درست موبائل نمبر نہیں'));
    final intl = digits.startsWith('0') ? '92${digits.substring(1)}' : digits;
    final shop = (await UserRepository.instance.getSetting('shop_name')) ?? '';
    final msg = 'Assalam o Alaikum ${j.customerName}, aap ka ${j.device} (Job ${j.jobLabel}) tayyar hai. '
        'Charges: ${fmtRs(j.charge)}${j.advance > 0 ? ', advance: ${fmtRs(j.advance)}' : ''}. '
        'Meharbani kar ke le jayen.${shop.isEmpty ? '' : ' — $shop'}';
    final uri = Uri.parse('https://wa.me/$intl?text=${Uri.encodeComponent(msg)}');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) _snack(Loc.t('WhatsApp did not open', 'واٹس ایپ نہیں کھلا'));
  }

  Widget _row(AppPalette p, String label, String value, {bool bold = false, Color? color}) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 130, child: Text(label, style: TextStyle(color: p.textMuted))),
        Expanded(
            child: Text(value,
                style: TextStyle(color: color ?? p.textDark, fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final j = _j;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(j?.jobLabel ?? Loc.t('Repair', 'ریپیئر')),
        actions: [
          if (j != null) ...[
            IconButton(
              tooltip: Loc.t('Slip', 'سلپ'),
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: () => printRepairSlip(context, j),
            ),
            if (j.isOpen)
              IconButton(
                tooltip: Loc.t('Edit', 'تبدیل'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RepairFormScreen(job: j)));
                  _load();
                },
              ),
          ],
        ],
      ),
      body: j == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(18), border: Border.all(color: p.border)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(
                          child: Text('${j.customerName} — ${j.device}',
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: p.textDark)),
                        ),
                        Text(Loc.t(RepairStatus.english(j.status), RepairStatus.urdu(j.status)),
                            style: TextStyle(fontWeight: FontWeight.w800, color: p.teal)),
                      ]),
                      const Divider(height: 22),
                      _row(p, Loc.t('Mobile no', 'موبائل نمبر'), j.customerPhone),
                      _row(p, 'IMEI', j.imei),
                      _row(p, Loc.t('Problem', 'خرابی'), j.problem),
                      _row(p, Loc.t('Left with phone', 'ساتھ چھوڑا'), j.accessories),
                      _row(p, Loc.t('Technician', 'ٹیکنیشن'), j.technician),
                      _row(p, Loc.t('Received on', 'آیا'), _d(j.createdAt)),
                      _row(p, Loc.t('Promised', 'وعدہ'), _d(j.promisedAt), color: j.overdue ? p.red : null),
                      _row(p, Loc.t('Ready on', 'تیار ہوا'), _d(j.readyAt)),
                      _row(p, Loc.t('Delivered on', 'دیا'), _d(j.deliveredAt)),
                      _row(p, Loc.t('Notes', 'نوٹ'), j.notes),
                      _row(p, Loc.t('Booked by', 'بک کیا'), j.staff),
                      const Divider(height: 22),
                      _row(p, j.isClosed ? Loc.t('Charges', 'چارجز') : Loc.t('Estimate', 'اندازہ'), fmtRs(j.charge), bold: true),
                      _row(p, Loc.t('Advance', 'ایڈوانس'), j.advance > 0 ? fmtRs(j.advance) : ''),
                      _row(p, Loc.t('Paid at delivery', 'واپسی پر ملا'), j.paidOnDelivery > 0 ? fmtRs(j.paidOnDelivery) : ''),
                      _row(p, j.balance < 0 ? Loc.t('Refund due', 'واپس دینا') : Loc.t('Balance', 'باقی'), fmtRs(j.balance.abs()),
                          bold: true, color: j.balance.abs() > 0.5 ? p.red : p.flatTealFg),
                      if (j.isClosed && Session.isAdminOrManager) ...[
                        _row(p, Loc.t('Parts cost', 'پارٹس خرچ'), fmtRs(j.partsCost)),
                        _row(p, Loc.t('Profit', 'منافع'), fmtRs(j.profit), bold: true),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 16),
                  if (_busy) const LinearProgressIndicator(),
                  if (j.status == RepairStatus.pending)
                    _btn(p, Icons.check_circle_outline, Loc.t('Mark ready', 'تیار ہو گیا'),
                        () => _run(() => RepairRepository.instance.markReady(j)), filled: true),
                  if (j.status == RepairStatus.ready) ...[
                    _btn(p, Icons.chat_outlined, Loc.t('Tell customer on WhatsApp', 'کسٹمر کو واٹس ایپ'), () => _whatsappReady(j)),
                    _btn(p, Icons.undo, Loc.t('Back to pending', 'واپس زیرِ مرمت'),
                        () => _run(() => RepairRepository.instance.reopen(j))),
                  ],
                  if (j.isOpen) ...[
                    _btn(p, Icons.handshake_outlined, Loc.t('Deliver to customer', 'کسٹمر کو دیں'), () => _deliver(j), filled: true),
                    _btn(p, Icons.block, Loc.t('Return without repair', 'بغیر مرمت واپس'), () => _returnUnfixed(j)),
                  ],
                  if (j.isClosed && j.balance > 0.5)
                    _btn(p, Icons.payments_outlined, Loc.t('Receive balance', 'باقی وصول کریں'), () => _receive(j), filled: true),
                  if (j.status != RepairStatus.delivered && Session.isAdminOrManager)
                    _btn(p, Icons.delete_outline, Loc.t('Cancel job', 'جاب منسوخ'), () => _cancel(j), danger: true),
                ]),
              ),
            ),
    );
  }

  Widget _btn(AppPalette p, IconData icon, String label, VoidCallback onTap, {bool filled = false, bool danger = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: filled
            ? FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: p.navy, minimumSize: const Size.fromHeight(48)),
                onPressed: _busy ? null : onTap,
                icon: Icon(icon),
                label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
              )
            : OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  foregroundColor: danger ? p.red : p.navyInk,
                  side: BorderSide(color: danger ? p.red : p.border),
                ),
                onPressed: _busy ? null : onTap,
                icon: Icon(icon),
                label: Text(label),
              ),
      );
}
