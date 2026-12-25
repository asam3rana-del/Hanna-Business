import 'dart:io';

import 'package:ah_developer_kiryana_store/db/agency_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/desktop/desktop_prefs.dart';
import 'package:ah_developer_kiryana_store/desktop/desktop_shell.dart';
import 'package:ah_developer_kiryana_store/models/agency.dart';
import 'package:ah_developer_kiryana_store/screens/bt_collect_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_day_screen.dart';
import 'package:ah_developer_kiryana_store/screens/dashboard_screen.dart';
import 'package:ah_developer_kiryana_store/screens/settings_screen.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/theme/app_theme.dart';
import 'package:ah_developer_kiryana_store/theme/theme_manager.dart';
import 'package:ah_developer_kiryana_store/utils/loc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Agency PC par: baayen menu, dashboard, settings do column mein.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  tearDown(() {
    DesktopPrefs.debugIsDesktop = null;
    Session.username = null;
    Session.role = 'cashier';
    Business.notifier.value = '';
  });

  testWidgets('PC: menu ki tarteeb, dashboard, collection, report, settings', (t) async {
    t.view.physicalSize = const Size(1366, 768);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    DesktopPrefs.debugIsDesktop = true;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'), (c) async => c.method == 'check' ? ['none'] : null);
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (f, l) in [('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']), ('MaterialIcons', ['MaterialIcons-Regular.otf'])]) {
        final x = FontLoader(f);
        for (final y in l) {
          x.addFont(Future.value(ByteData.sublistView(File('$fonts/$y').readAsBytesSync())));
        }
        await x.load();
      }
      SharedPreferences.setMockInitialValues({});
      await AppDatabase.instance.close();
      await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('pc_')).path);
      Session.username = 'malik';
      Session.role = 'admin';
      await Business.save(Business.agency);
      await Loc.setLanguage('en');
      final r = AgencyRepository.instance;
      await r.createItems(brand: 'Next', flavours: ['Cola'], sizes: const [BtSizeDraft(size: '1.5 L', perPack: 6, cost: 600, rate: 720, opening: 40)]);
      final i = (await r.items()).single;
      await r.saveBill(shop: 'Bismillah', lines: [BtLine(i.code, i.product.name, 60, 720)], free: const [], paid: 3000, dueDateMillis: AgencyRepository.dayStart());
    });
    final nav = shellNavItems();
    expect(nav.take(6).map((x) => x.id), ['dashboard', 'bt_bill', 'bt_routes', 'bt_orders', 'bt_collect', 'bt_vans']);
    expect(nav.map((x) => x.id).toSet().length, nav.length); // koi do dafa nahi
    expect(nav.map((x) => x.id), containsAll(['bt_day', 'daily_bills', 'items', 'low_stock', 'settings']));

    final key = GlobalKey();
    final shots = Platform.environment['SHOTS'];
    Future<void> show(String name, Widget w, String active) async {
      await t.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(ThemeManager.palette, ThemeManager.isDark.value),
          home: Row(children: [
            SizedBox(width: 236, child: ShellSidebar(items: nav, activeId: active, collapsed: false, onTap: (_) {}, onLogout: () {}, onHelp: () {})),
            Expanded(child: LayoutBuilder(builder: (c, b) => MediaQuery(data: MediaQuery.of(c).copyWith(size: b.biggest), child: w))),
          ]),
        ),
      ));
      for (var i = 0; i < 14; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(t.takeException(), isNull, reason: name);
      if (shots != null) await expectLater(find.byKey(key), matchesGoldenFile('$shots/$name.png'));
    }

    await show('dash', const DashboardScreen(), 'dashboard');
    await show('collect', const BtCollectScreen(), 'bt_collect');
    await show('day', const BtDayScreen(), 'bt_day');
    await show('settings', const SettingsScreen(), 'settings');
    await t.scrollUntilVisible(find.text('Shop Information'), 200, scrollable: find.descendant(of: find.byType(SettingsScreen), matching: find.byType(Scrollable)).first);
    expect(t.getTopLeft(find.text('Shop Information')).dx, lessThan(t.getTopLeft(find.text(Business.fixed ? 'My Login' : 'Login Method')).dx)); // do column
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
  });
}
