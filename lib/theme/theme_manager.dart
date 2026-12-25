import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Poori app ka ek hi palette (light ya dark) — Hanna Business "Black & Gold".
/// Saari screens/widgets `ThemeManager.palette` se rang leti hain (Step 2 migration poori).
/// `AppColors` mein ab sirf `fade()` / `fadeDark()` helpers bache hain.
@immutable
class AppPalette {
  final Color bg, cardWhite, navy, teal, red, textDark, textMuted, border, amber, fieldFill;
  // AppColors se migrate hue extra rang. `navyInk` = navy jab text/icon/border ke tor par use ho (dark mode mein saaf dikhe);
  // `navy` sirf header/button jaisi surfaces ke liye.
  final Color navyInk, navyLight, tealDark, redDark, blue, orange, purple;
  final Color headerSubtitleColor, headerBadgeOverlay, savedHighlightBg;

  // Flat-minimal design system: har category ka soft "chip" background + matching icon/text rang.
  final Color flatPurpleBg, flatPurpleFg, flatCoralBg, flatCoralFg, flatBlueBg, flatBlueFg;
  final Color flatPinkBg, flatPinkFg, flatTealBg, flatTealFg, flatAmberBg, flatAmberFg;

  const AppPalette({
    required this.bg, required this.cardWhite, required this.navy, required this.teal, required this.red,
    required this.textDark, required this.textMuted, required this.border, required this.amber,
    required this.fieldFill, required this.headerSubtitleColor, required this.headerBadgeOverlay,
    required this.savedHighlightBg,
    required this.navyInk, required this.navyLight, required this.tealDark, required this.redDark,
    required this.blue, required this.orange, required this.purple,
    required this.flatPurpleBg, required this.flatPurpleFg, required this.flatCoralBg, required this.flatCoralFg,
    required this.flatBlueBg, required this.flatBlueFg, required this.flatPinkBg, required this.flatPinkFg,
    required this.flatTealBg, required this.flatTealFg, required this.flatAmberBg, required this.flatAmberFg,
  });

  /// Sirf brand (pehchaan) wale rang badle — hara / laal (mila / baqaya), likhai aur chips WAHI rehte hain.
  AppPalette withBrand({
    required Color bg, required Color cardWhite, required Color navy, required Color navyLight, required Color navyInk,
    required Color border, required Color fieldFill, required Color accent, required Color soft, required Color metal,
  }) =>
      AppPalette(
        bg: bg, cardWhite: cardWhite, navy: navy, teal: accent, red: red, textDark: textDark, textMuted: textMuted,
        border: border, amber: amber, fieldFill: fieldFill, headerSubtitleColor: Color.lerp(metal, navy, 0.18)!,
        headerBadgeOverlay: headerBadgeOverlay, savedHighlightBg: soft, navyInk: navyInk, navyLight: navyLight,
        tealDark: Color.lerp(accent, const Color(0xFF000000), 0.2)!, redDark: redDark, blue: blue, orange: orange, purple: purple,
        flatPurpleBg: flatPurpleBg, flatPurpleFg: flatPurpleFg, flatCoralBg: flatCoralBg, flatCoralFg: flatCoralFg,
        flatBlueBg: flatBlueBg, flatBlueFg: flatBlueFg, flatPinkBg: flatPinkBg, flatPinkFg: flatPinkFg,
        flatTealBg: flatTealBg, flatTealFg: flatTealFg, flatAmberBg: flatAmberBg, flatAmberFg: flatAmberFg,
      );
}

/// Rang-scheme (Hanna POS wali): har ek Light + Dark dono mein. Hisaab ke rang (hara = mila, laal = baqaya) nahi badalte.
@immutable
class ThemeScheme {
  final String id, nameEn, nameUr;

  /// [metal] = gehre header par chamakta rang (dark mode ka accent bhi); [lightAccent] = light mode ka accent.
  final Color header, headerLight, metal, onMetal, lightAccent;
  final Color darkBg, darkCard, darkBorder, darkField, darkSoft, darkInk;
  final Color lightBg, lightBorder, lightField, lightSoft;
  const ThemeScheme({
    required this.id, required this.nameEn, required this.nameUr,
    required this.header, required this.headerLight, required this.metal, required this.onMetal,
    required this.lightAccent,
    required this.darkBg, required this.darkCard, required this.darkBorder, required this.darkField,
    required this.darkSoft, required this.darkInk,
    required this.lightBg, required this.lightBorder, required this.lightField, required this.lightSoft,
  });

