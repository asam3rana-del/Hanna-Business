import 'package:flutter/material.dart';

import '../db/ag_lots_repository.dart';
import '../db/stock_adjustment_repository.dart';
import '../models/agri.dart' show fmtQty, fmtRs;
import '../models/product.dart';
import '../services/business_type.dart';
import '../services/permissions.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipDate;
import '../widgets/ag_ui.dart';

/// Batch war: kaunsa spray / beej expire ho chuka ya [agExpiryWarnDays] din mein hone wala hai, kitna bacha hai.
class AgExpiryScreen extends StatefulWidget {
  const AgExpiryScreen({super.key});

  @override
  State<AgExpiryScreen> createState() => _AgExpiryScreenState();
}

class _AgExpiryScreenState extends State<AgExpiryScreen> {
  List<AgExpiryRow>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await AgLotsRepository.instance.expiring();
      if (mounted) setState(() => _rows = r);
    } catch (e) {
      if (mounted) setState(() => _error = agError(e));
    }
  }

  double _value(AgExpiryRow r) => r.left * r.product.fromPrimaryUnitRate(r.product.cost, _unit(r.product));
  String _unit(Product p) => p.smallestUnitName();

  Future<void> _waste(AgExpiryRow r) async {
    final ok = await agConfirm(
        context,
        Loc.t('Remove from stock?', 'سٹاک سے نکالیں؟'),
        Loc.t(
            '${r.product.name}\n${fmtQty(r.left)} ${_unit(r.product)} will be written as damaged (loss).\n\nIf the company takes it back, use Purchase return instead.',
            '${r.product.name}\n${fmtQty(r.left)} ${_unit(r.product)} ضائع (نقصان) لکھا جائے گا۔\n\nاگر کمپنی واپس لے تو خریداری کی واپسی استعمال کریں۔'),
        Loc.t('Remove', 'نکالیں'),
        danger: true);
    if (!ok || !mounted) return;
    try {
      await StockAdjustmentRepository.instance.save(r.product.barcode, AdjustmentKind.damage, r.left,
          note: ['Expired', if (r.lot != null) r.lot!.label].join(' '));
      // Batch ki miqdar bhi utni kam: aane wala kam maal kisi aur batch se na kate.
      if (r.lot case final l?) {
        final rest = l.qty - r.left;
        await AgLotsRepository.instance.save(rest > 1e-6 ? l.copyWith(qty: rest) : l.copyWith(deleted: true));
      }
    } catch (e) {
      if (mounted) agToast(context, e is StockAdjustmentException ? e.message : agError(e));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final rows = _rows;
    final cost = Session.isAdminOrManager;
    final gone = [for (final r in rows ?? const <AgExpiryRow>[]) if (r.daysLeft < 0) r];
    final soon = [for (final r in rows ?? const <AgExpiryRow>[]) if (r.daysLeft >= 0) r];
    String sum(List<AgExpiryRow> l) =>
        cost ? '${l.length}  •  Rs ${fmtRs(l.fold(0.0, (a, r) => a + _value(r)).roundToDouble())}' : '${l.length}';
    return Scaffold(
      backgroundColor: p.bg,
      appBar: agBar(Loc.t('Expiry Report', 'ایکسپائری رپورٹ')),
      body: _error != null
          ? AgEmpty(_error!, icon: Icons.error_outline)
          : rows == null
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(padding: const EdgeInsets.all(14), children: [
                        AgFigures([
                          (Loc.t('Expired', 'ایکسپائر ہو چکا'), sum(gone), p.red),
                          (Loc.t('Within $agExpiryWarnDays days', '$agExpiryWarnDays دن کے اندر'), sum(soon), p.amber),
                        ]),
                        const SizedBox(height: 12),
                        if (rows.isEmpty)
                          AgEmpty(
                              Business.isAgency
                                  ? Loc.t('Nothing is expiring.\nExpiry is asked when you save a purchase.', 'کچھ ایکسپائر نہیں ہو رہا۔\nخریداری محفوظ کرتے وقت ایکسپائری پوچھی جاتی ہے۔')
                                  : Loc.t('Nothing is expiring.\nBatch and expiry are asked when you save a purchase of sprays or seed.',
                                  'کچھ ایکسپائر نہیں ہو رہا۔\nسپرے یا بیج کی خریداری محفوظ کرتے وقت بیچ اور ایکسپائری پوچھی جاتی ہے۔'),
                              icon: Icons.verified_outlined),
                        for (final r in rows) _card(p, r, cost),
                      ]),
                    ),
                  ),
                ),
    );
  }

  Widget _card(AppPalette p, AgExpiryRow r, bool cost) {
    final c = r.daysLeft < 0 ? p.red : p.amber;
    return AgCard(
      border: c.withValues(alpha: 0.5),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.product.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
            const SizedBox(height: 2),
            Text(
                [
                  '${fmtQty(r.left)} ${agU(_unit(r.product))}',
                  if (r.lot != null && r.lot!.batch.isNotEmpty) '${Loc.t('Batch', 'بیچ')} ${r.lot!.batch}',
                  if (cost) 'Rs ${fmtRs(_value(r).roundToDouble())}',
                ].join('  •  '),
                style: TextStyle(fontSize: 12.5, color: p.textMuted)),
            const SizedBox(height: 2),
            Text(
                '${slipDate(r.expiry)}  •  ${r.daysLeft < 0 ? Loc.t('expired ${-r.daysLeft} days ago', '${-r.daysLeft} دن پہلے ایکسپائر') : Loc.t('${r.daysLeft} days left', '${r.daysLeft} دن باقی')}',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: c)),
          ]),
        ),
        if (r.daysLeft < 0 && Permissions.can('stock_adjustment'))
          TextButton(onPressed: () => _waste(r), child: Text(Loc.t('Remove', 'نکالیں'), style: TextStyle(color: p.red))),
      ]),
    );
  }
}
