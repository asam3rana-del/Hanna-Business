import 'dart:io';

import 'package:ah_developer_kiryana_store/db/agency_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/party_transaction_repository.dart';
import 'package:ah_developer_kiryana_store/models/agency.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/screens/bt_items_screen.dart';
import 'package:ah_developer_kiryana_store/screens/party_ledger_screen.dart';
import 'package:ah_developer_kiryana_store/screens/party_transaction_screen.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/theme/app_theme.dart';
import 'package:ah_developer_kiryana_store/theme/theme_manager.dart';
import 'package:ah_developer_kiryana_store/utils/loc.dart';
import 'package:ah_developer_kiryana_store/widgets/bt_ui.dart';
import 'package:ah_developer_kiryana_store/widgets/contact_pick_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

int _ms(int y, int m, int d) => DateTime(y, m, d, 12).millisecondsSinceEpoch;

Future<void> _pay(int id, double amount, int at, {String bill = '', String ref = 'P'}) async =>
    (await AppDatabase.instance.database).insert('payments',
        Payment(reference: '$ref$at', partyType: 'customer', partyId: id, amount: amount, method: 'cash', createdAt: at, billReference: bill).toMap()..remove('id'));

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  Future<int> seed() async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('pl_')).path);
    Session.username = 'malik';
    Session.role = 'admin';
    await Business.save(Business.agency);
    final r = AgencyRepository.instance;
    await r.createItems(brand: 'Next', flavours: ['Cola'], sizes: const [BtSizeDraft(size: '1.5 L', perPack: 6, cost: 600, rate: 720, opening: 90)]);
    final shop = await r.addShop(name: 'Bismillah Store', opening: 1000);
    final i = (await r.items()).single;
    for (final paid in [500.0, 0.0, 0.0]) {
      await r.saveBill(shop: shop.name, lines: [BtLine(i.code, i.product.name, 60, 720)], free: const [], paid: paid);
    }
    final id = shop.customer.id!, db = await AppDatabase.instance.database;
    final s = await db.query('sales', where: 'customerId = ?', whereArgs: [id], orderBy: 'rowid');
    expect(s, hasLength(3));
    // Aik October ka, aik November ka, aik wapas shuda.
    await db.update('sales', {'createdAt': _ms(2026, 10, 5)}, where: 'invoice = ?', whereArgs: [s[0]['invoice']]);
    await db.update('sales', {'createdAt': _ms(2026, 11, 5)}, where: 'invoice = ?', whereArgs: [s[1]['invoice']]);
    await db.update('sales', {'createdAt': _ms(2026, 11, 6), 'status': 'returned'}, where: 'invoice = ?', whereArgs: [s[2]['invoice']]);
    await _pay(id, 2000, _ms(2026, 10, 20));
    await _pay(id, 500, _ms(2026, 10, 5), bill: s[0]['invoice'] as String); // bill ke paid mein pehle se
    return id;
  }

  tearDown(() {
    Session.username = null;
    Session.role = 'cashier';
    ThemeManager.isDark.value = true;
  });

  test('khata: har line ka baqaya, muddat, aur Party Details ke barabar aakhri raqam', () async {
    final id = await seed();
    final d = await PartyTransactionRepository.instance.load(isCustomer: true, partyId: id);
    final all = buildPartyLedger(d);
    final t = d.sales.first.total;
    expect(all.map((r) => (r.isPayment, r.bill, r.paid)), [(false, t, 500), (true, 0, 2000), (false, t, 0)]);
    expect(all.map((r) => r.balance), [1000 + t - 500, 1000 + t - 2500, 1000 + 2 * t - 2500]);

    final whole = partyLedgerRange(d.opening, all);
    final st = computePartyTxStats(
      bills: [for (final s in d.sales) (total: s.total, paid: s.paid, status: s.status, createdAt: s.createdAt, dueDate: 0)],
      standalone: [for (final p in d.payments) (amount: p.amount, billReference: p.billReference)],
      opening: d.opening,
      knownBillIds: {for (final s in d.sales) s.invoice},
    );
    expect(whole.closing, st.daily);
    expect(whole.closing, all.last.balance);

    final nov = partyLedgerRange(d.opening, all, from: DateTime(2026, 11), to: DateTime(2026, 12));
    expect([nov.previous, nov.bill, nov.paid, nov.rows.length], [1000 + t - 2500, t, 0, 1]);
    final oct = partyLedgerRange(d.opening, all, from: DateTime(2026, 10), to: DateTime(2026, 11));
    expect([oct.previous, oct.closing], [1000, nov.previous]);
    final khali = partyLedgerRange(d.opening, all, from: DateTime(2027));
    expect([khali.previous, khali.closing, khali.rows.length], [whole.closing, whole.closing, 0]);
  });

  for (final ur in [false, true]) {
    testWidgets('Party Details se ledger; nayi dukan mein contacts, ur=$ur', (t) async {
      t.view.physicalSize = const Size(720, 1500);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      ThemeManager.isDark.value = ur;
      late int id;
      await t.runAsync(() async {
        final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
        for (final (n, l) in [('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']), ('MaterialIcons', ['MaterialIcons-Regular.otf'])]) {
          final x = FontLoader(n);
          for (final f in l) {
            x.addFont(Future.value(ByteData.sublistView(File('$fonts/$f').readAsBytesSync())));
          }
          await x.load();
        }
        id = await seed();
        await Loc.setLanguage(ur ? 'ur' : 'en');
      });
      Future<void> settle() async {
        for (var i = 0; i < 12; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(t.takeException(), isNull);
      }

      final key = GlobalKey();
      final shots = Platform.environment['SHOTS'];
      Future<void> shot(String n) async {
        if (shots != null) await expectLater(find.byKey(key), matchesGoldenFile('$shots/${ur ? 'ur' : 'en'}_$n.png'));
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

      await show(PartyTransactionScreen(partyId: id, partyName: 'Bismillah Store', isCustomer: true));
      await shot('party');
      await t.tap(find.byIcon(Icons.menu_book_outlined));
      await settle();
      expect(find.byType(PartyLedgerScreen), findsOneWidget);
      expect(find.text('05 Oct 26'), findsOneWidget);
      expect(find.text('06 Nov 26'), findsNothing); // wapas shuda bill
      await shot('ledger');

      await show(Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => btNewShop(c), child: const Text('go')))));
      await t.tap(find.text('go'));
      await settle();
      expect(find.byType(ContactPickButton), findsOneWidget);
      await shot('shop');

      await show(const BtItemFormScreen());
      await shot('bottles');
    });
  }
}
