import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

Widget _app(Widget child, {double width = 1280}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: Size(width, 900)),
    child: Scaffold(
      body: SizedBox(
        width: width,
        child: SingleChildScrollView(child: child),
      ),
    ),
  ),
);

Widget _bar({VoidCallback? onNew, VoidCallback? onExport, VoidCallback? onClear}) {
  final search = TextEditingController();
  return Column(
    children: <Widget>[
      AbraFilterBar(
        filters: <Widget>[
          AbraFilterSearch(controller: search, onChanged: (_) {}),
          AbraFilterDate(label: 'From', value: DateTime(2026, 12, 8), onChanged: (_) {}),
          AbraFilterDropdown<String>(
            label: 'Status',
            value: null,
            items: const <String?, String>{null: 'All', 'SENT': 'Sent'},
            onChanged: (_) {},
          ),
        ],
        onClear: onClear,
        actions: <Widget>[
          AbraBarButton.export(onPressed: onExport),
          AbraBarButton.create(label: 'New announcement', onPressed: onNew),
        ],
        chips: const AbraFilterChips(
          chips: <AbraFilterChipData>[AbraFilterChipData('Status', 'SENT')],
        ),
      ),
      AbraSummaryCards(
        cards: <Widget>[
          for (var i = 0; i < 4; i++)
            AbraSummaryCard(
              icon: Icons.list,
              value: '$i',
              label: 'Card $i',
              tone: AbraCardTone.at(i),
              selected: i == 1,
              onTap: () {},
            ),
        ],
      ),
    ],
  );
}

void main() {
  testWidgets('wide bar: filters, ✕ Clear, then Export and New on the same line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var news = 0;
    var exports = 0;
    var clears = 0;
    await tester.pumpWidget(
      _app(_bar(onNew: () => news++, onExport: () => exports++, onClear: () => clears++)),
    );
    expect(find.text('Export Excel'), findsOneWidget);
    expect(find.text('New announcement'), findsOneWidget);
    expect(find.text('✕ Clear'), findsOneWidget);
    expect(find.text('Status: SENT'), findsOneWidget);
    expect(find.text('08 Dec 2026'), findsOneWidget);

    final search = tester.getRect(find.byType(TextField));
    final newButton = tester.getRect(find.text('New announcement'));
    final export = tester.getRect(find.text('Export Excel'));
    // Same line, at the end.
    expect((newButton.center.dy - search.center.dy).abs(), lessThan(12));
    expect(export.left, lessThan(newButton.left));
    expect(newButton.right, greaterThan(1100));

    await tester.tap(find.text('New announcement'));
    await tester.tap(find.text('Export Excel'));
    await tester.tap(find.text('✕ Clear'));
    expect((news, exports, clears), (1, 1, 1));

    // Four cards on one row.
    final first = tester.getRect(find.text('Card 0'));
    final last = tester.getRect(find.text('Card 3'));
    expect((first.top - last.top).abs(), lessThan(1));
  });

  testWidgets('phone: filters stack, buttons full width, cards swipe sideways', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_bar(onNew: () {}, onExport: () {}), width: 375));
    final bar = tester.getRect(find.byKey(const Key('abraFilterBar')));
    final search = tester.getRect(find.byType(TextField));
    expect(search.width, closeTo(bar.width - 24 - 2, 2));
    final newButton = tester.getRect(find.widgetWithText(FilledButton, 'New announcement'));
    expect(newButton.width, closeTo(bar.width - 24 - 2, 2));
    final export = tester.getRect(find.widgetWithText(OutlinedButton, 'Export Excel'));
    expect(export.top, lessThan(newButton.top));
    expect(find.byKey(const Key('abraSummaryCardsScroll')), findsOneWidget);
    final card0 = tester.getRect(find.text('Card 0'));
    final card1 = tester.getRect(find.text('Card 1'));
    expect((card0.top - card1.top).abs(), lessThan(1));
  });

  testWidgets('AbraGridTable keeps the table and paints the header gradient', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AbraTableFrame(
            child: AbraGridTable(
              table: DataTable(
                columns: const <DataColumn>[
                  DataColumn(label: Text('Name')),
                  DataColumn(label: Text('Seats'), numeric: true),
                ],
                rows: <DataRow>[
                  for (var i = 0; i < 3; i++)
                    DataRow(
                      onSelectChanged: (_) => taps++,
                      cells: <DataCell>[DataCell(Text('Row $i')), DataCell(Text('$i'))],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Row 2'), findsOneWidget);
    final table = tester.widget<DataTable>(find.byType(DataTable));
    expect(table.headingTextStyle?.color, AbraTableStyle.headerText);
    expect(table.headingTextStyle?.fontWeight, FontWeight.w700);
    await tester.tap(find.text('Row 1'));
    expect(taps, 1);
    // Hovering a row repaints without errors.
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(find.text('Row 1')));
    await tester.pump();
    await gesture.removePointer();
    expect(tester.takeException(), isNull);
  });

  test('AbraListPageStyle.date and card tones', () {
    expect(AbraListPageStyle.date(DateTime(2026, 1, 5)), '05 Jan 2026');
    expect(AbraCardTone.at(5), AbraCardTone.green);
    expect(AbraCardTone.blue.start, const Color(0xFF1D63D8));
    expect(AbraCardTone.violet.end, const Color(0xFFA78BFA));
  });
}
