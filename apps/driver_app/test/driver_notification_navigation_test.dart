import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:driver_app/app/driver_app.dart';
import 'package:driver_app/app/providers.dart';
import 'package:driver_app/features/driver_core/driver_core_driver_screen.dart';
import 'package:driver_app/features/notifications/driver_notification_opener.dart';
import 'package:driver_app/features/notifications/notifications_driver_screen.dart';
import 'package:driver_app/routing/driver_router.dart';
import 'package:driver_app/routing/driver_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_core/shared_core.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_notifications/shared_notifications.dart';
import 'package:shared_ui/shared_ui.dart';

import 'support/signed_in_driver.dart';

class _FakeDriverLive implements LiveNotificationSource {
  final _controller = StreamController<NotificationItem>.broadcast();
  void emit(NotificationItem item) => _controller.add(item);
  @override
  Stream<NotificationItem> connect(Future<String?> Function() accessToken) =>
      _controller.stream;
  @override
  Future<void> disconnect() async {}
}

/// A phone that has not been asked about notifications yet.
class _FakePhonePush implements DevicePush {
  var state = PushPermission.notAsked;
  final taps = StreamController<String>.broadcast();
  @override
  Future<PushPermission> permission() async => state;
  @override
  String get platform => 'ANDROID';
  @override
  Stream<String> get tappedRoutes => taps.stream;
  @override
  Future<String?> enable() async {
    state = PushPermission.granted;
    return 'driver-phone-token-aaaaaaaaaaaa';
  }
  @override
  Future<String?> disable() async => null;
  @override
  Stream<String> get tokenRefreshes => const Stream<String>.empty();
}

const launchLanguages = ['en', 'hi', 'te', 'kn', 'ta', 'ml', 'mr', 'bn'];

Map<String, String> driverArb(String tag) =>
    parseArb(File('l10n/driver_$tag.arb').readAsStringSync());

Map<String, String> sharedArb(String tag) => parseArb(
  File('../../packages/shared_localization/l10n/app_$tag.arb').readAsStringSync(),
);

MergedTranslationSource filesOnDisk() => MergedTranslationSource([
  MemoryTranslationSource({for (final tag in launchLanguages) tag: driverArb(tag)}),
  MemoryTranslationSource({for (final tag in launchLanguages) tag: sharedArb(tag)}),
]);

class _SignedIn implements AuthTokenSource {
  @override
  Future<String?> accessToken() async => 'test-driver-token';
  @override
  Future<bool> refreshAccessToken() async => false;
  @override
  Future<void> onSessionRejected() async {}
}

Future<ProviderContainer> pumpDriverApp(
  WidgetTester tester, {
  required Future<FakeResponse> Function(RecordedRequest) handler,
  LiveNotificationSource? live,
  DevicePush? push,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 1600);
  addTearDown(tester.view.reset);

  final adapter = FakeHttpAdapter(handler);
  final client = ApiClient(
    config: AppConfig(
      environment: AppEnvironment.test,
      appKind: AppKind.driver,
      apiBaseUrl: Uri.parse('http://localhost:4000'),
      clientType: ClientType.mobile,
    ),
    dio: Dio()..httpClientAdapter = adapter,
    logger: DeveloperLogger(),
  )..attachTokenSource(_SignedIn());

  final container = ProviderContainer(
    overrides: [
      driverApiClientProvider.overrideWithValue(client),
      driverTranslationsProvider.overrideWithValue(filesOnDisk()),
      driverNotificationFallbackProvider.overrideWithValue(null),
      driverDevicePushProvider.overrideWithValue(push),
      if (live != null) driverLiveNotificationSourceProvider.overrideWithValue(live),
      signedInDriverOverride,
    ],
  );
  addTearDown(container.dispose);
  container.read(driverLanguageProvider.notifier).set('en');

  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const DriverApp()),
  );
  await tester.pumpAndSettle();
  // The live center loads its list at sign-in; the test signs in by override, so load it here
  await tester.runAsync(
    () => container.read(driverNotificationCenterProvider).refresh(),
  );
  container.read(driverRouterProvider).go(DriverRoutes.alerts);
  await tester.pumpAndSettle();
  return container;
}

