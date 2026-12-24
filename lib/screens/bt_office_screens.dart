import 'package:flutter/material.dart';

import '../db/agency_repository.dart';
import '../db/supplier_repository.dart';
import '../models/agency.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipDate, slipMoney;
import '../widgets/ag_ui.dart';
import '../widgets/bt_ui.dart';

DateTime _at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);
int get _now => DateTime.now().millisecondsSinceEpoch;

// ==================================================================== scheme

class BtSchemesScreen extends StatelessWidget {
  const BtSchemesScreen({super.key});

  static String matchText(BtScheme s, List<BtItem> items) {
    if (s.match == BtScheme.matchAll) return Loc.t('Every bottle', 'ہر بوتل');
    for (final i in items) {
      if (s.match == BtScheme.matchItem(i.code)) return i.product.name;
      if (s.match == BtScheme.matchSize(i.size)) return Loc.t('All ${i.size}', 'سب ${i.size}');
    }
    return '—';
  }

  static String rule(BtScheme s, List<BtItem> items) {
    final f = items.where((i) => i.code == s.freeCode).firstOrNull;
    final unit = s.freeUnit == btPack ? Loc.t('pack', 'پیک') : Loc.t('bottle', 'بوتل');
    return Loc.t('${btNum(s.buy)} packs = ${btNum(s.free)} $unit free', '${btNum(s.buy)} پیک پر ${btNum(s.free)} $unit مفت') + (f == null ? '' : ' (${f.product.name})');
  }

