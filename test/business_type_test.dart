import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/hardware_repository.dart';
import 'package:ah_developer_kiryana_store/db/menu_repository.dart';
import 'package:ah_developer_kiryana_store/models/hardware.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/screens/biz_kit.dart';
import 'package:ah_developer_kiryana_store/screens/business_pick_screen.dart';
import 'package:ah_developer_kiryana_store/services/due_alert_service.dart';
import 'package:ah_developer_kiryana_store/utils/bulk_rate_planner.dart';
import 'package:ah_developer_kiryana_store/utils/rate_mode.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';
import 'package:ah_developer_kiryana_store/utils/loc.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('biz_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(dir.path);
    Session.username = 'malik';
    Session.role = 'admin';
    await Business.load();
  });
  tearDown(() async {
    await AppDatabase.instance.close();
    Business.notifier.value = '';
    Loc.terms = Loc.hardwareTerms;
    Session.username = null;
    Session.role = 'cashier';
    await dir.delete(recursive: true);
  });

  test('nayi app: kuch chuna nahi; save ke baad yaad rehta hai; ghalat qism nahi', () async {
    expect(Business.chosen, isFalse);
    await expectLater(Business.save('gym'), throwsArgumentError);
    await Business.save(Business.bakery);
    Business.notifier.value = '';
    expect(await Business.load(), Business.bakery);
    expect(SyncQueueHelper.isSyncedAppSettingKey(Business.settingKey), isTrue);
  });

  test('har karobar ke apne hisse', () async {
    (bool, bool, bool, bool) f() => (Business.isHardware, Business.hasCounter, Business.hasFood, Business.hasMilk);
    final want = {
      Business.hardware: (true, false, false, false),
      for (final k in const [Business.cloth, Business.garments, Business.footwear, Business.mobile, Business.pharmacy, Business.agri, Business.agency]) k: (false, false, false, false),
      Business.bakery: (false, true, true, false),
      Business.food: (false, true, true, false),
      Business.milk: (false, true, false, true),
      Business.foodMilk: (false, true, true, true),
    };
    expect(want.keys.toSet(), Business.all.toSet());
    for (final e in want.entries) {
      await Business.save(e.key);
      expect(f(), e.value, reason: e.key);
    }
  });

  test('kit wale karobar: apne button, report, dashboard khali dukaan par bhi chalta hai', () async {
    for (final b in const [Business.cloth, Business.garments, Business.footwear, Business.mobile, Business.pharmacy, Business.agri, Business.agency]) {
      await Business.save(b);
      expect(Business.hasKit, isTrue);
      final links = bizLinks();
      expect(links.map((l) => l.id).toSet().length, links.length, reason: b);
      expect(links.where((l) => l.report), isNotEmpty, reason: b);
      expect(bizPills(), isNotEmpty);
      final d = await loadBizDash();
      expect(d!.figures.length, 2, reason: b);
      expect(d.cards, isEmpty);
      expect(d.badges.keys.every(links.map((l) => l.id).contains), isTrue, reason: b);
    }
    for (final b in const [Business.hardware, Business.bakery, Business.foodMilk]) {
      await Business.save(b);
      expect(bizLinks(), isEmpty);
      expect(await loadBizDash(), isNull);
    }
  });

  test('agri: teesra rate udhaar (nakad + %), doosre karobar: sab se kam rate', () async {
    const p = Product(barcode: 'a', name: 'Urea', cost: 4000, salePrice: 4500, wholesalePrice: 4300);
    await Business.save(Business.agri);
    expect(basePriceFor(p, RateMode.shopkeeper), 4500);
    expect(Loc.t('Retail', ''), 'Cash');
    expect(Loc.t('Wholesale', ''), 'Dealer');
    final plan = planShopkeeperRates(products: const [p], rule: BulkRateRule.percentOff, value: 10, udhaar: true);
    expect(plan.rows.single.newRate, 4950);
    await Business.save(Business.cloth);
    expect(basePriceFor(p, RateMode.shopkeeper), 4300);
    expect(Loc.t('Retail', ''), 'Retail');
  });

  test('pharmacy: expire hone wali dawai board par, roz ki notification ka matn', () async {
    await Business.save(Business.pharmacy);
    await ProductRepository.instance.upsert(const Product(barcode: 'm1', name: 'Panadol', cost: 10, salePrice: 12, stock: 5, expiry: '2020-01-31'));
    final d = (await loadBizDash())!;
    expect(d.figures.first.$1, '1');
    expect(d.cards.single.bad, isTrue);
    expect(DueAlertService.kitBodyFor(d.cards), contains('Panadol'));
  });

  test('teesre rate ka naam karobar ke hisaab se', () async {
    await Business.save(Business.hardware);
    expect(Loc.t('Contractor rate', ''), 'Contractor rate');
    expect(Loc.t('SHOPKEEPER RATE (OPTIONAL)', ''), 'CONTRACTOR RATE (OPTIONAL)');
    await Business.save(Business.milk);
    expect(Loc.t('Contractor rate', ''), 'Shopkeeper rate');
  });

  test('karobar badalne par maal alag rehta hai, kuch nahi mitta', () async {
    await Business.save(Business.hardware);
    await HardwareRepository.instance.create(HwItemDraft(
      item: 'PVC Pipe',
      company: 'Dadex',
      group: HwGroup.sanitary,
      unit: 'feet',
      sizes: const [HwSizeDraft(size: '1"', cost: 40, retail: 55, opening: 100)],
    ));
    await Business.save(Business.bakery);
    expect(await MenuRepository.instance.all(), isEmpty); // pipe bakery ke counter par nahi
    final n = await MenuRepository.instance.addStarter(starterMenu(), {'Bun': (40, 0)});
    expect(n, kBakeryMenu.length);
    final all = await MenuRepository.instance.all();
    expect(all.every((e) => e.section == MenuSection.food), isTrue);
    expect(all.firstWhere((e) => e.product.name == 'Bun').product.category, 'Bakery');
    await Business.save(Business.hardware);
    final items = await HardwareRepository.instance.items();
    expect(items.single.variants.single.product.stock, 100);
  });

  testWidgets('pick screen: chuno, Start', (t) async {
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: BusinessPickScreen()));
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await t.tap(find.text('Hardware Store'));
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.text('START'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    expect(Business.current, Business.hardware);
  });
}
