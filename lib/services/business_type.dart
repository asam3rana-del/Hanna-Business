import 'package:flutter/foundation.dart';

import '../app_info.dart';
import '../db/user_repository.dart';
import '../utils/loc.dart';

/// Ye dukaan kya karobar karti hai. Pehli dafa app khulte hi poocha jata hai (screens/business_pick_screen.dart),
/// baad mein sirf Admin Settings se badal sakta hai. Dashboard, sidebar, settings, reports, sale screen aur roz ki
/// notification isi se banti hai. Badalne se koi data nahi mitta: doosre karobar ka maal bas chhup jata hai.
///
/// Naya karobar jorna ho: yahan naam + [all], neeche ke sawal (getters), phir dashboard / desktop_shell / settings
/// mein us ki screens, aur menu_repository mein us ka tayyar menu.
class Business {
  Business._();

  static const settingKey = 'business_type';

  static const hardware = 'hardware';
  static const bakery = 'bakery';
  static const food = 'food';
  static const milk = 'milk';
  static const foodMilk = 'food_milk';
  static const agri = 'agri';
  static const cloth = 'cloth';
  static const footwear = 'footwear';
  static const garments = 'garments';
  static const mobile = 'mobile';
  static const pharmacy = 'pharmacy';
  static const agency = 'agency';
  static const all = <String>[hardware, cloth, garments, footwear, mobile, pharmacy, agri, agency, bakery, food, milk, foodMilk];

  /// '' = abhi chuna nahi gaya.
  static final ValueNotifier<String> notifier = ValueNotifier<String>(AppInfo.onlyBusiness);
  static String get current => notifier.value;
  static bool get chosen => current.isNotEmpty;

  // ---- is karobar mein kya kya hai
  static bool get isHardware => current == hardware;
  static bool get isBakery => current == bakery;
  static bool get isAgri => current == agri;
  static bool get isAgency => current == agency;

  /// Purchase ke baad batch / expiry poochi jati hai (db/ag_lots_repository.dart).
  static bool get hasLots => isAgri || isAgency;
  static bool get isMobile => current == mobile;
  static bool get isFootwear => current == footwear;
  static bool get isGarments => current == garments;

  /// Article x rang x size ka chart (models/sized_kind.dart).
  static bool get hasSizes => isFootwear || isGarments;
  static bool get isPharmacy => current == pharmacy;

  /// Apni screens screens/biz_kit.dart se (agri, agency, cloth, garments, footwear, mobile, pharmacy).
  static bool get hasKit => const {agri, agency, cloth, garments, footwear, mobile, pharmacy}.contains(current);

  /// Sale se quotation banti hai.
  static bool get hasQuotes => isHardware || isAgri;

  /// Counter ke button, menu, tayyari, wastage, advance orders.
  static bool get hasCounter => !isHardware && !hasKit;
  static bool get hasFood => current != milk && hasCounter;
  static bool get hasMilk => hasCounter && !isBakery && current != food;

  /// Alag app: karobar pakka, badla nahi ja sakta.
  static bool get fixed => AppInfo.onlyBusiness.isNotEmpty;

  static Future<String> load() async {
    if (fixed) {
      _set(AppInfo.onlyBusiness);
      return current;
    }
    final v = await UserRepository.instance.getSetting(settingKey) ?? '';
    _set(all.contains(v) ? v : '');
    return current;
  }

  static Future<void> save(String type) async {
    if (!all.contains(type)) throw ArgumentError('Karobar chunein');
    await UserRepository.instance.setSetting(settingKey, type);
    _set(type);
  }

  /// Doosri database khuli (demo shop / backup restore): us mein karobar likha ho to wahi, warna [was] hi rahe.
  static Future<void> adopt(String was) async {
    if (fixed) return _set(AppInfo.onlyBusiness);
    final v = await UserRepository.instance.getSetting(settingKey) ?? '';
    if (all.contains(v)) return _set(v);
    if (all.contains(was)) await save(was);
  }

  static void _set(String v) {
    Loc.terms = v == hardware ? Loc.hardwareTerms : (v == agri ? Loc.agriTerms : Loc.shopTerms);
    notifier.value = v;
  }

  static String name(String t) => switch (t) {
        hardware => Loc.t('Hardware Store', 'ہارڈویئر اسٹور'),
        cloth => Loc.t('Cloth Shop', 'کپڑے کی دکان'),
        garments => Loc.t('Garments Shop', 'گارمنٹس کی دکان'),
        footwear => Loc.t('Shoe Shop', 'جوتوں کی دکان'),
        mobile => Loc.t('Mobile Shop', 'موبائل شاپ'),
        pharmacy => Loc.t('Pharmacy', 'فارمیسی'),
        agri => Loc.t('Khad, Spray & Seed', 'کھاد، سپرے اور بیج'),
        agency => Loc.t('Cola / Bottle Agency', 'بوتل ایجنسی'),
        bakery => Loc.t('Bakery & Sweets', 'بیکری اور سویٹس'),
        food => Loc.t('Food Point', 'فوڈ پوائنٹ'),
        milk => Loc.t('Milk Shop', 'ملک شاپ'),
        foodMilk => Loc.t('Food Point + Milk Shop', 'فوڈ پوائنٹ + ملک شاپ'),
        _ => Loc.t('Business', 'کاروبار'),
      };
}
