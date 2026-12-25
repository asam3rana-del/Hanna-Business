import 'package:flutter/material.dart';

import '../db/agency_repository.dart';
import '../services/whatsapp_sender.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipDate, slipMoney;
import '../widgets/ag_ui.dart';
import '../widgets/bt_ui.dart';
import 'party_ledger_screen.dart';

/// Wasooli ki list (qist wale software jaisi): Late, Aaj, Aane wali. Yahin se wasool, call, WhatsApp ya naya din.
class BtCollectScreen extends StatefulWidget {
  const BtCollectScreen({super.key, this.start = BtWhen.late});
  final BtWhen start;

  @override
  State<BtCollectScreen> createState() => _BtCollectScreenState();
}

class _BtCollectScreenState extends State<BtCollectScreen> {
  late BtWhen _tab = widget.start;
  String _route = '', _query = '';
  bool _picked = false;

  static String _d(int ms) => slipDate(DateTime.fromMillisecondsSinceEpoch(ms));

  Future<void> _receive(BtCollect c, String loadId, Future<void> Function() reload) async {
    final ok = await btMoney(context, '${Loc.t('Receive from', 'وصولی')}: ${c.shop.name}',
        suggested: c.of(_tab),
        hint: loadId.isEmpty ? null : Loc.t('Counts in your van cash.', 'آپ کی گاڑی کے کیش میں گنا جائے گا۔'),
        save: (a, m, n) => AgencyRepository.instance.receive(c.shop, a, method: m, note: n, loadId: loadId));
    if (ok) reload();
  }

