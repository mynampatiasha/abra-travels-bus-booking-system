import 'package:admin_app/app/providers.dart';
import 'package:admin_app/features/welcome/admin_welcome_back.dart';
import 'package:admin_app/features/welcome/admin_welcome_screen.dart';
import 'package:admin_app/routing/admin_route_guard.dart';
import 'package:admin_app/routing/admin_router.dart';
import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_authentication/shared_authentication.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_ui/shared_ui.dart';

import 'support/html_welcome.dart';
import 'support/test_admin.dart';

Finder field(String label) => find.widgetWithText(TextField, label);

const storedSession = <String, String>{
  AuthTokenStore.accessTokenKey: 'access-1',
  AuthTokenStore.refreshTokenKey: 'session-1.refresh-1',
  AuthTokenStore.sessionIdKey: 'session-1',
};

String locationOf(WidgetTester tester) => containerOf(
  tester,
).read(adminRouterProvider).routerDelegate.currentConfiguration.uri.path;

Uri uriOf(WidgetTester tester) => containerOf(
  tester,
).read(adminRouterProvider).routerDelegate.currentConfiguration.uri;

FakeResponse dashboard({num? bookings, num? kyc, num? sos}) =>
    FakeResponse.ok(<String, Object?>{
      'cards': <Object?>[
        if (bookings != null)
          <String, Object?>{
            'key': 'bookings',
            'value': bookings,
            'unit': 'count',
          },
      ],
      'attention': <Object?>[
        if (kyc != null) <String, Object?>{'key': 'kyc', 'count': kyc},
        if (sos != null) <String, Object?>{'key': 'sos', 'count': sos},
      ],
    });

/// Signs in from the sign-in page, and stops while the "welcome back"
/// screen is up.
Future<void> signInAndPause(WidgetTester tester) async {
  await tester.enterText(field('Email'), 'staff@example.com');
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
    testWidgets('signed out, the app opens on the welcome page', (
      tester,
    ) async {
      final app = TestAdmin(FakeBackend(Persona.superAdmin));
      await app.pump(tester, passWelcome: false);

      expect(locationOf(tester), AdminRoutes.welcome);
      expect(find.byType(AdminWelcomeScreen), findsOneWidget);
      // The welcome page and its tour are the admin HTML page
      expect(htmlWelcomeAsset(tester), 'assets/images/admin_welcome.html');
    });

    testWidgets('"Sign in" on the page goes to sign-in, keeping the section '
        'asked for', (tester) async {
      final app = TestAdmin(FakeBackend(Persona.superAdmin));
      await app.pump(tester, passWelcome: false);
      await open(tester, AdminRoutes.reviews);
      expect(locationOf(tester), AdminRoutes.welcome);

      tester.widget<AbraHtmlWelcome>(htmlWelcome).onSignIn();
      await settle(tester);
      expect(locationOf(tester), AdminRoutes.signIn);
      expect(
        uriOf(tester).queryParameters[AdminRoutes.fromParameter],
        AdminRoutes.reviews,
      );
    });

    testWidgets('"Skip" on the page also goes to sign-in', (tester) async {
      final app = TestAdmin(FakeBackend(Persona.superAdmin));
      await app.pump(tester, passWelcome: false, size: const Size(420, 860));
      final page = tester.widget<AbraHtmlWelcome>(htmlWelcome);
      (page.onSkip ?? page.onSignIn)();
      await settle(tester);
      expect(locationOf(tester), AdminRoutes.signIn);
    });

    testWidgets('a stored session skips the welcome and the welcome back', (
      tester,
    ) async {
      final app = TestAdmin(
        FakeBackend(Persona.superAdmin),
        stored: storedSession,
      );
      await app.pump(tester, passWelcome: false);
      expect(find.byType(AdminWelcomeScreen), findsNothing);
      expect(locationOf(tester), isNot(AdminRoutes.welcome));
      expect(find.byType(AdminWelcomeBack), findsNothing);
    });

    test('signed out, every section leads to the welcome page first', () {
      const signedOut = AccessState(AccessLevel.signedOut);
      expect(
        AdminRouteGuard.redirect(access: signedOut, path: AdminRoutes.reviews),
        '/welcome?from=%2Freviews',
      );
      for (final path in [AdminRoutes.welcome, AdminRoutes.signIn]) {
        expect(AdminRouteGuard.redirect(access: signedOut, path: path), isNull);
      }
    });
  });

  group('welcome back', () {
    Finder inScreen(String text) => find.descendant(
      of: find.byType(AdminWelcomeBack),
      matching: find.text(text),
    );

    Future<TestAdmin> signedIn(
      WidgetTester tester, {
      num? bookings,
      num? kyc,
      num? sos,
    }) async {
      final backend = FakeBackend(Persona.superAdmin);
      backend.overrides['GET admin/dashboard'] = (_) =>
          dashboard(bookings: bookings, kyc: kyc, sos: sos);
      final app = TestAdmin(backend);
      await app.pump(tester);
      await signInAndPause(tester);
      return app;
    }

    testWidgets('after signing in: the name, what needs attention and today\'s '
        'real numbers, then the app', (tester) async {
      final app = await signedIn(tester, bookings: 42, kyc: 5, sos: 1);

      expect(
        find.textContaining(
          RegExp(r'^Good (morning|afternoon|evening), Asha Admin$'),
        ),
        findsOneWidget,
      );
      for (final text in const [
        'Control Room',
        'Needs your attention',
        'Open SOS alerts',
        '1',
        'KYC waiting for review',
        '5',
        'Bookings today',
        '42',
        'Open dashboard',
      ]) {
        expect(inScreen(text), findsOneWidget, reason: text);
      }
      expect(inScreen('All clear'), findsNothing);
      final asked = app.adapter.requests.where(
        (r) => r.path == 'admin/dashboard',
      );
      expect(asked.first.options.queryParameters['range'], 'today');
      await settle(tester);
      expect(find.byType(AdminWelcomeBack), findsNothing);
    });

    testWidgets('nothing waiting says so', (tester) async {
      await signedIn(tester, bookings: 8, kyc: 0, sos: 0);
      expect(inScreen('All clear'), findsOneWidget);
      expect(inScreen('Needs your attention'), findsNothing);
      expect(inScreen('Open SOS alerts'), findsNothing);
      await settle(tester);
    });

    testWidgets('a number the dashboard does not give is left out', (
      tester,
    ) async {
      await signedIn(tester, kyc: 3);
      expect(inScreen('KYC waiting for review'), findsOneWidget);
      expect(inScreen('Bookings today'), findsNothing);
      expect(inScreen('Open SOS alerts'), findsNothing);
      expect(inScreen('All clear'), findsNothing);
      await settle(tester);
    });

    testWidgets('"Open dashboard" closes the screen on the dashboard', (
      tester,
    ) async {
      await signedIn(tester, bookings: 1);
      await tester.ensureVisible(inScreen('Open dashboard'));
      await tester.pump();
      await tester.tap(inScreen('Open dashboard'));
      await settle(tester);
      expect(find.byType(AdminWelcomeBack), findsNothing);
      expect(locationOf(tester), AdminRoutes.dashboard);
    });
  });
}
