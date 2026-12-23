import 'dart:convert';

import '../services/session.dart';
import 'user_repository.dart';

/// Dukaandar ki apni categories (Expenses aur Cash In / Cash Out). Pehle se bani koi list nahi: "+ Nayi category" se
/// banti hain. app_settings ki ek row (JSON), saare devices par sync.
///
/// Jo rows app khud likhti hai (repairing, commission, opening cash) un ke naam CashCategories mein hain, yahan nahi.
enum MoneyKind {
  /// Cash Out: asal kharcha (munafa kam karta hai).
  expense,

  /// Cash In: kamai (munafe mein judti hai) — kiraya wasool, commission.
  income,

  /// Malik ka apna paisa: In = dukaan mein dala, Out = ghar ke liye nikala. Munafe par asar nahi, Balance Sheet mein alag.
  owner,

  /// Sirf lena dena (bank mein transfer, udhaar pakra): munafe par asar nahi.
  other,
}

class MoneyCategory {
  const MoneyCategory(this.name, this.kind, {required this.cashIn});
  final String name;
  final MoneyKind kind;

  /// true = Cash In ki category, false = Cash Out / kharcha.
  final bool cashIn;

  /// Is taraf kaunsi qismen ho sakti hain (pehli = default).
  static List<MoneyKind> kindsFor({required bool cashIn}) =>
      cashIn ? const [MoneyKind.income, MoneyKind.owner, MoneyKind.other] : const [MoneyKind.expense, MoneyKind.owner, MoneyKind.other];

  /// ':' aur '|' nahi: cash row ke matn mein "Income:" / "Owner:" se Reports hisaab lagati hain.
  static String clean(String raw) => raw.replaceAll(RegExp(r'[:|]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  Map<String, Object?> toJson() => {'n': name, 'k': kind.name, 'in': cashIn};

  static MoneyCategory? fromJson(Object? j) {
    if (j is! Map) return null;
    final name = clean('${j['n'] ?? ''}');
    final cashIn = j['in'] == true;
    final kind = MoneyKind.values.where((k) => k.name == j['k']).firstOrNull;
    if (name.isEmpty || kind == null || !kindsFor(cashIn: cashIn).contains(kind)) return null;
    return MoneyCategory(name, kind, cashIn: cashIn);
  }
}

class MoneyCategories {
  MoneyCategories._();
  static const settingKey = 'money_categories';

  /// Cashier ki banai hui: sirf isi device par, sync nahi. (Settings cloud par sirf admin / manager likh sakte hain;
  /// cashier ki entry server rad karta.) Kharcha khud apni category ke naam ke saath sync hota hai.
  static const localKey = 'money_categories_local';

  static List<MoneyCategory> parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final d = jsonDecode(raw);
      return d is List ? [for (final x in d) if (MoneyCategory.fromJson(x) case final c?) c] : const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<List<MoneyCategory>> _read(String key) async => parse(await UserRepository.instance.getSetting(key));

  static Future<List<MoneyCategory>> all() async {
    final shared = await _read(settingKey);
    return [...shared, for (final c in await _read(localKey)) if (!shared.any((x) => _same(x, c.name, c.cashIn))) c];
  }

  /// Naam se tarteeb.
  static Future<List<MoneyCategory>> list({required bool cashIn, Set<MoneyKind>? kinds}) async =>
      (await all()).where((c) => c.cashIn == cashIn && (kinds == null || kinds.contains(c.kind))).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  static bool _same(MoneyCategory a, String name, bool cashIn) => a.cashIn == cashIn && a.name.toLowerCase() == name.toLowerCase();

  static Future<void> _write(String key, List<MoneyCategory> l) =>
      UserRepository.instance.setSetting(key, jsonEncode([for (final c in l) c.toJson()]));

  static Future<MoneyCategory> add(String rawName, MoneyKind kind, {required bool cashIn}) async {
    final name = MoneyCategory.clean(rawName);
    if (name.isEmpty) throw ArgumentError('Category ka naam likhein');
    if (!MoneyCategory.kindsFor(cashIn: cashIn).contains(kind)) throw ArgumentError('Ye qism is taraf nahi ho sakti');
    if ((await all()).any((c) => _same(c, name, cashIn))) throw ArgumentError('"$name" pehle se maujood hai');
    final c = MoneyCategory(name, kind, cashIn: cashIn);
    final key = Session.isAdminOrManager ? settingKey : localKey;
    await _write(key, [...await _read(key), c]);
    return c;
  }

  /// Sirf list se hatti hai; purani entries waisi hi rehti hain.
  static Future<void> remove(MoneyCategory c) async {
    for (final key in const [settingKey, localKey]) {
      final l = await _read(key);
      final left = [for (final x in l) if (!_same(x, c.name, c.cashIn)) x];
      if (left.length != l.length) await _write(key, left);
    }
  }
}
