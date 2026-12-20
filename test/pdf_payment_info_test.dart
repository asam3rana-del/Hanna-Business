import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/services/payment_info.dart';
import 'package:ah_developer_kiryana_store/services/slip_pdf_service.dart';
import 'package:ah_developer_kiryana_store/utils/bill_doc.dart';
import 'package:ah_developer_kiryana_store/utils/slip_pdf_data.dart';

/// PDF bill par sirf dukaan ki apni payment maloomat aani chahiye; kuch na likha ho to kuch nahi.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('koi pakka number code mein nahi', () {
    for (final f in ['lib/utils/slip_pdf_data.dart', 'lib/services/slip_pdf_service.dart']) {
      expect(RegExp(r'03\d{2}-?\d{7}').hasMatch(File(f).readAsStringSync()), isFalse, reason: f);
    }
  });

  test('PDF dukaan ki payment setting se banta hai', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('pay_pdf_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(dir.path);
    final d = billDocSlipData(BillDoc(isPurchase: false, ref: 'B1', date: DateTime(2026, 12, 20), partyName: 'Ali', items: const [BillItem(name: 'Item', qty: 1, unit: 'pcs', rate: 100, amount: 100)], subtotal: 100, discount: 0, total: 100, paid: 100, paymentMethod: 'Cash'));
    final blank = await SlipPdfService.build(d);
    await PaymentInfo.save('JazzCash 0311-1111111');
    final own = await SlipPdfService.build(d);
    expect(own.length, greaterThan(blank.length + 20));
    await AppDatabase.instance.close();
    await dir.delete(recursive: true);
  });
}
