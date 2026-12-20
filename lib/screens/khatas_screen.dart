import 'package:flutter/material.dart';

import '../db/customer_repository.dart';
import '../db/ag_records_repository.dart';
import '../models/ag_records.dart';
import '../models/agri.dart' show fmtQty;
import '../services/session.dart';
import '../services/whatsapp_sender.dart' show loadShopHeader;
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart';
import '../widgets/ag_dialogs.dart';
import '../widgets/ag_ui.dart';
import '../widgets/slip_share.dart';
import 'sale_screen.dart';

/// Kisan ke fasal khate: har fasal ka maal, wasooli aur baqaya alag.
class KhatasScreen extends StatefulWidget {
  const KhatasScreen({super.key});

  @override
  State<KhatasScreen> createState() => _KhatasScreenState();
}

class _KhatasScreenState extends State<KhatasScreen> {
  List<AgKhataSummary>? _all;
  String _q = '';
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await AgRecordsRepository.instance.khataSummaries();
    if (mounted) setState(() => _all = l);
  }

  Future<void> _add() async {
    final names = [for (final c in await CustomerRepository.instance.listAll()) c.name];
    if (!mounted) return;
    if (names.isEmpty) {
      return agToast(context, Loc.t('Add the farmer in Customers first', 'پہلے کسان کو گاہکوں میں شامل کریں'));
    }
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _CustomerPicker(names),
    );
    if (picked == null || !mounted) return;
    if (await showKhataDialog(context, customer: picked) != null) _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final t = _q.trim().toLowerCase();
    final list = [
      for (final s in _all ?? const <AgKhataSummary>[])
        if (s.khata.closed == _closed &&
            (t.isEmpty || '${s.khata.name} ${s.customer} ${s.khata.address} ${s.khata.crop}'.toLowerCase().contains(t)))
          s,
    ]..sort((a, b) => b.due.compareTo(a.due));
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Fasal Khata', 'فصل کھاتہ')),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: _add, icon: const Icon(Icons.add), label: Text(Loc.t('New Khata', 'نیا کھاتہ'))),
      body: _all == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: TextField(
                      decoration: agDec(Loc.t('Farmer, crop or village', 'کسان، فصل یا گاؤں'), icon: Icons.search),
                      onChanged: (v) => setState(() => _q = v),
                    ),
                  ),
                  AgChips<bool>(
                    options: [(false, Loc.t('Running', 'چل رہے ہیں')), (true, Loc.t('Settled', 'حساب ختم'))],
                    selected: _closed,
                    onTap: (v) => setState(() => _closed = v),
                  ),
                  if (list.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: AgFigures([
                        (Loc.t('Khatas', 'کھاتے'), '${list.length}', null),
                        (Loc.t('Goods given', 'کل مال'), slipMoney(list.fold(0.0, (a, s) => a + s.total)), null),
                        (Loc.t('Balance', 'بقایا'), slipMoney(list.fold(0.0, (a, s) => a + s.due)), p.red),
                      ]),
                    ),
                  Expanded(
                    child: list.isEmpty
                        ? AgEmpty(
                            Loc.t('No fasal khata here.\nMake one for a farmer (Gandum, Kapas…), then his udhaar for each crop stays separate.',
                                'یہاں کوئی فصل کھاتہ نہیں۔\nکسان کا کھاتہ بنائیں (گندم، کپاس…)، پھر ہر فصل کا ادھار الگ رہے گا۔'),
                            icon: Icons.grass)
                        : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 96), children: [
                            for (final s in list)
                              AgCard(
                                onTap: () async {
                                  await Navigator.of(context)
                                      .push(MaterialPageRoute(builder: (_) => KhataDetailScreen(khataId: s.khata.id)));
                                  _load();
                                },
                                child: Row(children: [
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(s.khata.name,
                                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.textDark)),
                                      const SizedBox(height: 2),
                                      Text(
                                          [
                                            s.customer,
                                            if (s.khata.acres > 0) Loc.t('${fmtQty(s.khata.acres)} acre', '${fmtQty(s.khata.acres)} ایکڑ'),
                                            Loc.t('${s.bills.length} bills', '${s.bills.length} بل'),
                                          ].join('  •  '),
                                          style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                                      if (s.due > 0.5 && s.khata.dueAt > 0) _dueText(p, s),
                                    ]),
                                  ),
                                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                    Text(slipMoney(s.due),
                                        style: TextStyle(
                                            fontSize: 16, fontWeight: FontWeight.w900, color: s.due > 0 ? p.red : p.teal)),
                                    Text(Loc.t('of ${slipMoney(s.total)}', '${slipMoney(s.total)} میں سے'),
                                        style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                                  ]),
                                ]),
                              ),
                          ]),
                  ),
                ]),
              ),
            ),
    );
  }
}