  Future<bool> _edit(BuildContext context, List<BtItem> items, [BtScheme? s]) {
    final name = TextEditingController(text: s?.name ?? '');
    final buy = TextEditingController(text: s == null ? '10' : btNum(s.buy)), free = TextEditingController(text: s == null ? '1' : btNum(s.free));
    var match = s?.match ?? BtScheme.matchAll, unit = s?.freeUnit ?? btPack, code = s?.freeCode ?? '';
    var company = s?.byCompany ?? true;
    var to = s?.to ?? 0;
    final sizes = {for (final i in items) BtScheme.matchSize(i.size): i.size};
    return btForm(
      context,
      title: s == null ? Loc.t('New Scheme', 'نئی سکیم') : Loc.t('Edit Scheme', 'سکیم بدلیں'),
      fields: (ctx, setD) => [
        btChoice<String>(
            Loc.t('On which bottles', 'کن بوتلوں پر'),
            [
              (BtScheme.matchAll, Loc.t('Every bottle', 'ہر بوتل')),
              for (final e in sizes.entries) (e.key, Loc.t('All ${e.value}', 'سب ${e.value}')),
              for (final i in items) (BtScheme.matchItem(i.code), i.product.name),
            ],
            match,
            (v) => setD(() => match = v)),
        Row(children: [
          Expanded(child: AgNumField(buy, Loc.t('Buys (packs)', 'خریدے (پیک)'))),
          const SizedBox(width: 10),
          Expanded(child: AgNumField(free, Loc.t('Gets free', 'مفت ملے'))),
        ]),
        btChoice(Loc.t('Free in', 'مفت کیا'), [(btPack, Loc.t('Packs', 'پیک')), (btBottle, Loc.t('Bottles', 'بوتلیں'))], unit, (v) => setD(() => unit = v)),
        btChoice<String>(Loc.t('Free item', 'مفت آئٹم'), [('', Loc.t('Same bottle', 'وہی بوتل')), for (final i in items) (i.code, i.product.name)], code, (v) => setD(() => code = v)),
        OutlinedButton.icon(
          icon: const Icon(Icons.event, size: 18),
          label: Text(to == 0 ? Loc.t('No last date', 'آخری تاریخ نہیں') : '${Loc.t('Till', 'تک')} ${slipDate(_at(to))}'),
          onPressed: () async {
            final now = DateTime.now();
            final x = await showDatePicker(context: ctx, initialDate: to > _now ? _at(to) : now, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 730)));
            setD(() => to = x == null ? 0 : AgencyRepository.dayStart(x));
          },
        ),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: company, onChanged: (v) => setD(() => company = v), title: Text(Loc.t('Company pays for free bottles (claim)', 'مفت بوتلوں کا خرچہ کمپنی دے گی (کلیم)'))),
        TextField(controller: name, decoration: agDec(Loc.t('Name (optional)', 'نام (اختیاری)'))),
      ],
      save: () => AgencyRepository.instance.saveScheme(BtScheme(
          id: s?.id ?? AgencyRepository.newId(), name: name.text.trim(), match: match, buy: agNum(buy), free: agNum(free), freeUnit: unit, freeCode: code,
          from: s?.from ?? 0, to: to, byCompany: company, active: s?.active ?? true)),
    );
  }

  @override
  Widget build(BuildContext context) => BtLoader(
        load: () async => (await AgencyRepository.instance.schemes(), await AgencyRepository.instance.items()),
        builder: (context, d, reload) {
          final p = ThemeManager.palette;
          final (all, items) = d;
          final office = Session.isAdminOrManager;
          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(Loc.t('Schemes', 'سکیمیں')),
            floatingActionButton: office
                ? FloatingActionButton.extended(
                    onPressed: () async {
                      if (await _edit(context, items)) reload();
                    },
                    icon: const Icon(Icons.add),
                    label: Text(Loc.t('New Scheme', 'نئی سکیم')))
                : null,
            body: all.isEmpty
                ? AgEmpty(Loc.t('No scheme yet.\nFor example: 10 packs = 1 pack free.\nThe bill adds free bottles by itself.', 'ابھی کوئی سکیم نہیں۔\nمثلاً: 10 پیک پر 1 پیک مفت۔\nبل میں مفت بوتلیں خود لگ جائیں گی۔'), icon: Icons.card_giftcard)
                : btBody([
                    for (final s in all)
                      AgCard(
                        onTap: office
                            ? () async {
                                if (await _edit(context, items, s)) reload();
                              }
                            : null,
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(rule(s, items), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: s.running(DateTime.now()) ? p.textDark : p.textMuted)),
                              Text(
                                  [
                                    if (s.name.isNotEmpty) s.name,
                                    matchText(s, items),
                                    if (s.to > 0) '${Loc.t('Till', 'تک')} ${slipDate(_at(s.to))}',
                                    s.byCompany ? Loc.t('Company claim', 'کمپنی کلیم') : Loc.t('From agency', 'ایجنسی کی طرف سے'),
                                  ].join('  •  '),
                                  style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                            ]),
                          ),
                          if (office) ...[
                            Switch(
                                value: s.active,
                                onChanged: (v) async {
                                  await btTry(context, () => AgencyRepository.instance.saveScheme(s.copyWith(active: v)));
                                  reload();
                                }),
                            IconButton(
                                tooltip: Loc.t('Delete', 'مٹائیں'),
                                onPressed: () async {
                                  if (await agConfirm(context, Loc.t('Delete scheme?', 'سکیم مٹائیں؟'), rule(s, items), Loc.t('Delete', 'مٹائیں'), danger: true) && context.mounted) {
                                    await btTry(context, () => AgencyRepository.instance.saveScheme(s.copyWith(deleted: true)));
                                    reload();
                                  }
                                },
                                icon: Icon(Icons.delete_outline, color: p.red)),
                          ],
                        ]),
                      ),
                    Text(Loc.t('A scheme for one bottle is used before a size scheme, and a size scheme before "every bottle".', 'ایک بوتل کی سکیم پہلے لگتی ہے، پھر سائز کی، پھر "ہر بوتل" والی۔'),
                        style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                  ], onRefresh: reload),
          );
        },
      );
}

// ==================================================================== chiller

