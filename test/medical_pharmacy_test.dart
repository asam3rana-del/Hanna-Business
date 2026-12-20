import 'package:flutter_test/flutter_test.dart';
import 'package:ah_developer_kiryana_store/db/rx_repository.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/utils/medical_expiry.dart';

/// Hanna Pharmacy POS: expiry parsing, FIFO batch hisaab, parchi (Rx) wale nishan aur register lines.
void main() {
  group('MedicalExpiry.parse', () {
    test('pack par likhe aam format', () {
      expect(MedicalExpiry.parse('06/27'), '2027-06');
      expect(MedicalExpiry.parse('6/27'), '2027-06');
      expect(MedicalExpiry.parse('06/2027'), '2027-06');
      expect(MedicalExpiry.parse('06-27'), '2027-06');
      expect(MedicalExpiry.parse('0627'), '2027-06');
      expect(MedicalExpiry.parse('062027'), '2027-06');
      expect(MedicalExpiry.parse('2027-06'), '2027-06');
    });

    test('khali = khali, ghalat = null', () {
      expect(MedicalExpiry.parse(''), '');
      expect(MedicalExpiry.parse('   '), '');
      expect(MedicalExpiry.parse(null), '');
      expect(MedicalExpiry.parse('13/27'), isNull);
      expect(MedicalExpiry.parse('00/27'), isNull);
      expect(MedicalExpiry.parse('abc'), isNull);
    });

    test('display pack jaisa', () {
      expect(MedicalExpiry.display('2027-06'), '06/27');
      expect(MedicalExpiry.display(''), '');
    });
  });

  group('MedicalExpiry.daysLeft', () {
    final now = DateTime(2026, 12, 11);

    test('mahine ke aakhri din tak valid', () {
      expect(MedicalExpiry.daysLeft('2026-12', now: now), 20); // 31 Dec tak
      expect(MedicalExpiry.daysLeft('2026-11', now: now), -11); // 30 Nov guzar gaya
    });

    test('poori tareekh (product form) bhi samajhta hai', () {
      expect(MedicalExpiry.daysLeft('2026-12-21', now: now), 10);
    });

    test('set nahi = null', () {
      expect(MedicalExpiry.daysLeft('', now: now), isNull);
      expect(MedicalExpiry.daysLeft(null, now: now), isNull);
    });

    test('statusLabel', () {
      expect(MedicalExpiry.statusLabel(-3), 'Expired (3 days ago)');
      expect(MedicalExpiry.statusLabel(0), 'Expires today');
      expect(MedicalExpiry.statusLabel(12), '12 days left');
    });
  });

  group('MedicalBatches.spreadStock (FIFO)', () {
    Map<String, Object?> row(String bill, double qty, String batch, String expiry, int at) => {
          'billNo': bill,
          'barcode': 'p1',
          'qty': qty,
          'unit': 'pcs',
          'conversionFactor': 1.0,
          'batchNo': batch,
          'expiry': expiry,
          'createdAt': at,
          'supplierName': 'ABC',
        };

    test('bacha stock naye purchase se shuru hota hai', () {
      const p = Product(barcode: 'p1', name: 'Panadol', stock: 15);
      final rows = [row('B2', 10, 'NEW', '2028-01', 2), row('B1', 20, 'OLD', '2027-01', 1)]; // naye pehle
      final out = MedicalBatches.spreadStock(p, rows);
      expect(out.length, 2);
      expect(out[0].batchNo, 'NEW');
      expect(out[0].remainingSmallest, 10);
      expect(out[1].batchNo, 'OLD');
      expect(out[1].remainingSmallest, 5);
    });

    test('purchase se zyada stock = product ki apni expiry wali line', () {
      const p = Product(barcode: 'p1', name: 'Panadol', stock: 12, expiry: '2027-03-01');
      final out = MedicalBatches.spreadStock(p, [row('B1', 10, 'X', '2027-06', 1)]);
      expect(out.length, 2);
      expect(out[1].billNo, '');
      expect(out[1].remainingSmallest, 2);
      expect(out[1].expiry, '2027-03-01');
    });

    test('stock sifar = koi batch nahi', () {
      const p = Product(barcode: 'p1', name: 'Panadol', stock: 0);
      expect(MedicalBatches.spreadStock(p, [row('B1', 10, 'X', '2027-06', 1)]), isEmpty);
    });
  });

  group('Parchi (Rx) nishan', () {
    test('needsRx: controlled ya Schedule B / D', () {
      expect(const Product(barcode: 'a', name: 'A').needsRx, isFalse);
      expect(const Product(barcode: 'a', name: 'A', controlled: true).needsRx, isTrue);
      expect(const Product(barcode: 'a', name: 'A', drugSchedule: 'B').needsRx, isTrue);
      expect(const Product(barcode: 'a', name: 'A', drugSchedule: 'D').needsRx, isTrue);
      expect(const Product(barcode: 'a', name: 'A', drugSchedule: 'G').needsRx, isFalse);
    });

    test('medicalInfoLine', () {
      const p = Product(barcode: 'a', name: 'Tramal', genericName: 'Tramadol 50mg', company: 'Searle', rackLocation: 'A3', drugSchedule: 'B');
      expect(p.medicalInfoLine, '℞ Sch-B · Tramadol 50mg · Searle · Rack A3');
      expect(const Product(barcode: 'b', name: 'X').medicalInfoLine, '');
    });

    test('toMap / fromMap mein naye khane', () {
      const p = Product(barcode: 'a', name: 'A', controlled: true, drugSchedule: 'D', mrp: 120.5, genericName: 'G');
      final back = Product.fromMap(p.toMap());
      expect(back.controlled, isTrue);
      expect(back.drugSchedule, 'D');
      expect(back.mrp, 120.5);
      expect(back.genericName, 'G');
    });

    test('purana map (naye khane nahi) = default', () {
      final back = Product.fromMap({'barcode': 'a', 'name': 'A'});
      expect(back.controlled, isFalse);
      expect(back.drugSchedule, '');
      expect(back.mrp, 0.0);
    });
  });

  group('Register lines', () {
    test('encode / decode', () {
      const lines = [
        RxLine(product: 'Tramal', manufacturer: 'Searle', qty: 1, unit: 'strip', batch: 'B23', expiry: '2027-06', barcode: 't1'),
      ];
      final back = RxLine.decodeList(RxLine.encodeList(lines));
      expect(back.length, 1);
      expect(back.first.product, 'Tramal');
      expect(back.first.batch, 'B23');
      expect(back.first.qtyText, '1 strip');
    });

    test('kharab / khali text = khali list', () {
      expect(RxLine.decodeList(''), isEmpty);
      expect(RxLine.decodeList('not json'), isEmpty);
      expect(RxLine.decodeList('{"a":1}'), isEmpty);
    });

    test('RxRecord map round trip', () {
      const r = RxRecord(invoice: 'S-1', patientName: 'Ali', doctorName: 'Dr. Khan', createdAt: 5, serialNo: 7, qualifiedPerson: 'Q');
      final back = RxRecord.fromMap(r.toMap());
      expect(back.serialNo, 7);
      expect(back.qualifiedPerson, 'Q');
      expect(back.toSync()['serialNo'], 7);
    });
  });
}
