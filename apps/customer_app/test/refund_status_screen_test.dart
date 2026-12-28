import 'package:customer_app/features/my_trips/booking_details_screen.dart';
import 'package:customer_app/features/my_trips/controllers/trips_controller.dart';
import 'package:customer_app/features/my_trips/models/trip_models.dart';
import 'package:customer_app/features/my_trips/refund_status_screen.dart';
import 'package:customer_app/features/my_trips/repositories/trips_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_ui/shared_ui.dart';

import 'my_trips_api_test.dart' show trip;
import 'support/test_app.dart' show englishTranslations;

void main() {
  final now = DateTime.utc(2026, 11, 5);

  Widget testScreen(Booking booking) {
    final config = AbraLocaleConfig();
    return ProviderScope(
      overrides: [
        bookingProvider('b1').overrideWith((ref) => Future.value(booking)),
      ],
      child: MaterialApp(
        supportedLocales: config.supportedLocales,
        localizationsDelegates: <LocalizationsDelegate<Object?>>[
          AbraLocalizationsDelegate(config: config, source: englishTranslations),
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: const RefundStatusScreen(bookingId: 'b1'),
      ),
    );
  }

  testWidgets('refund screen not blank when refund is processing', (tester) async {
    final booking = myTripFromJson(
      trip(
        status: 'PARTIALLY_CANCELLED',
        cancelled: const <String>['2'],
        refunds: <Map<String, Object?>>[
          <String, Object?>{
            'status': 'PROCESSING',
            'amountPaise': 67500,
            'seatIds': <Object?>['2'],
            'requestedAt': '2026-11-04T11:00:00.000Z',
          },
        ],
      ),
      now,
    );

    await tester.pumpWidget(testScreen(booking));
    await tester.pumpAndSettle();

    expect(find.byType(RefundStatusScreen), findsOneWidget);
    expect(find.text('Refund status'), findsOneWidget);
    // Screen must not be blank: has card and refund amount details
    expect(find.byType(AbraCard), findsWidgets);
    expect(find.textContaining('675'), findsWidgets);
  });

  testWidgets('refund screen not blank when refund is null (0% non-refundable or pending)', (tester) async {
    final booking = myTripFromJson(
      trip(
        status: 'CANCELLED',
        cancelled: const <String>['1', '2'],
        refunds: const <Map<String, Object?>>[], // No refund record
      ),
      now,
    );

    await tester.pumpWidget(testScreen(booking));
    await tester.pumpAndSettle();

    expect(find.byType(RefundStatusScreen), findsOneWidget);
    expect(find.text('Refund status'), findsWidgets);
    // No refund record = no money due: said plainly, never "being processed" forever
    expect(find.byType(AbraCard), findsOneWidget);
    expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.hourglass_empty_rounded), findsNothing);
    expect(find.textContaining('no refund is due'), findsOneWidget);
    expect(find.textContaining('being processed'), findsNothing);
    expect(find.textContaining('0%'), findsNothing);
    expect(find.text('Contact support'), findsOneWidget);
  });

  Booking doneRefund({required bool paidManually}) => myTripFromJson(
    trip(
      status: 'PARTIALLY_CANCELLED',
      cancelled: const <String>['2'],
      refunds: <Map<String, Object?>>[
        <String, Object?>{
          'status': 'COMPLETED',
          'amountPaise': 88000,
          'seatIds': <Object?>['2'],
          'requestedAt': '2026-11-04T11:00:00.000Z',
          'completedAt': '2026-11-04T11:05:00.000Z',
          'reference': 'UTR123456',
          'paidManually': paidManually,
        },
      ],
    ),
    now,
  );

  testWidgets('a refund recorded by hand does not claim the bank or the original payment method', (tester) async {
    await tester.pumpWidget(testScreen(doneRefund(paidManually: true)));
    await tester.pumpAndSettle();
    expect(find.textContaining('original payment method'), findsNothing);
    expect(find.textContaining('Bank confirmed'), findsNothing);
    expect(find.textContaining('paid directly by Abra'), findsOneWidget);
    expect(find.text('UTR number'), findsOneWidget);
    expect(find.textContaining('Razorpay'), findsNothing);
    // Done: no "Refund taking longer?"
    expect(find.textContaining('taking longer'), findsNothing);
  });

  testWidgets('a gateway refund says it was sent, never that the bank confirmed or credited it', (tester) async {
    await tester.pumpWidget(testScreen(doneRefund(paidManually: false)));
    await tester.pumpAndSettle();
    expect(find.textContaining('original payment method'), findsOneWidget);
    expect(find.textContaining('Bank confirmed'), findsNothing);
    expect(find.textContaining('Credited'), findsNothing);
    expect(find.text('Refund sent'), findsWidgets);
    expect(find.textContaining('5 to 7 working days'), findsOneWidget);
    expect(find.textContaining('Approved on'), findsOneWidget);
    expect(find.text('Razorpay refund number'), findsOneWidget);
    expect(find.text('UTR number'), findsNothing);
    expect(find.textContaining('taking longer'), findsNothing);
  });

  Booking openRefund(Map<String, Object?> more) => myTripFromJson(
    trip(
      status: 'REFUND_PENDING',
      cancelled: const <String>['1', '2'],
      refunds: <Map<String, Object?>>[
        <String, Object?>{
          'status': 'INITIATED',
          'amountPaise': 88000,
          'seatIds': <Object?>['1', '2'],
          'requestedAt': '2026-11-04T11:00:00.000Z',
          ...more,
        },
      ],
    ),
    now,
  );

  testWidgets('before the approval it waits; it never says it was sent to the bank', (tester) async {
    await tester.pumpWidget(testScreen(openRefund(const <String, Object?>{})));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(find.textContaining('Sent to your bank'), findsNothing);
  });

  testWidgets('a rejected refund is not approved, with no date to wait for', (tester) async {
    await tester.pumpWidget(testScreen(openRefund(const <String, Object?>{
      'status': 'FAILED',
      'rejectReason': 'Already paid',
    })));
    await tester.pumpAndSettle();
    expect(find.text('Not approved'), findsOneWidget);
    expect(find.textContaining('Already paid'), findsOneWidget);
    expect(find.textContaining('Expected by'), findsNothing);
  });

  for (final cancelled in <bool>[true, false]) {
    testWidgets('trip page, cancelled $cancelled: no boarding step or empty seats after a cancel', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final config = AbraLocaleConfig();
      final booking = myTripFromJson(
        trip(
          status: cancelled ? 'REFUND_PENDING' : 'CONFIRMED',
          cancelled: cancelled ? const <String>['1', '2'] : const <String>[],
        ),
        now,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingProvider('b1').overrideWith((ref) => Future.value(booking)),
          ],
          child: MaterialApp(
            supportedLocales: config.supportedLocales,
            localizationsDelegates: <LocalizationsDelegate<Object?>>[
              AbraLocalizationsDelegate(config: config, source: englishTranslations),
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: const BookingDetailsScreen(bookingId: 'b1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Booking cancelled'), cancelled ? findsOneWidget : findsNothing);
      expect(find.text('Cancelled seats: 1, 2'), cancelled ? findsOneWidget : findsNothing);
      expect(find.textContaining('Boarding at'), cancelled ? findsNothing : findsOneWidget);
      expect(find.textContaining('Arrival at'), cancelled ? findsNothing : findsOneWidget);
      expect(find.text('View ticket'), cancelled ? findsNothing : findsOneWidget);
    });
  }
}
