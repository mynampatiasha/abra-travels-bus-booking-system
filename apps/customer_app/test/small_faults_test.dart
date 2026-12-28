// The small faults found in the full test of December 2026.
import 'package:customer_app/features/booking/models/ticket_models.dart';
import 'package:customer_app/features/booking/widgets/ticket_widgets.dart';
import 'package:customer_app/routing/customer_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_localization/shared_localization.dart';

import 'support/test_app.dart';

Ticket ticketWith(String? phone) => Ticket(
  bookingId: 'b1',
  tripId: 't1',
  pnr: 'ABR7K2M9QX',
  operatorName: 'Demo Travels',
  busTypeName: 'AC Seater',
  originName: 'Hyderabad',
  destinationName: 'Bengaluru',
  travelDate: '2026-10-29',
  timezone: 'Asia/Kolkata',
  departureAt: DateTime.utc(2026, 10, 29, 16),
  arrivalAt: DateTime.utc(2026, 10, 30, 1),
  durationMinutes: 540,
  passengers: const <TicketPassenger>[],
  boarding: TicketPoint(name: 'Ameerpet', time: DateTime.utc(2026, 10, 29, 16)),
  dropping: TicketPoint(name: 'Majestic', time: DateTime.utc(2026, 10, 30, 1)),
  paidPaise: 100000,
  currency: 'INR',
  qrPayload: 'ABR1.x.y',
  operatorPhone: phone,
);

Future<void> pumpTicket(WidgetTester tester, String? phone) async {
  final config = AbraLocaleConfig();
  await tester.pumpWidget(
    MaterialApp(
      supportedLocales: config.supportedLocales,
      localizationsDelegates: <LocalizationsDelegate<Object?>>[
        AbraLocalizationsDelegate(config: config, source: englishTranslations),
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Scaffold(
        body: SingleChildScrollView(
          child: TicketCard(ticket: ticketWith(phone), onCall: () {}),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the ticket has no empty contact line when the operator gave no number', (tester) async {
    await pumpTicket(tester, null);
    expect(find.byIcon(Icons.call_rounded), findsNothing);
    await pumpTicket(tester, ' ');
    expect(find.byIcon(Icons.call_rounded), findsNothing);
    await pumpTicket(tester, '9000011111');
    expect(find.byIcon(Icons.call_rounded), findsOneWidget);
    expect(find.text('9000011111'), findsOneWidget);
  });

  for (final path in <String>['/profile/messages', '/profile/edit', '/profile/notifications']) {
    testWidgets('$path has one top bar, with its own name', (tester) async {
      final app = TestApp(stored: storedSession);
      await app.pump(tester, size: const Size(400, 800));
      final router = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      ).read(customerRouterProvider);
      router.go(path);
      await tester.pumpAndSettle();
      expect(find.byType(AppBar).hitTestable(), findsOneWidget);
      final title = switch (path) {
        '/profile/messages' => 'Messages sent to me',
        '/profile/edit' => 'Edit profile',
        _ => 'Notification settings',
      };
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.textContaining(RegExp(title, caseSensitive: false)),
        ),
        findsWidgets,
      );
      // Straight to a sister page: the bar follows, and is cleared at the end
      router.go('/profile/messages');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Messages sent to me')),
        findsWidgets,
      );
    });
  }
}
