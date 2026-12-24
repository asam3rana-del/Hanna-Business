import 'dart:convert';

import '../models/cloth.dart';
import '../services/session.dart';
import 'user_repository.dart';

/// Kapre ki dukaan ke apne rang (naye design ke form mein "+ Naya rang"). app_settings ki ek row (JSON), sync hoti hai.
class ClothColors {
  ClothColors._();
  static const settingKey = 'cloth_colors';

  static Future<List<String>> list() async {
    final raw = await UserRepository.instance.getSetting(settingKey);
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final d = jsonDecode(raw);
      return d is List
          ? ([for (final x in d) if (x is String && x.trim().isNotEmpty) x.trim()]
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())))
          : [];
    } catch (_) {
      return [];
    }
  }

  static bool isPreset(String c) => clothColorPresets.keys.any((x) => x.toLowerCase() == c.toLowerCase());

  static List<String> parse(String input) => [for (final c in parseColors(input)) c.replaceAll(RegExp(r'\s+'), ' ')];

  /// Sirf naye yaad hote hain (dohre / tayyar rang nahi). Settings cloud par sirf admin / manager likh sakte hain.
  static Future<void> add(List<String> names) async {
    if (!Session.isAdminOrManager) return;
    final l = await list();
    final before = l.length;
    for (final n in names) {
      if (!isPreset(n) && !l.any((x) => x.toLowerCase() == n.toLowerCase())) l.add(n);
    }
    if (l.length != before) await UserRepository.instance.setSetting(settingKey, jsonEncode(l));
  }

  /// Sirf list se hat-ta hai; bane hue design waise hi rehte hain.
  static Future<void> remove(String name) async {
    final l = await list();
    final left = [for (final x in l) if (x.toLowerCase() != name.toLowerCase()) x];
    if (left.length != l.length) await UserRepository.instance.setSetting(settingKey, jsonEncode(left));
  }
}
