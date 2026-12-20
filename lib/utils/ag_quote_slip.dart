import '../models/ag_records.dart';
import 'slip_pdf_data.dart';

/// Quotation ka PDF aur saada text — PURE. Neeche saaf likha ke ye bill nahi.
const String quoteFooter = 'یہ صرف تخمینہ ہے، بل نہیں۔';

SlipPdfData agQuoteSlipData(AgQuote q, {String shopName = '', String shopPhone = '', String khata = ''}) {
  final t = q.totals;
  return SlipPdfData(
    title: 'QUOTATION',
    shopName: shopName,
    shopPhone: shopPhone,
    partyName: q.customer,
    meta: [
      SlipKv('Quotation no', q.number, bold: true),
      SlipKv('Date', slipDate(DateTime.fromMillisecondsSinceEpoch(q.createdAt))),
      if (khata.isNotEmpty) SlipKv('Khata', khata),
      if (q.validTill case final v?) SlipKv('Rates valid till', slipDate(v)),
      if (q.note.isNotEmpty) SlipKv('Note', q.note),
    ],
    blocks: [
      SlipBlock(
        headers: const ['Item', 'Qty', 'Rate', 'Amount'],
        weights: const [3.2, 1.3, 1.1, 1.3],
        rows: [
          for (final l in q.lines)
            [l.itemName, '${slipQty(l.qty)}${l.unit.isEmpty ? '' : ' ${l.unit}'}', slipRate(l.unitPrice), slipMoney(l.amount)],
        ],
        lines: [
          if (t.discount > 0.009) ...[
            SlipKv('Subtotal', slipMoney(t.subtotal)),
            SlipKv('Discount', '- ${slipMoney(t.discount)}'),
          ],
          SlipKv('Total', slipMoney(t.total), bold: true),
        ],
      ),
    ],
    footer: quoteFooter,
  );
}

String agQuoteText(AgQuote q, {String shopName = '', String khata = ''}) {
  final t = q.totals;
  return [
    shopName.trim().isEmpty ? 'QUOTATION' : '${shopName.trim()} - QUOTATION',
    '${q.number}  ${slipDate(DateTime.fromMillisecondsSinceEpoch(q.createdAt))}',
    if (q.customer.trim().isNotEmpty) q.customer.trim(),
    if (khata.isNotEmpty) 'Khata: $khata',
    '',
    for (final l in q.lines)
      '${l.itemName}  ${slipQty(l.qty)}${l.unit.isEmpty ? '' : ' ${l.unit}'} x ${slipRate(l.unitPrice)} = ${slipMoney(l.amount)}',
    '',
    if (t.discount > 0.009) 'Discount: - ${slipMoney(t.discount)}',
    'Total: ${slipMoney(t.total)}',
    if (q.validTill case final v?) 'Rates valid till ${slipDate(v)}',
    if (q.note.isNotEmpty) q.note,
    quoteFooter,
  ].join('\n');
}