  AppPalette lightOf(AppPalette base) => base.withBrand(
      bg: lightBg, cardWhite: const Color(0xFFFFFFFF), navy: header, navyLight: headerLight, navyInk: header,
      border: lightBorder, fieldFill: lightField, accent: lightAccent, soft: lightSoft, metal: metal);

  AppPalette darkOf(AppPalette base) => base.withBrand(
      bg: darkBg, cardWhite: darkCard, navy: header, navyLight: headerLight, navyInk: darkInk,
      border: darkBorder, fieldFill: darkField, accent: metal, soft: darkSoft, metal: metal);
}

class ThemeManager {
  ThemeManager._();

  static const _keyDarkMode = 'dark_mode';

  // Hanna Business — "Black & Gold" executive palette (HD premium, gold nahi):
  // gehri kaali surfaces + gold accent, cream (light) ya matte cocoa-black (dark).
  // Series mein alag pehchan: POS navy, Pharmacy teal, Installment violet, Fitness gold, Bakery mulberry, Food Milk purple, Agri sabz — Business black & gold.
  // Error / "dena hai" ka laal (orange-red) jaan boojh kar gold se door rakha hai taake ghalti na lage.
  // NOTE: purane naam (navy / teal) wahi rakhe taake 70+ screens bina tabdeeli naya rang lein:
  //   navy  = header / button surface (dark cocoa)      teal = main accent (gold)
  //   navyInk = navy jab text / icon ho (light: kaali, dark: gold)
  static const light = AppPalette(
    bg: Color(0xFFF5F4F1), cardWhite: Color(0xFFFFFDFC), navy: Color(0xFF1B1A1D), teal: Color(0xFF8A6410),
    red: Color(0xFFD2452F), textDark: Color(0xFF1E1D20), textMuted: Color(0xFF716D66), border: Color(0xFFE4E0D8),
    amber: Color(0xFFC97A12), fieldFill: Color(0xFFF9F8F5), headerSubtitleColor: Color(0xFFE9DAB4),
    headerBadgeOverlay: Color(0x26FFFFFF), savedHighlightBg: Color(0xFFF6EDD6),
    navyInk: Color(0xFF3A3226), navyLight: Color(0xFF3A383D), tealDark: Color(0xFF6B4D0A), redDark: Color(0xFFA9341F),
    blue: Color(0xFF2F6FB0), orange: Color(0xFFD98A1C), purple: Color(0xFF6E4AA0),
    flatPurpleBg: Color(0xFFEEE8F6), flatPurpleFg: Color(0xFF5E3F8F), // lavender
    flatCoralBg: Color(0xFFFBE6DF), flatCoralFg: Color(0xFFB2401F), // terracotta (nuqsan / dena)
    flatBlueBg: Color(0xFFE3ECF4), flatBlueFg: Color(0xFF2B5D86), // slate
    flatPinkBg: Color(0xFFF7E4EA), flatPinkFg: Color(0xFF9C2F55), // purple (advance orders)
    flatTealBg: Color(0xFFE1F1E7), flatTealFg: Color(0xFF2B7A4B), // pistachio (wusool / theek)
    flatAmberBg: Color(0xFFF8EBD4), flatAmberFg: Color(0xFF9A6512), // caramel (production)
  );

  static const dark = AppPalette(
    bg: Color(0xFF0B0B0C), cardWhite: Color(0xFF161618), navy: Color(0xFF1B1A1D), teal: Color(0xFFE3B861),
    red: Color(0xFFFF7D6B), textDark: Color(0xFFF4F2EC), textMuted: Color(0xFFA09C94), border: Color(0xFF2B2A2D),
    amber: Color(0xFFF0A94A), fieldFill: Color(0xFF1E1E21), headerSubtitleColor: Color(0xFFE9DAB4),
    headerBadgeOverlay: Color(0x26FFFFFF), savedHighlightBg: Color(0xFF2E2715),
    navyInk: Color(0xFFF0D9A0), navyLight: Color(0xFF3A383D), tealDark: Color(0xFFB98F3C), redDark: Color(0xFFE0583F),
    blue: Color(0xFF7FB0E6), orange: Color(0xFFF2B45C), purple: Color(0xFFC3A6EC),
    flatPurpleBg: Color(0xFF2E2540), flatPurpleFg: Color(0xFFD7C6F2),
    flatCoralBg: Color(0xFF44241B), flatCoralFg: Color(0xFFF7BFA9),
    flatBlueBg: Color(0xFF1C2B38), flatBlueFg: Color(0xFFB9D3EA),
    flatPinkBg: Color(0xFF3D1C28), flatPinkFg: Color(0xFFF4B8CC),
    flatTealBg: Color(0xFF1B3325), flatTealFg: Color(0xFFA8DEB8),
    flatAmberBg: Color(0xFF3E2C12), flatAmberFg: Color(0xFFF2CF8A),
  );

