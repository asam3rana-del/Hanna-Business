import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/shoe_repository.dart';
import 'package:ah_developer_kiryana_store/screens/purchase_screen.dart';
import 'package:ah_developer_kiryana_store/screens/shoe_article_form_screen.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Purchase > + (naya product): rang / size ke saath naya article seedha bill mein; stock sirf bill save par.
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

  testWidgets('naya article rang ke saath bill mein', (t) async {
    t.view.physicalSize = const Size(400, 3200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(open);
    await t.pumpWidget(const MaterialApp(home: PurchaseScreen()));
    await wait(t);
    // Item ka naam likh kar "+": poora form (article no., brand, category, rang, size) seedha khulta hai.
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && (w.decoration?.hintText ?? '').startsWith('Type')), 'Crocs 9');
    await t.tap(find.byTooltip('New product'));
    await wait(t);
    expect(find.byType(ShoeArticleFormScreen), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Brand'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Crocs 9'), findsOneWidget); // naam dobara nahi likhna parta
    await t.tap(find.widgetWithText(FilterChip, 'Black'));
    await t.enterText(find.widgetWithText(TextField, 'Sizes *'), '40, 41, 42');
    await t.pump();
    final boxes = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == '0');
    await t.enterText(boxes.at(0), '4'); // sirf 40 aur 42 khareede
    await t.enterText(boxes.at(2), '3');
    await t.enterText(find.widgetWithText(TextField, 'Sale price *'), '900');
    await t.tap(find.text('Add to bill')); // khareed ka rate nahi: rukna chahiye
    await wait(t);
    expect(find.byType(ShoeArticleFormScreen), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Purchase rate *'), '600');
    await t.tap(find.text('Add to bill'));
    await wait(t);
    expect(find.byType(ShoeArticleFormScreen), findsNothing);
    expect(find.textContaining('Crocs 9'), findsNWidgets(2));
    expect(find.textContaining('4200'), findsWidgets);
    final a = (await t.runAsync(ShoeRepository.instance.articles))!.single;
    expect(a.sizes, ['40', '42']);
    expect(a.totalPairs, 0); // bill save hone tak stock nahi barhta
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && (w.decoration?.hintText ?? '').startsWith('Party Name')), 'Service');
    t.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).clearSnackBars(); // neeche ka paigham button ko dhakta hai
    await wait(t, 6);
    await t.tap(find.text('SAVE PURCHASE'));
    await wait(t);
    await t.tap(find.text('Yes, Save as Credit'));
    await wait(t, 24);
    final b = (await t.runAsync(ShoeRepository.instance.articles))!.single;
    expect(b.variants.map((v) => v.stock).toList(), [4, 3]);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('saada item: chhota form, saari tayyar categories ke saath', (t) async {
    t.view.physicalSize = const Size(400, 3200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(open);
    await t.pumpWidget(const MaterialApp(home: PurchaseScreen()));
    await wait(t);
    await t.tap(find.byTooltip('New product'));
    await wait(t);
    await t.tap(find.textContaining('Simple item'));
    await wait(t);
    expect(find.text('Add New Product'), findsOneWidget);
    await t.tap(find.byTooltip('Pick category'));
    await wait(t);
    expect(find.byWidgetPredicate((w) => w is PopupMenuItem<String>).evaluate().length, greaterThan(8));
    await t.tap(find.byWidgetPredicate((w) => w is PopupMenuItem<String>).last);
    await wait(t);
    await t.tap(find.textContaining('Add more units'));
    await wait(t);
    expect(find.textContaining('SECONDARY UNIT'), findsOneWidget);
    expect(find.textContaining('TERTIARY UNIT'), findsNothing); // sab se choti unit nahi hoti
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}
