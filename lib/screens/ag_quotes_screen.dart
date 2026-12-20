import 'package:flutter/material.dart';

import '../db/ag_records_repository.dart';
import '../models/ag_records.dart';
import '../services/whatsapp_sender.dart' show loadShopHeader;
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/ag_quote_slip.dart';
import '../utils/slip_pdf_data.dart' show slipDate, slipMoney;
import '../widgets/ag_ui.dart';
import '../widgets/slip_share.dart';
import 'sale_screen.dart';

/// Quotation bhejna (PDF / WhatsApp).
Future<void> agShareQuote(BuildContext context, AgQuote q) async {
  final shop = await loadShopHeader();
  final khata = q.khataId.isEmpty
      ? ''
      : (await AgRecordsRepository.instance.khatas(withDeleted: true)).where((s) => s.id == q.khataId).firstOrNull?.name ?? '';
  if (!context.mounted) return;
  await shareSlip(context, agQuoteSlipData(q, shopName: shop.name, shopPhone: shop.phone, khata: khata),
      fallbackText: agQuoteText(q, shopName: shop.name, khata: khata), whatsappPhone: q.phone.isEmpty ? null : q.phone);
}

/// Saari quotations. "Sale banao" = Sale screen par wahi items aur rate; bill save hote hi yahan number aa jata hai.
/// [pick] = Sale screen se khula: chuni hui quotation wapas jati hai.
class AgQuotesScreen extends StatefulWidget {
  const AgQuotesScreen({super.key, this.pick = false});
  final bool pick;

  @override
  State<AgQuotesScreen> createState() => _AgQuotesScreenState();
}

class _AgQuotesScreenState extends State<AgQuotesScreen> {
  List<AgQuote>? _all;
  String _q = '';
  bool _sold = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await AgRecordsRepository.instance.quotes();
    if (mounted) setState(() => _all = l);
  }

  Future<void> _sale(AgQuote q) async {
    if (q.sold &&
        !await agConfirm(
            context,
            Loc.t('Already billed', 'بل بن چکا ہے'),
            Loc.t('Bill ${q.invoice} was made from this quotation. Make another one?',
                'اس کوٹیشن کا بل ${q.invoice} بن چکا ہے۔ ایک اور بنائیں؟'),
            Loc.t('Make another', 'اور بنائیں'))) {
      return;
    }
    if (!mounted) return;
    if (widget.pick) return Navigator.of(context).pop(q);
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SaleScreen(fromAgQuote: q)));
    _load();
  }

  Future<void> _delete(AgQuote q) async {
    if (!await agConfirm(context, Loc.t('Delete quotation?', 'کوٹیشن حذف کریں؟'),
        '${q.number}  •  ${slipMoney(q.totals.total)}', Loc.t('Delete', 'حذف'),
        danger: true)) {
      return;
    }
    await AgRecordsRepository.instance.deleteQuote(q);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final t = _q.trim().toLowerCase();
    final list = [
      for (final q in _all ?? const <AgQuote>[])
        if (q.sold == _sold && (t.isEmpty || '${q.customer} ${q.number} ${q.note}'.toLowerCase().contains(t))) q,
    ];
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Quotations', 'کوٹیشن')),
      floatingActionButton: widget.pick
          ? null
          : FloatingActionButton.extended(
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SaleScreen(quoteMode: true)));
                _load();
              },
              icon: const Icon(Icons.add),
              label: Text(Loc.t('New Quotation', 'نئی کوٹیشن')),
            ),
      body: _all == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: TextField(
                      decoration: agDec(Loc.t('Customer or quotation no', 'گاہک یا کوٹیشن نمبر'), icon: Icons.search),
                      onChanged: (v) => setState(() => _q = v),
                    ),
                  ),
                  AgChips<bool>(
                    options: [(false, Loc.t('Open', 'باقی')), (true, Loc.t('Billed', 'بل بن گیا'))],
                    selected: _sold,
                    onTap: (v) => setState(() => _sold = v),
                  ),
                  Expanded(
                    child: list.isEmpty
                        ? AgEmpty(
                            Loc.t('No quotation here.\nA quotation does not change stock, khata or cash.',
                                'یہاں کوئی کوٹیشن نہیں۔\nکوٹیشن سے سٹاک، کھاتہ یا کیش نہیں بدلتا۔'),
                            icon: Icons.request_quote_outlined)
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 96), children: [for (final q in list) _card(p, q)]),
                  ),
                ]),
              ),
            ),
    );
  }

  Widget _card(AppPalette p, AgQuote q) {
    final old = !q.sold && q.expired(DateTime.now());
    return AgCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(q.customer.trim().isEmpty ? Loc.t('Walk-in customer', 'عام گاہک') : q.customer,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.textDark)),
          ),
          Text(slipMoney(q.totals.total), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: p.teal)),
        ]),
        const SizedBox(height: 4),
        Text(
          [
            q.number,
            slipDate(DateTime.fromMillisecondsSinceEpoch(q.createdAt)),
            Loc.t('${q.lines.length} items', '${q.lines.length} آئٹم'),
            if (q.note.isNotEmpty) q.note,
          ].join('  •  '),
          style: TextStyle(fontSize: 12.5, color: p.textMuted),
        ),
        if (q.sold)
          Text('${Loc.t('Bill', 'بل')}: ${q.invoice}',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.teal))
        else if (q.validTill case final v?)
          Text(
              old
                  ? Loc.t('Rates expired on ${slipDate(v)}', 'ریٹ کی تاریخ ${slipDate(v)} کو ختم ہو گئی')
                  : Loc.t('Rates valid till ${slipDate(v)}', 'ریٹ ${slipDate(v)} تک قائم'),
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: old ? p.red : p.textMuted)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Builder(
              builder: (ctx) => OutlinedButton.icon(
                onPressed: () => agShareQuote(ctx, q),
                icon: const Icon(Icons.share_outlined, size: 18),
                label: Text(Loc.t('Send', 'بھیجیں')),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _sale(q),
              icon: const Icon(Icons.point_of_sale, size: 18),
              label: Text(Loc.t('Make sale', 'سیل بنائیں')),
            ),
          ),
          IconButton(
              tooltip: Loc.t('Delete', 'حذف'), onPressed: () => _delete(q), icon: Icon(Icons.delete_outline, color: p.red)),
        ]),
      ]),
    );
  }
}