  static const _keyScheme = 'theme_scheme';

  /// Asal rang: "Black & Gold" (upar wale [light] / [dark]).
  static const base = 'black_gold';

  static const schemes = <ThemeScheme>[
    ThemeScheme(
      id: 'navy_gold', nameEn: 'Navy Gold', nameUr: 'نیوی سنہرا',
      header: Color(0xFF0B1426), headerLight: Color(0xFF1C2742), metal: Color(0xFFE2C27D), onMetal: Color(0xFF1A1406),
      lightAccent: Color(0xFF85661D),
      darkBg: Color(0xFF0A0F1C), darkCard: Color(0xFF121829), darkBorder: Color(0xFF232B3E), darkField: Color(0xFF161D2E),
      darkSoft: Color(0xFF1A2133), darkInk: Color(0xFFE9D9AE),
      lightBg: Color(0xFFF6F4EF), lightBorder: Color(0xFFE6E1D3), lightField: Color(0xFFF3F0E8),
      lightSoft: Color(0xFFF4ECD8),
    ),
    ThemeScheme(
      id: 'emerald', nameEn: 'Emerald Royal', nameUr: 'زمرد شاہی',
      header: Color(0xFF0B3D2E), headerLight: Color(0xFF14513E), metal: Color(0xFFDDBF6E), onMetal: Color(0xFF1A1406),
      lightAccent: Color(0xFF765A12),
      darkBg: Color(0xFF071A14), darkCard: Color(0xFF0E241C), darkBorder: Color(0xFF1E3A2F), darkField: Color(0xFF11291F),
      darkSoft: Color(0xFF13281F), darkInk: Color(0xFFE9D9AE),
      lightBg: Color(0xFFF4F1E8), lightBorder: Color(0xFFE2DCCB), lightField: Color(0xFFEFEBDF),
      lightSoft: Color(0xFFF2EAD3),
    ),
    ThemeScheme(
      id: 'maroon', nameEn: 'Royal Maroon', nameUr: 'شاہی مرون',
      header: Color(0xFF4A0E1E), headerLight: Color(0xFF64182C), metal: Color(0xFFE6B79C), onMetal: Color(0xFF2A0A12),
      lightAccent: Color(0xFF8A4127),
      darkBg: Color(0xFF160A0E), darkCard: Color(0xFF221117), darkBorder: Color(0xFF3A2028), darkField: Color(0xFF1E0F14),
      darkSoft: Color(0xFF2A141B), darkInk: Color(0xFFF0CDBB),
      lightBg: Color(0xFFFAF3EF), lightBorder: Color(0xFFEBDDD6), lightField: Color(0xFFF5EBE6),
      lightSoft: Color(0xFFF6E4DA),
    ),
    ThemeScheme(
      id: 'onyx', nameEn: 'Onyx Copper', nameUr: 'سیاہ تانبا',
      header: Color(0xFF16181C), headerLight: Color(0xFF2A2E35), metal: Color(0xFFE0A070), onMetal: Color(0xFF1A0E06),
      lightAccent: Color(0xFF934A1A),
      darkBg: Color(0xFF0E0F12), darkCard: Color(0xFF1A1C21), darkBorder: Color(0xFF2C3038), darkField: Color(0xFF1F2228),
      darkSoft: Color(0xFF2A221C), darkInk: Color(0xFFEFC9A6),
      lightBg: Color(0xFFF4F2EF), lightBorder: Color(0xFFE2DED8), lightField: Color(0xFFEEEBE6),
      lightSoft: Color(0xFFF5E6D9),
    ),
    ThemeScheme(
      id: 'purple', nameEn: 'Royal Purple', nameUr: 'شاہی جامنی',
      header: Color(0xFF2E1A47), headerLight: Color(0xFF432A63), metal: Color(0xFFE3C77E), onMetal: Color(0xFF1E1030),
      lightAccent: Color(0xFF765A12),
      darkBg: Color(0xFF120B1C), darkCard: Color(0xFF1C1329), darkBorder: Color(0xFF33264A), darkField: Color(0xFF1A1226),
      darkSoft: Color(0xFF241A33), darkInk: Color(0xFFE9D9AE),
      lightBg: Color(0xFFF6F2FA), lightBorder: Color(0xFFE4DCEE), lightField: Color(0xFFF0EAF6),
      lightSoft: Color(0xFFF1E9D6),
    ),
    ThemeScheme(
      id: 'ruby', nameEn: 'Midnight Ruby', nameUr: 'آدھی رات یاقوت',
      header: Color(0xFF0D0D14), headerLight: Color(0xFF22222E), metal: Color(0xFFF08A99), onMetal: Color(0xFF2A0A10),
      lightAccent: Color(0xFF9E1B33),
      darkBg: Color(0xFF09090E), darkCard: Color(0xFF15151E), darkBorder: Color(0xFF2A2A38), darkField: Color(0xFF1A1A24),
      darkSoft: Color(0xFF2A1519), darkInk: Color(0xFFF4B9C2),
      lightBg: Color(0xFFF5F5F8), lightBorder: Color(0xFFE0E0E8), lightField: Color(0xFFEEEEF3),
      lightSoft: Color(0xFFF8E3E7),
    ),
  ];

