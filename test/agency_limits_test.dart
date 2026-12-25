import 'dart:io';

import 'package:ah_developer_kiryana_store/db/agency_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/models/agency.dart';
import 'package:ah_developer_kiryana_store/screens/bill_preview_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_bill_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_limits_screen.dart';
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

/// Salesman ki had, "kuch payment kuch baqi", aur salesman ke phone ki sync (cloud rules).
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final repo = AgencyRepository.instance;

  void who(String name, String role) {
    Session.username = name;
    Session.role = role;
  }

  Future<BtItem> seed() async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('lim_')).path);
    who('malik', 'admin');
    await Business.save(Business.agency);
    await repo.createItems(brand: 'Next', flavours: ['Cola'], sizes: const [BtSizeDraft(size: '1.5 L', perPack: 6, cost: 600, rate: 720, opening: 200)]);
    return (await repo.items()).single;
  }

  tearDown(() {
    Session.username = null;
    Session.role = 'cashier';
    ThemeManager.isDark.value = true;
  });

  test('salesman: rate, discount, muft, gaari aur udhaar ki had; malik azaad', () async {
    final i = await seed();
    final van = await repo.saveLoad(salesman: 'Bilal', lines: {i.code: 12});
    await repo.saveScheme(BtScheme(id: 's1', name: '10+1', buy: 10, free: 1, freeUnit: btPack));
    final db = await AppDatabase.instance.database;
    await db.insert('users', {'username': 'bilal', 'passwordHash': 'x', 'displayName': 'Bilal', 'role': 'cashier', 'active': 1});
    Future<String> sell({double packs = 1, double rate = 720, double disc = 0, double? paid, List<BtFree> free = const [], String load = '', String shop = 'Ali', String order = '', bool over = false}) =>
        repo.saveBill(shop: shop, lines: [BtLine(i.code, i.product.name, packs * 6, rate)], free: free, discount: disc,
            paid: paid ?? (packs * rate - disc).roundToDouble(), loadId: load, orderId: order, overrideCreditLimit: over);
    Matcher no(String t) => throwsA(isA<StateError>().having((e) => e.message, 'message', contains(t)));

    who('Usman', 'cashier');
    await sell();
    await sell(rate: 750); // zyada rate theek
    await expectLater(sell(rate: 1), no('rate kam'));
    await expectLater(sell(disc: 10), no('Discount ki ijazat nahi'));
    await expectLater(sell(free: [BtFree(i, 6, 0)]), no('scheme se zyada'));
    await sell(packs: 10, free: [BtFree(i, 6, 0)]);
    await expectLater(sell(load: van.id), no('Bilal ki gaari'));
    who('Bilal', 'cashier');
    await expectLater(sell(packs: 3, load: van.id), no('gaari par sirf'));
    await sell(packs: 2, load: van.id);
    await expectLater(sell(load: van.id), no('gaari par sirf'));
    // Udhaar: purana + naya milakar 20,000 tak.
    await sell(packs: 20, paid: 0, shop: 'Naya'); // 14400
    await expectLater(sell(packs: 10, paid: 0, shop: 'Naya', free: [BtFree(i, 6, 0)]), no('had Rs 20000'));
    await sell(packs: 10, paid: 2000, shop: 'Naya', free: [BtFree(i, 6, 0)]); // 14400 + 5200
    expect((await repo.shops()).firstWhere((s) => s.name == 'Naya').due, 19600);
    // Aam Counter / Quick Sale se bachna band.
    await expectLater(
        SaleRepository.instance.saveSale(lines: AgencyRepository.saleLines([BtLine(i.code, 'x', 6, 1)], const [], await repo.itemMap()),
            customerName: '', discountInput: 0, paidInput: 1, saleType: 'retail', saleDateMillis: 1),
        throwsArgumentError);
    await expectLater(SaleRepository.instance.saveQuickSale(product: i.product, qty: 1, price: 1, unit: 'pack', customerName: ''), throwsArgumentError);
    await expectLater(repo.saveLimits(const BtLimits(rate: true)), no('sirf Admin'));
    await expectLater(repo.saveOrder(shop: 'Ali', lines: [BtLine(i.code, 'x', 6, 100)]), no('rate kam'));

    // Malik ka diya hua order rate / discount salesman pahuncha sakta hai, us se kam nahi.
    who('malik', 'admin');
    final o = await repo.saveOrder(shop: 'Ali', lines: [BtLine(i.code, i.product.name, 6, 650)], discount: 20);
    await sell(rate: 500, disc: 100, paid: 0, shop: 'Naya');
    who('Usman', 'cashier');
    await expectLater(sell(rate: 640, order: o.id), no('rate kam'));
    await sell(rate: 650, disc: 20, order: o.id);

    // Malik had badle.
    who('malik', 'admin');
    await expectLater(repo.saveLimits(const BtLimits(discountPct: 101)), throwsArgumentError);
    await repo.saveLimits(const BtLimits(rate: true, discountPct: 5, maxDue: 0, overVan: true));
    who('Bilal', 'cashier');
    await sell(rate: 610);
    await expectLater(sell(rate: 590), no('laagat se kam'));
    await sell(disc: 36);
    await expectLater(sell(disc: 40), no('5%'));
    await sell(packs: 5, load: van.id);
    await sell(packs: 30, paid: 0, shop: 'Naya', free: const []);
  });

  test('dukan ki apni limit: salesman upar nahi ja sakta, malik ja sakta hai', () async {
    final i = await seed();
    await repo.addShop(name: 'Had Wali', limit: 1000);
    Future<String> sell({bool over = false}) =>
        repo.saveBill(shop: 'Had Wali', lines: [BtLine(i.code, i.product.name, 12, 720)], free: const [], paid: 0, overrideCreditLimit: over);
    who('Usman', 'cashier');
    await expectLater(sell(), throwsA(isA<SaleCreditLimitException>()));
    await expectLater(sell(over: true), throwsStateError);
    who('malik', 'admin');
    await sell(over: true);
  });

  test('had ki setting: kharab data par bhi pabandi rahe', () {
    final l = BtLimits.decode(const BtLimits(rate: true, discountPct: 3, maxDue: 0, overVan: true).encode())!;
    expect([l.rate, l.discountPct, l.maxDue, l.overVan], [true, 3, 0, true]);
    final k = BtLimits.decode('{"disc":"x","due":-5}')!;
    expect([k.rate, k.discountPct, k.maxDue, k.overVan], [false, 0, 20000, false]);
    expect(BtLimits.decode('kharab'), isNull);
  });

  test('salesman ka poora din: jo bhi cloud par jata hai, cashier wale rules us ki ijazat dete hain', () async {
    final i = await seed();
    final van = await repo.saveLoad(salesman: 'Bilal', lines: {i.code: 60});
    final db = await AppDatabase.instance.database;
    await db.delete('sync_queue');
    who('Bilal', 'cashier');
    final shop = await repo.addShop(name: 'Raste Wala');
    final o = await repo.saveOrder(shop: shop.name, shopKey: shop.key, lines: [BtLine(i.code, i.product.name, 6, 720)]);
    await repo.saveBill(shop: shop.name, shopKey: shop.key, orderId: o.id, loadId: van.id, lines: o.lines, free: const [], paid: 300);
    await repo.receive((await repo.shops()).firstWhere((s) => s.name == shop.name), 200, loadId: van.id);
    await repo.spend(van.id, category: 'Diesel', amount: 100);
    await repo.cancelOrder(await repo.saveOrder(shop: shop.name, shopKey: shop.key, lines: o.lines));
    final keys = {for (final r in await db.query('sync_queue', where: "entityType = 'app_setting'")) '${r['entityId']}'};
    expect(keys.map((k) => k.split(':')[1]).toSet(), {'order', 'bill', 'shop', 'trip'});
    final rules = File('firebase/firestore.device-roles.rules').readAsStringSync();
    final re = RegExp('^(?:${RegExp(r"matches\(\s*'(bt:[^']+)'").firstMatch(rules)![1]!})\$');
    for (final k in keys) {
      expect(re.hasMatch(k), isTrue, reason: k);
    }
    expect(re.hasMatch('bt:limits:main') || re.hasMatch('bt:load:1') || re.hasMatch('bt:scheme:1'), isFalse);
  });

  for (final ur in [false, true]) {
    testWidgets('kuch payment, kuch baqi: raqam likhte hi baqi nazar aaye aur khate mein jaye, ur=$ur', (t) async {
      t.view.physicalSize = const Size(720, 1500);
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
        await repo.addShop(name: 'Bismillah', opening: 1000);
        await Loc.setLanguage(ur ? 'ur' : 'en');
      });
      if (ur) who('Usman', 'cashier');
      final key = GlobalKey();
      final shots = Platform.environment['SHOTS'];
      Future<void> settle() async {
        for (var i = 0; i < 14; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(t.takeException(), isNull);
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

      Future<void> shot(String n) async {
        if (shots != null) await expectLater(find.byKey(key), matchesGoldenFile('$shots/${ur ? 'ur' : 'en'}_$n.png'));
      }

      await show(const BtBillScreen());
      await t.enterText(find.byType(TextField).first, 'Bismillah');
      await settle();
      await t.tap(find.byIcon(Icons.add_circle));
      await settle();
      await t.tap(find.byIcon(Icons.shopping_cart_checkout));
      await settle();
      expect(find.text(Loc.t('Discount (Rs)', 'رعایت (روپے)')), ur ? findsNothing : findsOneWidget); // salesman: had 0
      await shot('pay1');
      await t.tap(find.text(Loc.t('Some paid, some left', 'کچھ رقم ملی، کچھ باقی')));
      await settle();
      await t.enterText(find.widgetWithText(TextField, Loc.t('Paid now (Rs)', 'ابھی کتنی رقم ملی (روپے)')), '500');
      await settle();
      expect(find.text('Rs 220'), findsOneWidget);
      expect(find.text('Rs 1,220'), findsOneWidget);
      await shot('pay2');
      final save = find.widgetWithText(FilledButton, Loc.t('Save Sale', 'سیل محفوظ کریں')).last;
      await t.ensureVisible(save);
      await settle();
      await t.tap(save);
      await settle();
      expect(find.byType(BillPreviewScreen), findsOneWidget);
      await t.runAsync(() async {
        expect((await repo.shops()).single.due, 1220);
        final d = (await (await AppDatabase.instance.database).query('sales')).single;
        expect([d['total'], d['paid']], [720, 500]);
      });
      if (!ur) {
        await show(const BtLimitsScreen());
        await shot('limits');
        await t.tap(find.byType(Switch).first);
        await t.enterText(find.byType(TextField).first, '5000');
        await t.tap(find.text('Save'));
        await settle();
        await t.runAsync(() async => expect([(await repo.limits()).rate, (await repo.limits()).maxDue], [true, 5000]));
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
    });
  }
}
