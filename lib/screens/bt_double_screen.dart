import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/agency_repository.dart';
import '../models/agency.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart' show slipMoney;
import '../widgets/ag_ui.dart';
import '../widgets/bt_ui.dart';

/// Laal patti: "ek order ke do bill ban gaye". Orders screen par sab se upar.
class BtDoubleBanner extends StatelessWidget {
  const BtDoubleBanner(this.list, {super.key, required this.onTap});
  final List<BtDouble> list;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return AgCard(
      border: p.red,
      onTap: onTap,
      child: Row(children: [
        Icon(Icons.warning_amber_rounded, color: p.red, size: 28),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(Loc.t('One order was billed twice', 'ایک آرڈر کے دو بل بن گئے'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: p.red)),
            Text(list.map((d) => d.order.shop).join(', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: p.textDark)),
          ]),
        ),
        Text(Loc.t('Check', 'دیکھیں'), style: TextStyle(fontWeight: FontWeight.w800, color: p.red)),
      ]),
    );
  }
}

/// Ek hi order ke do bill: do phone ne net ke baghair alag alag bana diye. Admin ek wapas kare, ya "dono sahi" kahe.
class BtDoubleScreen extends StatelessWidget {
  const BtDoubleScreen({super.key});

  static String _when(int at) => DateFormat('dd MMM, hh:mm a').format(DateTime.fromMillisecondsSinceEpoch(at));

  @override
  Widget build(BuildContext context) => BtLoader(
        load: () async {
          final repo = AgencyRepository.instance;
          final list = Session.isAdminOrManager ? await repo.doubleBills() : const <BtDouble>[];
          return (
            list,
            {
              for (final d in list)
                for (final b in d.bills)
                  if (b.link.loadId.isNotEmpty) b.link.loadId: (await repo.load(b.link.loadId))?.closed ?? false
            }
          );
        },
        builder: (context, data, reload) {
          final p = ThemeManager.palette;
          final (list, closed) = data;
          Future<void> back(BtDouble d, BtBillRow b) async {
            final ok = await agConfirm(
              context,
              Loc.t('Return bill ${b.invoice}?', 'بل ${b.invoice} واپس کریں؟'),
              [
                Loc.t('Its bottles go back into stock and ${slipMoney(b.total - b.paid)} udhaar is removed from ${d.order.shop}.',
                    'اس کا مال سٹاک میں واپس آئے گا اور ${d.order.shop} سے ${slipMoney(b.total - b.paid)} ادھار ہٹ جائے گا۔'),
                if (b.paid > 0.5)
                  Loc.t('${slipMoney(b.paid)} written as received on it is also reversed. If the shop really paid it, enter it again in Collection.',
                      'اس پر لکھی وصولی ${slipMoney(b.paid)} بھی الٹ ہو گی۔ اگر دکان نے واقعی یہ رقم دی ہے تو وصولی میں دوبارہ لکھیں۔'),
                if (closed[b.link.loadId] ?? false)
                  Loc.t('This van is already settled — check its account again after this.', 'اس گاڑی کا حساب بند ہو چکا ہے — اس کے بعد گاڑی کا حساب دوبارہ دیکھیں۔'),
              ].join('\n\n'),
              Loc.t('Return bill', 'بل واپس'),
              danger: true,
            );
            if (!ok || !context.mounted) return;
            if (await btTry(context, () => AgencyRepository.instance.returnDouble(d, b.invoice)) && context.mounted) {
              agToast(context, Loc.t('Bill ${b.invoice} returned', 'بل ${b.invoice} واپس ہو گیا'));
            }
            await reload();
          }

          Future<void> both(BtDouble d) async {
            if (!await agConfirm(context, Loc.t('Both bills are correct?', 'دونوں بل صحیح ہیں؟'),
                    Loc.t('${d.order.shop} really got the goods twice. Both bills stay and this warning goes away.', '${d.order.shop} کو واقعی دو دفعہ مال ملا۔ دونوں بل رہیں گے اور یہ وارننگ ہٹ جائے گی۔'), Loc.t('Yes, both', 'جی، دونوں')) ||
                !context.mounted) {
              return;
            }
            await btTry(context, () => AgencyRepository.instance.keepBoth(d));
            await reload();
          }

          return Scaffold(
            backgroundColor: p.bg,
            appBar: agBar(Loc.t('One order, two bills', 'ایک آرڈر، دو بل')),
            body: list.isEmpty
                ? AgEmpty(Loc.t('No order has two bills.', 'کسی آرڈر کے دو بل نہیں۔'), icon: Icons.verified_outlined)
                : btBody([
                    Text(
                        Loc.t('Two phones billed the same order without internet. Ask which delivery really happened, then return the other bill.',
                            'دو فون نے نیٹ کے بغیر ایک ہی آرڈر کا بل بنا دیا۔ پوچھیں کہ مال اصل میں کس نے دیا، پھر دوسرا بل واپس کریں۔'),
                        style: TextStyle(fontSize: 14, height: 1.4, color: p.textDark)),
                    const SizedBox(height: 10),
                    for (final d in list)
                      AgCard(
                        border: p.red,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(d.order.shop, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: p.textDark)),
                          for (final b in d.bills) ...[
                            const Divider(height: 18),
                            Row(children: [
                              Expanded(child: Text('${Loc.t('Bill', 'بل')} ${b.invoice}', style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark))),
                              Text(slipMoney(b.total), style: TextStyle(fontWeight: FontWeight.w900, color: p.textDark)),
                            ]),
                            Text(
                                [
                                  if (b.link.by.isNotEmpty) b.link.by,
                                  _when(b.at),
                                  Loc.t('received ${slipMoney(b.paid)}', 'وصول ${slipMoney(b.paid)}'),
                                  if (b.link.loadId.isNotEmpty) Loc.t('from van', 'گاڑی سے'),
                                ].join('  •  '),
                                style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                            if (Session.isAdmin)
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(foregroundColor: p.red),
                                  onPressed: () => back(d, b),
                                  icon: const Icon(Icons.undo, size: 18),
                                  label: Text(Loc.t('Return this bill', 'یہ بل واپس کریں')),
                                ),
                              ),
                          ],
                          const Divider(height: 18),
                          if (!Session.isAdmin) Text(Loc.t('Only Admin can return a bill.', 'بل صرف ایڈمن واپس کر سکتا ہے۔'), style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                          TextButton(onPressed: () => both(d), child: Text(Loc.t('Both are correct', 'دونوں صحیح ہیں'))),
                        ]),
                      ),
                  ], onRefresh: reload),
          );
        },
      );
}
