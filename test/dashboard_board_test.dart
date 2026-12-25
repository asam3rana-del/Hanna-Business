import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/cloth_repository.dart';
import 'package:ah_developer_kiryana_store/db/dashboard_board_repository.dart';
import 'package:ah_developer_kiryana_store/db/expense_repository.dart';
import 'package:ah_developer_kiryana_store/db/hardware_repository.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/shoe_repository.dart';
import 'package:ah_developer_kiryana_store/desktop/desktop_prefs.dart';
import 'package:ah_developer_kiryana_store/models/cloth.dart';
import 'package:ah_developer_kiryana_store/models/hardware.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/models/shoe.dart';
import 'package:ah_developer_kiryana_store/screens/biz_kit.dart';
import 'package:ah_developer_kiryana_store/screens/dashboard_screen.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/dashboard_prefs.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/theme/app_theme.dart';
import 'package:ah_developer_kiryana_store/theme/theme_manager.dart';
import 'package:ah_developer_kiryana_store/widgets/dash_board.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final board = DashboardBoardRepository.instance;

  Future<void> open(String business, {String role = 'admin'}) async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('dash_')).path);
    Session.username = 'malik';
    Session.role = 'admin';
    await Business.save(business);
    DashboardPrefs.boardStyle.value = 'new';
    switch (business) {
      case Business.hardware:
        await HardwareRepository.instance.create(const HwItemDraft(item: 'PVC Pipe', company: 'Popular', group: HwGroup.sanitary, reorder: 5, sizes: [
          HwSizeDraft(size: '1/2 inch', cost: 180, retail: 250, opening: 60),
          HwSizeDraft(size: '1 inch', cost: 380, retail: 480, opening: 3),
        ]));
      case Business.cloth:
        await ClothRepository.instance.createArticle(
            const ClothArticleDraft(design: 'WW 990', brand: 'Gul Ahmed', colors: ['Black', 'Navy'], cost: 3200, salePrice: 4500),
            opening: {'Black': 12, 'Navy': 9});
      case Business.garments || Business.footwear:
        await ShoeRepository.instance.createArticle(
            const ShoeArticleDraft(article: '102', brand: 'Local', category: 'Casual', colors: ['Black'], sizes: ['8', '9'], cost: 700, salePrice: 1200),
            opening: {'Black|8': 40, 'Black|9': 1});
      default:
        await ProductRepository.instance.upsert(const Product(barcode: 'X1', name: 'Test Item', category: 'Aam', unit: 'pcs', cost: 60, salePrice: 100, stock: 500));
        await ProductRepository.instance.upsert(const Product(barcode: 'X2', name: 'Doosri Cheez', unit: 'kg', cost: 700, salePrice: 900, stock: 4));
    }
    Session.role = role;
  }

  Future<List<Product>> goods() async => switch (Business.current) {
        Business.hardware => [for (final a in await HardwareRepository.instance.items()) for (final v in a.variants) v.product],
        Business.cloth => [for (final a in await ClothRepository.instance.articles()) for (final v in a.variants) v.product],
        Business.garments || Business.footwear => [for (final a in await ShoeRepository.instance.articles()) for (final v in a.variants) v.product],
        _ => [(await ProductRepository.instance.find('X1'))!, (await ProductRepository.instance.find('X2'))!],
      };

  Future<String> sell(Product v, double qty, int daysAgo, {double? paid, String customer = ''}) {
    final now = DateTime.now();
    final total = qty * v.salePrice;
    return SaleRepository.instance.saveSale(
      lines: [SaleLine(itemName: v.name, barcode: v.barcode, qty: qty, unit: v.unit, unitPrice: v.salePrice, cost: v.cost * qty, amount: total, mainUnit: v.unit)],
      customerName: customer,
      discountInput: 0,
      paidInput: paid ?? total,
      saleType: 'retail',
      saleDateMillis: (daysAgo == 0 ? now : DateTime(now.year, now.month, now.day - daysAgo, 12)).millisecondsSinceEpoch,
      overrideCreditLimit: true,
      limitsChecked: true, // namoona data; agency ke cashier par aam sale band hai
    );
  }

  tearDown(() {
    DesktopPrefs.debugIsDesktop = null;
    ThemeManager.isDark.value = true;
    DashboardPrefs.boardStyle.value = null;
    Business.notifier.value = '';
    Session.username = null;
    Session.role = 'cashier';
  });

  test('muddat aur chart ke nuqte: koi din na chhute, na dohra gina jaye', () {
    final now = DateTime(2026, 3, 31, 15);
    for (final (p, n) in const [(DashPeriod.days30, 30), (DashPeriod.months3, 13), (DashPeriod.year, 12)]) {
      final s = DashSpan.of(p, now);
      expect(s.buckets.length, n);
      expect(s.buckets.first, s.start, reason: '$p');
      expect(s.prevEnd.isAfter(s.start), isFalse);
      final days = <String, double>{};
      for (var d = s.start; d.isBefore(s.end); d = DateTime(d.year, d.month, d.day + 1)) {
        days[d.toIso8601String().substring(0, 10)] = 1;
      }
      expect(bucketTotals(s.buckets, days).fold(0.0, (a, b) => a + b), days.length, reason: '$p');
    }
    expect(DashSpan.of(DashPeriod.year, now).buckets.map((d) => d.month), [4, 5, 6, 7, 8, 9, 10, 11, 12, 1, 2, 3]);
    expect(percentChange(150, 100), 50);
    expect(percentChange(50, 100), -50);
    expect(percentChange(50, 0), isNull);
    expect([dashShort(950), dashShort(1500), dashShort(250000), dashShort(12000000)], ['950', '1.5k', '2.5L', '1.2cr']);
    expect(dashRs(-1200), '-Rs 1,200');
  });

  test('figures, wapas bill bahar, kharcha; size ek line mein, bari unit chhoti unit mein', () async {
    await open(Business.cloth);
    final g = await goods();
    await sell(g[0], 2, 0);
    await sell(g[1], 1, 5, paid: 1000, customer: 'Ali');
    await sell(g[1], 1, 40);
    final back = await sell(g[1], 3, 1);
    // Aam item, bari unit mein: 2 carton = 24 piece.
    await ProductRepository.instance.upsert(const Product(barcode: 'C1', name: 'Dhaga', unit: 'pcs', cost: 10, salePrice: 20, stock: 100));
    final db = await AppDatabase.instance.database;
    final carton = await sell((await ProductRepository.instance.find('C1'))!, 2, 2);
    await db.update('sale_items', {'conversionFactor': 12.0}, where: 'invoice=?', whereArgs: [carton]);
    await db.update('sales', {'status': 'returned'}, where: 'invoice=?', whereArgs: [back]);
    await ExpenseRepository.instance.save(category: 'Rent', amount: 1500, method: 'cash');
    final kit = (await loadBizDash())!;
    final d = await board.load(DashPeriod.days30, groups: kit.groups);
    expect([d.now.sale, d.now.bills, d.now.expenses], [13540, 3, 1500]);
    expect(d.now.profit, 13540 - (3 * 3200 + 20) - 1500);
    expect(d.before.sale, 4500);
    expect(d.saleLine.fold(0.0, (a, b) => a + b), 13540);
    expect(d.top.map((x) => (x.name, x.sold)), [('WW 990', 3.0), ('Dhaga', 24.0)]);
    expect(d.live.firstWhere((x) => x.customer == 'Ali').due, 3500);
    expect(kit.openItem!(d.top.first.groupKey!), isNotNull);
    Session.role = 'manager';
    expect((await board.load(DashPeriod.days30)).now.profit, isNull);
    Session.role = 'cashier';
    final c = await board.load(DashPeriod.year);
    expect([c.period, c.now.sale, c.top, c.live], [DashPeriod.today, 9000, isEmpty, isEmpty]);
  });

  Future<void> wait(WidgetTester t, [int n = 14]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  for (final b in Business.all) {
    for (final (name, w, h, desktop, role, dark) in const [
      ('phone', 360.0, 5200.0, false, 'cashier', true),
      ('tablet', 800.0, 2000.0, false, 'admin', false),
      ('pc', 1240.0, 1700.0, true, 'manager', true),
    ]) {
      testWidgets('$b: $name', (t) async {
        t.view.physicalSize = Size(w, h);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        DesktopPrefs.debugIsDesktop = desktop;
        ThemeManager.isDark.value = dark;
        final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
        await t.runAsync(() async {
          final roboto = FontLoader('Roboto');
          for (final n in const ['Regular', 'Bold', 'Black']) {
            roboto.addFont(Future.value(ByteData.sublistView(File('$fonts/Roboto-$n.ttf').readAsBytesSync())));
          }
          await roboto.load();
          await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(File('$fonts/MaterialIcons-Regular.otf').readAsBytesSync())))).load();
          await open(b, role: role);
          final g = await goods();
          for (var i = 0; i < 40; i += 3) {
            await sell(g[i % 2], 1 + (i % 4), i, paid: i == 3 ? 50 : null, customer: i == 3 ? 'Ali Raza' : '');
          }
          await ExpenseRepository.instance.save(category: 'Rent', amount: 900, method: 'cash');
        });
        await t.pumpWidget(MaterialApp(
            theme: AppTheme.build(ThemeManager.palette, dark).copyWith(platform: TargetPlatform.android), debugShowCheckedModeBanner: false, home: const DashboardScreen()));
        await wait(t, 24);
        if (find.byType(AlertDialog).evaluate().isNotEmpty) {
          await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)).first);
          await wait(t, 6);
        }
        expect(t.takeException(), isNull);
        final full = role != 'cashier';
        expect(find.byType(DashChart), full ? findsOneWidget : findsNothing);
        expect(find.byType(DashStatCard), findsNWidgets(4));
        expect(find.text('Net profit'), role == 'admin' ? findsOneWidget : findsNothing);
        final shots = Platform.environment['DASH_SHOTS'];
        if (shots != null) await expectLater(find.byType(MaterialApp), matchesGoldenFile('$shots/$b $name.png'));
        if (full) {
          await t.tap(find.text('3 Months'));
          await wait(t, 6);
          expect(t.takeException(), isNull);
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 10));
      });
    }
  }
}
