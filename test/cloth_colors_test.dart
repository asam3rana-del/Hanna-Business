import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/cloth_colors.dart';
import 'package:ah_developer_kiryana_store/db/cloth_repository.dart';
import 'package:ah_developer_kiryana_store/screens/product_screen.dart';
import 'package:ah_developer_kiryana_store/screens/cloth_article_form_screen.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';

/// Naya design: apna rang banana, yaad rehna, hatana; Items > + se bhi rang wala form khulta hai.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  Future<void> open() async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('opt_')).path);
    Session.username = 'malik';
    Session.role = 'admin';
    Business.notifier.value = Business.cloth;
  }

  tearDown(() {
    Session.username = null;
    Session.role = 'cashier';
  });

  Future<void> wait(WidgetTester t, [int n = 14]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  test('yaad rehta hai, dohra / tayyar rang nahi, hat jata hai, sync hota hai', () async {
    await open();
    await ClothColors.add(ClothColors.parse('rust, sea  green, RUST, black'));
    expect(await ClothColors.list(), ['Rust', 'Sea green']);
    await ClothColors.remove('rust');
    expect(await ClothColors.list(), ['Sea green']);
    expect(SyncQueueHelper.isSyncedAppSettingKey(ClothColors.settingKey), isTrue);
    final db = await AppDatabase.instance.database;
    await db.update('app_settings', {'value': 'kharab'}, where: 'key=?', whereArgs: [ClothColors.settingKey]);
    expect(await ClothColors.list(), isEmpty);
  });

  testWidgets('Items > + se design form, naye rang se design banta hai aur rang yaad rehta hai', (t) async {
    t.view.physicalSize = const Size(360, 2800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(open);
    await t.pumpWidget(const MaterialApp(home: ProductScreen()));
    await wait(t);
    await t.tap(find.text('Add design with colors'));
    await wait(t);
    await t.tap(find.widgetWithText(ActionChip, 'New color'));
    await wait(t, 5);
    await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Rust, Sea Green');
    await t.tap(find.widgetWithText(FilledButton, 'Add'));
    await wait(t);
    await t.tap(find.widgetWithText(FilterChip, 'Black'));
    await t.pump();
    await t.tap(find.widgetWithText(FilterChip, 'Sea Green')); // chuna hua rang ek tap mein hat-ta hai
    await t.enterText(find.widgetWithText(TextField, 'Design no. / name *'), '1024');
    await t.enterText(find.widgetWithText(TextField, 'Sale rate *'), '2500');
    await wait(t, 3);
    await t.tap(find.text('Save design'));
    await wait(t);
    final a = (await t.runAsync(ClothRepository.instance.articles))!.single;
    expect(a.colors.toSet(), {'Rust', 'Black'});

    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(const MaterialApp(home: ClothArticleFormScreen()));
    await wait(t);
    expect(t.widget<FilterChip>(find.widgetWithText(FilterChip, 'Rust')).selected, isFalse);
    await t.longPress(find.widgetWithText(FilterChip, 'Rust'));
    await wait(t, 5);
    await t.tap(find.widgetWithText(TextButton, 'Remove'));
    await wait(t);
    expect(find.widgetWithText(FilterChip, 'Rust'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}
