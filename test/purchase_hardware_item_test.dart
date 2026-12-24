import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/hardware_repository.dart';
import 'package:ah_developer_kiryana_store/screens/purchase_screen.dart';
import 'package:ah_developer_kiryana_store/screens/hardware_item_form_screen.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Purchase > + (naya product): company / size ke saath naya item seedha bill mein; stock sirf bill save par.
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
    Business.notifier.value = Business.hardware;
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

  testWidgets('naya item size ke saath bill mein, stock sirf bill save par', (t) async {
    t.view.physicalSize = const Size(420, 4200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(open);
    final repo = HardwareRepository.instance;
    Finder label(String s) => find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == s);

    Future<void> openForm(String name) async {
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(const MaterialApp(home: PurchaseScreen()));
      await wait(t);
      await t.enterText(find.byWidgetPredicate((w) => w is TextField && (w.decoration?.hintText ?? '').startsWith('Type')), name);
      await t.tap(find.byTooltip('New product'));
      await wait(t);
      expect(find.byType(HardwareItemFormScreen), findsOneWidget);
    }

    await openForm('Naya Maal');
    expect(find.widgetWithText(TextField, 'Naya Maal'), findsOneWidget);
    await t.enterText(label('Company / brand'), 'Alpha');
    await t.tap(find.widgetWithText(ActionChip, 'New size'));
    await wait(t, 5);
    await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '7/16", 1/2", 3/4"');
    await t.tap(find.widgetWithText(FilledButton, 'Add'));
    await wait(t, 6);
    expect(label('Quantity bought'), findsNWidgets(3));
    for (var i = 0; i < 2; i++) { // teesra size nahi khareeda: na bane
      await t.enterText(label('Purchase rate *').at(i), '100');
      await t.enterText(label('Retail *').at(i), '150');
      await t.enterText(label('Quantity bought').at(i), '${i + 4}');
    }
    await t.tap(find.text('Add to bill'));
    await wait(t);
    expect(find.byType(HardwareItemFormScreen), findsNothing);
    var v = (await t.runAsync(repo.variants))!;
    expect(v.length, 2);
    expect(v.every((x) => x.stock == 0), isTrue);
    expect(v.every((x) => x.company == 'Alpha' && x.retail == 150), isTrue);
    expect(find.textContaining('900'), findsWidgets);

    await t.enterText(find.byWidgetPredicate((w) => w is TextField && (w.decoration?.hintText ?? '').startsWith('Party Name')), 'Service');
    t.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).clearSnackBars();
    await wait(t, 6);
    await t.tap(find.text('SAVE PURCHASE'));
    await wait(t);
    await t.tap(find.text('Yes, Save as Credit'));
    await wait(t, 24);
    v = (await t.runAsync(repo.variants))!;
    expect({for (final x in v) x.stock}, {4.0, 5.0});
    expect(v.every((x) => (x.costPerUnit - 100).abs() < 0.01), isTrue);

    // Agle item mein apna banaya size chips mein maujood.
    await openForm('Doosra');
    expect(find.widgetWithText(FilterChip, '7/16"'), findsOneWidget);
    await t.tap(find.textContaining('Simple item'));
    await wait(t);
    expect(find.text('Add New Product'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}
