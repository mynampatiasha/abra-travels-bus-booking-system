import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ui/shared_ui.dart';

Widget _host(void Function(BuildContext context) onTrigger) => MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: TextButton(
                onPressed: () => onTrigger(context),
                child: const Text('Send'),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  test('new feedback is tagged Feedback, whatever the company or the route is called', () {
    for (final (title, body) in <(String, String)>[
      ('New customer feedback', '5 of 5 stars for Hyderabad to Vijayawada (ABR1234567).'),
      ('Low customer rating', 'Sunrise Bus Trips: 1 of 5 stars for Bengaluru to Mysuru (ABR1234567).'),
    ]) {
      final spec = AbraPushNoticeSpec.fromNotification(type: 'rating.submitted', title: title, body: body);
      expect(spec.tag, 'Feedback');
      expect(spec.kind, AbraPushNoticeKind.info);
      expect(spec.urgent, isFalse);
    }
  });

  testWidgets('renders kind, title, message, tag, and no SnackBar', (tester) async {
    await tester.pumpWidget(
      _host(
        (context) => AbraPushNotice.show(
          context,
          spec: AbraPushNoticeSpec.fromNotification(
            type: 'kyc.submitted',
            title: 'New documents to review',
            body: "Tester's Company, bus TS01AB4321 sent documents for review.",
            data: const <String, String>{
              'companyName': "Tester's Company",
              'busNumber': 'TS01AB4321',
              'route': '/reviews/sub-1',
            },
          ),
          onOpen: () {},
          onMarkRead: () {},
        ),
      ),
    );

    await tester.tap(find.text('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(AbraPushNoticeCard), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('KYC'), findsOneWidget);
    expect(find.text('New documents to review'), findsOneWidget);
    expect(find.text('Review'), findsOneWidget);
    expect(find.text('Mark read'), findsOneWidget);

    // Let auto-close timer (7s) finish so no pending timers remain.
    await tester.pump(const Duration(seconds: 7));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AbraPushNoticeCard), findsNothing);
  });

  testWidgets('tapping card body opens target and marks read', (tester) async {
    var opened = 0;
    var markedRead = 0;

    await tester.pumpWidget(
      _host(
        (context) => AbraPushNotice.show(
          context,
          spec: AbraPushNoticeSpec.fromNotification(
            type: 'bus.approved',
            title: 'Bus approved',
            body: 'Bus TS01AB4321 has been approved and is ready for trips.',
            data: const <String, String>{'route': '/buses'},
          ),
          onOpen: () => opened++,
          onMarkRead: () => markedRead++,
        ),
      ),
    );

    await tester.tap(find.text('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Bus approved'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(opened, 1);
    expect(markedRead, 0);
    expect(find.byType(AbraPushNoticeCard), findsNothing);
  });

  testWidgets('tapping Mark read marks read without navigating', (tester) async {
    var opened = 0;
    var markedRead = 0;

    await tester.pumpWidget(
      _host(
        (context) => AbraPushNotice.show(
          context,
          spec: AbraPushNoticeSpec.fromNotification(
            type: 'offer.request',
            title: 'Offer request',
            body: 'FESTIVE100 from an operator needs approval.',
            data: const <String, String>{'route': '/offer-requests'},
          ),
          onOpen: () => opened++,
          onMarkRead: () => markedRead++,
        ),
      ),
    );

    await tester.tap(find.text('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Mark read'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(opened, 0);
    expect(markedRead, 1);
    expect(find.byType(AbraPushNoticeCard), findsNothing);
  });

  testWidgets('tapping close button closes without navigating or marking read', (tester) async {
    var opened = 0;
    var markedRead = 0;

    await tester.pumpWidget(
      _host(
        (context) => AbraPushNotice.show(
          context,
          spec: AbraPushNoticeSpec.fromNotification(
            type: 'bus.approved',
            title: 'Bus approved',
            body: 'Ready for trips.',
            data: const <String, String>{'route': '/buses'},
          ),
          onOpen: () => opened++,
          onMarkRead: () => markedRead++,
        ),
      ),
    );

    await tester.tap(find.text('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(opened, 0);
    expect(markedRead, 0);
    expect(find.byType(AbraPushNoticeCard), findsNothing);
  });

  testWidgets('SOS alert does not auto-close and acknowledges on tap', (tester) async {
    var opened = 0;

    await tester.pumpWidget(
      _host(
        (context) => AbraPushNotice.show(
          context,
          spec: AbraPushNoticeSpec.fromNotification(
            type: 'sos.triggered',
            title: 'SOS alert: bus KA01AB1234',
            body: 'Captain Driver Tester pressed SOS near Hosur Road.',
            data: const <String, String>{'route': '/sos'},
          ),
          onOpen: () => opened++,
        ),
      ),
    );

    await tester.tap(find.text('Send'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));

    expect(find.byType(AbraPushNoticeCard), findsOneWidget);
    expect(find.text('SOS'), findsOneWidget);
    expect(find.text('Acknowledge'), findsOneWidget);

    await tester.tap(find.text('Acknowledge'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(opened, 1);
    expect(find.byType(AbraPushNoticeCard), findsNothing);
  });

  testWidgets('caps visible cards at 3 and shows +N more pill', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var counter = 0;
    var openedPanel = 0;

    await tester.pumpWidget(
      _host((context) {
        counter++;
        AbraPushNotice.show(
          context,
          spec: AbraPushNoticeSpec(
            kind: AbraPushNoticeKind.error,
            tag: 'SOS',
            title: 'Alert $counter',
            message: 'Message $counter',
            primaryLabel: 'Acknowledge',
            icon: Icons.warning_amber_rounded,
            urgent: true,
          ),
          onOpen: () {},
          onOpenNotificationsPanel: () => openedPanel++,
        );
      }),
    );

    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Send'));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(AbraPushNoticeCard), findsNWidgets(3));
    expect(find.text('+1 more in notifications'), findsOneWidget);

    await tester.tap(find.text('+1 more in notifications'));
    await tester.pump();
    expect(openedPanel, 1);
  });

  testWidgets('Enter key activates focused card', (tester) async {
    var opened = 0;

    await tester.pumpWidget(
      _host(
        (context) => AbraPushNotice.show(
          context,
          spec: AbraPushNoticeSpec.fromNotification(
            type: 'sos.triggered',
            title: 'SOS alert',
            body: 'Urgent',
            data: const <String, String>{'route': '/sos'},
          ),
          onOpen: () => opened++,
        ),
      ),
    );

    await tester.tap(find.text('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final focusFinder = find.descendant(
      of: find.byType(AbraPushNoticeCard),
      matching: find.byWidgetPredicate((w) => w is Focus && w.focusNode != null),
    ).first;
    tester.widget<Focus>(focusFinder).focusNode!.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(opened, 1);
  });

  testWidgets('two notices closing at the same moment both go away', (tester) async {
    await tester.pumpWidget(
      _host((context) {
        for (final title in <String>['Boarding started', 'Your trip has started']) {
          AbraPushNotice.show(
            context,
            spec: AbraPushNoticeSpec.fromNotification(type: 'trip.started', title: title, body: 'Test'),
            onOpen: () {},
            onMarkRead: () {},
          );
        }
      }),
    );
    await tester.tap(find.text('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(AbraPushNoticeCard), findsNWidgets(2));

    await tester.pump(const Duration(seconds: 8));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.byType(AbraPushNoticeCard), findsNothing);
  });
}
