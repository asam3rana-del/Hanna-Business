# Hanna Business — app icon

Hanna Software Series ka Business icon (HD, series ka andaaz): kaala radial background (`#3A3630 → #070707`),
patli gold ring, gold "H" ke sutoon (metallic gradient, halka saya), beech mein chhoti dukaan. Har series app: apna rang + gold ring + gold H + beech mein product ka nishaan.
Android adaptive foreground mein ring + H 74% par (gol launcher par na kate).

- `hanna_business_icon.svg` — poora icon (master). `hanna_business_foreground.svg` — bina background (Android adaptive).
- `android/` — CI (`build.yml` › Set Android app icon) `android/app/src/main/res/` mein copy karta hai; adaptive background `#1E1C1A`.
- `ios/icon_<px>.png` — CI AppIcon.appiconset ki har PNG ko usi size se badalta hai (alpha nahi, background `#1E1C1A`).
- Windows: `../windows_assets/app_icon.ico` (16–256 px).
- App ke andar (About / License / Settings) wahi logo `lib/widgets/hanna_business_logo.dart` mein CustomPaint se.

Icon badalna ho to SVG badal kar ye PNG/ICO dobara banayein (rsvg-convert + ImageMagick).
