import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mirrors Loc.kt — chhota sa English/Urdu helper.
/// Istemal: `Loc.t('Item Name', 'آئٹم کا نام')`
/// Zabaan badalne par [language] notifier fire hota hai, aur MaterialApp
/// dobara build hota hai (Android ke bar-khilaf live refresh milta hai).
class Loc {
  Loc._();

  static const _key = 'language';
  static final ValueNotifier<String> language = ValueNotifier<String>('en');

  static bool get isUrdu => language.value == 'ur';

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    language.value = p.getString(_key) ?? 'en';
  }

  static Future<void> setLanguage(String lang) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, lang);
    language.value = lang;
  }

  /// Screens mein rate ke naam "Retail / Wholesale / Contractor" likhe hain; har karobar mein apne lafz
  /// (Business.load se set): hardware "Contractor", agri "Cash / Dealer / Udhaar", baqi "Shopkeeper".
  static List<(String, String)> terms = hardwareTerms;

  static const hardwareTerms = [('SHOPKEEPER RATE', 'CONTRACTOR RATE')];
  static const shopTerms = [('Contractor', 'Shopkeeper'), ('contractor', 'shopkeeper'), ('ٹھیکیدار', 'دکاندار')];
  static const agriTerms = [
    ('Contractor', 'Udhaar'), ('contractor', 'udhaar'), ('SHOPKEEPER RATE', 'UDHAAR RATE'), ('Shopkeeper', 'Udhaar'),
    ('Retail', 'Cash'), ('RETAIL', 'CASH'), ('Wholesale', 'Dealer'), ('WHOLESALE', 'DEALER'), ('wholesale rate', 'dealer rate'),
    ('ٹھیکیدار', 'ادھار'), ('دکاندار ریٹ', 'ادھار ریٹ'), ('ریٹیل', 'نقد'), ('پرچون', 'نقد'), ('خوردہ', 'نقد'),
    ('ہول سیل', 'ڈیلر'), ('تھوک', 'ڈیلر'),
  ];

  /// [urdu] agar Urdu chuni ho, warna [english].
  static String t(String english, String urdu) {
    var s = isUrdu ? urdu : english;
    for (final (from, to) in terms) {
      s = s.replaceAll(from, to);
    }
    return s;
  }
}
