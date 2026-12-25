import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../db/party_repository.dart' show partyIsGive;
import '../db/party_transaction_repository.dart';
import '../services/session.dart';
import '../services/whatsapp_sender.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart';
import '../widgets/ag_ui.dart';
import '../widgets/slip_share.dart';

/// Khate ki ek line. [bill] baqaya barhata hai, [paid] ghatata hai; [balance] us line ke baad ka baqaya.
class PartyLedgerRow {
  final int time;
  final bool isPayment;
  final String ref, note;
  final double bill, paid, balance;
  const PartyLedgerRow(this.time, {required this.isPayment, this.ref = '', this.note = '', this.bill = 0, this.paid = 0, this.balance = 0});
}

/// Ek muddat ka khata: pichla baqaya + lines = aakhri baqaya.
class PartyLedgerView {
  final double previous, bill, paid, closing;
  final List<PartyLedgerRow> rows;
  const PartyLedgerView(this.previous, this.rows, this.bill, this.paid, this.closing);
}

/// Poora khata, purani line pehle. Hisaab [computePartyTxStats] wala hi: wapas shuda bill shamil nahi, aur jo
/// payment kisi maujood bill ke `paid` mein hai wo dobara nahi ginti. "Stuck" raqam alag hai (yahan shamil nahi).
List<PartyLedgerRow> buildPartyLedger(PartyTxData d) {
  final own = {for (final s in d.sales) s.invoice, for (final b in d.purchases) b.billNo};
  final l = <PartyLedgerRow>[
    for (final s in d.sales)
      if (s.status != 'returned') PartyLedgerRow(s.createdAt, isPayment: false, ref: s.invoice, bill: s.total, paid: s.paid),
    for (final b in d.purchases)
      if (b.status != 'returned') PartyLedgerRow(b.createdAt, isPayment: false, ref: b.billNo, bill: b.total, paid: b.paid),
    for (final x in d.payments)
      if (!own.contains(x.reference) && !own.contains(x.billReference))
        PartyLedgerRow(x.createdAt, isPayment: true, ref: x.method, note: x.note, paid: x.amount),
  ];
  // Barabar waqt par bill pehle; List.sort stable nahi, is liye index bhi.
  final order = l.indexed.toList()
    ..sort((a, b) => a.$2.time != b.$2.time ? a.$2.time.compareTo(b.$2.time) : a.$1.compareTo(b.$1));
  var bal = d.opening;
  return [
    for (final (_, r) in order)
      PartyLedgerRow(r.time, isPayment: r.isPayment, ref: r.ref, note: r.note, bill: r.bill, paid: r.paid, balance: bal += r.bill - r.paid),
  ];
}

/// [from] shamil, [to] shamil nahi (null = koi hadd nahi).
PartyLedgerView partyLedgerRange(double opening, List<PartyLedgerRow> all, {DateTime? from, DateTime? to}) {
  final a = from?.millisecondsSinceEpoch, b = to?.millisecondsSinceEpoch;
  var previous = opening, bill = 0.0, paid = 0.0;
  final rows = <PartyLedgerRow>[];
  for (final r in all) {
    if (a != null && r.time < a) {
      previous = r.balance;
    } else if (b == null || r.time < b) {
      rows.add(r);
      bill += r.bill;
      paid += r.paid;
    }
  }
  return PartyLedgerView(previous, rows, bill, paid, previous + bill - paid);
}

/// Party ka khata (ledger): tareekh, bill, wusooli aur har line ke baad ka baqaya. Muddat chunein, PDF bhejein.
class PartyLedgerScreen extends StatefulWidget {
  const PartyLedgerScreen({super.key, required this.partyId, required this.partyName, required this.isCustomer});
  final int partyId;
  final String partyName;
  final bool isCustomer;

  @override
  State<PartyLedgerScreen> createState() => _PartyLedgerScreenState();
}

class _PartyLedgerScreenState extends State<PartyLedgerScreen> {
  PartyTxData? _data;
  List<PartyLedgerRow> _all = const [];
  Object? _error;
  String _period = 'all';
  DateTimeRange? _custom;

