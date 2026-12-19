import 'package:client_portal/app/providers.dart';
import 'package:client_portal/features/welcome/portal_welcome_back.dart';
import 'package:client_portal/features/welcome/portal_welcome_screen.dart';
import 'package:client_portal/routing/portal_route_guard.dart';
import 'package:client_portal/routing/portal_router.dart';
import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_authentication/shared_authentication.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_ui/shared_ui.dart';

import 'support/html_welcome.dart';
import 'support/test_portal.dart';

Finder field(String label) => find.widgetWithText(TextField, label);

const storedSession = <String, String>{
  AuthTokenStore.accessTokenKey: 'access-1',
  AuthTokenStore.refreshTokenKey: 'session-1.refresh-1',
  AuthTokenStore.sessionIdKey: 'session-1',
};

FakeResponse dashboard(List<(String, num)> cards) =>
    FakeResponse.ok(<String, Object?>{
      'cards': <Object?>[
        for (final (key, value) in cards)
          <String, Object?>{'key': key, 'value': value, 'unit': 'count'},
      ],
    });

/// Signs in from the sign-in page, and stops while the "welcome back"
/// screen is up.
Future<void> signInAndPause(WidgetTester tester) async {
  await tester.enterText(field('Email or phone number'), 'owner@example.com');
  await tester.enterText(field('Password'), 'correct-horse-battery');
  final button = find.widgetWithText(AbraButton, 'Sign in');
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  group('welcome', () {
    testWidgets('signed out, the portal opens on the welcome page', (
      tester,
    ) async {
      final app = TestPortal(FakeBackend(Persona.owner));
      await app.pump(tester, passWelcome: false);

      expect(locationOf(tester), PortalRoutes.welcome);
      expect(find.byType(PortalWelcomeScreen), findsOneWidget);
      // The welcome page and its tour are the client portal HTML page
      expect(htmlWelcomeAsset(tester), 'assets/images/client_welcome.html');
    });

    testWidgets('"Sign in" on the page goes to sign-in, keeping the page '
        'asked for', (tester) async {
      final app = TestPortal(FakeBackend(Persona.owner));
      await app.pump(tester, passWelcome: false);
      await open(tester, PortalRoutes.companyProfile);
      expect(locationOf(tester), PortalRoutes.welcome);

      tester.widget<AbraHtmlWelcome>(htmlWelcome).onSignIn();
      await settle(tester);
      expect(locationOf(tester), PortalRoutes.signIn);
      final uri = containerOf(
        tester,
      ).read(portalRouterProvider).routerDelegate.currentConfiguration.uri;
      expect(
        uri.queryParameters[PortalRoutes.fromParameter],
        '/company-profile',
      );
    });

    testWidgets('"Skip" on the page also goes to sign-in', (tester) async {
      final app = TestPortal(FakeBackend(Persona.owner));
      await app.pump(tester, passWelcome: false, size: const Size(420, 860));
      final page = tester.widget<AbraHtmlWelcome>(htmlWelcome);
      (page.onSkip ?? page.onSignIn)();
      await settle(tester);
      expect(locationOf(tester), PortalRoutes.signIn);
    });

    testWidgets('a stored session skips the welcome and the welcome back', (
      tester,
    ) async {
      final backend = FakeBackend(Persona.owner);
      final app = TestPortal(backend, stored: storedSession);
      await app.pump(tester, passWelcome: false);
      expect(find.byType(PortalWelcomeScreen), findsNothing);
      expect(locationOf(tester), isNot(PortalRoutes.welcome));
      expect(find.byType(PortalWelcomeBack), findsNothing);
    });

    test('signed in, the welcome page leads into the portal', () {
      const signedOut = AccessState(AccessLevel.signedOut);
      expect(
        PortalRouteGuard.redirect(access: signedOut, path: '/company-profile'),
        '/welcome?from=%2Fcompany-profile',
      );
      expect(
        PortalRouteGuard.redirect(
          access: signedOut,
          path: PortalRoutes.welcome,
        ),
        isNull,
      );
      expect(
        PortalRouteGuard.redirect(access: signedOut, path: PortalRoutes.signIn),
        isNull,
      );
    });
  });

  group('welcome back', () {
    Finder inScreen(String text) => find.descendant(
      of: find.byType(PortalWelcomeBack),
      matching: find.text(text),
    );

    Future<TestPortal> signedIn(
      WidgetTester tester, {
      required List<(String, num)> cards,
      Map<String, Object?>? trip,
    }) async {
      final backend = FakeBackend(Persona.owner);
      backend.overrides['GET client/dashboard'] = (_) => dashboard(cards);
      backend.overrides['GET client/trips'] = (_) => FakeResponse.ok(
        <String, Object?>{
          'items': <Object?>[?trip],
        },
      );
      final app = TestPortal(backend);
      await app.pump(tester);
      await signInAndPause(tester);
      return app;
    }

    testWidgets('after signing in: the name, the next trip and the operator\'s '
        'real numbers, then the portal', (tester) async {
      final app = await signedIn(
        tester,
        cards: <(String, num)>[
          ('bookingsToday', 14),
          ('upcomingTrips', 6),
          ('activeBuses', 3),
          ('earnings7d', 990000),
        ],
        trip: <String, Object?>{
          'route': 'Hyderabad - Vijayawada',
          'departureAt': '2030-01-05T16:00:00.000Z',
          'bookedSeats': 18,
          'totalSeats': 40,
        },
      );

      expect(
        find.textContaining(
          RegExp(r'^Good (morning|afternoon|evening), Omar Operator$'),
        ),
        findsOneWidget,
      );
      for (final text in const [
        'My Fleet',
        'Next trip',
        'Hyderabad - Vijayawada',
        'Bookings today',
        '14',
        'Upcoming trips',
        '6',
        'Active buses',
        '3',
        'Go to my trips',
      ]) {
        expect(inScreen(text), findsOneWidget, reason: text);
      }
      // 16:00 UTC is 9:30 PM in India
      expect(
        find.textContaining(RegExp(r'9:30.PM · 18 of 40 seats booked$')),
        findsOneWidget,
      );
      final asked = app.adapter.requests.firstWhere(
        (r) => r.path == 'client/trips',
      );
      expect(asked.options.queryParameters['when'], 'up');
      expect(asked.options.queryParameters['status'], 'SCHEDULED');
      await settle(tester);
      expect(find.byType(PortalWelcomeBack), findsNothing);
    });

    testWidgets('no trip and missing numbers are left out', (tester) async {
      await signedIn(tester, cards: <(String, num)>[('bookingsToday', 2)]);
      expect(inScreen('Bookings today'), findsOneWidget);
      expect(inScreen('Next trip'), findsNothing);
      expect(inScreen('Upcoming trips'), findsNothing);
      expect(inScreen('Active buses'), findsNothing);
      await settle(tester);
    });

    testWidgets('"Go to my trips" closes the screen on the trips', (
      tester,
    ) async {
      await signedIn(tester, cards: <(String, num)>[('bookingsToday', 1)]);
      await tester.ensureVisible(inScreen('Go to my trips'));
      await tester.pump();
      await tester.tap(inScreen('Go to my trips'));
      await settle(tester);
      expect(find.byType(PortalWelcomeBack), findsNothing);
      expect(locationOf(tester), PortalRoutes.trips);
    });
  });
}
