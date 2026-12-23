import '../models/product.dart';
import '../models/sale.dart';
import 'rate_mode.dart';

/// Exchange mein naye item ka rate (fi unit):
///  * usi article ka doosra size / rang aur rate dono ka ek: customer ne jitna diya tha wohi (bill ka discount ya
///    Sale rate barqarar), is liye farq 0;
///  * warna bill jis rate par bani thi (wholesale / shopkeeper / retail) us hisaab se naye item ka rate.
/// [lineSum] = asal bill ki saari lines ka jor (discount se pehle).
double exchangeRate({
  required Sale sale,
  required SaleItem old,
  required double lineSum,
  required Product? oldProduct,
  required Product newItem,
  required bool sameArticle,
}) {
  final mode = RateMode.values.firstWhere((m) => m.name == sale.saleType, orElse: () => RateMode.retail);
  double rate(Product p) {
    final r = basePriceFor(p, mode);
    return r > 0 ? r : p.salePrice;
  }

  if (sameArticle && oldProduct != null && old.qty > 0 && old.unit == newItem.unit && rate(oldProduct) == rate(newItem)) {
    return old.amount / old.qty * (lineSum > 0.009 ? sale.total / lineSum : 1.0);
  }
  return rate(newItem);
}
