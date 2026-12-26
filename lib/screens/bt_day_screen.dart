import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../db/agency_repository.dart';
import '../models/agency.dart';
import '../services/session.dart';
import '../services/whatsapp_sender.dart' show loadShopHeader;
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart';
import '../widgets/ag_ui.dart';
import '../widgets/bt_ui.dart';
import '../widgets/slip_share.dart';
import 'bt_collect_screen.dart';
import 'bt_double_screen.dart';
import 'bt_items_screen.dart';
import 'bt_loads_screen.dart';
import 'bt_orders_screen.dart';

/// Malik ke liye poore din ka kaam ek nazar mein: pehle seedhi baat, phir paisa, salesman, dukanein, maal, dhyan talab.
class BtDayScreen extends StatefulWidget {
  const BtDayScreen({super.key});

  @override
  State<BtDayScreen> createState() => _BtDayScreenState();
}

class _BtDayScreenState extends State<BtDayScreen> {
  DateTime _day = DateTime.now();
  bool _allShops = false;

  bool get _today => AgencyRepository.dayStart(_day) == AgencyRepository.dayStart();
  static String _packs(double v) => btNum((v * 10).round() / 10);

  void _move(DateTime d) => setState(() {
        _day = d;
        _allShops = false;
      });

  static String _nShops(int n) => '$n ${n == 1 ? 'shop' : 'shops'}';
  static String _nBills(int n) => '$n ${Loc.t(n == 1 ? 'bill' : 'bills', 'بل')}';

  /// Din ki kahani seedhe jumlon mein.
  static List<String> story(BtDayReport r) => [
        if (r.bills > 0)
          Loc.t(
              '${_packs(r.report.total.packs)} packs sold for ${slipMoney(r.sale)}${r.shopCount > 0 ? ' to ${_nShops(r.shopCount)}' : ''}${r.walkIn.bills > 0 ? (r.shopCount > 0 ? ' and cash customers' : ' to cash customers') : ''}.',
              '${_packs(r.report.total.packs)} پیک بکے، کل ${slipMoney(r.sale)}۔ ${r.shopCount} دکانیں${r.walkIn.bills > 0 ? ' اور نقد گاہک' : ''}۔')
        else
          Loc.t('No sale on this day.', 'اس دن کوئی سیل نہیں ہوئی۔'),
        if (r.bills > 0)
          Loc.t('${slipMoney(r.sale - r.credit)} was paid at sale, ${slipMoney(r.credit)} went on udhaar.',
              '${slipMoney(r.sale - r.credit)} سیل کے وقت ملے، ${slipMoney(r.credit)} ادھار گئے۔'),
        if (r.khataGot > 0.5) Loc.t('${slipMoney(r.khataGot)} was collected from khata.', 'کھاتے سے ${slipMoney(r.khataGot)} وصول ہوئے۔'),
        if (r.spent > 0.5) Loc.t('${slipMoney(r.spent)} was spent.', '${slipMoney(r.spent)} خرچہ ہوا۔'),
        if (r.company > 0.5) Loc.t('${slipMoney(r.company)} was paid to the company.', 'کمپنی کو ${slipMoney(r.company)} دیے۔'),
      ];

