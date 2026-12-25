import 'dart:io';

import 'package:ah_developer_kiryana_store/db/agency_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/models/agency.dart';
import 'package:ah_developer_kiryana_store/screens/bill_preview_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_bill_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_collect_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_day_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_loads_screen.dart';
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

/// Sale (naam likh kar), Collection aur Daily Report.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final repo = AgencyRepository.instance;
  final n = DateTime.now();
  int at(int days) => DateTime(n.year, n.month, n.day + days).millisecondsSinceEpoch;

  /// Kal: Ahmad ko 5 pack (3600) saara udhaar. Aaj ka kaam neeche.
  Future<BtItem> seed() async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('ad_')).path);
    Session.username = 'malik';
    Session.role = 'admin';
    await Business.save(Business.agency);
    await repo.createItems(brand: 'Next', flavours: ['Cola'], sizes: const [BtSizeDraft(size: '1.5 L', perPack: 6, cost: 600, rate: 720, opening: 100)]);
    final i = (await repo.items()).single;
    Future<String> bill(String shop, double packs, double paid, int due, {String method = 'Cash'}) =>
        repo.saveBill(shop: shop, lines: [BtLine(i.code, i.product.name, packs * 6, 720)], free: const [], paid: paid, method: method, dueDateMillis: due);
    final db = await AppDatabase.instance.database;
    final old = await bill('Ahmad Store', 5, 0, at(-3));
    await db.update('sales', {'createdAt': at(-10) + 3600000}, where: 'invoice = ?', whereArgs: [old]);
    await bill('Bismillah', 10, 5000, at(0)); // 7200, 2200 udhaar, aaj ki tareekh
    await bill('Madina', 2, 0, at(7)); // 1440 aage
    await bill('', 1, 720, 0, method: 'Bank'); // naqad gahak
    await repo.addShop(name: 'Purana Khata', opening: 900);
    final ahmad = (await repo.shops()).firstWhere((s) => s.name == 'Ahmad Store');
    await repo.receive(ahmad, 1000);
    // Thori wasooli par baqi ki tareekh khud aage hoti hai (purana usool); yahan guzri hui chahiye.
    await db.update('sales', {'dueDate': at(-3)}, where: 'invoice = ?', whereArgs: [old]);
    final load = await repo.saveLoad(salesman: 'Bilal', lines: {i.code: 60});
    await repo.spend(load.id, category: 'Diesel / Petrol', amount: 700);
    return i;
  }

  tearDown(() async {
    Session.username = null;
    Session.role = 'cashier';
    ThemeManager.isDark.value = true;
  });

  test('Daily Report: har raqam', () async {
    await seed();
    final r = await repo.day(n);
    expect([r.bills, r.shopCount, r.report.total.packs], [3, 2, 13]);
    expect([r.sale, r.credit, r.khataGot, r.saleGot], [9360, 3640, 1000, 5720]);
    expect([r.cashIn, r.cashOut, r.bankIn, r.bankOut], [6000, 700, 720, 0]);
    expect(r.expenses, {'Diesel / Petrol': 700});
    expect([r.otherIn, r.otherOut, r.company, r.returned], [0, 0, 0, 0]);
    expect(r.saleGot + r.khataGot + r.otherIn, r.cashIn + r.bankIn);
    expect([r.margin, r.walkIn.sale, r.vans.single.load.salesman], [13 * 120, 720, 'Bilal']);
    expect(r.shops.map((s) => (s.name, s.sale, s.cash, s.credit, s.got)),
        [('Bismillah', 7200, 5000, 2200, 0), ('Madina', 1440, 0, 1440, 0), ('Ahmad Store', 0, 0, 0, 1000)]);
    // Aaj ki baad wali wasooli se aaj ka diya udhaar nahi badalta.
    await repo.receive((await repo.shops()).firstWhere((s) => s.name == 'Bismillah'), 200);
    final r2 = await repo.day(n);
    expect([r2.credit, r2.khataGot, r2.saleGot], [3640, 1200, 5720]);
    final kal = await repo.day(DateTime(n.year, n.month, n.day - 1));
    expect([kal.empty, kal.pending, kal.low], [true, 0, isEmpty]);
    final old = await repo.day(DateTime(n.year, n.month, n.day - 10));
    expect([old.sale, old.credit, old.khataGot], [3600, 3600, 0]);
    Session.role = 'cashier';
    await expectLater(repo.day(n), throwsStateError);
  });

  test('Collection: late, aaj, aage, bina tareekh; wada aur wasooli', () async {
    await seed();
    Future<Map<String, BtCollect>> get([DateTime? x]) async => {for (final c in await repo.collection(now: x)) c.shop.name: c};
    var m = await get();
    expect(m.keys.toSet(), {'Ahmad Store', 'Bismillah', 'Madina', 'Purana Khata'});
    expect([m['Ahmad Store']!.amount, m['Ahmad Store']!.lateDays], [{BtWhen.late: 2600.0}, 3]);
    expect(m['Bismillah']!.amount, {BtWhen.today: 2200.0});
    expect([m['Madina']!.amount, m['Madina']!.nextDate], [{BtWhen.coming: 1440.0}, at(7)]);
    expect(m['Purana Khata']!.amount, {BtWhen.noDate: 900.0});
    expect(await repo.collectedToday(), 1000);

    // Parson ka wada: late se nikal kar aane wali mein; guzar jaye to dobara late.
    final a = m['Ahmad Store']!.shop;
    await repo.promise(a, DateTime(n.year, n.month, n.day + 2));
    m = await get();
    expect([m['Ahmad Store']!.amount, m['Ahmad Store']!.nextDate], [{BtWhen.coming: 2600.0}, at(2)]);
    m = await get(DateTime(n.year, n.month, n.day + 2, 9));
    expect(m['Ahmad Store']!.amount, {BtWhen.today: 2600.0});
    m = await get(DateTime(n.year, n.month, n.day + 3, 9));
    expect([m['Ahmad Store']!.amount, m['Ahmad Store']!.lateDays, m['Ahmad Store']!.broken], [{BtWhen.late: 2600.0}, 6, true]);
    await expectLater(repo.promise(a, DateTime(n.year, n.month, n.day - 1)), throwsArgumentError);

    await repo.receive(a, 2600);
    expect((await get()).containsKey('Ahmad Store'), isFalse);
  });

  test('Salesman ki list: malik khud nahi, add / hatana, report mein Office', () async {
    final i = await seed();
    final db = await AppDatabase.instance.database;
    await db.insert('users', {'username': 'malik', 'passwordHash': 'x', 'displayName': 'Asam', 'role': 'admin', 'active': 1});
    await db.insert('users', {'username': 'ali', 'passwordHash': 'x', 'displayName': 'Ali', 'role': 'cashier', 'active': 1});
    Session.username = 'Asam';
    expect(await repo.salesmen(), ['Ali', 'Bilal']); // staff ka login + gaari; malik ka naam nahi
    await repo.addSalesman('  Usman ', phone: '0300');
    expect(await repo.salesmen(), ['Ali', 'Bilal', 'Usman']);
    await expectLater(repo.addSalesman('usman'), throwsStateError);
    await expectLater(repo.addSalesman(' '), throwsArgumentError);
    await expectLater(repo.removeSalesman('Bilal'), throwsStateError); // gaari bahar
    await repo.removeSalesman('Usman');
    expect(await repo.salesmen(), ['Ali', 'Bilal']);
    await repo.addSalesman('Usman');
    await repo.saveRoute(name: 'Adda', salesman: 'Asam');
    expect(await repo.salesmen(), ['Ali', 'Bilal', 'Usman']);
    await repo.saveBill(shop: 'Madina', lines: [BtLine(i.code, i.product.name, 6, 720)], free: const [], paid: 720);
    final r = await repo.report(at(0), at(1));
    expect(r.bySalesman.map((x) => x.name), isNot(contains('Asam')));
    expect(r.bySalesman.map((x) => x.name), contains('Office'));
    await repo.addSalesman('Asam'); // khud gaari chalate hon to add kar sakte hain
    expect(await repo.salesmen(), contains('Asam'));
    expect((await repo.report(at(0), at(1))).bySalesman.map((x) => x.name), contains('Asam'));
    Session.role = 'cashier';
    await expectLater(repo.addSalesman('X'), throwsStateError);
  });

  testWidgets('Gaari load: + Add Salesman se naam chun jata hai, X se hat jata hai', (t) async {
    t.view.physicalSize = const Size(720, 1500);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(seed);
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(t.takeException(), isNull);
    }

    await t.pumpWidget(MaterialApp(theme: AppTheme.build(ThemeManager.palette, true), home: const BtLoadFormScreen()));
    await settle();
    await t.tap(find.text('Add Salesman'));
    await settle();
    await t.enterText(find.byType(TextField).hitTestable().first, 'Kashif');
    await t.tap(find.text('Save'));
    await settle();
    final chip = find.widgetWithText(InputChip, 'Kashif');
    expect(t.widget<InputChip>(chip).selected, isTrue);
    t.widget<InputChip>(chip).onDeleted!();
    await settle();
    await t.tap(find.text('Remove'));
    await settle();
    expect(find.text('Kashif'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
  });

  for (final ur in [false, true]) {
    testWidgets('naam likh kar sale, phir Collection aur Daily Report, ur=$ur', (t) async {
      t.view.physicalSize = const Size(720, 1600);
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

      await show(const BtBillScreen());
      expect(find.byIcon(Icons.event_note_outlined), findsNothing); // order yahan nahi
      // Purani dukan: do harf par samne.
      await t.enterText(find.byType(TextField).first, 'mad');
      await settle();
      expect(find.text('Madina'), findsOneWidget);
      await shot('sale_hint');
      await t.tap(find.text('Madina'));
      await settle();
      expect(find.textContaining('1,440'), findsOneWidget);
      // Naya naam: sale ke saath hi dukan ban jaye.
      await t.enterText(find.byType(TextField).first, 'Naya Dukandar');
      await settle();
      await t.enterText(find.byType(TextField).at(1), '03001234567');
      await t.tap(find.byIcon(Icons.add_circle));
      await settle();
      await shot('sale_new');
      await t.tap(find.byIcon(Icons.shopping_cart_checkout));
      await settle();
      await t.tap(find.text(Loc.t('All udhaar', 'سارا ادھار')));
      await settle();
      expect(find.byType(BillPreviewScreen), findsOneWidget);
      await t.runAsync(() async {
        final s = (await repo.shops()).firstWhere((s) => s.name == 'Naya Dukandar');
        expect([s.due, s.customer.phone], [720, '03001234567']);
      });

      await show(const BtCollectScreen());
      expect(find.text('Ahmad Store'), findsOneWidget);
      expect(find.text('Bismillah'), findsNothing);
      await shot('collect');
      await t.tap(find.byIcon(Icons.south_west).first);
      await settle();
      await t.tap(find.text(Loc.t('Save', 'محفوظ کریں')).hitTestable().last);
      await settle();
      expect(find.text('Ahmad Store'), findsNothing);
      expect(find.text('Bismillah'), findsOneWidget); // late khatam: khud "Aaj" khula

      await show(const BtDayScreen());
      await shot('day1');
      await t.drag(find.byType(ListView), const Offset(0, -700));
      await settle();
      await shot('day2');
      await t.drag(find.byType(ListView), const Offset(0, -900));
      await settle();
      await shot('day3');
      await show(const BtDayScreen());
      await t.tap(find.byIcon(Icons.chevron_left).first);
      await settle();
      expect(find.text(Loc.t('No sale on this day.', 'اس دن کوئی سیل نہیں ہوئی۔')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
    });
  }
}