class BtChillersScreen extends StatelessWidget {
  const BtChillersScreen({super.key});

  Future<bool> _edit(BuildContext context, [BtChiller? c]) {
    final model = TextEditingController(text: c?.model ?? ''), serial = TextEditingController(text: c?.serial ?? ''), note = TextEditingController(text: c?.note ?? '');
    return btForm(
      context,
      title: c == null ? Loc.t('New Chiller', 'نیا چلر') : Loc.t('Edit Chiller', 'چلر بدلیں'),
      fields: (_, __) => [
        TextField(controller: model, autofocus: true, decoration: agDec(Loc.t('Name / size *', 'نام / سائز *'), hint: '1 door, 12 cft')),
        TextField(controller: serial, decoration: agDec(Loc.t('Serial number', 'سیریل نمبر'))),
        TextField(controller: note, decoration: agDec(Loc.t('Note (condition, paper)', 'نوٹ (حالت، کاغذ)'))),
      ],
      save: () => AgencyRepository.instance.saveChiller(BtChiller(
          id: c?.id ?? AgencyRepository.newId(), model: model.text.trim(), serial: serial.text.trim(), note: note.text.trim(), shopKey: c?.shopKey ?? '', shop: c?.shop ?? '', givenAt: c?.givenAt ?? 0)),
    );
  }

  @override
  Widget build(BuildContext context) => BtLoader(
        load: AgencyRepository.instance.chillers,
        builder: (context, all, reload) {
          final p = ThemeManager.palette;
          final office = Session.isAdminOrManager;
          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(Loc.t('Chillers', 'چلر / فریج')),
            floatingActionButton: office
                ? FloatingActionButton.extended(
                    onPressed: () async {
                      if (await _edit(context)) reload();
                    },
                    icon: const Icon(Icons.add),
                    label: Text(Loc.t('New Chiller', 'نیا چلر')))
                : null,
            body: all.isEmpty
                ? AgEmpty(Loc.t('No chiller yet.\nWrite each one, then which shop has it.', 'ابھی کوئی چلر نہیں۔\nہر چلر لکھیں، پھر کس دکان پر ہے۔'), icon: Icons.kitchen_outlined)
                : btBody([
                    AgFigures([
                      (Loc.t('With shops', 'دکانوں پر'), '${all.where((c) => c.out).length}', null),
                      (Loc.t('In godown', 'گودام میں'), '${all.where((c) => !c.out).length}', null),
                    ]),
                    const SizedBox(height: 10),
                    for (final c in all)
                      AgCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Icon(Icons.kitchen_outlined, color: c.out ? p.teal : p.textMuted),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(c.out ? c.shop : Loc.t('In godown', 'گودام میں'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.textDark)),
                                Text(
                                    [c.model, if (c.serial.isNotEmpty) '#${c.serial}', if (c.out && c.givenAt > 0) '${Loc.t('Since', 'تاریخ')} ${slipDate(_at(c.givenAt))}'].join('  •  '),
                                    style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                                if (c.note.isNotEmpty) Text(c.note, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                              ]),
                            ),
                          ]),
                          if (office)
                            Wrap(alignment: WrapAlignment.end, children: [
                              TextButton(
                                  onPressed: () async {
                                    if (await _edit(context, c)) reload();
                                  },
                                  child: Text(Loc.t('Edit', 'ترمیم'))),
                              if (!c.out)
                                TextButton(
                                    onPressed: () async {
                                      if (await agConfirm(context, Loc.t('Delete chiller?', 'چلر مٹائیں؟'), c.model, Loc.t('Delete', 'مٹائیں'), danger: true) && context.mounted) {
                                        await btTry(context, () => AgencyRepository.instance.saveChiller(c.copyWith(deleted: true)));
                                        reload();
                                      }
                                    },
                                    child: Text(Loc.t('Delete', 'مٹائیں'), style: TextStyle(color: p.red))),
                              TextButton(
                                onPressed: () async {
                                  if (c.out) {
                                    if (!await agConfirm(context, Loc.t('Chiller came back?', 'چلر واپس آ گیا؟'), c.shop, Loc.t('Yes, back', 'جی، واپس')) || !context.mounted) return;
                                    await btTry(context, () => AgencyRepository.instance.saveChiller(c.copyWith(shopKey: '', shop: '', givenAt: 0)));
                                  } else {
                                    final s = await btPickShop(context, title: Loc.t('Which shop?', 'کس دکان کو؟'));
                                    if (s == null || !context.mounted) return;
                                    await btTry(context, () => AgencyRepository.instance.saveChiller(c.copyWith(shopKey: s.key, shop: s.name, givenAt: _now)));
                                  }
                                  reload();
                                },
                                child: Text(c.out ? Loc.t('Take back', 'واپس لیں') : Loc.t('Give to shop', 'دکان کو دیں')),
                              ),
                            ]),
                        ]),
                      ),
                  ], onRefresh: reload),
          );
        },
      );
}