  Future<void> _share(BtDayReport r) async {
    final shop = await loadShopHeader();
    if (!mounted) return;
    SlipKv kv(String k, double v, {bool bold = false}) => SlipKv(k, slipMoney(v), bold: bold);
    await shareSlip(
      context,
      SlipPdfData(
        title: 'DAILY REPORT',
        shopName: shop.name,
        shopPhone: shop.phone,
        footer: '',
        meta: [SlipKv('Date', slipDate(_day)), SlipKv('Shops / bills', '${r.shopCount} / ${r.bills}'), SlipKv('Packs sold', _packs(r.report.total.packs))],
        blocks: [
          SlipBlock(heading: 'SALE', lines: [kv('Total sale', r.sale, bold: true), kv('Paid at sale', r.sale - r.credit), kv('Udhaar', r.credit)]),
          SlipBlock(heading: 'MONEY', lines: [
            kv('From sales', r.saleGot),
            kv('Collected from khata', r.khataGot),
            if (r.otherIn > 0.5) kv('Other money in', r.otherIn),
            for (final e in r.expenses.entries) kv('Expense: ${e.key}', -e.value),
            if (r.company > 0.5) kv('Paid to company', -r.company),
            if (r.returned > 0.5) kv('Returned to shops', -r.returned),
            if (r.otherOut > 0.5) kv('Other money out', -r.otherOut),
            kv('Cash left from this day', r.cashIn - r.cashOut, bold: true),
            if (r.bankIn > 0.5 || r.bankOut > 0.5) kv('Bank / JazzCash', r.bankIn - r.bankOut, bold: true),
          ]),
          if (r.report.bySalesman.isNotEmpty)
            SlipBlock(heading: 'SALESMEN', headers: const ['Name', 'Packs', 'Bills', 'Sale'], weights: const [3, 1.2, 1.2, 2], rows: [
              for (final x in r.report.bySalesman) [x.name, _packs(x.packs), '${x.bills.length}', slipMoney(x.sale)],
            ]),
          if (r.shops.isNotEmpty)
            SlipBlock(heading: 'SHOPS', headers: const ['Shop', 'Sale', 'Paid', 'Udhaar', 'Khata recd'], weights: const [3, 1.7, 1.7, 1.7, 1.7], rows: [
              for (final s in r.shops) [s.name, slipMoney(s.sale), slipMoney(s.cash), slipMoney(s.credit), slipMoney(s.got)],
            ]),
          if (r.report.byItem.isNotEmpty)
            SlipBlock(heading: 'BOTTLES SOLD', headers: const ['Bottle', 'Packs', 'Free'], weights: const [4, 1.2, 1.2], rows: [
              for (final x in r.report.byItem) [x.name, _packs(x.packs), x.freePacks > 0 ? _packs(x.freePacks) : '-'],
            ]),
        ],
      ),
      fileName: 'Daily-Report_${DateFormat('dd-MM-yyyy').format(_day)}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) => BtLoader(
        key: ValueKey(AgencyRepository.dayStart(_day)),
        load: () async => (await AgencyRepository.instance.day(_day), _today ? await AgencyRepository.instance.collection() : const <BtCollect>[],
            _today && Session.isAdminOrManager ? await AgencyRepository.instance.doubleBills() : const <BtDouble>[]),
        builder: (context, d, reload) {
          final p = ThemeManager.palette;
          final (r, collect, twice) = d;
          Future<void> go(Widget w) async {
            await btPush(context, w);
            reload();
          }

          final late = [for (final c in collect) if (c.of(BtWhen.late) > 0.5) c], due = [for (final c in collect) if (c.of(BtWhen.today) > 0.5) c];
          final unsettled = [for (final v in r.vans) if (!v.load.closed) v];
          final watch = <Widget>[
            if (twice.isNotEmpty)
              _watch(p, Icons.copy_all_outlined, p.red, Loc.t('One order billed twice: ${_nShops(twice.length)}', 'ایک آرڈر کے دو بل: ${twice.length} دکانیں'),
                  slipMoney(twice.fold(0.0, (a, d) => a + d.extra)), () => go(const BtDoubleScreen())),
            if (late.isNotEmpty)
              _watch(p, Icons.event_busy_outlined, p.red, Loc.t('Late collection: ${_nShops(late.length)}', 'لیٹ وصولی: ${late.length} دکانیں'),
                  slipMoney(late.fold(0.0, (a, c) => a + c.of(BtWhen.late))), () => go(const BtCollectScreen())),
            if (due.isNotEmpty)
              _watch(p, Icons.today_outlined, p.flatAmberFg, Loc.t('Due today: ${_nShops(due.length)}', 'آج لینے ہیں: ${due.length} دکانیں'),
                  slipMoney(due.fold(0.0, (a, c) => a + c.of(BtWhen.today))), () => go(const BtCollectScreen(start: BtWhen.today))),
            if (unsettled.isNotEmpty)
              _watch(p, Icons.local_shipping_outlined, p.flatAmberFg,
                  Loc.t('Vans not settled: ${unsettled.map((v) => v.load.salesman).join(', ')}', 'گاڑی کا حساب باقی: ${unsettled.map((v) => v.load.salesman).join('، ')}'),
                  slipMoney(unsettled.fold(0.0, (a, v) => a + v.cashDue)), () => go(const BtLoadsScreen())),
            if (r.pending > 0)
              _watch(p, Icons.event_note_outlined, r.late > 0 ? p.red : p.flatPurpleFg,
                  Loc.t('Orders to deliver${r.late > 0 ? ' (${r.late} late)' : ''}', 'پہنچانے والے آرڈر${r.late > 0 ? ' (${r.late} لیٹ)' : ''}'), '${r.pending}', () => go(const BtOrdersScreen())),
            if (r.low.isNotEmpty)
              _watch(p, Icons.local_drink_outlined, p.red, Loc.t('Bottles finished or low', 'ختم یا کم بوتلیں'), '${r.low.length}', () => go(const BtItemsScreen(lowOnly: true))),
          ];
          final shops = _allShops ? r.shops : r.shops.take(6).toList();
          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(Loc.t('Daily Report', 'روزانہ رپورٹ'), actions: [
              IconButton(tooltip: Loc.t('Send PDF', 'پی ڈی ایف بھیجیں'), icon: const Icon(Icons.share_outlined), onPressed: r.empty ? null : () => _share(r)),
            ]),
            body: btBody([
              _dayBar(p),
              const SizedBox(height: 8),
              AgCard(
                border: p.teal,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final s in story(r))
                    Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text(s, style: TextStyle(fontSize: 15.5, height: 1.4, fontWeight: FontWeight.w600, color: p.textDark))),
                ]),
              ),
              AgFigures([
                (Loc.t('Sale', 'سیل'), slipMoney(r.sale), null),
                (Loc.t('Udhaar', 'ادھار'), slipMoney(r.credit), r.credit > 0.5 ? p.red : null),
                (Loc.t('Khata received', 'کھاتہ وصولی'), slipMoney(r.khataGot), p.flatTealFg),
              ]),
              if (Session.isAdmin && r.bills > 0) ...[
                const SizedBox(height: 8),
                AgFigures([
                  (Loc.t('Margin on bottles', 'بوتلوں کی بچت'), slipMoney(r.margin), null),
                  (Loc.t('After expenses', 'خرچہ نکال کر'), slipMoney(r.margin - r.spent), r.margin - r.spent < 0 ? p.red : p.flatTealFg),
                ]),
              ],
              if (watch.isNotEmpty) ...[AgSection(Loc.t('Needs attention', 'توجہ دیں')), AgCard(child: Column(children: watch))],
              AgSection(Loc.t('Money', 'پیسے کا حساب')),
              AgCard(
                child: Column(children: [
                  _money(p, Loc.t('From sales', 'سیل سے'), r.saleGot),
                  _money(p, Loc.t('Collected from khata', 'کھاتے سے وصولی'), r.khataGot),
                  if (r.otherIn > 0.5) _money(p, Loc.t('Other money in', 'اور رقم آئی'), r.otherIn),
                  for (final e in r.expenses.entries) _money(p, '${Loc.t('Expense', 'خرچہ')}: ${e.key}', -e.value),
                  if (r.company > 0.5) _money(p, Loc.t('Paid to company', 'کمپنی کو دیے'), -r.company),
                  if (r.returned > 0.5) _money(p, Loc.t('Returned to shops', 'دکانوں کو واپس'), -r.returned),
                  if (r.otherOut > 0.5) _money(p, Loc.t('Other money out', 'اور رقم گئی'), -r.otherOut),
                  Divider(color: p.border),
                  _money(p, Loc.t('Cash left from this day', 'اس دن کا نقد بچا'), r.cashIn - r.cashOut, bold: true),
                  if (r.bankIn > 0.5 || r.bankOut > 0.5) _money(p, Loc.t('Bank / JazzCash', 'بینک / جیز کیش'), r.bankIn - r.bankOut, bold: true),
                  if (r.bought > 0.5)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text('${Loc.t('Goods bought from company', 'کمپنی سے مال آیا')}: ${slipMoney(r.bought)}', style: TextStyle(fontSize: 13, color: p.textMuted))),
                    ),
                ]),
              ),
              if (r.report.bySalesman.isNotEmpty) ...[
                AgSection(Loc.t('Salesmen', 'سیلز مین')),
                for (final x in r.report.bySalesman) _row(p, x.name, '${_packs(x.packs)} ${Loc.t('pack', 'پیک')}  •  ${_nBills(x.bills.length)}', slipMoney(x.sale)),
              ],
              if (r.vans.isNotEmpty) ...[
                AgSection(Loc.t('Vans', 'گاڑیاں')),
                for (final v in r.vans)
                  _row(
                      p,
                      v.load.salesman,
                      v.load.closed
                          ? (v.load.cashShort > 0.5 ? Loc.t('Settled, cash short ${slipMoney(v.load.cashShort)}', 'حساب ہو گیا، نقد کم ${slipMoney(v.load.cashShort)}') : Loc.t('Settled', 'حساب ہو گیا'))
                          : v.cashDue <= 0.5
                              ? Loc.t('Still out', 'ابھی باہر')
                              : Loc.t('Still out, cash with him ${slipMoney(v.cashDue)}', 'ابھی باہر، اس کے پاس نقد ${slipMoney(v.cashDue)}'),
                      slipMoney(v.sale),
                      onTap: () => go(BtLoadScreen(id: v.load.id))),
              ],
              if (r.shops.isNotEmpty) ...[
                AgSection('${Loc.t('Shops', 'دکانیں')} (${r.shops.length})'),
                for (final s in shops)
                  _row(
                      p,
                      s.name,
                      [
                        if (s.bills > 0) '${Loc.t('Paid', 'دیے')} ${slipMoney(s.cash)}',
                        if (s.credit > 0.5) '${Loc.t('Udhaar', 'ادھار')} ${slipMoney(s.credit)}',
                        if (s.got > 0.5) '${Loc.t('Khata received', 'کھاتہ وصولی')} ${slipMoney(s.got)}',
                      ].join('  •  '),
                      s.bills > 0 ? slipMoney(s.sale) : ''),
                if (r.shops.length > shops.length)
                  TextButton(onPressed: () => setState(() => _allShops = true), child: Text(Loc.t('Show all ${r.shops.length} shops', 'سب ${r.shops.length} دکانیں دیکھیں'))),
              ],
              if (r.walkIn.bills > 0) _row(p, Loc.t('Cash customers (no name)', 'نقد گاہک (بغیر نام)'), _nBills(r.walkIn.bills), slipMoney(r.walkIn.sale)),
              if (r.report.byItem.isNotEmpty) ...[
                AgSection(Loc.t('Bottles sold', 'کون سی بوتل بکی')),
                AgCard(
                  child: Column(children: [
                    for (final x in r.report.byItem)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          Expanded(child: Text(x.name, style: TextStyle(fontWeight: FontWeight.w600, color: p.textDark))),
                          Text('${_packs(x.packs)} ${Loc.t('pack', 'پیک')}${x.freePacks > 0 ? '  + ${_packs(x.freePacks)} ${Loc.t('free', 'مفت')}' : ''}',
                              style: TextStyle(fontWeight: FontWeight.w800, color: p.teal)),
                        ]),
                      ),
                  ]),
                ),
              ],
              if (r.booked > 0) _row(p, Loc.t('New orders booked', 'نئے آرڈر لکھے گئے'), '', '${r.booked}'),
            ], onRefresh: reload),
          );
        },
      );

  Widget _dayBar(AppPalette p) => Row(children: [
        IconButton.filledTonal(
            tooltip: Loc.t('Previous day', 'پچھلا دن'), onPressed: () => _move(DateTime(_day.year, _day.month, _day.day - 1)), icon: const Icon(Icons.chevron_left)),
        Expanded(
          child: TextButton.icon(
            icon: const Icon(Icons.calendar_month_outlined, size: 18),
            label: Text(_today ? '${Loc.t('Today', 'آج')}, ${slipDate(_day)}' : slipDate(_day), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(2015), lastDate: DateTime.now());
              if (d != null && mounted) _move(d);
            },
          ),
        ),
        IconButton.filledTonal(
            tooltip: Loc.t('Next day', 'اگلا دن'),
            onPressed: _today ? null : () => _move(DateTime(_day.year, _day.month, _day.day + 1)),
            icon: const Icon(Icons.chevron_right)),
      ]);

  Widget _watch(AppPalette p, IconData i, Color c, String t, String v, VoidCallback f) => InkWell(
        onTap: f,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Icon(i, color: c, size: 22),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.textDark))),
            Text(v, style: TextStyle(fontWeight: FontWeight.w900, color: c)),
            Icon(Icons.chevron_right, color: p.textMuted, size: 20),
          ]),
        ),
      );

  Widget _money(AppPalette p, String k, double v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(k, style: TextStyle(fontSize: bold ? 15 : 14, fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: p.textDark))),
          Text(slipMoney(v),
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: bold ? 17 : 14.5, fontWeight: bold ? FontWeight.w900 : FontWeight.w700, color: v < -0.5 ? p.red : (bold ? p.flatTealFg : p.textDark))),
        ]),
      );

  Widget _row(AppPalette p, String name, String sub, String v, {VoidCallback? onTap}) => AgCard(
        onTap: onTap,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
              if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
            ]),
          ),
          const SizedBox(width: 8),
          Text(v, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: p.textDark)),
        ]),
      );
}
