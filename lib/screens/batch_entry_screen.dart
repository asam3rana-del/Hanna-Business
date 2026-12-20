import 'package:flutter/material.dart';

import '../db/ag_lots_repository.dart';
import '../models/ag_lots.dart';
import '../models/agri.dart' show fmtQty;
import '../models/product.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/ag_ui.dart';

/// Kharidari ke foran baad: har spray / beej ka batch number aur expiry. Chhor bhi sakte hain, baad mein item par
/// tap kar ke likh lein.
class BatchEntryScreen extends StatefulWidget {
  const BatchEntryScreen({super.key, required this.billNo, required this.items});

  final String billNo;

  /// (item, sab se chhoti unit mein kitna aaya)
  final List<(Product, double)> items;

  @override
  State<BatchEntryScreen> createState() => _BatchEntryScreenState();
}

class _Row {
  _Row(this.product, this.qty, [this.old])
      : batch = TextEditingController(text: old?.batch ?? ''),
        expiry = old?.expiry ?? '';
  final Product product;
  final double qty;
  final AgLot? old;
  final TextEditingController batch;
  String expiry;
}

class _BatchEntryScreenState extends State<BatchEntryScreen> {
  List<_Row>? _rows;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Bill edit: jo batch pehle likhe thay wahi bhare hue.
    final old = await AgLotsRepository.instance.ofPurchase(widget.billNo);
    final rows = <_Row>[];
    for (final (p, q) in widget.items) {
      final mine = old.where((l) => l.barcode == p.barcode).toList();
      if (mine.length <= 1) {
        rows.add(_Row(p, q, mine.firstOrNull));
      } else {
        rows.addAll([for (final l in mine) _Row(p, l.qty, l)]);
      }
    }
    if (mounted) setState(() => _rows = rows);
  }

  @override
  void dispose() {
    for (final r in _rows ?? const <_Row>[]) {
      r.batch.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final repo = AgLotsRepository.instance;
    try {
      for (final r in _rows!) {
        final b = r.batch.text.trim();
        if (b.isEmpty && r.expiry.isEmpty) {
          if (r.old != null) await repo.save(r.old!.copyWith(deleted: true));
        } else if (r.old != null) {
          await repo.save(r.old!.copyWith(qty: r.qty, batch: b, expiry: r.expiry));
        } else {
          await repo.add(
              barcode: r.product.barcode, qty: r.qty, batch: b, expiry: r.expiry, purchase: widget.billNo);
        }
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        agToast(context, agError(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Batch & Expiry', 'بیچ اور ایکسپائری'), actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: Text(Loc.t('Skip', 'چھوڑیں'), style: const TextStyle(color: Colors.white))),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _saving || _rows == null ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(Loc.t('Save', 'محفوظ کریں')),
          ),
        ),
      ),
      body: _rows == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(padding: const EdgeInsets.all(14), children: [
                  Text(
                      Loc.t('Purchase saved. Write batch number and expiry from the pack — the app then sells the oldest batch first and stops expired stock.',
                          'خریداری محفوظ ہو گئی۔ پیک سے بیچ نمبر اور ایکسپائری لکھیں — ایپ پرانا بیچ پہلے بیچے گی اور ایکسپائر مال روک دے گی۔'),
                      style: TextStyle(color: p.textMuted)),
                  const SizedBox(height: 12),
                  for (final r in _rows!)
                    AgCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.product.name,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.textDark)),
                        Text('${fmtQty(r.qty)} ${agU(r.product.smallestUnitName())}',
                            style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(
                              child: TextField(
                                  controller: r.batch,
                                  textCapitalization: TextCapitalization.characters,
                                  decoration: agDec(Loc.t('Batch no.', 'بیچ نمبر')))),
                          const SizedBox(width: 10),
                          Expanded(child: AgExpiryField(r.expiry, (v) => setState(() => r.expiry = v))),
                        ]),
                      ]),
                    ),
                ]),
              ),
            ),
    );
  }
}
