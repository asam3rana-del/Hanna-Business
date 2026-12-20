import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/license/license_service.dart';
import 'package:ah_developer_kiryana_store/main.dart';
import 'package:ah_developer_kiryana_store/screens/business_pick_screen.dart';
import 'package:ah_developer_kiryana_store/screens/dashboard_screen.dart';
import 'package:ah_developer_kiryana_store/screens/login_screen.dart';
import 'package:ah_developer_kiryana_store/services/app_lock.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/demo_mode.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// POORI app (main.dart) ke saath: karobar chunne ke baad agli screen khulti hai.
/// (Sirf screen ka test ye nahi pakarta: AppLock.navigatorKey purana Navigator saath le aata hai.)
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  Future<void> wait(WidgetTester t) async {
    for (var i = 0; i < 15; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> start(WidgetTester t) async {
    t.view.physicalSize = const Size(800, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      await AppDatabase.instance.close();
      await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('start_')).path);
      await LicenseService.check();
      await Business.load();
    });
    addTearDown(() {
      Business.notifier.value = '';
      Session.username = null;
      Session.role = 'cashier';
    });
  }

  testWidgets('pehli dafa: karobar chuno, START -> login / setup', (t) async {
    await start(t);
    await t.pumpWidget(const AhDeveloperApp());
    await wait(t);
    expect(find.byType(BusinessPickScreen), findsOneWidget);
    await t.tap(find.text('Shoe Shop'));
    await t.pump();
    await t.tap(find.text('START'));
    await wait(t);
    expect(Business.current, Business.footwear);
    expect(find.byType(BusinessPickScreen), findsNothing);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(AppLock.navigatorKey.currentState!.canPop(), isFalse); // back se picker wapas nahi
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('Settings se badlo -> naye karobar ka dashboard', (t) async {
    await start(t);
    Session.username = 'malik';
    Session.role = 'admin';
    await t.runAsync(() => Business.save(Business.hardware));
    await t.pumpWidget(const AhDeveloperApp());
    await wait(t);
    AppLock.navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const BusinessPickScreen(change: true)));
    await wait(t);
    await t.tap(find.text('Pharmacy'));
    await t.pump();
    await t.tap(find.text('SAVE'));
    await wait(t);
    await t.tap(find.text('Change'));
    await wait(t);
    expect(Business.current, Business.pharmacy);
    expect(find.byType(BusinessPickScreen), findsNothing);
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(find.textContaining('Pharmacy'), findsWidgets);
    expect(AppLock.navigatorKey.currentState!.canPop(), isFalse);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('Demo shop on -> login screen, karobar wahi', (t) async {
    await start(t);
    Session.username = 'malik';
    Session.role = 'admin';
    await t.runAsync(() => Business.save(Business.cloth));
    await t.pumpWidget(const AhDeveloperApp());
    await wait(t);
    expect(find.byType(DashboardScreen), findsOneWidget);
    await t.runAsync(() async {
      await AppDatabase.instance.close();
      await Session.clear();
      await DemoMode.setEnabled(true);
      await Business.adopt(Business.current);
    });
    await wait(t);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(DashboardScreen), findsNothing);
    expect(await t.runAsync(Business.load), Business.cloth);
    await t.runAsync(() async {
      await AppDatabase.instance.close();
      await DemoMode.setEnabled(false);
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}
