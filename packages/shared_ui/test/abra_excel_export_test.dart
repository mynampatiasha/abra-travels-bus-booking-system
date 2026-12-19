import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ui/shared_ui.dart';

/// The bytes are a zip file, as every `.xlsx` is: `PK\x03\x04`.
bool _isZip(Uint8List bytes) =>
    bytes.length > 4 &&
    bytes[0] == 0x50 &&
    bytes[1] == 0x4B &&
    bytes[2] == 0x03 &&
    bytes[3] == 0x04;

void main() {
  group('AbraExcel', () {
    test('fileName is <page>-<yyyy-mm-dd>.xlsx', () {
      final day = DateTime(2026, 12, 8);
      expect(AbraExcel.fileName('bookings', now: day), 'bookings-2026-12-08.xlsx');
      expect(
        AbraExcel.fileName('Offers & coupons', now: day),
        'offers-coupons-2026-12-08.xlsx',
      );
      expect(AbraExcel.fileName('', now: day), 'export-2026-12-08.xlsx');
      expect(
        AbraExcel.mimeType,
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
    });

    test('build writes a real xlsx with typed cells that read back', () {
      final bytes = AbraExcel.build(
        header: const <String>[
          'PNR',
          'Phone',
          'Seats',
          'Amount (₹)',
          'Booked',
          'Travel date',
          'Status',
          'Note',
        ],
        rows: <List<Object?>>[
          <Object?>[
            'AB12345',
            '9876543210',
            2,
            '1250.50',
            '2026-12-08T04:36:00.000Z',
            '2026-12-24',
            'CONFIRMED',
            "'=HYPERLINK(1)",
          ],
          <Object?>['AB9', '+91 98765', 1, 900, null, '24/12/2026', 'PENDING', ''],
        ],
      );
      expect(_isZip(bytes), isTrue);

      final cells = AbraExcel.read(bytes);
      expect(cells, hasLength(3));
      expect(cells[0], <Object?>[
        'PNR',
        'Phone',
        'Seats',
        'Amount (₹)',
        'Booked',
        'Travel date',
        'Status',
        'Note',
      ]);
      // Identifiers stay text, counts and amounts become numbers.
      expect(cells[1][0], 'AB12345');
      expect(cells[1][1], '9876543210');
      expect(cells[1][2], 2);
      expect(cells[1][3], 1250.5);
      // A UTC time from the API becomes India wall-clock time (UTC+05:30).
      expect(cells[1][4], DateTime(2026, 12, 8, 10, 6));
      expect(cells[1][5], DateTime(2026, 12, 24));
      expect(cells[1][6], 'CONFIRMED');
      // The CSV formula guard comes off: a text cell never runs.
      expect(cells[1][7], '=HYPERLINK(1)');
      expect(cells[2][1], '+91 98765');
      expect(cells[2][3], 900);
      expect(cells[2][4], isNull);
      expect(cells[2][5], DateTime(2026, 12, 24));
      expect(cells[2].length < 8 || cells[2][7] == null, isTrue);

      // Bold header, rupee and date formats.
      expect(AbraExcel.styleAt(bytes, 0, 0).bold, isTrue);
      expect(AbraExcel.styleAt(bytes, 0, 3).bold, isTrue);
      expect(AbraExcel.styleAt(bytes, 1, 0).bold, isFalse);
      expect(AbraExcel.styleAt(bytes, 1, 3).format, AbraExcel.moneyFormat);
      expect(AbraExcel.styleAt(bytes, 1, 4).format, AbraExcel.dateTimeFormat);
      expect(AbraExcel.styleAt(bytes, 1, 5).format, AbraExcel.dateFormat);

      // Widths fit the text: never tiny, never huge.
      for (var c = 0; c < 8; c++) {
        final width = AbraExcel.columnWidth(bytes, c);
        expect(width, isNotNull, reason: 'column $c');
        expect(width, inInclusiveRange(8, 62), reason: 'column $c');
      }
      expect(
        AbraExcel.columnWidth(bytes, 7)!,
        greaterThan(AbraExcel.columnWidth(bytes, 2)!),
      );
    });

    test('rupee text, grouped numbers and formatted dates', () {
      final bytes = AbraExcel.build(
        header: const <String>['Route', 'Fare', 'Refund', 'Trips', 'When', 'On'],
        rows: <List<Object?>>[
          <Object?>['A-B', '₹1,250.00', '-₹40', '1,200', '8 Dec 2026, 3:06 pm', '08 Dec 2026'],
          <Object?>[
            'C-D',
            '₹ 99',
            '0',
            '12',
            DateTime.utc(2026, 1, 2, 18, 30),
            DateTime.utc(2026, 1, 2, 18, 30),
          ],
        ],
      );
      final cells = AbraExcel.read(bytes);
      expect(cells[1][1], 1250);
      expect(cells[1][2], -40);
      expect(cells[1][3], 1200);
      expect(cells[1][4], DateTime(2026, 12, 8, 15, 6));
      expect(cells[1][5], DateTime(2026, 12, 8));
      expect(cells[2][1], 99);
      expect(cells[2][2], 0);
      // A DateTime cell is an instant: 18:30 UTC is midnight in India.
      expect(cells[2][4], DateTime(2026, 1, 3));
      expect(AbraExcel.styleAt(bytes, 1, 1).format, AbraExcel.moneyFormat);
      // "Refund" is a money header, so a plain 0 there is money too.
      expect(AbraExcel.styleAt(bytes, 2, 2).format, AbraExcel.moneyFormat);
      expect(AbraExcel.styleAt(bytes, 1, 3).format, isNot(AbraExcel.moneyFormat));
    });

    test('explicit column types win over the guess', () {
      final bytes = AbraExcel.build(
        header: const <String>['Code', 'Pin', 'Discount'],
        rows: <List<Object?>>[
          <Object?>['00123', '560001', '15'],
        ],
        types: const <int, AbraExcelType>{
          1: AbraExcelType.number,
          2: AbraExcelType.text,
        },
      );
      final cells = AbraExcel.read(bytes);
      expect(cells[1], <Object?>['00123', 560001, '15']);
    });

    test('fromCsv keeps the same rows and columns as the CSV', () {
      const csv =
          '\u{FEFF}Name,Amount,Created at,Note\r\n'
          'Asha,"1,500.25",2026-12-08T10:00:00+05:30,"says ""hi"", twice"\r\n'
          '\r\n'
          'Ravi,0,,"two\nlines"\r\n';
      final bytes = AbraExcel.fromCsv(
        csv,
        types: const <String, AbraExcelType>{'Note': AbraExcelType.text},
      );
      final cells = AbraExcel.read(bytes);
      expect(cells, hasLength(3));
      expect(cells[0], <Object?>['Name', 'Amount', 'Created at', 'Note']);
      expect(cells[1][0], 'Asha');
      expect(cells[1][1], 1500.25);
      expect(cells[1][2], DateTime(2026, 12, 8, 10));
      expect(cells[1][3], 'says "hi", twice');
      expect(cells[2][0], 'Ravi');
      expect(cells[2][1], 0);
      expect(cells[2][2], isNull);
      expect(cells[2][3], 'two\nlines');
    });

    test('an empty export still opens with its header', () {
      final bytes = AbraExcel.build(
        header: const <String>['A', 'B'],
        rows: const <List<Object?>>[],
      );
      expect(_isZip(bytes), isTrue);
      expect(AbraExcel.read(bytes), <List<Object?>>[
        <Object?>['A', 'B'],
      ]);
    });

    test('parseCsv reads quotes, commas and line breaks', () {
      expect(AbraExcel.parseCsv('a,"b,c"\n"d""e",f'), <List<String>>[
        <String>['a', 'b,c'],
        <String>['d"e', 'f'],
      ]);
    });
  });
}
