import 'dart:async';

import 'package:customer_app/features/booking/controllers/seat_hold_controller.dart';
import 'package:customer_app/features/booking/controllers/ticket_actions.dart';
import 'package:customer_app/features/booking/models/booking_models.dart';
import 'package:customer_app/features/booking/models/payment_models.dart';
import 'package:customer_app/features/booking/models/seat_models.dart';
import 'package:customer_app/features/booking/models/ticket_models.dart';
import 'package:customer_app/features/booking/controllers/fare_calculator.dart';
import 'package:customer_app/features/booking/repositories/booking_repository.dart';
import 'package:customer_app/features/booking/repositories/payment_repository.dart';
import 'package:customer_app/features/booking/repositories/seat_repository.dart';
import 'package:customer_app/features/discovery/controllers/trip_search_controller.dart';
import 'package:customer_app/features/discovery/controllers/trip_selection_controller.dart';
import 'package:customer_app/features/discovery/models/discovery_models.dart';
import 'package:customer_app/features/my_trips/models/trip_models.dart';
import 'package:customer_app/routing/customer_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/fake_trips_repository.dart';
import 'support/test_app.dart';

const _trip = 'trip-1';

/// As the server answers while this customer holds the seats (and after they are booked):
/// taken for everybody, this customer included.
class _HeldSeats implements SeatRepository {
  @override
  Future<SeatMap> seatMap(String tripId, {SeatLayoutKind? layoutHint}) async => SeatMap(
    kind: SeatLayoutKind.sleeper,
    seats: <Seat>[
      for (var i = 0; i < 2; i++)
        Seat(id: 'L${i + 1}', deck: SeatDeck.lower, row: 0, column: i, status: SeatStatus.booked, farePaise: 100000),
    ],
  );
}

class _Bookings implements BookingRepository {
  @override
  Future<BookingCreated> createBooking(BookingRequest request) async =>
      const BookingCreated(bookingId: 'bk-1', amountPaise: 214900);

  @override
  Future<FeeRates> feeRates() async => FeeRates.standard;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The pay screen is open until the test says how it ended.
class _Payments implements PaymentRepository {
  final outcome = Completer<PaymentResult>();
  bool opened = false;

  @override
  Future<PaymentResult> pay({
    required String bookingId,
    required int amountPaise,
    required PaymentInstrument instrument,
  }) {
    opened = true;
    return outcome.future;
  }

  @override
  Future<PaymentResult?> checkSharedPayment({required String bookingId}) async => null;

  @override
  Future<String> createShareLink({required String bookingId}) async => '';
}

/// Reads the PNR only when the test lets it, like a slow network.
class _SlowTrips extends FakeTripsRepository {
  final gate = Completer<void>();

  @override
  Future<Booking> booking(String bookingId) async {
    await gate.future;
    return super.booking(bookingId);
  }
}

/// A trip with these stops, for other tests too.
TripDetail tripWithPoints({
  required List<TripPoint> boarding,
  required List<TripPoint> dropping,
}) => _detail(DateTime.utc(2027, 1, 3), boarding, dropping);

TripDetail _detail(
  DateTime now, [
  List<TripPoint> boarding = const <TripPoint>[],
  List<TripPoint> dropping = const <TripPoint>[],
]) => TripDetail(
  id: _trip,
  operator: const NamedRef(id: 'o1', name: 'Test Travels'),
  bus: TripBus.fromJson(const <String, Object?>{
    'name': 'Night',
    'typeKey': 'AC_SLEEPER',
    'typeName': 'AC Sleeper',
    'isAc': true,
    'berthType': 'SLEEPER',
    'amenities': <String>[],
  }),
  origin: const NamedRef(id: 'c1', name: 'Chennai'),
  destination: const NamedRef(id: 'c2', name: 'Coimbatore'),
  travelDate: '2026-12-29',
  timezone: 'Asia/Kolkata',
  departureAt: now.add(const Duration(days: 2)),
  arrivalAt: now.add(const Duration(days: 2, hours: 9)),
  durationMinutes: 540,
  startingFarePaise: 100000,
  currency: 'INR',
  totalSeats: 2,
  availableSeats: 0,
  isSoldOut: false,
  boardingPoints: boarding,
  droppingPoints: dropping,
  stops: const <NamedRef>[],
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<({_Payments payments, _SlowTrips trips, GoRouter router, ProviderContainer container})> _openPayment(
  WidgetTester tester, {
  Duration hold = const Duration(minutes: 9),
}) async {
  final payments = _Payments();
  final trips = _SlowTrips();
  final app = TestApp(
    stored: storedSession,
    seats: _HeldSeats(),
    trips: trips,
    extraOverrides: [
      tripDetailProvider.overrideWith((ref, id) async => _detail(DateTime.now())),
      bookingRepositoryProvider.overrideWithValue(_Bookings()),
      paymentRepositoryProvider.overrideWithValue(payments),
      ticketProvider.overrideWith((ref, id) async => (await FakeTripsRepository().booking(id)).ticket),
    ],
  );
  await app.pump(tester);
  final container = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  container.read(tripSelectionProvider(_trip).notifier).setSeats(<String>['L1', 'L2']);
  container.read(seatHoldProvider(_trip).notifier).start(
    SeatLock(lockId: 'lock-1', expiresAt: DateTime.now().add(hold)),
  );
  final router = container.read(customerRouterProvider);
  router.go('/trip/$_trip/payment');
  await _settle(tester);
  await tester.tap(find.textContaining(RegExp(r'^Pay ')).last);
  await _settle(tester);
  expect(payments.opened, isTrue);
  return (payments: payments, trips: trips, router: router, container: container);
}

String _path(GoRouter router) => router.routerDelegate.currentConfiguration.uri.path;

/// Shows the confirmed page, then leaves so that no timer is left running.
Future<void> _expectConfirmed(WidgetTester tester, GoRouter router) async {
  expect(_path(router), matches(RegExp(r'^/booking/.+/confirmed$')));
  expect(find.text('Booking confirmed'), findsWidgets);
  await tester.pump(const Duration(seconds: 1));
  router.go('/home');
  await tester.pump(const Duration(seconds: 10));
  await _settle(tester);
}

void main() {
  testWidgets('after paying, "Booking confirmed" opens although the seats now show as taken', (tester) async {
    final opened = await _openPayment(tester);

    opened.payments.outcome.complete(const PaymentResult.success(bookingId: 'bk-1'));
    await _settle(tester);
    // The PNR is still being read: a page that says it is working, never an empty screen
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    expect(find.textContaining(RegExp(r'^Pay ')), findsNothing);

    opened.trips.gate.complete();
    await _settle(tester);
    await _expectConfirmed(tester, opened.router);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a PNR that cannot be read still opens "Booking confirmed"', (tester) async {
    final opened = await _openPayment(tester);
    opened.payments.outcome.complete(const PaymentResult.success(bookingId: 'bk-1'));
    opened.trips.gate.completeError(StateError('offline'));
    await _settle(tester);
    expect(_path(opened.router), '/booking/bk-1/confirmed');
    await _expectConfirmed(tester, opened.router);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the payment page went away while the customer paid: the paid booking still opens', (tester) async {
    final opened = await _openPayment(tester);
    // As when the hold ends during the payment: the page is replaced
    opened.router.go('/home');
    await _settle(tester);
    opened.trips.gate.complete();
    opened.payments.outcome.complete(const PaymentResult.success(bookingId: 'bk-1'));
    await _settle(tester);
    await _expectConfirmed(tester, opened.router);
    expect(tester.takeException(), isNull);
  });
}
