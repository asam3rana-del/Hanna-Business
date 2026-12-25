# Hanna Business (Flutter) — Hanna Solutions

Ek app, kai karobar: shuru mein karobar chunein (Hardware, Cloth, Garments, Shoe, Mobile, Pharmacy, Khad / Spray / Seed, Cola / Bottle Agency, Bakery, Food Point, Milk Shop, Food + Milk), sirf usi ke hisse nazar aate hain. Android + Windows. Hanna Software Series ki **alag app**:
Android / iOS `com.hannasolutions.business`, Windows data `%APPDATA%\Hanna Solutions\Hanna Business`,
installer `HannaBusiness-Setup-<version>.exe` (apna AppId). Series ki baqi apps ke saath ek hi phone / PC par chal sakti hai.

## Agency: Sale, Collection, Daily Report, Ledger
- **Sale** (`bt_bill_screen.dart`): dukandar ka naam likhein; naya ho to sale ke saath hi dukan ban jati hai. Order sirf **Orders** tile se.
- **Salesman**: gaari load ya route ke form mein **+ Add Salesman** (naam, phone); X se list se hat jata hai (purana hisaab rehta hai). Malik / manager khud list mein nahi aate, un ki apni sale report mein "Office".
- **Payment**: Full paid / Some paid, some left / All udhaar. "Some" mein mili hui raqam likhein, baqi khate mein.
- **Salesman ki had** (`bt_limits_screen.dart`, sirf admin; `bt:limits:main` sync): udhaar fi dukan (Rs 20,000), discount (0%), rate kam karna (band), gaari ke maal se zyada (band). Jaanch `AgencyRepository.saveBill` / `saveOrder` mein, cashier login par; Counter / Quick Sale us ke liye band.
- **Collection** (`bt_collect_screen.dart`): Late / Aaj / Aane wali / Bina tareekh. Due date bill se; "naya din" = `due_followups` ka wada. Thori wasooli par baqi ki tareekh khud aage (`PaymentRepository._renewDueDates`).
- **Daily Report** (`bt_day_screen.dart`, sirf admin / manager; bachat sirf admin): `AgencyRepository.day()`, raqam cash book ki asal rows se.
- **Ledger** (`party_ledger_screen.dart`): Party Details se, har line ke baad ka baqaya, muddat aur PDF.

## Dashboard aur rang
- Settings › Appearance: 7 rang (`ThemeManager.schemes` + `base`), Light / Dark, aur Dashboard **Classic** (`dashboard_home.dart`, phone par default) ya **New**. Sab sirf us device par.

## Modules
- **Karobar ka chunao:** `lib/services/business_type.dart` (setting `business_type`), screen `business_pick_screen.dart`. Naya karobar yahin se juta hai. Database sab ka ek hai.
- **Hardware:** item + size ka stock, quotation, thekedar ki sites, mistri commission, company rate update, sariya wazan, barcode sticker.
- **Garments aur Shoe** ka engine ek hai (article x rang x size); farq `lib/models/sized_kind.dart` mein.
- **Cloth, Garments, Shoe, Mobile, Pharmacy, Agri:** har ek ke button, report aur dashboard ek hi file mein: `lib/screens/biz_kit.dart`.
- **Bakery:** counter, cake orders, recipes, aaj banaya, wastage.
- **Counter:** button wala tez bill, poori / aadhi plate, tol ya rupay se doodh.
- **Ghar ka doodh:** subah / shaam delivery, naagha, mahine ka bill, WhatsApp / print.
- **Gawala se khareed:** seedha / fat / fat + LR rate, khata.
- **Aaj banaya:** dahi, khoya, ghee, biryani — stock aur laagat khud; recipes bhi.
- **Advance orders, wastage, khata, reports, backup.**

Tafseel: `docs/BUSINESS_GUIDE.md`. License (offline, device-bound, Ed25519 + 7 din trial): `docs/LICENSE_GUIDE.md`.

## Design — "Black & Gold" (HD premium)
- Matte kaali surfaces + gold accent (light `#8A6410`, dark `#E3B861`), dark mode default.
  Error / "dena hai" ka laal orange-red rakha hai taake accent se na mile.
- Rang ek jagah: `lib/theme/theme_manager.dart` (`AppPalette` light/dark, `heroTop/heroBottom`, `gold` = gehre surfaces
  ka gold accent, `onAccent`). Component theme: `lib/theme/app_theme.dart`.
- Premium parts: `lib/widgets/food_premium.dart` (hero, pills, KPI tiles), `premium_header.dart`, logo `hanna_business_logo.dart`.
- Dashboard: hero (aaj ki sale, aaj ke orders, order baqi, quick pills + search), Today's Bake Board, performance KPIs,
  dukaan ke button. PC par alag wide layout.
- App icon (HD, series ka andaaz: kaala + gold ring + gold H + chhoti dukaan): `app_icon/` (SVG master + Android / iOS PNG) aur `windows_assets/app_icon.ico`.

## Folder structure
- `lib/` — app (screens, db, sync, backup, services, models, utils, widgets, theme, license, desktop)
- `test/` — Dart tests (`flutter test`)
- `firebase/` — Firestore rules / indexes (cloud sync) + `rules-tests/`
- `tools/` — `android_fix.sh` (CI: Android native hissa, signing), `license/` (license key generator), `import_zip.sh`,
  `check_root.sh`, `make_legacy_fixtures.py`, privacy / rules deploy scripts
- `docs/` — istemal ki guide, license, setup, cloud sync, device roles, backup, expiry, app rules
- `web_public/` — privacy policy page
- `.github/workflows/` — `build.yml` (analyze + test, Android APK/AAB, iOS, Windows exe), `import-zip.yml`, `firebase-rules-test.yml`

`android/`, `ios/`, `windows/` repo mein nahi; CI `flutter create` se banata hai.

## Build (GitHub Actions)
- **Build** workflow: Actions › Build › Run workflow (aur `main` par push). Pehle Analyze + Test, phir Android / iOS / Windows.
- Flutter version `build.yml` ke `FLUTTER_VERSION` mein (abhi 3.47.x).
- Android secrets: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_PASSWORD` (alias `ahkey`) — inhi se update hoti rehti hai.
- `pubspec.lock` repo mein hai; CI lock check karta hai.

## Windows (PC)
- Artifact: `HannaBusiness-Setup-<version>.exe` (installer) aur `Hanna-Business-windows.zip` (portable).
- VC++ runtime bundle, Windows 10/11 64-bit, admin ki zaroorat nahi, ek waqt mein ek hi app (DB mehfooz).
- Data `%APPDATA%\Hanna Solutions\Hanna Business` — uninstall / update par nahi mitta; naam **kabhi na badlein**.
- PC par: sidebar menu, text size (Ctrl + / −), shortcuts (F1). Bluetooth printer / notifications / background sync nahi.

## Code zip se update
Zip mein ek wrapper folder; repo root par `.zip` daalein to `import-zip.yml` unzip karke files add / overwrite karta hai
(`.github/` ko haath nahi lagata). Phir Build chalayein.

## Checks
`flutter analyze && flutter test`, aur `bash tools/check_root.sh`.
