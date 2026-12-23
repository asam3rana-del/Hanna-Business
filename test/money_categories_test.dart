import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/balance_sheet_repository.dart';
import 'package:ah_developer_kiryana_store/db/cash_repository.dart';
import 'package:ah_developer_kiryana_store/db/dashboard_board_repository.dart';
import 'package:ah_developer_kiryana_store/db/expense_repository.dart';
import 'package:ah_developer_kiryana_store/db/money_categories.dart';
import 'package:ah_developer_kiryana_store/screens/cash_screen.dart';
import 'package:ah_developer_kiryana_store/screens/expense_screen.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';

/// Apni categories: list khali se shuru, nayi banana / hatana, aur har qism ka munafe par sahi asar.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  Future<void> open() async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('cat_')).path);
    Session.username = 'malik';
    Session.role = 'admin';
  }

  tearDown(() {
    Session.username = null;
    Session.role = 'cashier';
  });

  test('khali se shuru; banana, dohra nahi, hatana; sync hoti hai', () async {
    await open();
    expect(await MoneyCategories.all(), isEmpty);
    await MoneyCategories.add('  Bijli   Bill ', MoneyKind.expense, cashIn: false);
    await MoneyCategories.add('Income: Kiraya', MoneyKind.other, cashIn: true);
    expect((await MoneyCategories.list(cashIn: false)).single.name, 'Bijli Bill');
    expect((await MoneyCategories.list(cashIn: true)).single.name, 'Income Kiraya'); // ':' nahi, warna kamai gini jati
    await expectLater(MoneyCategories.add('bijli bill', MoneyKind.expense, cashIn: false), throwsArgumentError);
    await expectLater(MoneyCategories.add('X', MoneyKind.income, cashIn: false), throwsArgumentError);
    await expectLater(MoneyCategories.add(' : ', MoneyKind.expense, cashIn: false), throwsArgumentError);
    await MoneyCategories.remove((await MoneyCategories.list(cashIn: false)).single);
    expect(await MoneyCategories.list(cashIn: false), isEmpty);
    expect(MoneyCategories.parse('kharab'), isEmpty);
    expect(SyncQueueHelper.isSyncedAppSettingKey(MoneyCategories.settingKey), isTrue);
  });

  test('cashier ki banai category isi device par rehti hai, cloud queue mein nahi jati', () async {
    await open();
    await MoneyCategories.add('Bijli', MoneyKind.expense, cashIn: false);
    final db = await AppDatabase.instance.database;
    Future<int> queued() async => (await db.query('sync_queue', where: "entityType='app_setting'")).length;
    final before = await queued();
    expect(before, greaterThan(0));
    Session.role = 'cashier';
    await MoneyCategories.add('Chai', MoneyKind.expense, cashIn: false);
    expect(await queued(), before);
    expect((await MoneyCategories.list(cashIn: false)).map((c) => c.name), ['Bijli', 'Chai']);
    await expectLater(MoneyCategories.add('bijli', MoneyKind.expense, cashIn: false), throwsArgumentError);
    Session.role = 'admin';
    await MoneyCategories.add('Chai Pani', MoneyKind.expense, cashIn: false);
    expect(MoneyCategories.parse('${(await db.query('app_settings', where: 'key=?', whereArgs: ['money_categories'])).single['value']}').map((c) => c.name),
        ['Bijli', 'Chai Pani']);
    await MoneyCategories.remove((await MoneyCategories.list(cashIn: false)).firstWhere((c) => c.name == 'Chai'));
    expect((await MoneyCategories.list(cashIn: false)).map((c) => c.name), ['Bijli', 'Chai Pani']);
  });

  test('har qism ka munafa aur balance sheet par asar', () async {
    await open();
    Future<void> save(String type, String name, MoneyKind k, double amount) =>
        CashRepository.instance.save(type: type, amount: amount, method: 'cash', category: name, kind: k, note: 'n');
    await save('IN', 'Kiraya', MoneyKind.income, 5000);
    await save('IN', 'Ghar se laya', MoneyKind.owner, 20000);
    await save('IN', 'Dost se udhaar', MoneyKind.other, 7000);
    await save('OUT', 'Bijli', MoneyKind.expense, 1200);
    await save('OUT', 'Ghar kharch', MoneyKind.owner, 3000);
    await save('OUT', 'Bank jama', MoneyKind.other, 4000);
    await ExpenseRepository.instance.save(amount: 300, category: 'Chai', method: 'cash');
    final d = await DashboardBoardRepository.instance.load(DashPeriod.days30);
    expect([d.now.expenses, d.now.profit], [1500, 3500]);
    final b = (await BalanceSheetRepository.instance.load()).figures;
    expect([b.ownerCapitalIn, b.ownerDrawings, b.netProfit], [20000, 3000, 3500]);
    final t = await CashRepository.instance.todayTotals();
    expect([t.cashIn, t.cashOut], [32000, 8500]);
    expect((await CashRepository.instance.recent()).map((r) => r.reason),
        containsAll(['Income: Kiraya | n', 'Owner: Capital - Ghar se laya | n', 'Dost se udhaar | n', 'Owner: Drawings - Ghar kharch | n', 'Bank jama | n']));
    await expectLater(save('OUT', 'X', MoneyKind.income, 1), throwsArgumentError);
  });

  Future<void> wait(WidgetTester t, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('Expense screen: purani list nahi, category ke baghair save nahi, nayi bana kar save', (t) async {
    t.view.physicalSize = const Size(700, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(open);
    await t.pumpWidget(const MaterialApp(home: ExpenseScreen()));
    await wait(t);
    expect(find.text('Food Authority License Fees'), findsNothing);
    await t.enterText(find.widgetWithText(TextField, 'Amount'), '450');
    await t.tap(find.text('SAVE EXPENSE'));
    await wait(t, 3);
    expect(find.text('Choose a category or make a new one'), findsOneWidget);
    await t.tap(find.text('New category'));
    await wait(t, 4);
    expect(find.text('What is this money?'), findsNothing);
    await t.enterText(find.widgetWithText(TextField, 'Category name'), 'Chai Pani');
    await t.tap(find.text('Add'));
    await wait(t);
    await t.tap(find.text('SAVE EXPENSE'));
    await wait(t);
    final e = (await t.runAsync(() => ExpenseRepository.instance.recent()))!.single;
    expect([e.category, e.amount], ['Chai Pani', 450]);
    await t.longPress(find.widgetWithText(ChoiceChip, 'Chai Pani'));
    await wait(t, 4);
    await t.tap(find.text('Remove'));
    await wait(t);
    expect(find.widgetWithText(ChoiceChip, 'Chai Pani'), findsNothing);
    expect(find.text('Chai Pani'), findsOneWidget); // purani entry apni jagah
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('Cash screen: Cash In ki nayi category "Income" se, Cash Out ki alag list', (t) async {
    t.view.physicalSize = const Size(700, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(open);
    await t.pumpWidget(const MaterialApp(home: CashScreen()));
    await wait(t);
    await t.enterText(find.widgetWithText(TextField, 'Amount'), '9000');
    await t.tap(find.text('New category'));
    await wait(t, 4);
    expect(find.text('What is this money?'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Category name'), 'Dukaan Kiraya');
    await t.tap(find.text('Add'));
    await wait(t);
    await t.tap(find.text('SAVE CASH RECEIVED'));
    await wait(t);
    expect((await t.runAsync(() => CashRepository.instance.recent()))!.single.reason, 'Income: Dukaan Kiraya');
    await t.tap(find.text('Cash Out'));
    await wait(t);
    expect(find.widgetWithText(ChoiceChip, 'Dukaan Kiraya'), findsNothing);
    expect(find.text('SAVE CASH OUT'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}
