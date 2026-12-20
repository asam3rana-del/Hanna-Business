import 'package:flutter/material.dart';

import '../db/customer_repository.dart';
import '../db/hw_records_repository.dart';
import '../models/hw_records.dart';
import '../services/session.dart';
import '../services/whatsapp_sender.dart' show loadShopHeader;
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart';
import '../widgets/hw_dialogs.dart';
import '../widgets/hw_ui.dart';
import '../widgets/slip_share.dart';
import 'sale_screen.dart';

/// Thekedar ki sites: har site ka maal, wasooli aur baqaya alag.
class SitesScreen extends StatefulWidget {
  const SitesScreen({super.key});

  @override
  State<SitesScreen> createState() => _SitesScreenState();
}

class _SitesScreenState extends State<SitesScreen> {
  List<HwSiteSummary>? _all;
  String _q = '';
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await HwRecordsRepository.instance.siteSummaries();
    if (mounted) setState(() => _all = l);
  }

  Future<void> _add() async {
    final names = [for (final c in await CustomerRepository.instance.listAll()) c.name];
    if (!mounted) return;
    if (names.isEmpty) {
      return hwToast(context, Loc.t('Add the contractor in Customers first', 'پہلے ٹھیکیدار کو گاہکوں میں شامل کریں'));
    }
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _CustomerPicker(names),
    );
    if (picked == null || !mounted) return;
    if (await showSiteDialog(context, customer: picked) != null) _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final t = _q.trim().toLowerCase();
    final list = [
      for (final s in _all ?? const <HwSiteSummary>[])
        if (s.site.closed == _closed &&
            (t.isEmpty || '${s.site.name} ${s.customer} ${s.site.address}'.toLowerCase().contains(t)))
          s,
    ]..sort((a, b) => b.due.compareTo(a.due));
    return Scaffold(
      backgroundColor: p.bg,
      appBar: hwBar(Loc.t('Contractor Sites', 'ٹھیکیدار کی سائٹس')),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: _add, icon: const Icon(Icons.add), label: Text(Loc.t('New Site', 'نئی سائٹ'))),
      body: _all == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: TextField(
                      decoration: hwDec(Loc.t('Site or contractor', 'سائٹ یا ٹھیکیدار'), icon: Icons.search),
                      onChanged: (v) => setState(() => _q = v),
                    ),
                  ),
                  HwChips<bool>(
                    options: [(false, Loc.t('Running', 'چل رہی ہیں')), (true, Loc.t('Finished', 'کام ختم'))],
                    selected: _closed,
                    onTap: (v) => setState(() => _closed = v),
                  ),
                  if (list.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: HwFigures([
                        (Loc.t('Sites', 'سائٹس'), '${list.length}', null),
                        (Loc.t('Goods given', 'کل مال'), slipMoney(list.fold(0.0, (a, s) => a + s.total)), null),
                        (Loc.t('Balance', 'بقایا'), slipMoney(list.fold(0.0, (a, s) => a + s.due)), p.red),
                      ]),
                    ),
                  Expanded(
                    child: list.isEmpty
                        ? HwEmpty(
                            Loc.t('No sites here.\nAdd a site, then choose it on the Sale screen — its goods and balance stay separate.',
                                'یہاں کوئی سائٹ نہیں۔\nسائٹ بنائیں، پھر سیل سکرین پر چنیں — اس کا مال اور بقایا الگ رہے گا۔'),
                            icon: Icons.location_city_outlined)
                        : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 96), children: [
                            for (final s in list)
                              HwCard(
                                onTap: () async {
                                  await Navigator.of(context)
                                      .push(MaterialPageRoute(builder: (_) => SiteDetailScreen(siteId: s.site.id)));
                                  _load();
                                },
                                child: Row(children: [
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(s.site.name,
                                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.textDark)),
                                      const SizedBox(height: 2),
                                      Text([s.customer, Loc.t('${s.bills.length} bills', '${s.bills.length} بل')].join('  •  '),
                                          style: TextStyle(fontSize: 12.5, color: p.textMuted)),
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
                decoration: hwDec(Loc.t('Which contractor?', 'کون سا ٹھیکیدار؟'), icon: Icons.search),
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

/// Ek site ka poora hisaab: bills, wasooli, PDF statement.
class SiteDetailScreen extends StatefulWidget {
  const SiteDetailScreen({super.key, required this.siteId});
  final String siteId;

  @override
  State<SiteDetailScreen> createState() => _SiteDetailScreenState();
}

class _SiteDetailScreenState extends State<SiteDetailScreen> {
  HwSiteSummary? _s;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = (await HwRecordsRepository.instance.siteSummaries()).where((x) => x.site.id == widget.siteId).firstOrNull;
    if (mounted) {
      setState(() {
        _s = s;
        _loading = false;
      });
    }
  }

  Future<void> _receive(HwSiteSummary s) async {
    final ok = await showMoneyDialog(
      context,
      title: Loc.t('Receive — ${s.site.name}', 'وصولی — ${s.site.name}'),
      message: Loc.t('Oldest bills of this site are cleared first. Anything extra goes to ${s.customer}\'s khata as advance.',
          'اس سائٹ کے پرانے بل پہلے ادا ہوں گے۔ زیادہ رقم ${s.customer} کے کھاتے میں ایڈوانس بن جائے گی۔'),
      suggested: s.due,
      save: (a, m, n) => HwRecordsRepository.instance.receiveForSite(s, a, method: m, note: n),
    );
    if (!ok || !mounted) return;
    hwToast(context, Loc.t('Payment saved', 'ادائیگی محفوظ'));
    _load();
  }

  Future<void> _share(BuildContext ctx, HwSiteSummary s) async {
    final shop = await loadShopHeader();
    if (!ctx.mounted) return;
    await shareSlip(
      ctx,
      SlipPdfData(
        title: 'SITE STATEMENT',
        shopName: shop.name,
        shopPhone: shop.phone,
        partyName: s.customer,
        meta: [
          SlipKv('Site', s.site.name, bold: true),
          if (s.site.address.isNotEmpty) SlipKv('Address', s.site.address),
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
              SlipKv('Received', slipMoney(s.paid)),
              SlipKv('Balance', slipMoney(s.due), bold: true),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _menu(String v, HwSiteSummary s) async {
    final r = HwRecordsRepository.instance;
    try {
      if (v == 'edit') await showSiteDialog(context, customer: s.customer, edit: s.site);
      if (v == 'close') await r.saveSite(s.site.copyWith(closed: !s.site.closed));
      if (v == 'delete') {
        await r.deleteSite(s.site);
        if (mounted) return Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) hwToast(context, hwError(e));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final s = _s;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: hwBar(s?.site.name ?? '', actions: [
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
                  child: Text(s.site.closed ? Loc.t('Open again', 'دوبارہ کھولیں') : Loc.t('Work finished', 'کام ختم'))),
              if (s.bills.isEmpty) PopupMenuItem(value: 'delete', child: Text(Loc.t('Delete', 'حذف'))),
            ],
          ),
        ],
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : s == null
              ? HwEmpty(Loc.t('Site not found', 'سائٹ نہیں ملی'))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: ListView(padding: const EdgeInsets.all(14), children: [
                      Text([s.customer, if (s.site.address.isNotEmpty) s.site.address].join('  •  '),
                          style: TextStyle(color: p.textMuted)),
                      const SizedBox(height: 10),
                      HwFigures([
                        (Loc.t('Goods', 'مال'), slipMoney(s.total), null),
                        (Loc.t('Received', 'وصول'), slipMoney(s.paid), null),
                        (Loc.t('Balance', 'بقایا'), slipMoney(s.due), s.due > 0 ? p.red : p.teal),
                      ]),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: s.site.closed
                                ? null
                                : () async {
                                    await Navigator.of(context).push(MaterialPageRoute(
                                        builder: (_) => SaleScreen(initialCustomer: s.customer, initialSite: s.site)));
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
                      if (s.bills.isEmpty) HwEmpty(Loc.t('No bills on this site yet', 'ابھی اس سائٹ پر کوئی بل نہیں')),
                      for (final b in s.bills)
                        HwCard(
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
                          Loc.t('Balance goes down with payments received here or on a bill. A general payment in the khata does not choose a site.',
                              'بقایا ان ادائیگیوں سے کم ہوتا ہے جو یہاں یا کسی بل پر لی جائیں۔ کھاتے کی عام ادائیگی کسی سائٹ پر نہیں لگتی۔'),
                          style: TextStyle(fontSize: 12, color: p.textMuted)),
                    ]),
                  ),
                ),
    );
  }
}
