import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
import 'package:shared_localization/shared_localization.dart';

/// What kind of value a column of an Excel export holds.
///
/// [auto] (the default) looks at each cell: a number stays a number, a
/// [DateTime] or a date written as text becomes a date, a `₹` amount becomes
/// a number with a rupee format, and anything else stays text. Headers that
/// name identifiers (phone, PNR, ID, code, GST, IFSC, account…) keep their
/// digits as text, so a phone number never turns into `9.88E+09`.
enum AbraExcelType {
  auto,
  text,
  number,
  money,
  date,
  dateTime,
}

/// Builds real `.xlsx` files for the list pages' "Export Excel" buttons.
///
/// The file has one sheet with a bold header row, numbers as numbers, dates
/// as dates, rupee amounts as numbers with a `₹#,##0.00` format and column
/// widths that fit the text. It does not download anything: pass the bytes
/// to the app's own download helper together with [fileName] and [mimeType].
///
/// ```dart
/// final bytes = AbraExcel.build(header: header, rows: rows);
/// downloadBytesFile(AbraExcel.fileName('bookings'), bytes,
///     mimeType: AbraExcel.mimeType);
/// ```
///
/// For an export the server sends as CSV text, [fromCsv] turns that text
/// into the same rows and columns.
abstract final class AbraExcel {
  /// The MIME type of an `.xlsx` file.
  static const String mimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  /// The number format used for rupee amounts.
  static const String moneyFormat = '"₹"#,##0.00';

  /// The number format used for dates.
  static const String dateFormat = 'dd mmm yyyy';

  /// The number format used for dates with a time.
  static const String dateTimeFormat = 'dd mmm yyyy hh:mm';

  /// `<page>-<yyyy-mm-dd>.xlsx`, with [page] lower-cased and spaces turned
  /// into dashes: `fileName('Bookings')` → `bookings-2026-12-18.xlsx`.
  static String fileName(String page, {DateTime? now}) {
    final day = now ?? DateTime.now();
    final slug = page
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final date =
        '${day.year.toString().padLeft(4, '0')}-'
        '${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    return '${slug.isEmpty ? 'export' : slug}-$date.xlsx';
  }

  /// An `.xlsx` file of [header] and [rows], in that order.
  ///
  /// [types] sets a column's kind by its index; columns not named there are
  /// [AbraExcelType.auto]. Cells may be `null`, [String], [num], [bool] or
  /// [DateTime]; anything else is written as its `toString()`.
  static Uint8List build({
    required List<String> header,
    required Iterable<List<Object?>> rows,
    Map<int, AbraExcelType> types = const <int, AbraExcelType>{},
    String sheetName = 'Sheet1',
  }) {
    final book = xl.Excel.createExcel();
    final defaultName = book.getDefaultSheet() ?? 'Sheet1';
    if (sheetName != defaultName) book.rename(defaultName, sheetName);
    final sheet = book[sheetName];

    final widths = <int, int>{
      for (var c = 0; c < header.length; c++) c: header[c].length,
    };
    final headerStyle = xl.CellStyle(bold: true);
    for (var c = 0; c < header.length; c++) {
      sheet.updateCell(
        xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0),
        xl.TextCellValue(header[c]),
        cellStyle: headerStyle,
      );
    }

    final moneyStyle = xl.CellStyle(
      numberFormat: xl.NumFormat.custom(formatCode: moneyFormat),
    );
    final dateStyle = xl.CellStyle(
      numberFormat: xl.NumFormat.custom(formatCode: dateFormat),
    );
    final dateTimeStyle = xl.CellStyle(
      numberFormat: xl.NumFormat.custom(formatCode: dateTimeFormat),
    );