  /// Chuni hui scheme ([base] ya [schemes] mein se koi id). Sirf is device par.
  static final ValueNotifier<String> scheme = ValueNotifier<String>(base);

  static ThemeScheme? schemeById(String? id) {
    for (final x in schemes) {
      if (x.id == id) return x;
    }
    return null;
  }

  static Future<void> setScheme(String id) async {
    final v = schemeById(id)?.id ?? base;
    final p = await SharedPreferences.getInstance();
    await p.setString(_keyScheme, v);
    scheme.value = v;
  }

  static ThemeScheme? get _now => schemeById(scheme.value);

  /// Premium gradient (hero header / desktop top bar / screen header).
  static Color get heroTop => _now == null ? const Color(0xFF0D0D0F) : Color.lerp(_now!.header, const Color(0xFF000000), 0.25)!;
  static Color get heroBottom => _now?.headerLight ?? const Color(0xFF3A3018);

  /// Hero / gehre surfaces par accent aur us par likhne ka rang. (Naam "gold" purana hai.)
  static Color get gold => _now?.metal ?? const Color(0xFFE3B861);
  static Color get goldSoft => _now == null ? const Color(0xFFF4E3BC) : Color.lerp(_now!.metal, const Color(0xFFFFFFFF), 0.6)!;
  static Color get onGold => _now?.onMetal ?? const Color(0xFF17130A);
  static Color get cream => _now == null ? const Color(0xFFF6F2E7) : const Color(0xFFF7F1E3);

  /// Accent (palette.teal) wale button par likhne ka rang: light mode mein accent gehra (safed text),
  /// dark mode mein halka (gehra text).
  static Color get onAccent => isDark.value ? onGold : const Color(0xFFFFFFFF);

  /// MaterialApp is par listen karta hai — toggle par poori app dobara banti hai.
  static final ValueNotifier<bool> isDark = ValueNotifier<bool>(true); // Fitness jaisa: dark default

  static AppPalette get palette => paletteFor(isDark.value, scheme.value);

  // Har (scheme, mode) ka palette ek hi dafa banta hai.
  static final _cache = <String, AppPalette>{};
  static AppPalette paletteFor(bool isDark, String id) {
    final s = schemeById(id);
    if (s == null) return isDark ? dark : light;
    return _cache.putIfAbsent('$id-$isDark', () => isDark ? s.darkOf(dark) : s.lightOf(light));
  }

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    scheme.value = schemeById(p.getString(_keyScheme))?.id ?? base;
    isDark.value = p.getBool(_keyDarkMode) ?? true;
  }

  static Future<void> setDarkMode(bool enabled) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_keyDarkMode, enabled);
    isDark.value = enabled;
  }

  /// Current setting ulat kar naya value wapas deta hai.
  static Future<bool> toggleDarkMode() async {
    final v = !isDark.value;
    await setDarkMode(v);
    return v;
  }
}