  static final _num = NumberFormat('#,##0');
  static final _day = DateFormat('dd MMM yy');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!widget.isCustomer && !Session.isAdminOrManager) {
      setState(() => _error = Loc.t('Only Admin/Manager can see this', 'یہ صرف ایڈمن / منیجر دیکھ سکتا ہے'));
      return;
    }
    try {
      final d = await PartyTransactionRepository.instance.load(isCustomer: widget.isCustomer, partyId: widget.partyId);
      if (!mounted) return;
      setState(() {
        _data = d;
        _all = buildPartyLedger(d);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  (DateTime?, DateTime?) get _range {
    final n = DateTime.now();
    return switch (_period) {
      'month' => (DateTime(n.year, n.month), null),
      'last' => (DateTime(n.year, n.month - 1), DateTime(n.year, n.month)),
      'custom' when _custom != null => (_custom!.start, DateTime(_custom!.end.year, _custom!.end.month, _custom!.end.day + 1)),
      _ => (null, null),
    };
  }

  Future<void> _choose(String v) async {
    if (v == 'custom') {
      final n = DateTime.now();
      final r = await showDateRangePicker(
          context: context, firstDate: DateTime(2015), lastDate: DateTime(n.year, n.month, n.day), initialDateRange: _custom);
      if (r == null || !mounted) return;
      _custom = r;
    }
    setState(() => _period = v);
  }

  String get _customLabel => _custom == null || _period != 'custom'
      ? Loc.t('Choose dates', 'تاریخ چنیں')
      : '${_day.format(_custom!.start)} - ${_day.format(_custom!.end)}';

  String _n(double v) => v.abs() < 0.5 ? '-' : _num.format(v.round());

  /// Dena / lena lafz mein, taake minus ka matlab sochna na pare.
  String _side(double v) => v.abs() < 0.5
      ? Loc.t('Clear', 'حساب برابر')
      : partyIsGive(isCustomer: widget.isCustomer, closing: v)
          ? Loc.t("You'll give", 'آپ نے دینے ہیں')
          : Loc.t("You'll get", 'آپ نے لینے ہیں');

  Color _sideColor(AppPalette p, double v) =>
      v.abs() < 0.5 ? p.textDark : (partyIsGive(isCustomer: widget.isCustomer, closing: v) ? p.red : p.flatTealFg);

  Future<void> _share(PartyLedgerView v) async {
    final shop = await loadShopHeader();
    if (!mounted) return;
    final stuck = _data!.stuck, total = v.closing + stuck, whole = _range.$2 == null;
    String d(int ms) => slipDate(DateTime.fromMillisecondsSinceEpoch(ms));
    final (a, b) = _range;
    final side = total.abs() < 0.5 ? '' : (partyIsGive(isCustomer: widget.isCustomer, closing: total) ? ' (to give)' : ' (to get)');
    await shareSlip(
      context,
      SlipPdfData(
        title: 'LEDGER',
        shopName: shop.name,
        shopPhone: shop.phone,
        partyName: widget.partyName,
        meta: [
          if (_data!.phone.trim().isNotEmpty) SlipKv('Phone', _data!.phone),
          SlipKv('Period', a == null ? 'All' : '${slipDate(a)} - ${slipDate(b == null ? DateTime.now() : b.subtract(const Duration(hours: 1)))}'),
        ],
        blocks: [
          SlipBlock(
            headers: ['Date', 'Detail', 'Bill', widget.isCustomer ? 'Received' : 'Paid', 'Balance'],
            weights: const [2, 2.6, 1.8, 1.8, 2],
            rightFrom: 2,
            rows: [
              ['', 'Previous balance', '', '', _num.format(v.previous.round())],
              for (final r in v.rows)
                [d(r.time), r.isPayment ? 'Payment ${r.ref}' : (widget.isCustomer ? 'Sale' : 'Purchase'), _n(r.bill), _n(r.paid), _num.format(r.balance.round())],
            ],
          ),
          SlipBlock(lines: [
            SlipKv('Total bills', slipMoney(v.bill)),
            SlipKv(widget.isCustomer ? 'Total received' : 'Total paid', slipMoney(v.paid)),
            if (whole && stuck.abs() >= 0.5) SlipKv('Old stuck balance', slipMoney(stuck)),
            SlipKv('Balance${whole ? side : ''}', slipMoney(whole ? total : v.closing), bold: true),
          ]),
        ],
      ),
      fileName: slipCustomerFileName(widget.partyName, 'Ledger', DateTime.now()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final d = _data;
    final (from, to) = _range;
    final v = d == null ? null : partyLedgerRange(d.opening, _all, from: from, to: to);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Ledger', 'کھاتہ'), actions: [
        if (v != null) IconButton(tooltip: Loc.t('Send PDF', 'پی ڈی ایف بھیجیں'), icon: const Icon(Icons.share_outlined), onPressed: () => _share(v)),
      ]),
      bottomNavigationBar: v == null ? null : _footer(p, v, to == null ? d!.stuck : 0),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('$_error', textAlign: TextAlign.center)))
          : v == null
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(widget.partyName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.textDark)),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: [
                          for (final (k, label) in [
                            ('all', Loc.t('All', 'سب')),
                            ('month', Loc.t('This month', 'یہ مہینہ')),
                            ('last', Loc.t('Last month', 'پچھلا مہینہ')),
                            ('custom', _customLabel),
                          ])
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: ChoiceChip(label: Text(label), selected: _period == k, onSelected: (_) => _choose(k)),
                            ),
                        ]),
                      ),
                    ]),
                  ),
                  _line(p, [
                    Loc.t('Date', 'تاریخ'),
                    Loc.t('Bill', 'بل'),
                    widget.isCustomer ? Loc.t('Received', 'وصول') : Loc.t('Paid', 'ادا'),
                    Loc.t('Balance', 'بقایا'),
                  ], head: true),
                  Expanded(
                    child: ListView(children: [
                      _line(p, [Loc.t('Previous balance', 'پچھلا بقایا'), '', '', _num.format(v.previous.round())]),
                      if (v.rows.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(28),
                          child: Text(Loc.t('No entry in this period', 'اس مدت میں کوئی اندراج نہیں'), textAlign: TextAlign.center, style: TextStyle(color: p.textMuted)),
                        ),
                      for (final r in v.rows)
                        _line(p, [_day.format(DateTime.fromMillisecondsSinceEpoch(r.time)), _n(r.bill), _n(r.paid), _num.format(r.balance.round())],
                            sub: _detail(r)),
                      const SizedBox(height: 16),
                    ]),
                  ),
                ]),
    );
  }

  String _detail(PartyLedgerRow r) => r.isPayment
      ? [
          widget.isCustomer ? Loc.t('Payment received', 'رقم وصول') : Loc.t('Payment made', 'رقم ادا'),
          if (r.ref.isNotEmpty) r.ref,
          if (r.note.isNotEmpty) r.note,
        ].join(' • ')
      : widget.isCustomer
          ? Loc.t('Sale', 'سیل')
          : Loc.t('Purchase', 'خریداری');

  Widget _line(AppPalette p, List<String> c, {String sub = '', bool head = false}) {
    Widget money(String t, Color color, {FontWeight w = FontWeight.w600}) => Expanded(
          flex: 3,
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(t, maxLines: 1, style: TextStyle(fontSize: head ? 12.5 : 14.5, fontWeight: head ? FontWeight.w800 : w, color: head ? p.textMuted : color)),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: head ? p.fieldFill : p.cardWhite, border: Border(bottom: BorderSide(color: p.border))),
      child: Row(children: [
        Expanded(
          flex: 4,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c[0], style: TextStyle(fontSize: head ? 12.5 : 13.5, fontWeight: head ? FontWeight.w800 : FontWeight.w600, color: head ? p.textMuted : p.textDark)),
            if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.textMuted)),
          ]),
        ),
        const SizedBox(width: 6),
        money(c[1], p.textDark),
        const SizedBox(width: 8),
        money(c[2], p.flatTealFg),
        const SizedBox(width: 8),
        money(c[3], p.textDark, w: FontWeight.w800),
      ]),
    );
  }

  Widget _footer(AppPalette p, PartyLedgerView v, double stuck) {
    final total = v.closing + stuck;
    Widget kv(String k, double x, {Color? color, bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(k, style: TextStyle(fontSize: big ? 15.5 : 13.5, fontWeight: big ? FontWeight.w800 : FontWeight.w500, color: big ? p.textDark : p.textMuted))),
            Text('Rs ${_num.format(x.abs().round())}',
                textDirection: TextDirection.ltr, style: TextStyle(fontSize: big ? 18 : 14, fontWeight: big ? FontWeight.w900 : FontWeight.w700, color: color ?? p.textDark)),
          ]),
        );
    return Material(
      color: p.cardWhite,
      elevation: 8,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            kv(Loc.t('Total bills', 'کل بل'), v.bill),
            kv(widget.isCustomer ? Loc.t('Total received', 'کل وصول') : Loc.t('Total paid', 'کل ادا'), v.paid, color: p.flatTealFg),
            if (stuck.abs() >= 0.5) kv(Loc.t('Old stuck balance', 'پرانی پھنسی رقم'), stuck),
            kv(_side(total), total, color: _sideColor(p, total), big: true),
          ]),
        ),
      ),
    );
  }
}
