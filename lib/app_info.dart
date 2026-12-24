/// App / developer ki public maloomat — About screen, privacy link, store listing ek hi jagah se.
class AppInfo {
  AppInfo._();

  static const appName = 'Hanna Business';
  static const developer = 'Asam Hameed';
  static const business = 'Hanna Solutions';
  static const appId = 'com.hannasolutions.business';
  /// Sirf ek karobar wali alag app (maslan Hanna Agency) mein us ka naam; khali = shuru mein poocho.
  static const onlyBusiness = '';
  static const address = 'Hanna Solutions, Bhikhi, District Sheikhupura';
  static const supportEmail = 'hannasolutions1@gmail.com';
  static const supportPhone = '03006296815';
  static const supportWhatsAppIntl = '923006296815';

  /// Firebase Hosting (tools/deploy_privacy_site.sh).
  static const privacyPolicyUrl = 'https://my-grocery-pos-8a444.web.app/privacy.html';

  /// CI: `--dart-define=APP_BUILD=<run number>`; local / purani build par khali.
  static const build = String.fromEnvironment('APP_BUILD');

  /// App ke andar update check (lib/services/app_update.dart, docs/UPDATES.md): public repo `hanna-updates`
  /// ki `hanna-business.json` (series ki baqi apps ki apni files usi repo mein). Khali = check band.
  static const updateUrl = 'https://raw.githubusercontent.com/asam3rana-del/hanna-updates/main/hanna-business.json';
}