void main() {
  group('Driver Notification Navigation', () {
    testWidgets('Tapping notification on alerts screen opens trip page', (tester) async {
      final itemJson = {
        'id': 'notif-d-1',
        'type': 'trip.driver-assigned',
        'title': 'Trip assigned',
        'body': 'You have been assigned to trip T1 Mumbai - Pune',
        'data': {
          'tripId': 'trip-101',
          'route': '/trips/trip-101',
        },
        'read': false,
        'createdAt': DateTime.now().toIso8601String(),
      };

      await pumpDriverApp(
        tester,
        handler: (req) async {
          if (req.path.contains('notifications/unread-count') || req.path.endsWith('/read')) {
            return FakeResponse.ok({'count': 0});
          }
          if (req.path.contains('notifications')) {
            return FakeResponse.ok([itemJson]);
          }
          if (req.path.contains('trips')) {
            return FakeResponse.ok([
              {
                'id': 'trip-101',
                'status': 'SCHEDULED',
                'originName': 'Mumbai',
                'destinationName': 'Pune',
              }
            ]);
          }
          return FakeResponse.ok(null);
        },
      );

      final notifFinder = find.text('Trip assigned');
      expect(notifFinder, findsOneWidget);

      await tester.tap(notifFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(DriverTripScreen), findsOneWidget);
    });

    testWidgets('Tapping an SOS notice shows what to do, then opens the trip', (tester) async {
      final itemJson = {
        'id': 'notif-sos-1',
        'type': 'sos.raised',
        'title': 'SOS on your bus',
        'body': 'A passenger raised an SOS. Stop safely and check.',
        'data': {'tripId': 'trip-101', 'route': '/trip'},
        'read': false,
        'createdAt': DateTime.now().toIso8601String(),
      };
      await pumpDriverApp(
        tester,
        handler: (req) async {
          if (req.path.contains('notifications/unread-count') || req.path.endsWith('/read')) {
            return FakeResponse.ok({'count': 0});
          }
          if (req.path.contains('notifications')) return FakeResponse.ok([itemJson]);
          if (req.path.contains('trips')) {
            return FakeResponse.ok([
              {'id': 'trip-101', 'status': 'IN_TRANSIT', 'originName': 'Mumbai', 'destinationName': 'Pune'},
            ]);
          }
          return FakeResponse.ok(null);
        },
      );
      await tester.tap(find.text('SOS on your bus'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('A passenger needs help'), findsOneWidget);
      expect(find.text('What to do now'), findsOneWidget);
      expect(find.text('Call 112'), findsOneWidget);
      expect(find.byType(DriverTripScreen), findsNothing);

      await tester.tap(find.text('Open Trip Details & Passengers'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(DriverTripScreen), findsOneWidget);
    });

    testWidgets('Push notification tap routes through DriverNotificationOpener', (tester) async {
      await pumpDriverApp(
        tester,
        handler: (req) async => FakeResponse.ok(null),
      );

      final context = tester.element(find.byType(NotificationsDriverScreen));
      await DriverNotificationOpener.openRoute(
        context,
        '/trips/trip-101',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(DriverTripScreen), findsOneWidget);
    });

    testWidgets('User without permission sees localized stateNoPermission snackbar', (tester) async {
      await pumpDriverApp(
        tester,
        handler: (req) async => FakeResponse.ok(null),
      );

      final context = tester.element(find.byType(NotificationsDriverScreen));
      await DriverNotificationOpener.openRoute(
        context,
        '/operators/op-123?tab=payout',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('No permission to open this'), findsOneWidget);
      expect(find.byType(DriverTripScreen), findsNothing);
    });

    testWidgets('Deleted record shows stateNoLongerAvailable snackbar', (tester) async {
      await pumpDriverApp(
        tester,
        handler: (req) async => FakeResponse.ok(null),
      );

      final context = tester.element(find.byType(NotificationsDriverScreen));
      await DriverNotificationOpener.openRoute(
        context,
        '/trips/missing-trip-999',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('No longer available'), findsOneWidget);
    });

    testWidgets('Legacy notice without destination opens closest list page', (tester) async {
      await pumpDriverApp(
        tester,
        handler: (req) async {
          if (req.path.endsWith('/read')) {
            return FakeResponse.ok({'count': 0});
          }
          return FakeResponse.ok(null);
        },
      );

      final context = tester.element(find.byType(NotificationsDriverScreen));
      final item = NotificationItem(
        id: 'legacy-driver-1',
        type: 'trip.delayed',
        title: 'Trip delay alert',
        body: 'Trip has a delay notice',
        data: const {},
        read: false,
        createdAt: DateTime.now(),
      );

      await DriverNotificationOpener.open(
        context,
        item,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(DriverTripScreen), findsOneWidget);
    });

    testWidgets('The driver turns on phone notifications once, and a tapped one opens its page', (tester) async {
      final push = _FakePhonePush();
      final registered = <Object?>[];
      final container = await pumpDriverApp(
        tester,
        live: _FakeDriverLive(),
        push: push,
        handler: (req) async {
          if (req.options.method == 'POST') registered.add(req.body);
          return FakeResponse.ok({'count': 0});
        },
      );
      final button = find.byKey(const Key('driver-push-turn-on'));
      expect(button, findsNothing);
      unawaited(container.read(driverNotificationCenterProvider).start(() async => 'test-driver-token'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(button, findsOneWidget);
      expect(find.text('Turn on notifications'), findsOneWidget);

      await tester.tap(button);
      // The phone answers, then the server stores this device
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(button, findsNothing);
      expect(registered, equals(<Object?>[<String, Object?>{'token': 'driver-phone-token-aaaaaaaaaaaa', 'platform': 'ANDROID'}]));

      push.taps.add('/trips/t1');
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(DriverTripScreen), findsOneWidget);
    });

    testWidgets('Live SOS card shows, says Open, and closes by itself', (tester) async {
      final fakeLive = _FakeDriverLive();
      final container = await pumpDriverApp(
        tester,
        live: fakeLive,
        handler: (req) async => FakeResponse.ok({'count': 0}),
      );
      unawaited(container.read(driverNotificationCenterProvider).start(() async => 'test-driver-token'));
      await tester.pump();

      fakeLive.emit(NotificationItem(
        id: 'sos-driver-live-1',
        type: 'sos.updated',
        title: 'SOS acknowledged',
        body: 'Our safety team has seen your alert.',
        data: const {'route': '/sos'},
        read: false,
        createdAt: DateTime.now(),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(AbraPushNoticeCard), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Acknowledge'), findsNothing);

      await tester.pump(const Duration(seconds: 7));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AbraPushNoticeCard), findsNothing);
    });

    testWidgets('Tapping Open on SOS card closes card and opens SOS sheet', (tester) async {
      final fakeLive = _FakeDriverLive();
      final container = await pumpDriverApp(
        tester,
        live: fakeLive,
        handler: (req) async => FakeResponse.ok({'count': 0}),
      );
      unawaited(container.read(driverNotificationCenterProvider).start(() async => 'test-driver-token'));
      await tester.pump();

      fakeLive.emit(NotificationItem(
        id: 'sos-driver-live-2',
        type: 'sos.updated',
        title: 'SOS acknowledged',
        body: 'Our safety team has seen your alert.',
        data: const {'route': '/sos'},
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

      expect(find.byType(AbraPushNoticeCard), findsNothing);
      expect(find.text('Call 112'), findsOneWidget);
    });
  });
}
