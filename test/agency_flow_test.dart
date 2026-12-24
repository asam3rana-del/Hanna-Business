import 'dart:io';

import 'package:ah_developer_kiryana_store/db/agency_repository.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/models/agency.dart';
import 'package:ah_developer_kiryana_store/screens/bill_preview_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_bill_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_loads_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bt_routes_screen.dart';
import 'package:ah_developer_kiryana_store/services/business_type.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Salesman ka din button daba kar: route > order, bill (pura cash / udhaar), wasooli, phir office ka shaam ka hisaab.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  testWidgets('agency ka poora din', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = AgencyRepository.instance;
    late BtRoute route;
    late BtLoad load;
    late BtItem item;
    await t.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      await AppDatabase.instance.close();
      await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('btf_')).path);
      Session.username = 'malik';
      Session.displayName = 'Malik';
      Session.role = 'admin';
      await Business.save(Business.agency);
      await repo.createItems(brand: 'Next', flavours: ['Cola'], sizes: const [BtSizeDraft(size: '1.5 L', perPack: 6, cost: 600, rate: 720, opening: 100)]);
      await repo.saveScheme(const BtScheme(id: 's', name: '', buy: 2, free: 1));
      item = (await repo.items()).single;
      route = await repo.saveRoute(name: 'Adda', salesman: 'Bilal');
      await repo.addShop(name: 'Bismillah', routeId: route.id, opening: 5000);
      load = await repo.saveLoad(salesman: 'Bilal', routeId: route.id, lines: {item.code: 240});
      Session.username = 'bilal';
      Session.displayName = 'Bilal';
      Session.role = 'cashier';
    });
    addTearDown(() {
      Session.username = null;
      Session.displayName = '';
      Session.role = 'cashier';
      Business.notifier.value = '';
    });

    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(t.takeException(), isNull);
    }

    Future<void> tap(Finder f) async {
      await t.tap(f);
      await settle();
    }

    await t.pumpWidget(MaterialApp(home: BtRouteScreen(route: route)));
    await settle();

    // Order.
    await tap(find.text('Order'));
    for (var i = 0; i < 4; i++) {
      await tap(find.byIcon(Icons.add_circle));
    }
    expect(find.text('+ 2 pack free'), findsOneWidget);
    await tap(find.text('Save Order'));
    await tap(find.text('Save order'));
    expect(find.text('Order taken today'), findsOneWidget);

    // Bill, saara udhaar.
    await tap(find.text('Bill'));
    await tap(find.byIcon(Icons.add_circle));
    await tap(find.text('Make Bill'));
    await tap(find.text('All udhaar'));
    expect(find.byType(BillPreviewScreen), findsOneWidget);
    expect(find.textContaining('Salesman: Bilal'), findsWidgets);
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    await settle();
    expect(find.byType(BtBillScreen), findsNothing);
    expect(find.text('Rs 5,720'), findsWidgets);

    // Wasooli gaari ke cash mein.
    await tap(find.text('Receive'));
    await t.enterText(find.byType(TextField).first, '1720');
    await tap(find.text('Save'));
    expect(find.text('Rs 4,000'), findsWidgets);

    // Office: shaam ka hisaab.
    Session.role = 'admin';
    await t.pumpWidget(MaterialApp(key: UniqueKey(), home: BtLoadScreen(id: load.id)));
    await settle();
    expect(find.text('Rs 1,720'), findsWidgets);
    await tap(find.text('Evening Settlement'));
    await tap(find.byIcon(Icons.remove_circle_outline)); // 1 pack kam
    await t.enterText(find.byType(TextField).first, '1700');
    await t.pump();
    await tap(find.text('Close account'));
    await tap(find.text('Close account').last);
    await t.runAsync(() async {
      final l = (await repo.load(load.id))!;
      expect([l.closed, l.cashShort, l.short[item.code]], [true, 20, 6]);
      expect((await repo.dues()).single.total, 740);
      expect((await repo.items()).single.product.stock, 600 - 6 - 6);
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
  });
}
