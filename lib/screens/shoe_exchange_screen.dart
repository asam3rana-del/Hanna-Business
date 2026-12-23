import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/sale_history_repository.dart';
import '../db/shoe_repository.dart';
import '../models/product.dart';
import '../models/sale.dart';
import '../models/shoe.dart';
import '../models/sized_kind.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/exchange_rate.dart';
import '../utils/loc.dart';

/// Size Exchange (joota badalna): bill chunein -> wapas aane wala joota -> naya size / color.
/// Purana joota stock mein wapas, naya nayi bill par; screen farq batati hai (lena hai / dena hai).
/// Sirf Admin (wapsi ka asool).
class ShoeExchangeScreen extends StatefulWidget {
  const ShoeExchangeScreen({super.key});

  @override
  State<ShoeExchangeScreen> createState() => _ShoeExchangeScreenState();
}

class _ShoeExchangeScreenState extends State<ShoeExchangeScreen> {
  final _invoiceCtrl = TextEditingController();
  final _findCtrl = TextEditingController();
  static final _time = DateFormat('d MMM, h:mm a');

  List<Sale> _sales = const [];
  Sale? _sale;
  List<SaleItem> _items = const [];
  SaleItem? _old;
  List<ShoeVariant> _variants = const [];
  ShoeVariant? _new;
  String _find = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadSales();
    ShoeRepository.instance.variants().then((v) {
      if (mounted) setState(() => _variants = v);
    });
  }

  @override
  void dispose() {
    _invoiceCtrl.dispose();
    _findCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSales() async {
    final list = await ShoeRepository.instance.recentShoeSales(query: _invoiceCtrl.text);
    if (mounted) setState(() => _sales = list);
  }

  Future<void> _pickSale(Sale s) async {
    final items = await SaleHistoryRepository.instance.itemsForInvoice(s.invoice);
    if (!mounted) return;
    setState(() {
      _sale = s;
      _items = items;
      _old = items.length == 1 ? items.first : null;
      _new = null;
      _find = '';
      _findCtrl.clear();
    });
  }

  ShoeVariant? _variantOf(String barcode) {
    for (final v in _variants) {
      if (v.product.barcode == barcode) return v;
    }
    return null;
  }

  /// Wapsi ki andaza qeemat (bill ke discount ke hisaab se) — asal raqam repository batati hai.
  double _estReturn() {
    final s = _sale, o = _old;
    if (s == null || o == null) return 0;
    final lineSum = _items.fold(0.0, (a, i) => a + i.amount);
    final scale = lineSum > 0.009 ? s.total / lineSum : 1.0;
    final per = o.qty > 0 ? o.amount / o.qty : 0.0;
    return per * scale;
  }

  /// Naye item ka rate (fi unit) — wohi hisaab jo bill save karte waqt lagta hai.
  double _newRate() {
    final s = _sale, o = _old, n = _new;
    if (s == null || o == null || n == null) return 0;
    final was = _variantOf(o.barcode);
    return exchangeRate(
        sale: s,
        old: o,
        lineSum: _items.fold(0.0, (a, i) => a + i.amount),
        oldProduct: was?.product,
        newItem: n.product,
        sameArticle: was?.articleKey == n.articleKey);
  }

  Future<void> _confirm() async {
    final s = _sale, o = _old, n = _new;
    if (s == null || o == null || o.id == null || n == null || _busy) return;
    setState(() => _busy = true);
    try {
      final r = await ShoeRepository.instance.exchange(invoice: s.invoice, saleItemId: o.id!, newItem: n.product);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          final p = ThemeManager.palette;
          final d = r.difference;
          final money = d.abs().round();
          return AlertDialog(
            title: Text(Loc.t('Exchange done', 'تبدیلی مکمل')),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${Loc.t('Returned', 'واپس')}: ${o.product}  —  Rs ${r.returnedTotal.round()}'),
              const SizedBox(height: 4),
              Text('${Loc.t('New bill', 'نیا بل')} #${r.newInvoice}: ${n.product.name}  —  Rs ${r.newTotal.round()}'),
              const SizedBox(height: 14),
              Text(
                r.onCredit
                    ? Loc.t('Adjusted in customer account (udhaar).', 'کسٹمر کے کھاتے میں ایڈجسٹ (ادھار)۔')
                    : d.abs() < 0.5
                        ? Loc.t('No difference — nothing to pay.', 'کوئی فرق نہیں — کچھ لینا دینا نہیں۔')
                        : d > 0
                            ? Loc.t('Take Rs $money from customer', 'کسٹمر سے Rs $money لیں')
                            : Loc.t('Give Rs $money back to customer', 'کسٹمر کو Rs $money واپس دیں'),
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w900, color: d > 0.5 && !r.onCredit ? p.teal : p.red),
              ),
            ]),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('OK', 'ٹھیک ہے')))],
          );
        },
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${Loc.t('Exchange not done — nothing changed', 'تبدیلی نہیں ہوئی — کچھ نہیں بدلا')}: ${'$e'.replaceFirst(RegExp(r'^(Bad state|Invalid argument\(s\)|Exception): '), '')}')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(Loc.t('Size Exchange', 'سائز تبدیلی')),
      ),
      bottomNavigationBar: _sale == null ? null : _summary(p),
      body: !Session.isAdmin
          ? Center(
              child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(Loc.t('Only Admin can exchange / return.', 'صرف ایڈمن تبدیلی / واپسی کر سکتا ہے۔'),
                  textAlign: TextAlign.center),
            ))
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: _sale == null ? _stepBill(p) : _stepItems(p),
              ),
            ),
    );
  }

  Widget _stepBill(AppPalette p) => ListView(padding: const EdgeInsets.all(16), children: [
        _title(p, '1', Loc.t('Choose the bill', 'بل چنیں')),
        TextField(
          controller: _invoiceCtrl,
          decoration: InputDecoration(
            hintText: Loc.t('Bill / invoice no.', 'بل / انوائس نمبر'),
            prefixIcon: const Icon(Icons.receipt_long_outlined),
            isDense: true,
            filled: true,
            fillColor: p.fieldFill,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onChanged: (_) => _loadSales(),
        ),
        const SizedBox(height: 10),
        if (_sales.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(SizedKind.t('No shoe bill found.', 'جوتوں کا کوئی بل نہیں ملا۔'),
                textAlign: TextAlign.center, style: TextStyle(color: p.textMuted)),
          ),
        for (final s in _sales)
          Card(
            elevation: 0,
            color: p.cardWhite,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
            child: ListTile(
              leading: const Icon(Icons.receipt_outlined),
              title: Text('#${s.invoice}', style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(_time.format(DateTime.fromMillisecondsSinceEpoch(s.createdAt))),
              trailing: Text('Rs ${s.total.round()}', style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
              onTap: () => _pickSale(s),
            ),
          ),
      ]);

  Widget _stepItems(AppPalette p) {
    final o = _old;
    final ov = o == null ? null : _variantOf(o.barcode);
    // Naye size ke options: pehle usi article ke doosre size / color, phir search se koi bhi juta.
    final same = ov == null
        ? const <ShoeVariant>[]
        : (_variants.where((v) => v.articleKey == ov.articleKey && v.product.barcode != ov.product.barcode).toList()
          ..sort((a, b) {
            final c = a.color.compareTo(b.color);
            return c != 0 ? c : compareSizes(a.size, b.size);
          }));
    final q = _find.trim().toLowerCase();
    final found = q.isEmpty
        ? const <ShoeVariant>[]
        : _variants
            .where((v) => v.product.barcode != o?.barcode && v.product.matchesQuery(q))
            .take(30)
            .toList();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
      Row(children: [
        Expanded(child: _title(p, '1', '${Loc.t('Bill', 'بل')} #${_sale!.invoice}')),
        TextButton(
            onPressed: () => setState(() {
                  _sale = null;
                  _old = null;
                  _new = null;
                }),
            child: Text(Loc.t('Change', 'بدلیں'))),
      ]),
      _title(p, '2', SizedKind.t('Which pair is coming back?', 'کون سا جوڑا واپس آ رہا ہے؟')),
      for (final i in _items)
        Card(
          elevation: 0,
          color: _old?.id == i.id ? p.savedHighlightBg : p.cardWhite,
          margin: const EdgeInsets.only(bottom: 6),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: _old?.id == i.id ? p.teal : p.border, width: _old?.id == i.id ? 2 : 1)),
          child: ListTile(
            dense: true,
            leading: Icon(_old?.id == i.id ? Icons.radio_button_checked : Icons.radio_button_off,
                color: _old?.id == i.id ? p.teal : p.textMuted),
            title: Text(i.product, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${_q(i.qty)} x Rs ${i.unitPrice.round()}'),
            onTap: () => setState(() {
              _old = i;
              _new = null;
            }),
          ),
        ),
      if (o != null) ...[
        _title(p, '3', Loc.t('New size / color', 'نیا سائز / رنگ')),
        if (same.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 8, children: [for (final v in same) _option(p, v, showArticle: false)]),
        const SizedBox(height: 10),
        TextField(
          controller: _findCtrl,
          decoration: InputDecoration(
            hintText: Loc.t('Other article — search name / size', 'دوسرا آرٹیکل — نام / سائز تلاش کریں'),
            prefixIcon: const Icon(Icons.search),
            isDense: true,
            filled: true,
            fillColor: p.fieldFill,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onChanged: (v) => setState(() => _find = v),
        ),
        if (found.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final v in found) _option(p, v, showArticle: true)]),
        ],
      ],
    ]);
  }

  Widget _option(AppPalette p, ShoeVariant v, {required bool showArticle}) {
    final sel = _new?.product.barcode == v.product.barcode;
    final out = v.stock <= 0;
    final label = [
      if (showArticle) v.article,
      if (v.color.isNotEmpty) v.color,
      SizedKind.current.sizeLabel(v.size),
    ].join(' ');
    return ChoiceChip(
      selected: sel,
      // Bina stock bhi exchange ho sakta hai (stock minus mein jayega).
      onSelected: (_) => setState(() => _new = v),
      label: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
        Text(out ? Loc.t('finished', 'ختم') : '${_q(v.stock)} ${Loc.t('in stock', 'موجود')} • Rs ${v.product.salePrice.round()}',
            style: TextStyle(fontSize: 11, color: out ? p.red : p.textMuted)),
      ]),
    );
  }

  Widget _summary(AppPalette p) {
    final o = _old, n = _new;
    final back = _estReturn();
    final price = _newRate();
    final d = price - back;
    final ready = o != null && n != null && !_busy;
    return SafeArea(
      child: Container(
        padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
        decoration: BoxDecoration(color: p.cardWhite, border: Border(top: BorderSide(color: p.border))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (o != null && n != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(child: Text('${Loc.t('Back', 'واپس')} ~Rs ${back.round()}  →  ${Loc.t('New', 'نیا')} Rs ${price.round()}')),
                Text(
                  d.abs() < 0.5
                      ? Loc.t('Even', 'برابر')
                      : d > 0
                          ? Loc.t('Take ~Rs ${d.round()}', 'لیں ~Rs ${d.round()}')
                          : Loc.t('Give ~Rs ${(-d).round()}', 'دیں ~Rs ${(-d).round()}'),
                  style: TextStyle(fontWeight: FontWeight.w900, color: d > 0.5 ? p.teal : p.red),
                ),
              ]),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), // rang theme se (dark mode mein bhi parhne layak)
            onPressed: ready ? _confirm : null,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.swap_horiz),
            label: Text(Loc.t('Exchange', 'تبدیل کریں')),
          ),
        ]),
      ),
    );
  }

  Widget _title(AppPalette p, String n, String t) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 10),
        child: Row(children: [
          CircleAvatar(radius: 12, backgroundColor: p.navy, child: Text(n, style: const TextStyle(color: Colors.white, fontSize: 12))),
          const SizedBox(width: 8),
          Flexible(child: Text(t, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: p.textDark))),
        ]),
      );
}

String _q(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
