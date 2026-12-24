import 'dart:convert';

import '../models/shoe.dart';
import '../services/session.dart';
import 'user_repository.dart';

/// Dukaandar ke apne rang aur size (naye article ke form mein "+ Naya rang" / "+ Naya size"). app_settings ki ek row
/// (JSON), saare devices par sync. Har qism ke maal (joota / garments) ki list alag.
class ArticleOptions {
  ArticleOptions._();
  static const settingKey = 'article_options';
  static const color = 'c';
  static const size = 's';

  static String get _tag => ShoeTag.prefix;

  static List<Map<String, Object?>> _parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final d = jsonDecode(raw);
      return d is List
          ? [
              for (final x in d)
                if (x is Map && '${x['n'] ?? ''}'.trim().isNotEmpty) {'t': '${x['t']}', 'k': '${x['k']}', 'n': '${x['n']}'.trim()},
            ]
          : [];
    } catch (_) {
      return [];
    }
  }

  static Future<List<Map<String, Object?>>> _read() async => _parse(await UserRepository.instance.getSetting(settingKey));
  static Future<void> _write(List<Map<String, Object?>> l) => UserRepository.instance.setSetting(settingKey, jsonEncode(l));

  static bool _is(Map<String, Object?> x, String kind, String name) =>
      x['t'] == _tag && x['k'] == kind && '${x['n']}'.toLowerCase() == name.toLowerCase();

  static Future<List<String>> list(String kind) async {
    final l = [for (final x in await _read()) if (x['t'] == _tag && x['k'] == kind) '${x['n']}'];
    l.sort(kind == size ? compareSizes : (a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return l;
  }

  /// Likha hua -> naam. Ek se zyada comma se. "Free Size" jaisa size ek hi rehta hai (FREE-SIZE), "40 41" do.
  static List<String> parse(String kind, String input) {
    if (kind == color) return [for (final c in parseColors(input)) c.replaceAll(RegExp(r'\s+'), ' ')];
    final parts = [
      for (final raw in input.replaceAll(RegExp(r'\s*[-–]\s*'), '-').split(','))
        raw.trim().split(RegExp(r'\s+')).every((w) => RegExp(r'^([\d.]+(-[\d.]+)?|[A-Za-z]{1,3}|\d[A-Za-z]{1,2})$').hasMatch(w))
            ? raw.trim()
            : raw.trim().replaceAll(RegExp(r'\s+'), '-'),
    ];
    return parseSizes(parts.join(','));
  }

  /// Sirf naye yaad hote hain (dohre nahi). Settings cloud par sirf admin / manager likh sakte hain.
  static Future<void> add(String kind, List<String> names) async {
    if (!Session.isAdminOrManager) return;
    final l = await _read();
    final before = l.length;
    for (final n in names) {
      if (n.trim().isNotEmpty && !l.any((x) => _is(x, kind, n))) l.add({'t': _tag, 'k': kind, 'n': n});
    }
    if (l.length != before) await _write(l);
  }

  /// Sirf list se hat-ta hai; bane hue articles waise hi rehte hain.
  static Future<void> remove(String kind, String name) async {
    final l = await _read();
    final left = [for (final x in l) if (!_is(x, kind, name)) x];
    if (left.length != l.length) await _write(left);
  }
}
