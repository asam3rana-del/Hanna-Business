import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/backup/backup_helper.dart';
import 'package:ah_developer_kiryana_store/backup/backup_password_store.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/db/payment_repository.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';
import 'package:ah_developer_kiryana_store/sync/sync_repository.dart';

import 'devices.dart';

void main() {
  setUpTwoDevices();

  test('shuru: maal aur customer dono devices par', () async {
    await use(b);
    expect(await stockOf('cheeni'), 100);
    expect(await balanceOf('Bilal'), 0);
    await expectSame('shuru');
  });

  test('A par udhaar sale, B par payment => dono par wahi balance, payment ek hi', () async {
    await use(a);
    await sell('Bilal', 'cheeni', 3, paid: 0); // 300 udhaar
    await syncAll();
    await use(b);
    expect(await balanceOf('Bilal'), 300);
    await receive('Bilal', 200);
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      expect(await balanceOf('Bilal'), 100, reason: d.name);
      expect(await stockOf('cheeni'), 97, reason: d.name);
    }
    await expectSame('sale + payment');
  });

  test('dono offline sale karein => wapas online hone par stock dono ka kat jaye', () async {
    cloud.online = false;
    await use(a);
    await sell('', 'cheeni', 2);
    await use(b);
    await sell('', 'cheeni', 5);
    cloud.online = true;
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      expect(await stockOf('cheeni'), 93, reason: d.name);
    }
    await expectSame('offline sales');
  });

  test('payment A par delete => B se bhi hat jaye, balance wapas', () async {
    await use(a);
    await receive('Bilal', 150);
    await syncAll();
    await use(a);
    final db = await AppDatabase.instance.database;
    final p = Payment.fromMap((await db.query('payments')).single);
    await PaymentRepository.instance.delete(payment: p, isCustomer: true);
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      expect(await db.query('payments'), isEmpty, reason: d.name);
      expect(await balanceOf('Bilal'), 0, reason: d.name);
    }
    await expectSame('payment delete');
  });

  test('dono devices ek hi waqt payment lein (offline) => dono gini jayein, dohri nahi', () async {
    cloud.online = false;
    await use(a);
    await receive('Bilal', 100);
    await use(b);
    await receive('Bilal', 40);
    cloud.online = true;
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      expect(await db.query('payments'), hasLength(2), reason: d.name);
      expect(await balanceOf('Bilal'), -140, reason: d.name);
    }
    await expectSame('offline payments');
  });

  test('purana (bina serverId) payment dono devices par — sync ke baad dohri nahi (Bilal walana)', () async {
    // Dono devices par wahi purani payment (restore / Kotlin data): serverId khali, sync queue mein nahi.
    final t = DateTime.now().millisecondsSinceEpoch - 86400000;
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      await db.insert('payments', {
        'reference': 'manual-customer-1-OLD-$t', 'partyType': 'customer', 'partyId': await customerId('Bilal'),
        'amount': 500.0, 'method': 'cash', 'note': '', 'billReference': '', 'createdAt': t, 'updatedAt': t, 'dirty': 0,
      });
    }
    // A apna sab data dobara cloud par bhejta hai (Cloud Sync Setup ka "sab bhejo").
    await use(a);
    await SyncQueueHelper.resyncAllLocalData(await AppDatabase.instance.database);
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      expect(await db.query('payments'), hasLength(1), reason: '${d.name}: payment dohri ho gayi');
    }
  });

  test('A par purana backup restore (sync ke saath) => dono devices phir barabar, koi payment gum / dohri nahi', () async {
    await use(a);
    await receive('Bilal', 100);
    await syncAll();
    await use(a);
    final backup = await BackupHelper.backupNow();
    expect(backup, isNotNull, reason: '${BackupHelper.lastError}');
    await receive('Bilal', 50); // backup ke BAAD
    await syncAll();
    await use(a);
    final ok = await BackupHelper.restore(backup!, pass: await BackupPasswordStore.peek());
    expect(ok, isTrue, reason: '${BackupHelper.lastError}');
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      expect(await db.query('payments'), hasLength(2), reason: d.name);
      expect(await balanceOf('Bilal'), -150, reason: d.name);
    }
    await expectSame('restore ke baad');
  });

  Future<Payment> onlyPayment() async => Payment.fromMap((await (await AppDatabase.instance.database).query('payments')).single);

  // Screens / limit hamesha LIVE ledger se baqaya dikhate hain (stored balance "Recalculate" se theek hota hai).
  for (final linked in [false, true]) {
    for (final editFirst in [true, false]) {
      test('ek payment (${linked ? 'bill wali' : 'khate wali'}): A ne badli, B ne mitai, ${editFirst ? 'edit' : 'delete'} pehle => dono par baqaya ek aur sahi',
          () async {
        await use(a);
        final inv = await sell('Bilal', 'cheeni', 5, paid: 0);
        await PaymentRepository.instance.save(
            isCustomer: true, partyId: await customerId('Bilal'), partyName: 'Bilal', amount: 100, method: 'cash', note: '',
            dateMillis: DateTime.now().millisecondsSinceEpoch, billRef: linked ? inv : '');
        await syncAll();
        cloud.online = false;
        Future<void> change() async {
          await use(a);
          final p = await onlyPayment();
          await PaymentRepository.instance.update(original: p, isCustomer: true, partyName: 'Bilal', newAmount: 150, newMethod: 'cash',
              newNote: '', newDateMillis: p.createdAt, newBillRef: p.billReference);
        }

        Future<void> remove() async {
          await use(b);
          await PaymentRepository.instance.delete(payment: await onlyPayment(), isCustomer: true);
        }

        editFirst ? await change() : await remove();
        await Future<void>.delayed(const Duration(milliseconds: 5));
        editFirst ? await remove() : await change();
        cloud.online = true;
        await sync(b);
        await syncAll();
        await syncAll();
        await expectSame('edit + delete');
        // MAUJOODA HAD: bill se juri payment ek admin ne mitai aur us ke BAAD doosre admin ne (net ke baghair) wahi badli:
        // payment dono se hat jati hai magar bill ka "paid" baad wale edit ka rehta hai. Dono device barabar, raqam khud dekhni hai.
        if (linked && !editFirst) return;
        for (final d in [a, b]) {
          await use(d);
          final db = await AppDatabase.instance.database;
          final paid = (await db.rawQuery('SELECT COALESCE(SUM(amount), 0) AS t FROM payments')).single['t'] as num;
          expect(await PartyRepository.instance.liveCustomerBalance(await customerId('Bilal')), 500 - paid, reason: d.name);
        }
      });
    }
  }

  group('heartbeat', () {
    test('kuch naya na ho => poori pull nahi; doosre ka naya bill => foran aata hai; apna push => dobara pull nahi', () async {
      await syncAll();
      var n = cloud.pulls;
      await sync(a);
      await sync(b);
      expect(cloud.pulls, n, reason: 'khali sync ne sab lists parh lin');
      await use(a);
      await sell('', 'cheeni', 4);
      await sync(a);
      expect(cloud.pulls, n, reason: 'apne hi push par poori pull');
      await sync(b);
      expect(cloud.pulls, n + 1);
      expect(await stockOf('cheeni'), 96);
      n = cloud.pulls;
      SyncRepository.forceNextPull = true; // Sync Now
      await sync(b);
      expect(cloud.pulls, n + 1);
      await sync(b);
      expect(cloud.pulls, n + 1);
      await expectSame('heartbeat');
    });

    test('dono ne ek saath bheja => har ek doosre ka bill leta hai', () async {
      cloud.online = false;
      await use(a);
      await sell('', 'cheeni', 2);
      await use(b);
      await sell('', 'cheeni', 3);
      cloud.online = true;
      await sync(a);
      await sync(b);
      await sync(a);
      await expectSame('ek saath');
      expect(await stockOf('cheeni'), 95);
    });

    test('bhejne ke baad net gaya (nishan na badla) => agli sync par nishan badalta hai, doosra device le leta hai', () async {
      await syncAll();
      await use(a);
      await sell('', 'cheeni', 6);
      cloud.dropBump = true;
      await sync(a);
      cloud.dropBump = false;
      await sync(a); // bhejne ko kuch nahi, sirf baqi nishan
      await sync(b);
      expect(await stockOf('cheeni'), 94);
    });

    test('purane rules (branch_sync publish nahi) => pehle jaisi har dafa poori pull', () async {
      cloud.heartbeatRules = false;
      await syncAll();
      final n = cloud.pulls;
      await sync(a);
      expect(cloud.pulls, n + 1);
      await use(a);
      await sell('', 'cheeni', 1);
      await sync(a);
      await sync(b);
      expect(await stockOf('cheeni'), 99);
    });

    test('koi purani app nishan na badle => 3 ghante baad phir bhi poori pull', () async {
      await syncAll();
      final n = cloud.pulls;
      final old = SyncRepository.nowMs;
      SyncRepository.nowMs = () => DateTime.now().millisecondsSinceEpoch + SyncRepository.fullPullEveryMs + 1000;
      addTearDown(() => SyncRepository.nowMs = old);
      await sync(a);
      expect(cloud.pulls, n + 1);
    });
  });
}