// ==================================================================== claim

class BtClaimsScreen extends StatelessWidget {
  const BtClaimsScreen({super.key});

  static String kind(String k) => switch (k) {
        BtClaim.scheme => Loc.t('Scheme bottles', 'سکیم کی بوتلیں'),
        BtClaim.breakage => Loc.t('Leak / broken', 'لیک / ٹوٹ پھوٹ'),
        BtClaim.expiry => Loc.t('Expired', 'ایکسپائر'),
        _ => Loc.t('Other', 'دیگر'),
      };

  @override
  Widget build(BuildContext context) => BtLoader(
        load: () async => (await AgencyRepository.instance.claims(), await AgencyRepository.instance.unclaimedScheme()),
        builder: (context, d, reload) {
          final p = ThemeManager.palette;
          final (all, scheme) = d;
          final pending = [for (final c in all) if (c.pending) c];
          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(Loc.t('Company Claims', 'کمپنی کلیم')),
            floatingActionButton: FloatingActionButton.extended(
                onPressed: () async {
                  if (await _add(context)) reload();
                },
                icon: const Icon(Icons.add),
                label: Text(Loc.t('New Claim', 'نیا کلیم'))),
            body: btBody([
              AgFigures([
                (Loc.t('To get from company', 'کمپنی سے لینا ہے'), slipMoney(pending.fold(0.0, (a, c) => a + c.amount)), p.red),
                (Loc.t('Scheme not claimed', 'سکیم کا کلیم باقی'), slipMoney(scheme), null),
              ]),
              const SizedBox(height: 10),
              if (scheme > 0)
                FilledButton.tonalIcon(
                    onPressed: () async {
                      if (await agConfirm(context, Loc.t('Make scheme claim?', 'سکیم کا کلیم بنائیں؟'),
                              Loc.t('Free bottles given so far, at cost: ${slipMoney(scheme)}', 'اب تک دی گئی مفت بوتلیں، لاگت پر: ${slipMoney(scheme)}'), Loc.t('Make claim', 'کلیم بنائیں')) &&
                          context.mounted) {
                        await btTry(context, () => AgencyRepository.instance.addClaim(kind: BtClaim.scheme, amount: scheme, note: slipDate(DateTime.now())));
                        reload();
                      }
                    },
                    icon: const Icon(Icons.card_giftcard),
                    label: Text(Loc.t('Make scheme claim', 'سکیم کا کلیم بنائیں'))),
              const SizedBox(height: 8),
              if (all.isEmpty) AgEmpty(Loc.t('No claims yet.', 'ابھی کوئی کلیم نہیں۔'), icon: Icons.assignment_return_outlined),
              for (final c in all)
                AgCard(
                  border: c.pending ? p.amber.withValues(alpha: 0.6) : null,
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(kind(c.kind), style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                        Text([slipDate(_at(c.at)), if (c.note.isNotEmpty) c.note].join('  •  '), style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                        if (!c.pending)
                          Text('${Loc.t('Got', 'ملا')} ${slipMoney(c.got)}  •  ${slipDate(_at(c.gotAt))}  •  ${c.how}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.teal)),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(slipMoney(c.amount), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: c.pending ? p.red : p.textMuted)),
                      if (c.pending)
                        Row(children: [
                          IconButton(
                              tooltip: Loc.t('Delete', 'مٹائیں'),
                              onPressed: () async {
                                if (await agConfirm(context, Loc.t('Delete claim?', 'کلیم مٹائیں؟'), slipMoney(c.amount), Loc.t('Delete', 'مٹائیں'), danger: true) && context.mounted) {
                                  await btTry(context, () => AgencyRepository.instance.deleteClaim(c));
                                  reload();
                                }
                              },
                              icon: Icon(Icons.delete_outline, size: 20, color: p.red)),
                          FilledButton.tonal(
                              onPressed: () async {
                                if (await _got(context, c)) reload();
                              },
                              child: Text(Loc.t('Received', 'مل گیا'))),
                        ]),
                    ]),
                  ]),
                ),
            ], onRefresh: reload),
          );
        },
      );

  Future<bool> _add(BuildContext context) {
    final amount = TextEditingController(), note = TextEditingController();
    var k = BtClaim.breakage;
    return btForm(context,
        title: Loc.t('New Claim', 'نیا کلیم'),
        fields: (_, setD) => [
              btChoice(Loc.t('For', 'کس چیز کا'), [for (final x in const [BtClaim.breakage, BtClaim.expiry, BtClaim.other]) (x, kind(x))], k, (v) => setD(() => k = v)),
              AgNumField(amount, Loc.t('Amount (Rs)', 'رقم (روپے)'), autofocus: true),
              TextField(controller: note, decoration: agDec(Loc.t('Detail', 'تفصیل'), hint: '1.5 L Cola 4 pack')),
              if (k != BtClaim.other)
                Text(Loc.t('This only writes the claim. Remove the bottles from stock in Stock Adjustment.', 'یہ صرف کلیم لکھتا ہے۔ بوتلیں سٹاک سے "سٹاک ایڈجسٹمنٹ" میں نکالیں۔'),
                    style: TextStyle(fontSize: 12.5, color: ThemeManager.palette.textMuted)),
            ],
        save: () => AgencyRepository.instance.addClaim(kind: k, amount: agNum(amount), note: note.text));
  }

  Future<bool> _got(BuildContext context, BtClaim c) async {
    final suppliers = await SupplierRepository.instance.listAll();
    if (!context.mounted) return false;
    final amount = TextEditingController(text: btNum(c.amount));
    var how = suppliers.isEmpty ? 'cash' : '${suppliers.first.id}';
    return btForm(context,
        title: Loc.t('Claim received', 'کلیم مل گیا'),
        fields: (_, setD) => [
              AgNumField(amount, Loc.t('Amount (Rs)', 'رقم (روپے)'), autofocus: true),
              btChoice<String>(
                  Loc.t('How', 'کیسے'),
                  [
                    for (final s in suppliers) ('${s.id}', Loc.t('Cut from ${s.name} khata', '${s.name} کے کھاتے سے کٹا')),
                    ('cash', Loc.t('Cash', 'نقد')),
                    ('bank', Loc.t('Bank', 'بینک')),
                  ],
                  how,
                  (v) => setD(() => how = v)),
            ],
        save: () {
          final s = suppliers.where((x) => '${x.id}' == how).firstOrNull;
          return AgencyRepository.instance.receiveClaim(c, agNum(amount), method: s == null ? how : 'cash', supplierId: s?.id, supplier: s?.name ?? '');
        });
  }
}