  Future<void> _newDay(BtCollect c, Future<void> Function() reload) async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context,
        helpText: Loc.t('When will ${c.shop.name} pay?', '${c.shop.name} کب دے گا؟'),
        initialDate: DateTime(now.year, now.month, now.day + 1),
        firstDate: DateTime(now.year, now.month, now.day),
        lastDate: DateTime(now.year + 1, now.month, now.day));
    if (d == null || !mounted) return;
    if (await btTry(context, () => AgencyRepository.instance.promise(c.shop, d))) reload();
  }

  Future<void> _whatsApp(BtCollect c) async {
    final shop = await loadShopHeader();
    if (!mounted) return;
    final late = c.of(BtWhen.late);
    await sendOnWhatsApp(context,
        phone: c.shop.customer.phone,
        text: 'Assalam o Alaikum ${c.shop.name}, aap ke khate mein ${slipMoney(c.shop.due)} baqi hai'
            '${late > 0.5 ? ', jis mein ${slipMoney(late)} ki tareekh guzar chuki hai' : ''}. '
            'Barah-e-karam ada kar dein. Shukriya!${shop.name.isEmpty ? '' : '\n${shop.name}'}');
  }

  @override
  Widget build(BuildContext context) => BtLoader(
        load: () async {
          final r = AgencyRepository.instance;
          return (await r.collection(), {for (final x in await r.routes()) x.id: x.name}, await r.collectedToday(), await r.openLoadOf(AgencyRepository.me()));
        },
        builder: (context, d, reload) {
          final p = ThemeManager.palette;
          final (all, routes, got, load) = d;
          final used = {for (final c in all) if (routes.containsKey(c.shop.shop.routeId)) c.shop.shop.routeId};
          final route = used.contains(_route) ? _route : '';
          final mine = [for (final c in all) if (route.isEmpty || c.shop.shop.routeId == route) c];
          double sum(BtWhen w) => mine.fold(0.0, (a, c) => a + c.of(w));
          int count(BtWhen w) => mine.where((c) => c.of(w) > 0.5).length;
          // Pehli dafa wahi khana kholo jis mein kuch ho.
          if (!_picked) _tab = [widget.start, ...BtWhen.values].firstWhere((w) => count(w) > 0, orElse: () => widget.start);
          final q = _query.toLowerCase();
          final list = [
            for (final c in mine)
              if (c.of(_tab) > 0.5 && (q.isEmpty || '${c.shop.name} ${c.shop.shop.area} ${c.shop.customer.phone}'.toLowerCase().contains(q))) c,
          ]..sort((a, b) => switch (_tab) {
                BtWhen.late => b.lateDays != a.lateDays ? b.lateDays.compareTo(a.lateDays) : b.of(_tab).compareTo(a.of(_tab)),
                BtWhen.coming => a.nextDate != b.nextDate ? a.nextDate.compareTo(b.nextDate) : b.of(_tab).compareTo(a.of(_tab)),
                _ => b.of(_tab).compareTo(a.of(_tab)),
              });
          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(Loc.t('Collection', 'وصولی لسٹ')),
            body: btBody([
              AgFigures([
                (Loc.t('Late', 'لیٹ'), slipMoney(sum(BtWhen.late)), p.red),
                (Loc.t('Due today', 'آج لینے ہیں'), slipMoney(sum(BtWhen.today)), p.flatAmberFg),
                (Loc.t('Received today', 'آج وصول ہوئے'), slipMoney(got), p.flatTealFg),
              ]),
              const SizedBox(height: 10),
              AgChips<BtWhen>(options: [
                (BtWhen.late, '${Loc.t('Late', 'لیٹ')} (${count(BtWhen.late)})'),
                (BtWhen.today, '${Loc.t('Today', 'آج')} (${count(BtWhen.today)})'),
                (BtWhen.coming, '${Loc.t('Coming', 'آنے والی')} (${count(BtWhen.coming)})'),
                if (count(BtWhen.noDate) > 0) (BtWhen.noDate, '${Loc.t('No date', 'بغیر تاریخ')} (${count(BtWhen.noDate)})'),
              ], selected: _tab, onTap: (v) => setState(() {
                    _picked = true;
                    _tab = v;
                  })),
              if (used.length > 1)
                AgChips<String>(options: [('', Loc.t('All routes', 'سب روٹ')), for (final r in used) (r, routes[r]!)], selected: route, onTap: (v) => setState(() => _route = v)),
              if (all.length > 8) ...[
                const SizedBox(height: 6),
                TextField(decoration: agDec(Loc.t('Search name, area, phone', 'نام، علاقہ، فون'), icon: Icons.search), onChanged: (v) => setState(() => _query = v.trim())),
              ],
              const SizedBox(height: 8),
              if (list.isEmpty)
                AgEmpty(
                    _tab == BtWhen.late ? Loc.t('No late payment.', 'کوئی وصولی لیٹ نہیں۔') : Loc.t('Nothing here.', 'یہاں کچھ نہیں۔'),
                    icon: Icons.event_available_outlined),
              for (final c in list) _card(p, c, routes[c.shop.shop.routeId] ?? '', load?.id ?? '', reload),
            ], onRefresh: reload),
          );
        },
      );

  Widget _card(AppPalette p, BtCollect c, String route, String loadId, Future<void> Function() reload) {
    final amount = c.of(_tab);
    final (tag, color) = switch (_tab) {
      BtWhen.late => (Loc.t('${c.lateDays} ${c.lateDays == 1 ? 'day' : 'days'} late', '${c.lateDays} دن لیٹ'), p.red),
      BtWhen.today => (c.promise > 0 ? Loc.t('Promised today', 'آج کا وعدہ') : Loc.t('Due today', 'آج کی تاریخ'), p.flatAmberFg),
      BtWhen.coming => (c.promise > 0 && c.promise == c.nextDate ? Loc.t('Promised ${_d(c.promise)}', 'وعدہ ${_d(c.promise)}') : _d(c.nextDate), p.flatTealFg),
      BtWhen.noDate => (Loc.t('Old balance, no date', 'پرانا بقایا، تاریخ نہیں'), p.textMuted),
    };
    final phone = c.shop.customer.phone.trim();
    Widget icon(IconData i, String t, VoidCallback f, Color col) => IconButton(tooltip: t, onPressed: f, icon: Icon(i, color: col));
    return AgCard(
      border: _tab == BtWhen.late ? p.red.withValues(alpha: 0.5) : null,
      onTap: () async {
        await btPush(context, PartyLedgerScreen(partyId: c.shop.customer.id!, partyName: c.shop.name, isCustomer: true));
        reload();
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(c.shop.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.textDark))),
          const SizedBox(width: 8),
          Text(slipMoney(amount), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color)),
        ]),
        const SizedBox(height: 2),
        Text(tag, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
        if (c.broken && _tab != BtWhen.coming)
          Text(Loc.t('Did not pay on the promised day', 'وعدے والے دن رقم نہیں دی'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.red)),
        Text(
            [
              if (route.isNotEmpty) route,
              if (c.shop.shop.area.isNotEmpty) c.shop.shop.area,
              if ((c.shop.due - amount).abs() > 0.5) '${Loc.t('Full balance', 'کل بقایا')} ${slipMoney(c.shop.due)}',
            ].join('  •  '),
            style: TextStyle(fontSize: 12.5, color: p.textMuted)),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
                onPressed: () => _receive(c, loadId, reload),
                icon: const Icon(Icons.south_west, size: 18),
                label: FittedBox(child: Text(Loc.t('Receive', 'وصول کریں')))),
          ),
          icon(Icons.edit_calendar_outlined, Loc.t('Give a new day', 'نیا دن دیں'), () => _newDay(c, reload), p.flatPurpleFg),
          icon(Icons.chat_outlined, Loc.t('WhatsApp reminder', 'واٹس ایپ یاد دہانی'), () => _whatsApp(c), p.flatTealFg),
          if (phone.isNotEmpty) icon(Icons.call_outlined, Loc.t('Call', 'کال'), () => btCall(phone), p.flatBlueFg),
        ]),
      ]),
    );
  }
}
