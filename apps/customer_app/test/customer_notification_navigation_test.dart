import 'dart:async';
import 'package:customer_app/features/my_trips/booking_details_screen.dart';
import 'package:customer_app/features/my_trips/my_trips_screen.dart';
import 'package:customer_app/features/my_trips/refund_status_screen.dart';
import 'package:customer_app/features/notifications/customer_notification_opener.dart';
import 'package:customer_app/features/my_trips/models/trip_models.dart';
import 'package:customer_app/features/tracking/live_tracking_screen.dart';
import 'package:customer_app/features/tracking/women_safety_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_core/shared_core.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_notifications/shared_notifications.dart';
import 'package:shared_ui/shared_ui.dart';

import 'support/fake_trips_repository.dart';
import 'support/test_app.dart';

class _FakeLive implements LiveNotificationSource {
  final _controller = StreamController<NotificationItem>.broadcast();
  void emit(NotificationItem item) => _controller.add(item);
  @override
  Stream<NotificationItem> connect(Future<String?> Function() accessToken) =>
      _controller.stream;
  @override
  Future<void> disconnect() async {}
}

/// The first booking's bus is on the road.
class _OneTripRunning extends FakeTripsRepository {
  @override
  Future<List<Booking>> bookings() async {
    final all = await super.bookings();
    final first = all.first;
    return <Booking>[
      Booking(
        ticket: first.ticket,
        status: first.status,
        bookedAt: first.bookedAt,
        seatFarePaise: first.seatFarePaise,
        tripStatus: 'IN_TRANSIT',
      ),
      ...all.skip(1),
    ];
  }
}

