import 'dart:io';
import 'dart:math';

import 'package:ah_developer_kiryana_store/db/agency_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/models/agency.dart';
import 'package:ah_developer_kiryana_store/screens/bt_bill_screen.dart';
import 'package:ah_developer_kiryana_store/screens/dashboard_screen.dart';
import 'package:ah_developer_kiryana_store/screens/settings_screen.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/dashboard_prefs.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/theme/app_theme.dart';
import 'package:ah_developer_kiryana_store/theme/theme_manager.dart';
import 'package:ah_developer_kiryana_store/utils/loc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

/// Classic (Hanna POS wala) dashboard aur rang-scheme.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final ids = [ThemeManager.base, for (final s in ThemeManager.schemes) s.id];

  tearDown(() {
    ThemeManager.scheme.value = ThemeManager.base;
    ThemeManager.isDark.value = true;
    DashboardPrefs.boardStyle.value = null;
    DashboardPrefs.hideAmounts.value = true;
    Session.username = null;
    Session.role = 'cashier';
  });

  test('har rang, light aur dark: likhai saaf parhi jaye', () {
    expect(ids.toSet().length, 7);
    for (final id in ids) {
      for (final dark in [false, true]) {
        final p = ThemeManager.paletteFor(dark, id);
        ThemeManager.scheme.value = id;
        ThemeManager.isDark.value = dark;
        final why = '$id dark=$dark';
        expect(_contrast(p.teal, p.cardWhite), greaterThan(4.5), reason: why);
        expect(_contrast(p.textDark, p.bg), greaterThan(7), reason: why);
        expect(_contrast(p.textMuted, p.cardWhite), greaterThan(4.5), reason: why);
        expect(_contrast(ThemeManager.onAccent, p.teal), greaterThan(4.5), reason: 'button $why');
        expect(_contrast(ThemeManager.gold, p.navy), greaterThan(4.5), reason: 'header $why');
        expect(_contrast(p.navyInk, p.savedHighlightBg), greaterThan(4.5), reason: 'chip $why');
        expect([p.red, p.flatTealFg], dark ? [ThemeManager.dark.red, ThemeManager.dark.flatTealFg] : [ThemeManager.light.red, ThemeManager.light.flatTealFg]);
      }
    }
  });

  test('rang aur dashboard ki pasand yaad rehti hai; ghalat value par asal', () async {
    SharedPreferences.setMockInitialValues({});
    await ThemeManager.setScheme('maroon');
    await DashboardPrefs.setBoardStyle('new');
    ThemeManager.scheme.value = ThemeManager.base;
    DashboardPrefs.boardStyle.value = null;
    await ThemeManager.load();
    await DashboardPrefs.load();
    expect([ThemeManager.scheme.value, DashboardPrefs.boardStyle.value], ['maroon', 'new']);
    await ThemeManager.setScheme('kuch aur');
    expect(ThemeManager.scheme.value, ThemeManager.base);
    DashboardPrefs.boardStyle.value = null;
    expect([DashboardPrefs.useBoard(400), DashboardPrefs.useBoard(1200)], [false, true]);
  });

  for (final ur in [false, true]) {
    testWidgets('classic dashboard: har rang, malik aur salesman, ur=$ur', (t) async {
      t.view.physicalSize = const Size(720, 1700);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      // Update check internet dekhta hai: test mein "internet nahi".
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/connectivity'), (c) async => c.method == 'check' ? ['none'] : null);
      await t.runAsync(() async {
        final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
        Future<void> f(String n, List<String> l) async {
          final x = FontLoader(n);
          for (final p in l) {
            x.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
          }
          await x.load();
        }

        await f('Roboto', [for (final n in ['Regular', 'Medium', 'Bold', 'Black']) '$fonts/Roboto-$n.ttf']);
        await f('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
        SharedPreferences.setMockInitialValues({});
        await AppDatabase.instance.close();
        await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('cd_')).path);
        Session.username = 'malik';
        Session.role = 'admin';
        await Business.save(Business.agency);
        await Loc.setLanguage(ur ? 'ur' : 'en');
        final r = AgencyRepository.instance;
        await r.createItems(brand: 'Next', flavours: ['Cola'], sizes: const [BtSizeDraft(size: '1.5 L', perPack: 6, cost: 600, rate: 720, opening: 40)]);
        final i = (await r.items()).single;
        await r.saveBill(shop: 'Bismillah', lines: [BtLine(i.code, i.product.name, 60, 720)], free: const [], paid: 3000);
      });
      final key = GlobalKey();
      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(t.takeException(), isNull);
      }

      Future<void> show(Widget w) async {
        await t.pumpWidget(RepaintBoundary(
          key: key,
          child: MaterialApp(
            key: UniqueKey(),
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(ThemeManager.palette, ThemeManager.isDark.value),
            builder: (_, c) => Directionality(textDirection: ur ? TextDirection.rtl : TextDirection.ltr, child: c!),
            home: w,
          ),
        ));
        await settle();
      }

      final shots = Platform.environment['SHOTS'];
      Future<void> shot(String n) async {
        if (shots != null) await expectLater(find.byKey(key), matchesGoldenFile('$shots/${ur ? 'ur' : 'en'}_$n.png'));
      }

      for (final id in ids) {
        for (final dark in ur ? [true] : [true, false]) {
          ThemeManager.scheme.value = id;
          ThemeManager.isDark.value = dark;
          await show(const DashboardScreen());
          await shot('${id}_$dark');
        }
      }
      // Har karobar: malik aur cashier, 9 se zyada tile nahi, koi tile do jagah nahi.
      ThemeManager.scheme.value = ThemeManager.base;
      ThemeManager.isDark.value = true;
      for (final b in Business.all) {
        await t.runAsync(() => Business.save(b));
        for (final role in ['admin', 'cashier']) {
          Session.role = role;
          await show(const DashboardScreen());
          final big = b == Business.agency ? 'Sale' : (Business.hasCounter ? 'Counter' : 'New Sale');
          if (!ur) expect(find.text(big), findsOneWidget, reason: '$b $role');
          expect(find.descendant(of: find.byType(GridView), matching: find.byType(InkWell)).evaluate().length, inInclusiveRange(5, b == Business.agency ? 12 : 9), reason: '$b $role');
          if (!ur && b == Business.mobile && role == 'admin') {
            for (final n in ['Mobile Stock', 'Repairing', 'JazzCash / Load']) {
              expect(find.descendant(of: find.byType(GridView), matching: find.text(n)), findsOneWidget, reason: n);
            }
          }
          if (role == 'admin') await shot('biz_$b');
        }
      }
      Session.role = 'admin';
      await t.runAsync(() => Business.save(Business.agency));
      await show(const DashboardScreen());
      // Raqam chhupi, tap par dikhti hai.
      expect(find.text('Rs ••••••'), findsOneWidget);
      await t.tap(find.text('Rs ••••••'));
      await t.pump();
      expect(find.text('Rs 7,200'), findsOneWidget);
      if (!ur) {
        for (final x in ['Collection', 'Daily Report', 'Daily Bills', 'Items', 'Low Stock']) {
          expect(find.descendant(of: find.byType(GridView), matching: find.text(x, skipOffstage: false), skipOffstage: false), findsOneWidget, reason: x);
        }
        await t.scrollUntilVisible(find.text('More'), 200, scrollable: find.byType(Scrollable).first);
        await settle();
        await t.tap(find.text('More'));
        await settle();
        expect(find.text('Chillers'), findsOneWidget);
        await t.tap(find.text('Chillers'));
        await settle();
        Navigator.of(t.element(find.byType(Scaffold).last)).pop();
        await settle();
        await t.drag(find.byType(ListView).first, const Offset(0, 600));
        await settle();
        await t.tap(find.text('Sale'));
        await settle();
        expect(find.byType(BtBillScreen), findsOneWidget);
        // Salesman: Purchase button nahi, bill button hai.
        Session.role = 'cashier';
        await show(const DashboardScreen());
        expect(find.text('Purchase'), findsNothing);
        expect(find.text('Daily Bills'), findsNothing);
        expect(find.text('Sale'), findsOneWidget);
        Session.role = 'admin';
        // Settings se rang aur design badalna.
        await show(const SettingsScreen());
        final list = find.byType(Scrollable).first;
        await t.scrollUntilVisible(find.text('Royal Maroon'), 200, scrollable: list);
        await settle();
        await Scrollable.ensureVisible(t.element(find.text('Royal Maroon')), alignment: 0.4);
        await settle();
        await shot('settings');
        await t.runAsync(() => t.tap(find.text('Royal Maroon')));
        await settle();
        expect(ThemeManager.scheme.value, 'maroon');
        await t.ensureVisible(find.text('New'));
        await settle();
        await t.runAsync(() => t.tap(find.text('New')));
        await settle();
        expect(DashboardPrefs.boardStyle.value, 'new');
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}