// ==================================================================== report

class BtReportScreen extends StatefulWidget {
  const BtReportScreen({super.key});

  @override
  State<BtReportScreen> createState() => _BtReportScreenState();
}

class _BtReportScreenState extends State<BtReportScreen> {
  int _days = 1, _tab = 0;

  (int, int) get _range {
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch;
    final from = switch (_days) {
      1 => DateTime(now.year, now.month, now.day),
      7 => DateTime(now.year, now.month, now.day - 6),
      30 => DateTime(now.year, now.month),
      _ => DateTime(now.year, now.month - 1),
    };
    return (from.millisecondsSinceEpoch, _days == 60 ? DateTime(now.year, now.month).millisecondsSinceEpoch : end);
  }

  @override
  Widget build(BuildContext context) => BtLoader(
        key: ValueKey(_days),
        load: () => AgencyRepository.instance.report(_range.$1, _range.$2),
        builder: (context, r, reload) {
          final p = ThemeManager.palette;
          final rows = [r.bySalesman, r.byRoute, r.bySize, r.byItem][_tab];
          final admin = Session.isAdmin;
          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(Loc.t('Agency Report', 'ایجنسی رپورٹ')),
            body: btBody([
              AgChips<int>(options: [
                (1, Loc.t('Today', 'آج')),
                (7, Loc.t('7 days', '7 دن')),
                (30, Loc.t('This month', 'یہ مہینہ')),
                (60, Loc.t('Last month', 'پچھلا مہینہ')),
              ], selected: _days, onTap: (v) => setState(() => _days = v)),
              const SizedBox(height: 8),
              AgFigures([
                (Loc.t('Sale', 'سیل'), slipMoney(r.total.sale), null),
                (Loc.t('Packs', 'پیک'), btNum(r.total.packs), null),
                (Loc.t('Free packs', 'مفت پیک'), btNum(r.total.freePacks), null),
              ]),
              const SizedBox(height: 8),
              AgFigures([
                (Loc.t('Bills', 'بل'), '${r.total.bills.length}', null),
                (Loc.t('Still udhaar', 'ابھی ادھار'), slipMoney(r.total.credit), p.red),
                if (admin) (Loc.t('Margin', 'بچت'), slipMoney(r.total.sale - r.total.cost), null),
              ]),
              const SizedBox(height: 10),
              AgChips<int>(options: [
                (0, Loc.t('Salesman', 'سیلز مین')),
                (1, Loc.t('Route', 'روٹ')),
                (2, Loc.t('Size', 'سائز')),
                (3, Loc.t('Bottle', 'بوتل')),
              ], selected: _tab, onTap: (v) => setState(() => _tab = v)),
              const SizedBox(height: 8),
              if (rows.isEmpty) AgEmpty(Loc.t('No sale in this time', 'اس مدت میں کوئی سیل نہیں'), icon: Icons.bar_chart),
              for (final x in rows)
                AgCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark))),
                      Text(slipMoney(x.sale), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: p.textDark)),
                    ]),
                    const SizedBox(height: 6),
                    ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: rows.first.sale > 0 ? (x.sale / rows.first.sale).clamp(0.0, 1.0) : 0, minHeight: 6, color: p.teal, backgroundColor: p.fieldFill)),
                    const SizedBox(height: 6),
                    Text(
                        [
                          '${btNum(x.packs)} ${Loc.t('pack', 'پیک')}',
                          if (x.freePacks > 0) '${btNum(x.freePacks)} ${Loc.t('free', 'مفت')}',
                          '${x.bills.length} ${Loc.t('bills', 'بل')}',
                          if (x.credit > 0.5) '${Loc.t('Udhaar', 'ادھار')} ${slipMoney(x.credit)}',
                          if (admin) '${Loc.t('Margin', 'بچت')} ${slipMoney(x.sale - x.cost)}',
                        ].join('  •  '),
                        style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                  ]),
                ),
            ], onRefresh: reload),
          );
        },
      );
}
