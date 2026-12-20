import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/db/wallet_repository.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/models/mobile.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/models/repair.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';

void main() {
  group('IMEI', () {
    test('Luhn check accepts real IMEIs and rejects typos', () {
      expect(isValidImei('490154203237518'), isTrue);
      expect(isValidImei('356938035643809'), isTrue);
      expect(isValidImei('490154203237519'), isFalse); // aakhri hindsa ghalat
      expect(isValidImei('49015420323751'), isFalse); // 14 hindse
      expect(isValidImei(''), isFalse);
    });

    test('normalize keeps only digits', () {
      expect(normalizeImei('IMEI: 3569-3803 5643 809'), '356938035643809');
    });
  });

  group('MobileTag', () {
    test('build / parse round trip, pipes cleaned', () {
      const t = MobileTag(
        brand: 'Samsung',
        model: 'A15 | 5G',
        storage: '8/128',
        color: 'Black',
        imei2: '356938035643817',
        condition: MobileCondition.used,
        pta: MobilePta.non,
        warrantyDays: 30,
        sellerName: 'Ali',
        sellerCnic: '35401-1234567-1',
        sellerPhone: '03001234567',
        notes: 'box\nno charger',
      );
      final s = t.build();
      expect(s.startsWith(MobileTag.prefix), isTrue);
      final back = MobileTag.parse(s)!;
      expect(back.model, 'A15 / 5G');
      expect(back.imei2, '356938035643817');
      expect(back.isUsed, isTrue);
      expect(back.pta, MobilePta.non);
      expect(back.warrantyDays, 30);
      expect(back.sellerCnic, '35401-1234567-1');
      expect(back.notes, 'box no charger');
      expect(back.title, 'Samsung A15 / 5G 8/128 Black');
    });

    test('non-mobile tags are ignored, old short tags parse with defaults', () {
      expect(MobileTag.parse('cloth|x'), isNull);
      expect(MobileTag.parse(''), isNull);
      final t = MobileTag.parse('mob|Vivo|Y17')!;
      expect(t.condition, MobileCondition.fresh);
      expect(t.pta, MobilePta.approved);
      expect(t.warrantyDays, 0);
    });

    test('unit: product name carries IMEI, search by last digits and seller', () {
      const tag = MobileTag(brand: 'Oppo', model: 'A57', color: 'Blue', sellerName: 'Bilal');
      final p = Product(
        barcode: '356938035643809',
        name: mobileProductName(tag, '356938035643809'),
        stock: 1,
        searchTag: tag.build(),
      );
      final u = MobileUnit.fromProduct(p)!;
      expect(p.name, 'Oppo A57 Blue (IMEI 356938035643809)');
      expect(u.inStock, isTrue);
      expect(u.matches('3809'), isTrue);
      expect(u.matches('oppo blue'), isTrue);
      expect(u.matches('bilal'), isTrue);
      expect(u.matches('samsung'), isFalse);
    });
  });

  test('fmtRs groups thousands', () {
    expect(fmtRs(125000), 'Rs 125,000');
    expect(fmtRs(-950.4), '-Rs 950');
    expect(fmtRs(0), 'Rs 0');
  });

  group('RepairJob', () {
    test('JSON round trip and money math', () {
      const j = RepairJob(
        id: 'AB12-1',
        jobNo: 7,
        createdAt: 1,
        customerName: 'Usman',
        device: 'Redmi Note 12',
        estimate: 3500,
        advance: 1000,
      );
      final back = RepairJob.decode(j.encode())!;
      expect(back.jobLabel, 'R-0007');
      expect(back.charge, 3500);
      expect(back.balance, 2500);
      expect(back.isOpen, isTrue);
      final done = back.copyWith(status: RepairStatus.delivered, finalCharge: 3000, partsCost: 1800, paidOnDelivery: 2000);
      expect(done.charge, 3000);
      expect(done.balance, 0);
      expect(done.profit, 1200);
      expect(done.isClosed, isTrue);
    });

    test('bad JSON is skipped', () {
      expect(RepairJob.decode('not json'), isNull);
      expect(RepairJob.decode('{"jobNo": 1}'), isNull);
    });

    test('repair keys are synced, other device keys are not', () {
      expect(SyncQueueHelper.isSyncedAppSettingKey('repair:AB12-1'), isTrue);
      expect(SyncQueueHelper.isSyncedAppSettingKey('shop_name'), isTrue);
      expect(SyncQueueHelper.isSyncedAppSettingKey('printer_mac'), isFalse);
    });
  });

  group('Wallet', () {
    CashTransaction tx(String reason, double amount, String type) =>
        CashTransaction(type: type, method: 'cash', amount: amount, reason: reason, createdAt: 1000);

    test('parses own rows (amount + commission), ignores others', () {
      final a = WalletRepository.parse(tx('JazzCash Send | 03001234567', 5000, 'IN'))!;
      expect(a.service, WalletService.jazzcash);
      expect(a.action, WalletAction.send);
      expect(a.note, '03001234567');
      final b = WalletRepository.parse(tx('Easypaisa Withdraw', 2000, 'OUT'))!;
      expect(b.action, WalletAction.withdraw);
      expect(b.note, '');
      final c = WalletRepository.parse(tx('Income: JazzCash / Load Commission | Load | 0333', 20, 'IN'))!;
      expect(c.isCommission, isTrue);
      expect(c.service, WalletService.load);
      expect(c.note, '0333');
      expect(WalletRepository.parse(tx('Expense: Rent', 100, 'OUT')), isNull);
      expect(WalletRepository.parse(tx('JazzCashSend', 100, 'IN')), isNull);

      final s = WalletDaySummary([a, b, c]);
      expect(s.cashIn(WalletService.jazzcash), 5000);
      expect(s.cashOut(WalletService.easypaisa), 2000);
      expect(s.commission(), 20);
      expect(s.commission(WalletService.jazzcash), 0);
    });
  });
}
