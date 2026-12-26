import 'dart:io';

import 'package:ah_developer_kiryana_store/db/agency_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/models/agency.dart';
import 'package:ah_developer_kiryana_store/screens/biz_kit.dart';
import 'package:ah_developer_kiryana_store/screens/bt_day_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_double_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_orders_screen.dart';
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

/// Ek order ke do bill: dashboard, Orders, Daily Report par laal warning, aur screen se ek bill wapas.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final repo = AgencyRepository.instance;

  Future<void> seed() async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('dbl_')).path);
    Session.username = 'malik';
    Session.role = 'admin';
    await Business.save(Business.agency);
    await repo.createItems(brand: 'Next', flavours: ['Cola'], sizes: const [BtSizeDraft(size: '1.5 L', perPack: 6, cost: 600, rate: 720, opening: 100)]);
    final i = (await repo.items()).single;
    final lines = [BtLine(i.code, i.product.name, 30, 720)];
    await repo.addShop(name: 'Ahmad Store');
    final o = await repo.saveOrder(shop: 'Ahmad Store', lines: lines);
    final db = await AppDatabase.instance.database;
    for (var k = 0; k < 2; k++) {
      // Doosre (offline) phone ko order abhi khula nazar aata hai.
      await db.update('app_settings', {'value': o.encode()}, where: "key LIKE 'bt:order:%'");
      await repo.saveBill(shop: 'Ahmad Store', orderId: o.id, lines: lines, free: const [], paid: k * 1000);
    }
  }

  tearDown(() async {
    Session.username = null;
    Session.role = 'cashier';
    ThemeManager.isDark.value = true;
  });

  for (final ur in [false, true]) {
    testWidgets('warning har jagah, Admin ek bill wapas kare, ur=$ur', (t) async {
      t.view.physicalSize = const Size(720, 1400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      ThemeManager.isDark.value = ur;
      await t.runAsync(() async {
        final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
        for (final (f, l) in [('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']), ('MaterialIcons', ['MaterialIcons-Regular.otf'])]) {
          final x = FontLoader(f);
          for (final y in l) {
            x.addFont(Future.value(ByteData.sublistView(File('$fonts/$y').readAsBytesSync())));
          }
          await x.load();
        }
        await seed();
        await Loc.setLanguage(ur ? 'ur' : 'en');
        final kit = (await loadBizDash())!;
        expect([kit.cards.first.bad, kit.cards.first.title, kit.badges['bt_orders']], [true, 'Ahmad Store', 1]);
        expect(kit.cards.first.open(), isA<BtDoubleScreen>());
        Session.role = 'cashier'; // salesman ko nahi
        expect((await loadBizDash())!.badges['bt_orders'], 0);
        Session.role = 'admin';
      });
      Future<void> settle() async {
        for (var i = 0; i < 14; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(t.takeException(), isNull);
      }

      final key = GlobalKey();
      final shots = Platform.environment['SHOTS'];
      Future<void> shot(String x) async {
        if (shots != null) await expectLater(find.byKey(key), matchesGoldenFile('$shots/${ur ? 'ur' : 'en'}_$x.png'));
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

      await show(const BtDayScreen());
      await t.scrollUntilVisible(find.byIcon(Icons.copy_all_outlined), 200, scrollable: find.byType(Scrollable).first);
      await show(const BtOrdersScreen());
      await shot('dbl_orders');
      await t.tap(find.byType(BtDoubleBanner));
      await settle();
      expect(find.byIcon(Icons.undo), findsNWidgets(2));
      await shot('dbl_screen');
      await t.tap(find.byIcon(Icons.undo).last);
      await settle();
      await shot('dbl_confirm');
      await t.tap(find.text(Loc.t('Return bill', 'بل واپس')));
      await settle();
      expect(find.byIcon(Icons.verified_outlined), findsOneWidget);
      await t.runAsync(() async {
        expect((await repo.bills()).single.paid, 0);
        expect((await repo.shops()).single.due, 3600);
      });
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
    });
  }
}