Widget _dueText(AppPalette p, AgKhataSummary s) {
  final late = s.overdue(DateTime.now());
  final d = slipDate(DateTime.fromMillisecondsSinceEpoch(s.khata.dueAt));
  return Text(late ? Loc.t('was due $d', '$d تک دینے تھے') : Loc.t('due on $d', '$d کو دینے ہیں'),
      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: late ? p.red : p.amber));
}

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker(this.names);
  final List<String> names;

  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final l = widget.names.where((n) => n.toLowerCase().contains(_q.trim().toLowerCase())).toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.6,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                autofocus: true,
                decoration: agDec(Loc.t('Which farmer?', 'کون سا کسان؟'), icon: Icons.search),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: ListView(children: [
                for (final n in l) ListTile(title: Text(n), onTap: () => Navigator.pop(context, n)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Ek khata ka poora hisaab: bills, wasooli, PDF statement.
class KhataDetailScreen extends StatefulWidget {
  const KhataDetailScreen({super.key, required this.khataId});
  final String khataId;

  @override
  State<KhataDetailScreen> createState() => _KhataDetailScreenState();
}

class _KhataDetailScreenState extends State<KhataDetailScreen> {
  AgKhataSummary? _s;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = (await AgRecordsRepository.instance.khataSummaries()).where((x) => x.khata.id == widget.khataId).firstOrNull;
    if (mounted) {
      setState(() {
        _s = s;
        _loading = false;
      });
    }
  }

  Future<void> _receive(AgKhataSummary s) async {
    final ok = await showMoneyDialog(
      context,
      title: Loc.t('Receive — ${s.khata.name}', 'وصولی — ${s.khata.name}'),
      message: Loc.t('Oldest bills of this khata are cleared first. Anything extra goes to ${s.customer}\'s khata as advance.',
          'اس فصل کھاتہ کے پرانے بل پہلے ادا ہوں گے۔ زیادہ رقم ${s.customer} کے کھاتے میں ایڈوانس بن جائے گی۔'),
      suggested: s.due,
      save: (a, m, n) => AgRecordsRepository.instance.receiveForKhata(s, a, method: m, note: n),
    );
    if (!ok || !mounted) return;
    agToast(context, Loc.t('Payment saved', 'ادائیگی محفوظ'));
    _load();
  }

  Future<void> _share(BuildContext ctx, AgKhataSummary s) async {
    final shop = await loadShopHeader();
    if (!ctx.mounted) return;
    await shareSlip(
      ctx,
      SlipPdfData(
        title: 'FASAL KHATA',
        shopName: shop.name,
        shopPhone: shop.phone,
        partyName: s.customer,
        meta: [
          SlipKv('Khata', s.khata.name, bold: true),
          if (s.khata.address.isNotEmpty) SlipKv('Address', s.khata.address),
          if (s.khata.acres > 0) SlipKv('Land', '${fmtQty(s.khata.acres)} acre'),
          if (s.khata.dueAt > 0) SlipKv('Payment date', slipDate(DateTime.fromMillisecondsSinceEpoch(s.khata.dueAt))),
          SlipKv('Date', slipDate(DateTime.now())),
        ],
        blocks: [
          SlipBlock(
            headers: const ['Date', 'Bill', 'Total', 'Paid', 'Due'],
            weights: const [1.3, 1.9, 1.3, 1.3, 1.3],
            rightFrom: 2,
            rows: [
              for (final b in s.bills.reversed)
                [slipDate(DateTime.fromMillisecondsSinceEpoch(b.createdAt)), b.invoice, slipMoney(b.total), slipMoney(b.paid),
                  slipMoney(b.due)],
            ],
            lines: [
              SlipKv('Total goods', slipMoney(s.total)),
              if (s.perAcre > 0) SlipKv('Per acre', slipMoney(s.perAcre)),
              SlipKv('Received', slipMoney(s.paid)),
              SlipKv('Balance', slipMoney(s.due), bold: true),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _menu(String v, AgKhataSummary s) async {
    final r = AgRecordsRepository.instance;
    try {
      if (v == 'edit') await showKhataDialog(context, customer: s.customer, edit: s.khata);
      if (v == 'close') await r.saveKhata(s.khata.copyWith(closed: !s.khata.closed));
      if (v == 'delete') {
        await r.deleteKhata(s.khata);
        if (mounted) return Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) agToast(context, agError(e));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final s = _s;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(s?.khata.name ?? '', actions: [
        if (s != null) ...[
          Builder(
              builder: (ctx) => IconButton(
                  tooltip: Loc.t('Send statement', 'حساب بھیجیں'),
                  icon: const Icon(Icons.share_outlined),
                  onPressed: () => _share(ctx, s))),
          PopupMenuButton<String>(
            onSelected: (v) => _menu(v, s),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text(Loc.t('Edit', 'ترمیم'))),
              PopupMenuItem(
                  value: 'close',
                  child: Text(s.khata.closed ? Loc.t('Open again', 'دوبارہ کھولیں') : Loc.t('Settled', 'حساب ختم'))),
              if (s.bills.isEmpty) PopupMenuItem(value: 'delete', child: Text(Loc.t('Delete', 'حذف'))),
            ],
          ),
        ],
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : s == null
              ? AgEmpty(Loc.t('Khata not found', 'کھاتہ نہیں ملا'))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: ListView(padding: const EdgeInsets.all(14), children: [
                      Text([s.customer, if (s.khata.address.isNotEmpty) s.khata.address].join('  •  '),
                          style: TextStyle(color: p.textMuted)),
                      const SizedBox(height: 10),
                      AgFigures([
                        (Loc.t('Goods', 'مال'), slipMoney(s.total), null),
                        (Loc.t('Received', 'وصول'), slipMoney(s.paid), null),
                        (Loc.t('Balance', 'بقایا'), slipMoney(s.due), s.due > 0 ? p.red : p.teal),
                      ]),
                      if (s.khata.acres > 0 || s.khata.dueAt > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Row(children: [
                            if (s.khata.acres > 0)
                              Expanded(
                                  child: Text(
                                      Loc.t('${fmtQty(s.khata.acres)} acre  •  ${slipMoney(s.perAcre)} per acre',
                                          '${fmtQty(s.khata.acres)} ایکڑ  •  فی ایکڑ ${slipMoney(s.perAcre)}'),
                                      style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark))),
                            if (s.khata.dueAt > 0) _dueText(p, s),
                          ]),
                        ),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: s.khata.closed
                                ? null
                                : () async {
                                    await Navigator.of(context).push(MaterialPageRoute(
                                        builder: (_) => SaleScreen(initialCustomer: s.customer, initialKhata: s.khata)));
                                    _load();
                                  },
                            icon: const Icon(Icons.add_shopping_cart, size: 18),
                            label: Text(Loc.t('New sale', 'نئی سیل')),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: s.due > 0.009 ? () => _receive(s) : null,
                            icon: const Icon(Icons.south_west, size: 18),
                            label: Text(Loc.t('Receive', 'وصولی')),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 14),
                      if (s.bills.isEmpty) AgEmpty(Loc.t('No bills on this khata yet', 'ابھی اس کھاتے پر کوئی بل نہیں')),
                      for (final b in s.bills)
                        AgCard(
                          onTap: !Session.isAdmin
                              ? null
                              : () async {
                                  await Navigator.of(context)
                                      .push(MaterialPageRoute(builder: (_) => SaleScreen(editInvoice: b.invoice)));
                                  _load();
                                },
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(b.invoice, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                                Text(slipDate(DateTime.fromMillisecondsSinceEpoch(b.createdAt)),
                                    style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                              ]),
                            ),
                            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Text(slipMoney(b.total), style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
                              Text(b.due > 0 ? Loc.t('due ${slipMoney(b.due)}', 'باقی ${slipMoney(b.due)}') : Loc.t('paid', 'ادا'),
                                  style: TextStyle(fontSize: 12, color: b.due > 0 ? p.red : p.teal)),
                            ]),
                          ]),
                        ),
                      const SizedBox(height: 6),
                      Text(
                          Loc.t('Balance goes down with payments received here or on a bill. A general payment in the customer ledger does not choose a fasal khata.',
                              'بقایا ان ادائیگیوں سے کم ہوتا ہے جو یہاں یا کسی بل پر لی جائیں۔ گاہک کے عام کھاتے کی ادائیگی کسی فصل کھاتے پر نہیں لگتی۔'),
                          style: TextStyle(fontSize: 12, color: p.textMuted)),
                    ]),
                  ),
                ),
    );
  }
}