    var r = 1;
    for (final row in rows) {
      for (var c = 0; c < row.length; c++) {
        final title = c < header.length ? header[c] : '';
        final cell = _cell(row[c], types[c] ?? AbraExcelType.auto, title);
        if (cell == null) continue;
        final style = switch (cell.kind) {
          AbraExcelType.money => moneyStyle,
          AbraExcelType.date => dateStyle,
          AbraExcelType.dateTime => dateTimeStyle,
          _ => null,
        };
        sheet.updateCell(
          xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r),
          cell.value,
          cellStyle: style,
        );
        final shown = switch (cell.kind) {
          AbraExcelType.date => 11,
          AbraExcelType.dateTime => 17,
          AbraExcelType.money => cell.text.length + 4,
          _ => cell.text.length,
        };
        if (shown > (widths[c] ?? 0)) widths[c] = shown;
      }
      r += 1;
    }

    for (final entry in widths.entries) {
      sheet.setColumnWidth(
        entry.key,
        (entry.value + 2).clamp(8, 60).toDouble(),
      );
    }

    final bytes = book.encode();
    if (bytes == null) {
      throw StateError('The Excel file could not be written.');
    }
    return Uint8List.fromList(bytes);
  }

  /// An `.xlsx` file of the rows in [csv] (a CSV text, header first, as the
  /// server's exports send it). [types] sets a column's kind by its header.
  static Uint8List fromCsv(
    String csv, {
    Map<String, AbraExcelType> types = const <String, AbraExcelType>{},
    String sheetName = 'Sheet1',
  }) {
    final table = parseCsv(csv);
    if (table.isEmpty) return build(header: const <String>[], rows: const []);
    final header = table.first;
    return build(
      header: header,
      rows: table.skip(1),
      sheetName: sheetName,
      types: <int, AbraExcelType>{
        for (var c = 0; c < header.length; c++)
          if (types[header[c]] != null) c: types[header[c]]!,
      },
    );
  }

  /// The cells of the first sheet of an `.xlsx` file: text as [String],
  /// numbers as [num], dates as [DateTime] and empty cells as `null`. Used by
  /// tests to read a file back.
  static List<List<Object?>> read(Uint8List bytes) {
    final book = xl.Excel.decodeBytes(bytes);
    final sheet = book.tables[book.tables.keys.first]!;
    return <List<Object?>>[
      for (final row in sheet.rows)
        <Object?>[
          for (final cell in row)
            switch (cell?.value) {
              null => null,
              xl.TextCellValue(:final value) => value.text,
              xl.IntCellValue(:final value) => value,
              xl.DoubleCellValue(:final value) => value,
              xl.BoolCellValue(:final value) => value,
              final xl.DateCellValue d => d.asDateTimeLocal(),
              final xl.DateTimeCellValue d => d.asDateTimeLocal(),
              final other => other.toString(),
            },
        ],
    ];
  }

  /// The number format code of the cell at [row], [column] of the first
  /// sheet, and whether it is bold. Used by tests.
  static ({String format, bool bold}) styleAt(
    Uint8List bytes,
    int row,
    int column,
  ) {
    final book = xl.Excel.decodeBytes(bytes);
    final sheet = book.tables[book.tables.keys.first]!;
    final cell = sheet.cell(
      xl.CellIndex.indexByColumnRow(columnIndex: column, rowIndex: row),
    );
    final style = cell.cellStyle;
    return (
      format: style?.numberFormat.formatCode ?? 'General',
      bold: style?.isBold ?? false,
    );
  }

  /// The width of [column] in the first sheet of an `.xlsx` file. Used by tests.
  static double? columnWidth(Uint8List bytes, int column) {
    final book = xl.Excel.decodeBytes(bytes);
    final sheet = book.tables[book.tables.keys.first]!;
    return sheet.getColumnWidths[column];
  }

  /// The rows of a CSV [text]: commas, optional quotes around a field, a
  /// doubled quote inside quotes and line breaks inside quotes. A leading
  /// byte-order mark and blank lines are dropped.
  static List<List<String>> parseCsv(String text) {
    final source = text.startsWith('\u{FEFF}') ? text.substring(1) : text;
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    void endField() {
      row.add(field.toString());
      field.clear();
    }

    void endRow() {
      endField();
      if (row.any((value) => value.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
    }

    for (var i = 0; i < source.length; i++) {
      final char = source[i];
      if (inQuotes) {
        if (char == '"') {
          if (i + 1 < source.length && source[i + 1] == '"') {
            field.write('"');
            i += 1;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(char);
        }
      } else if (char == '"') {
        inQuotes = true;
      } else if (char == ',') {
        endField();
      } else if (char == '\n' || char == '\r') {
        if (char == '\r' && i + 1 < source.length && source[i + 1] == '\n') {
          i += 1;
        }
        endRow();
      } else {
        field.write(char);
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) endRow();
    return rows;
  }

  // ---------------------------------------------------------------- cells

  static final RegExp _identifierHeader = RegExp(
    r'\b(phone|mobile|contact|pnr|id|ids|code|pin|pincode|otp|gst|gstin|'
    r'ifsc|account|acct|a/c|upi|utr|ref|reference|txn|transaction|pan|'
    r'aadhaar|licen[cs]e|registration|reg|vehicle|bus no|number|no\.?)\b',
    caseSensitive: false,
  );

  static final RegExp _moneyHeader = RegExp(
    r'₹|\binr\b|\brs\.?\b|rupee|amount|\bfare|\bfees?\b|\btotal\b|\bprice|'
    r'payout|revenue|earning|balance|\bgross\b|\bnet\b|\bgmv\b|\bpaid\b|'
    r'\brefund(s|ed)?\b|settled|payable|receivable|commission \(₹|\bvalue \(₹',
    caseSensitive: false,
  );

  /// A count, not money, even when the header also says "total" or "paid".
  static final RegExp _countHeader = RegExp(
    r'\b(count|seats?|bookings|trips|passengers|people|qty|quantity|'
    r'%|percent|rate|rating|days|hours|minutes|km)\b',
    caseSensitive: false,
  );

  static final RegExp _plainNumber = RegExp(r'^-?(0|[1-9]\d{0,14})(\.\d+)?$');
  static final RegExp _groupedNumber = RegExp(
    r'^-?\d{1,3}(,\d{2,3})+(\.\d+)?$',
  );
  static final RegExp _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final RegExp _isoDateTime = RegExp(
    r'^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})?$',
  );
  static final RegExp _slashDate = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$');
  static final RegExp _wordDate = RegExp(
    r'^(\d{1,2}) ([A-Za-z]{3})[a-z]* (\d{4})'
    r'(?:,? (\d{1,2}):(\d{2})(?:\s*([AaPp][Mm]))?)?$',
  );
  static const List<String> _months = <String>[
    'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
    'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
  ];

  static _Cell? _cell(Object? raw, AbraExcelType type, String header) {
    if (raw == null) return null;
    if (raw is String && raw.isEmpty) return null;
    final text = raw is DateTime ? raw.toIso8601String() : '$raw';

    switch (type) {
      case AbraExcelType.text:
        return _Cell.text(_unguard(text));
      case AbraExcelType.number:
        final n = raw is num ? raw : _number(text);
        return n == null ? _Cell.text(_unguard(text)) : _Cell.number(n, text);
      case AbraExcelType.money:
        final n = raw is num ? raw : _money(text) ?? _number(text);
        return n == null
            ? _Cell.text(_unguard(text))
            : _Cell(_numberValue(n), AbraExcelType.money, text);
      case AbraExcelType.date:
      case AbraExcelType.dateTime:
        final d = raw is DateTime ? toIndiaTime(raw) : _date(text);
        if (d == null) return _Cell.text(_unguard(text));
        return type == AbraExcelType.date
            ? _Cell.date(d, text)
            : _Cell.dateTime(d, text);
      case AbraExcelType.auto:
        break;
    }

    if (raw is bool) return _Cell(xl.BoolCellValue(raw), type, text);
    if (raw is DateTime) {
      final d = toIndiaTime(raw);
      final hasTime = d.hour != 0 || d.minute != 0 || d.second != 0;
      return hasTime ? _Cell.dateTime(d, text) : _Cell.date(d, text);
    }
    final moneyColumn =
        _moneyHeader.hasMatch(header) && !_countHeader.hasMatch(header);
    if (raw is num) {
      return moneyColumn
          ? _Cell(_numberValue(raw), AbraExcelType.money, text)
          : _Cell.number(raw, text);
    }

    final value = text.trim();
    final rupees = _money(value);
    if (rupees != null) {
      return _Cell(_numberValue(rupees), AbraExcelType.money, text);
    }
    final identifier =
        _identifierHeader.hasMatch(header) && !moneyColumn;
    if (!identifier) {
      final n = _number(value);
      if (n != null) {
        return moneyColumn
            ? _Cell(_numberValue(n), AbraExcelType.money, text)
            : _Cell.number(n, text);
      }
    }
    if (_isoDate.hasMatch(value) ||
        _slashDate.hasMatch(value) ||
        (_wordDate.hasMatch(value) && _wordDate.firstMatch(value)![4] == null)) {
      final d = _date(value);
      if (d != null) return _Cell.date(d, text);
    }
    if (_isoDateTime.hasMatch(value) || _wordDate.hasMatch(value)) {
      final d = _date(value);
      if (d != null) return _Cell.dateTime(d, text);
    }
    return _Cell.text(_unguard(text));
  }

  /// CSV exports put `'` before a text that starts like a formula, so a
  /// spreadsheet doesn't run it. An Excel text cell never runs, so the mark
  /// comes off.
  static String _unguard(String text) =>
      text.length > 1 && text[0] == "'" && '=+-@'.contains(text[1])
      ? text.substring(1)
      : text;

  static num? _number(String text) {
    final value = text.trim();
    if (_plainNumber.hasMatch(value)) return num.tryParse(value);
    if (_groupedNumber.hasMatch(value)) {
      return num.tryParse(value.replaceAll(',', ''));
    }
    return null;
  }

  static num? _money(String text) {
    var value = text.trim();
    var negative = false;
    if (value.startsWith('-')) {
      negative = true;
      value = value.substring(1).trim();
    }
    if (!value.startsWith('₹')) return null;
    value = value.substring(1).trim();
    if (value.startsWith('-')) {
      negative = !negative;
      value = value.substring(1).trim();
    }
    final n = _number(value);
    if (n == null) return null;
    return negative ? -n : n;
  }

  static xl.CellValue _numberValue(num n) =>
      n is int ? xl.IntCellValue(n) : xl.DoubleCellValue(n.toDouble());

  static DateTime? _date(String text) {
    final value = text.trim();
    if (_isoDate.hasMatch(value) || _isoDateTime.hasMatch(value)) {
      return parseIndiaTime(value);
    }
    final slash = _slashDate.firstMatch(value);
    if (slash != null) {
      return _valid(
        int.parse(slash[3]!),
        int.parse(slash[2]!),
        int.parse(slash[1]!),
      );
    }
    final words = _wordDate.firstMatch(value);
    if (words != null) {
      final month = _months.indexOf(words[2]!.toLowerCase()) + 1;
      if (month == 0) return null;
      var hour = words[4] == null ? 0 : int.parse(words[4]!);
      final minute = words[5] == null ? 0 : int.parse(words[5]!);
      final half = words[6]?.toLowerCase();
      if (half == 'pm' && hour < 12) hour += 12;
      if (half == 'am' && hour == 12) hour = 0;
      if (hour > 23 || minute > 59) return null;
      final day = _valid(int.parse(words[3]!), month, int.parse(words[1]!));
      return day?.add(Duration(hours: hour, minutes: minute));
    }
    return null;
  }

  static DateTime? _valid(int year, int month, int day) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final d = DateTime(year, month, day);
    return d.month == month && d.day == day ? d : null;
  }
}

class _Cell {
  const _Cell(this.value, this.kind, this.text);

  _Cell.text(String text)
    : this(xl.TextCellValue(text), AbraExcelType.text, text);

  _Cell.number(num n, String text)
    : this(AbraExcel._numberValue(n), AbraExcelType.number, text);

  _Cell.date(DateTime d, String text)
    : this(
        xl.DateCellValue(year: d.year, month: d.month, day: d.day),
        AbraExcelType.date,
        text,
      );

  _Cell.dateTime(DateTime d, String text)
    : this(
        xl.DateTimeCellValue(
          year: d.year,
          month: d.month,
          day: d.day,
          hour: d.hour,
          minute: d.minute,
          second: d.second,
        ),
        AbraExcelType.dateTime,
        text,
      );

  final xl.CellValue value;
  final AbraExcelType kind;
  final String text;
}
