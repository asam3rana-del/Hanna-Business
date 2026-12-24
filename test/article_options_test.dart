import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/article_options.dart';
import 'package:ah_developer_kiryana_store/db/shoe_repository.dart';
import 'package:ah_developer_kiryana_store/screens/product_screen.dart';
import 'package:ah_developer_kiryana_store/screens/shoe_article_form_screen.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';

/// Naya article: apna rang / size banana, yaad rehna, hatana; Items > + se bhi rang / size wala form khulta hai.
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
    Business.notifier.value = Business.garments;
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

  test('yaad rehta hai, dohra nahi, hat jata hai, sync hota hai', () async {
    await open();
    const c = ArticleOptions.color, s = ArticleOptions.size;
    expect(ArticleOptions.parse(c, ' sky  blue , Peach, peach'), ['Sky blue', 'Peach']);
    expect(ArticleOptions.parse(s, '45, 46'), ['45', '46']);
    expect(ArticleOptions.parse(s, 'Free Size').single.toUpperCase(), 'FREE-SIZE');
    expect(ArticleOptions.parse(s, ' , '), isEmpty);
    await ArticleOptions.add(c, ['Peach', 'Sky blue']);
    await ArticleOptions.add(c, ['PEACH']);
    await ArticleOptions.add(s, ['46', '45']);
    expect(await ArticleOptions.list(c), ['Peach', 'Sky blue']);
    expect(await ArticleOptions.list(s), ['45', '46']);
    await ArticleOptions.remove(c, 'Peach');
    expect(await ArticleOptions.list(c), ['Sky blue']);
    expect(await ArticleOptions.list(s), ['45', '46']);
    expect(SyncQueueHelper.isSyncedAppSettingKey(ArticleOptions.settingKey), isTrue);
    final db = await AppDatabase.instance.database;
    await db.update('app_settings', {'value': 'kharab'}, where: 'key=?', whereArgs: [ArticleOptions.settingKey]);
    expect(await ArticleOptions.list(s), isEmpty);
  });

  testWidgets('Items > + se rang / size form, naya rang + size se article banta hai', (t) async {
    t.view.physicalSize = const Size(360, 2800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(open);
    await t.pumpWidget(const MaterialApp(home: ProductScreen()));
    await wait(t);
    await t.tap(find.text('Add with colors & sizes'));
    await wait(t);
    expect(find.byType(ShoeArticleFormScreen), findsOneWidget);

    Future<void> add(String chip, String text) async {
      await t.tap(find.widgetWithText(ActionChip, chip));
      await wait(t, 5);
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), text);
      await t.tap(find.widgetWithText(FilledButton, 'Add'));
      await wait(t);
    }

    await add('New color', 'Peach');
    await add('New size', '46, 47, 48');
    expect(t.widget<FilterChip>(find.widgetWithText(FilterChip, 'Peach')).selected, isTrue);
    await t.tap(find.widgetWithText(FilterChip, '47')); // chuna hua size ek tap mein hat-ta hai
    await t.enterText(find.widgetWithText(TextField, 'Article no. / name *'), 'A1');
    await t.enterText(find.widgetWithText(TextField, 'Sale price *'), '900');
    await wait(t, 3);
    await t.tap(find.text('Save article'));
    await wait(t);
    final a = (await t.runAsync(ShoeRepository.instance.articles))!.single;
    expect(a.colors, ['Peach']);
    expect(a.sizes, ['46', '48']);

    await t.pumpWidget(const SizedBox());
    // Agla article: rang aur size pehle se maujood (chune hue nahi).
    await t.pumpWidget(const MaterialApp(home: ShoeArticleFormScreen(key: ValueKey(2))));
    await wait(t);
    expect(t.widget<FilterChip>(find.widgetWithText(FilterChip, 'Peach')).selected, isFalse);
    expect(find.widgetWithText(FilterChip, '47'), findsOneWidget);
    await t.longPress(find.widgetWithText(FilterChip, 'Peach'));
    await wait(t, 5);
    await t.tap(find.widgetWithText(TextButton, 'Remove'));
    await wait(t);
    expect(find.widgetWithText(FilterChip, 'Peach'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}
