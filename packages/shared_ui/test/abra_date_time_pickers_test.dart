import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ui/shared_ui.dart';

void main() {
  test('formats and parses ISO dates and 24-hour times', () {
    final day = DateTime(2026, 12, 19);
    expect(formatAbraIsoDate(day), '2026-12-19');
    expect(formatAbraDisplayDate(day), '19 Dec 2026');
    expect(parseAbraIsoDate('2026-12-19'), day);
    expect(parseAbraIsoDate('2026-12-19T14:30:00Z')?.year, 2026);
    expect(parseAbraIsoDate('invalid'), isNull);

    const time = TimeOfDay(hour: 21, minute: 5);
    expect(formatAbraTime24(time), '21:05');
    expect(parseAbraTime24('21:05'), time);
    expect(parseAbraTime24('9:05'), const TimeOfDay(hour: 9, minute: 5));
    expect(parseAbraTime24('25:00'), isNull);
  });

  testWidgets('AbraDatePickerField opens calendar and writes YYYY-MM-DD', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: AbraDatePickerField(
              labelText: 'Travel Date',
              controller: controller,
              firstDate: DateTime(2026, 1, 1),
              lastDate: DateTime(2027, 12, 31),
              value: DateTime(2026, 12, 19),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextFormField));
    await tester.pumpAndSettle();

    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(controller.text, matches(RegExp(r'^\d{4}-\d{2}-20$')));
  });

  testWidgets('AbraTimePickerField opens 24-hour clock without AM/PM', (
    tester,
  ) async {
    final controller = TextEditingController(text: '21:30');
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: AbraTimePickerField(
              labelText: 'Departure Time',
              controller: controller,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextFormField));
    await tester.pumpAndSettle();

    expect(find.byType(TimePickerDialog), findsOneWidget);
    final dialogMedia = MediaQuery.of(
      tester.element(find.byType(TimePickerDialog)),
    );
    expect(dialogMedia.alwaysUse24HourFormat, isTrue);
    expect(find.text('AM'), findsNothing);
    expect(find.text('PM'), findsNothing);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(controller.text, '21:30');
  });

  testWidgets('pickers stay responsive on compact mobile and desktop screens', (
    tester,
  ) async {
    for (final size in const <Size>[Size(320, 480), Size(1280, 800)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => showAbraTimePicker(
                      context: context,
                      initialTime: const TimeOfDay(hour: 18, minute: 45),
                    ),
                    child: const Text('Pick time'),
                  ),
                  ElevatedButton(
                    onPressed: () => showAbraDateRangePicker(
                      context: context,
                      firstDate: DateTime(2026, 1, 1),
                      lastDate: DateTime(2027, 12, 31),
                    ),
                    child: const Text('Pick range'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Pick time'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pick range'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
    }
  });
}
