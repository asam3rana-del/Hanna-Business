import 'bill_text.dart';
import '../db/sale_repository.dart' show SaleLine;

/// One printed bill row (sale ya purchase dono ke liye).
class BillItem {
  final String name;
  final double qty;
  final String unit;
  final double rate;
  final double amount;
  const BillItem({required this.name, required this.qty, required this.unit, required this.rate, required this.amount});
}

/// Bill Preview / Print / WhatsApp ka saara data ek jagah.
/// Kotlin BillPreviewActivity ke intent extras ka Dart version.
class BillDoc {
  final bool isPurchase;
  final String shopName;
  final String shopOwner;
  final String shopPhone;
  final String receiptFooter;

  /// Invoice no (sale) ya Bill no (purchase).
  final String ref;
  final String partyName;
  final String partyPhone;
  final int? partyId;
  final DateTime date;
  final List<BillItem> items;
  final double subtotal;
  final double discount;
  final double total;
  final double paid;
  final String paymentMethod;

  /// Thekedar ki site ('' = nahi likhi jati).
  final String site;

  /// Agri: fasal khate ka naam ('' = nahi likha jata).
  final String khata;

  /// Items ke neeche: har spray / beej ka batch + expiry, dealer licence number.
  final List<String> notes;

  const BillDoc({
    required this.isPurchase,
    required this.ref,
    required this.date,
    required this.items,
    required this.subtotal,
    required this.discount,
    required this.total,
    required this.paid,
    this.shopName = '',
    this.shopOwner = '',
    this.shopPhone = '',
    this.receiptFooter = '',
    this.partyName = '',
    this.partyPhone = '',
    this.partyId,
    this.paymentMethod = 'Cash',
    this.site = '',
    this.khata = '',
    this.notes = const [],
  });

  double get balance => total - paid;

  BillDoc copyWith({String? shopName, String? shopOwner, String? shopPhone, String? receiptFooter, String? partyPhone, String? site, String? khata, List<String>? notes}) => BillDoc(
        isPurchase: isPurchase,
        ref: ref,
        date: date,
        items: items,
        subtotal: subtotal,
        discount: discount,
        total: total,
        paid: paid,
        shopName: shopName ?? this.shopName,
        shopOwner: shopOwner ?? this.shopOwner,
        shopPhone: shopPhone ?? this.shopPhone,
        receiptFooter: receiptFooter ?? this.receiptFooter,
        partyName: partyName,
        partyPhone: partyPhone ?? this.partyPhone,
        partyId: partyId,
        paymentMethod: paymentMethod,
        site: site ?? this.site,
        khata: khata ?? this.khata,
        notes: notes ?? this.notes,
      );

  /// Plain 32-column text (Copy / WhatsApp).
  String toText({double? netBalance}) {
    if (isPurchase) {
      return buildPurchaseBillText(
        shopName: shopName,
        shopOwner: shopOwner,
        shopPhone: shopPhone,
        billNo: ref,
        date: date,
        supplier: partyName,
        lines: [for (final i in items) (name: i.name, qty: i.qty, unit: i.unit, unitCost: i.rate, amount: i.amount)],
        subtotal: subtotal,
        discount: discount,
        total: total,
        paid: paid,
        paymentMethod: paymentMethod,
        netBalance: netBalance,
      );
    }
    return buildSaleBillText(
      shopName: shopName,
      shopOwner: shopOwner,
      shopPhone: shopPhone,
      invoice: ref,
      date: date,
      customer: partyName,
      site: site,
      khata: khata,
      notes: notes,
      lines: [
        for (final i in items)
          SaleLine(itemName: i.name, barcode: '', qty: i.qty, unit: i.unit, unitPrice: i.rate, cost: 0, amount: i.amount),
      ],
      subtotal: subtotal,
      discount: discount,
      total: total,
      paid: paid,
      paymentMethod: paymentMethod,
      netBalance: netBalance,
    );
  }
}
