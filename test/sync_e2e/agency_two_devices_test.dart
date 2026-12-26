import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/app_info.dart';
import 'package:ah_developer_kiryana_store/db/agency_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/models/agency.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';

import 'devices.dart';

/// Agency: office PC (A) aur salesman ka phone (B). Order, bill, gaari, wasooli aur raste ka kharcha dono par ek jaisa.
void main() {
  setUpTwoDevices();
  final repo = AgencyRepository.instance;
  late String code;

  setUp(() async {
    await use(a);
    await Business.save(Business.agency);
    await repo.createItems(brand: 'Next', flavours: ['Cola'], sizes: const [BtSizeDraft(size: '1.5 L', perPack: 6, cost: 600, rate: 720, opening: 100)]);
    code = (await repo.items()).firstWhere((i) => i.code != 'cheeni').code;
    await repo.addShop(name: 'Ahmad Store');
    await syncAll();
  });
  tearDown(() => Business.notifier.value = AppInfo.onlyBusiness);

  List<BtLine> packs(double n) => [BtLine(code, 'Cola', n * 6, 720)];
  Future<BtShopRow> shop() async => (await repo.shops()).firstWhere((s) => s.name == 'Ahmad Store');

  /// Agency ke record (order / bill / gaari / wasooli) dono devices par harf ba harf barabar.
  Future<void> expectAgencySame(String why) async {
    Future<Map<String, String>> records(Device d) async {
      await use(d);
      final db = await AppDatabase.instance.database;
      return {for (final r in await db.query('app_settings', where: "key LIKE 'bt:%'", orderBy: 'key')) '${r['key']}': '${r['value']}'};
    }

    final x = await records(a), y = await records(b);
    expect(y, x, reason: why);
    await expectSame(why);
  }

  test('phone par order => office par dikhe; office bill banaye => phone par order band', () async {
    await use(b);
    final o = await repo.saveOrder(shop: 'Ahmad Store', lines: packs(5));
    await syncAll();
    await use(a);
    expect((await repo.orders()).single.id, o.id);
    final inv = await repo.saveBill(shop: 'Ahmad Store', orderId: o.id, lines: packs(5), free: const [], paid: 1000);
    await syncAll();
    await use(b);
    expect(await repo.orders(), isEmpty);
    expect((await repo.order(o.id))!.invoice, inv);
    expect(await balanceOf('Ahmad Store'), 5 * 720 - 1000);
    expect((await repo.itemMap())[code]!.product.stock, 95 * 6);
    await expectLater(repo.saveBill(shop: 'Ahmad Store', orderId: o.id, lines: packs(5), free: const []), throwsStateError);
    await expectAgencySame('order + bill');
  });

  test('gaari: office load, phone offline bill + wasooli + diesel, office hisaab band', () async {
    await use(a);
    final l = await repo.saveLoad(salesman: 'Bilal', lines: {code: 60});
    await syncAll();
    cloud.online = false;
    await use(b);
    await repo.saveBill(shop: 'Ahmad Store', loadId: l.id, lines: packs(4), free: const [], paid: 2000);
    await repo.receive(await shop(), 300, loadId: l.id);
    await repo.spend(l.id, category: 'Diesel / Petrol', amount: 200);
    cloud.online = true;
    await syncAll();
    await use(a);
    final v = await repo.view((await repo.load(l.id))!);
    expect([v.left(code), v.cashDue], [36, 2100]);
    await repo.closeLoad(l.id, back: {code: 36}, cashGiven: 2100);
    await syncAll();
    await use(b);
    final done = (await repo.load(l.id))!;
    expect([done.closed, done.cashShort, done.short], [true, 0, isEmpty]);
    expect(await repo.openLoadOf('Bilal'), isNull);
    await expectLater(repo.saveBill(shop: 'Ahmad Store', loadId: l.id, lines: packs(1), free: const []), throwsStateError);
    expect(await balanceOf('Ahmad Store'), 4 * 720 - 2000 - 300);
    await expectAgencySame('gaari');
  });

  test('do phone offline alag order aur alag bill => koi gum nahi, stock dono ka kate', () async {
    cloud.online = false;
    await use(a);
    await repo.saveOrder(shop: 'Ahmad Store', lines: packs(1));
    await repo.saveBill(shop: 'Ahmad Store', lines: packs(2), free: const []);
    await use(b);
    await repo.saveOrder(shop: 'Ahmad Store', lines: packs(3));
    await repo.saveBill(shop: 'Ahmad Store', lines: packs(4), free: const []);
    cloud.online = true;
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      expect(await repo.orders(), hasLength(2), reason: d.name);
      expect(await repo.bills(), hasLength(2), reason: d.name);
      expect((await repo.itemMap())[code]!.product.stock, 94 * 6, reason: d.name);
      expect(await balanceOf('Ahmad Store'), 6 * 720, reason: d.name);
    }
    await expectAgencySame('do phone');
  });

  // Maujooda had (chhupi nahi): net ke baghair do phone ek doosre ko nahi dekh sakte.
  test('EK hi order ka bill do offline phone par => do bill bante hain, magar dono devices par hisaab barabar', () async {
    await use(a);
    final o = await repo.saveOrder(shop: 'Ahmad Store', lines: packs(5));
    await syncAll();
    cloud.online = false;
    for (final d in [a, b]) {
      await use(d);
      await repo.saveBill(shop: 'Ahmad Store', orderId: o.id, lines: packs(5), free: const []);
    }
    cloud.online = true;
    await syncAll();
    expect(await repo.bills(), hasLength(2));
    expect(await repo.orders(), isEmpty);
    await expectAgencySame('ek order do bill');
  });

  test('agency mein purana backup restore => dono phir barabar, bill / order dohra nahi', () async {
    await use(b);
    await repo.saveOrder(shop: 'Ahmad Store', lines: packs(2));
    await repo.saveBill(shop: 'Ahmad Store', lines: packs(3), free: const [], paid: 500);
    await syncAll();
    await restoreOld(a, () => repo.saveBill(shop: 'Ahmad Store', lines: packs(1), free: const []));
    for (final d in [a, b]) {
      await use(d);
      expect(await repo.bills(), hasLength(2), reason: d.name);
      expect(await repo.orders(), hasLength(1), reason: d.name);
      expect(await balanceOf('Ahmad Store'), 4 * 720 - 500, reason: d.name);
      expect((await repo.itemMap())[code]!.product.stock, 96 * 6, reason: d.name);
    }
    await expectAgencySame('restore');
  });
}