void main() {
  group('Customer Notification Navigation', () {
    testWidgets('"Your trip has started" opens the live map of the trip on the road', (tester) async {
      final app = TestApp(
        stored: storedSession,
        trips: _OneTripRunning(),
        notifications: NotificationCenter(
          repository: NotificationsRepository(ApiClient(
            config: AppConfig(
              environment: AppEnvironment.test,
              appKind: AppKind.customer,
              apiBaseUrl: Uri.parse('http://localhost:4000'),
            ),
            logger: MemoryLogger(),
          )),
          live: _FakeLive(),
          fallbackInterval: null,
        ),
      );
      await app.pump(tester, size: const Size(400, 900));
      await CustomerNotificationOpener.open(
        tester.element(find.byType(NotificationBell)),
        NotificationItem(
          id: 'started-1',
          type: 'trip.started',
          title: 'Your trip has started',
          body: 'Track your bus live.',
          data: const {'route': '/my-trips'},
          read: false,
          createdAt: DateTime.now(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LiveTrackingScreen), findsOneWidget);
      // Leaving the map stops its refresh timer
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Tapping notification in bell opens booking details page', (tester) async {
      final fakeLive = _FakeLive();
      final itemJson = {
        'id': 'notif-c-1',
        'type': 'booking.confirmed',
        'title': 'Booking confirmed',
        'body': 'Your trip to Pune is confirmed',
        'data': {
          'bookingId': 'bk-1',
          'route': '/my-trips/bk-1',
        },
        'read': false,
        'createdAt': DateTime.now().toIso8601String(),
      };

      final client = ApiClient(
        config: AppConfig(
          environment: AppEnvironment.test,
          appKind: AppKind.customer,
          apiBaseUrl: Uri.parse('http://localhost:4000'),
        ),
        dio: Dio()..httpClientAdapter = FakeHttpAdapter((request) async {
          if (request.path.contains('unread-count')) {
            return FakeResponse.ok({'count': 1});
          }
          if (request.path.endsWith('/read')) {
            return FakeResponse.ok({'id': 'notif-c-1', 'read': true});
          }
          if (request.path.contains('notifications')) {
            return FakeResponse.ok([itemJson]);
          }
          return currentUserResponse;
        }),
        logger: MemoryLogger(),
      );

      final center = NotificationCenter(
        repository: NotificationsRepository(client),
        live: fakeLive,
        // No backup refresh timer in widget tests
        fallbackInterval: null,
      );

      final app = TestApp(
        stored: storedSession,
        notifications: center,
      );
      client.attachTokenSource(app.sessionManager);

      await app.pump(tester, size: const Size(400, 900));

      final bellFinder = find.byType(NotificationBell);
      expect(bellFinder, findsOneWidget);
      await tester.tap(bellFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final itemFinder = find.text('Booking confirmed');
      expect(itemFinder, findsOneWidget);

      await tester.tap(itemFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(BookingDetailsScreen), findsOneWidget);
    });

    testWidgets('Tapping notification on notifications screen opens refund page', (tester) async {
      final itemJson = {
        'id': 'notif-c-refund',
        'type': 'refund.processed',
        'title': 'Refund initiated',
        'body': 'Your refund of ₹500 is initiated',
        'data': {
          'bookingId': 'bk-1',
          'refundId': 'ref-1',
          'route': '/my-trips/bk-1/refund',
        },
        'read': false,
        'createdAt': DateTime.now().toIso8601String(),
      };

      final client = ApiClient(
        config: AppConfig(
          environment: AppEnvironment.test,
          appKind: AppKind.customer,
          apiBaseUrl: Uri.parse('http://localhost:4000'),
        ),
        dio: Dio()..httpClientAdapter = FakeHttpAdapter((request) async {
          if (request.path == 'notifications/unread-count') {
            return FakeResponse.ok({'count': 1});
          }
          if (request.path == 'notifications') {
            return FakeResponse.ok([itemJson]);
          }
          if (request.path.endsWith('/read')) {
            return FakeResponse.ok({'id': 'notif-c-refund', 'read': true});
          }
          return currentUserResponse;
        }),
        logger: MemoryLogger(),
      );

      final center = NotificationCenter(
        repository: NotificationsRepository(client),
        live: _FakeLive(),
        fallbackInterval: null,
      );

      final app = TestApp(
        stored: storedSession,
        notifications: center,
      );
      client.attachTokenSource(app.sessionManager);

      await app.pump(tester, size: const Size(400, 900));

      final context = tester.element(find.byType(NotificationBell));
      await CustomerNotificationOpener.open(
        context,
        NotificationItem.fromJson(itemJson),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(RefundStatusScreen), findsOneWidget);
    });

    testWidgets('Push notification tap routes through CustomerNotificationOpener', (tester) async {
      final app = TestApp(
        stored: storedSession,
        notifications: NotificationCenter(
          repository: NotificationsRepository(ApiClient(
            config: AppConfig(
              environment: AppEnvironment.test,
              appKind: AppKind.customer,
              apiBaseUrl: Uri.parse('http://localhost:4000'),
            ),
            logger: MemoryLogger(),
          )),
          live: _FakeLive(),
          fallbackInterval: null,
        ),
      );

      await app.pump(tester, size: const Size(400, 900));

      final element = tester.element(find.byType(NotificationBell));
      await CustomerNotificationOpener.openRoute(
        element,
        '/my-trips/bk-1',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(BookingDetailsScreen), findsOneWidget);
    });

    testWidgets('User without permission sees localized stateNoPermission snackbar', (tester) async {
      final app = TestApp(
        stored: storedSession,
        notifications: NotificationCenter(
          repository: NotificationsRepository(ApiClient(
            config: AppConfig(
              environment: AppEnvironment.test,
              appKind: AppKind.customer,
              apiBaseUrl: Uri.parse('http://localhost:4000'),
            ),
            logger: MemoryLogger(),
          )),
          live: _FakeLive(),
          fallbackInterval: null,
        ),
      );

      await app.pump(tester, size: const Size(400, 900));

      final context = tester.element(find.byType(NotificationBell));
      await CustomerNotificationOpener.openRoute(
        context,
        '/operators/op-123?tab=payout',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('No permission to open this'), findsOneWidget);
    });

    testWidgets('Deleted record shows stateNoLongerAvailable snackbar', (tester) async {
      final app = TestApp(
        stored: storedSession,
        notifications: NotificationCenter(
          repository: NotificationsRepository(ApiClient(
            config: AppConfig(
              environment: AppEnvironment.test,
              appKind: AppKind.customer,
              apiBaseUrl: Uri.parse('http://localhost:4000'),
            ),
            logger: MemoryLogger(),
          )),
          live: _FakeLive(),
          fallbackInterval: null,
        ),
      );

      await app.pump(tester, size: const Size(400, 900));

      final context = tester.element(find.byType(NotificationBell));
      await CustomerNotificationOpener.openRoute(
        context,
        '/my-trips/non-existent-booking-id-999',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('No longer available'), findsOneWidget);
    });

    testWidgets('Legacy notice without destination opens closest list page', (tester) async {
      final app = TestApp(
        stored: storedSession,
        notifications: NotificationCenter(
          repository: NotificationsRepository(ApiClient(
            config: AppConfig(
              environment: AppEnvironment.test,
              appKind: AppKind.customer,
              apiBaseUrl: Uri.parse('http://localhost:4000'),
            ),
            logger: MemoryLogger(),
          )),
          live: _FakeLive(),
          fallbackInterval: null,
        ),
      );

      await app.pump(tester, size: const Size(400, 900));

      final context = tester.element(find.byType(NotificationBell));
      final item = NotificationItem(
        id: 'legacy-c-1',
        type: 'trip.delayed',
        title: 'Trip delayed',
        body: 'A trip was delayed',
        data: const {},
        read: false,
        createdAt: DateTime.now(),
      );

      await CustomerNotificationOpener.open(
        context,
        item,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(MyTripsScreen), findsOneWidget);
    });

    testWidgets('Live SOS card shows, says Open, and closes by itself', (tester) async {
      final fakeLive = _FakeLive();
      final center = NotificationCenter(
        repository: NotificationsRepository(ApiClient(
          config: AppConfig(
            environment: AppEnvironment.test,
            appKind: AppKind.customer,
            apiBaseUrl: Uri.parse('http://localhost:4000'),
          ),
          logger: MemoryLogger(),
        )),
        live: fakeLive,
        fallbackInterval: null,
      );
      final app = TestApp(stored: storedSession, notifications: center);
      await app.pump(tester, size: const Size(400, 900));

      fakeLive.emit(NotificationItem(
        id: 'sos-live-1',
        type: 'sos.updated',
        title: 'SOS acknowledged',
        body: 'Our safety team has seen your alert.',
        data: const {'route': '/sos'},
        read: false,
        createdAt: DateTime.now(),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(AbraPushNoticeCard), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);

      await tester.pump(const Duration(seconds: 7));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AbraPushNoticeCard), findsNothing);
    });

    testWidgets('Tapping Open on SOS card with PNR closes card and opens safety page', (tester) async {
      final fakeLive = _FakeLive();
      final center = NotificationCenter(
        repository: NotificationsRepository(ApiClient(
          config: AppConfig(
            environment: AppEnvironment.test,
            appKind: AppKind.customer,
            apiBaseUrl: Uri.parse('http://localhost:4000'),
          ),
          logger: MemoryLogger(),
        )),
        live: fakeLive,
        fallbackInterval: null,
      );
      final app = TestApp(stored: storedSession, notifications: center);
      await app.pump(tester, size: const Size(400, 900));

      fakeLive.emit(NotificationItem(
        id: 'sos-live-2',
        type: 'sos.updated',
        title: 'SOS acknowledged',
        body: 'Our safety team has seen your alert.',
        data: const {'pnr': 'ABR100001', 'route': '/sos'},
        read: false,
        createdAt: DateTime.now(),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(AbraPushNoticeCard), findsOneWidget);
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(AbraPushNoticeCard), findsNothing);
      expect(find.byType(WomenSafetyScreen), findsOneWidget);
    });
  });
}
