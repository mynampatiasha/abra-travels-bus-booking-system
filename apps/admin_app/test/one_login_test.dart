import 'package:admin_app/app/providers.dart';
import 'package:admin_app/features/auth/sign_in_controller.dart';
import 'package:admin_app/features/auth/signed_out_arrival.dart';
import 'package:admin_app/features/portal/choose_system_screen.dart';
import 'package:admin_app/features/portal/portal_choice.dart';
import 'package:admin_app/l10n/admin_strings.dart';
import 'package:admin_app/routing/admin_route_guard.dart';
import 'package:admin_app/routing/admin_router.dart';
import 'package:admin_app/routing/admin_routes.dart';
import 'package:admin_app/shell/admin_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'admin_app_test.dart' show seeded, tapOn;
import 'support/html_welcome.dart';
import 'support/test_admin.dart';

/// What the server says when the same admin may open Corporate travels too.
FakeBackend bothSystems() {
  final server = seeded(Persona.superAdmin);
  server.overrides['GET portal/systems'] = (_) => FakeResponse.ok(<String, Object?>{
    'systems': <Object?>[
      <String, Object?>{'key': 'ABRA_TRAVELS'},
      <String, Object?>{'key': 'FLEET'},
    ],
  });
  return server;
}

Future<void> htmlSignIn(
  WidgetTester tester, {
  String email = 'staff@example.com',
  String password = 'correct-horse-battery',
}) async {
  await htmlSend(tester, <String, dynamic>{
    'type': 'abra_welcome',
    'action': 'submit_login',
    'email': email,
    'password': password,
  }, settle: false);
}

void main() {
  group('route guard: choosing a system after sign-in', () {
    const granted = AccessState(AccessLevel.granted);

    test('right after sign-in the choice comes first, from every landing page', () {
      for (final path in <String>[
        AdminRoutes.splash,
        AdminRoutes.signIn,
        AdminRoutes.welcome,
        AdminRoutes.home,
      ]) {
        expect(
          AdminRouteGuard.redirect(access: granted, path: path, choosePending: true),
          AdminRoutes.chooseSystem,
          reason: path,
        );
      }
    });

    test('without a pending choice nothing changes', () {
      expect(
        AdminRouteGuard.redirect(access: granted, path: AdminRoutes.signIn),
        isNot(AdminRoutes.chooseSystem),
      );
      expect(AdminRouteGuard.redirect(access: granted, path: AdminRoutes.chooseSystem), isNull);
    });

    test('a pending choice does not trap anyone who is not signed in as staff', () {
      for (final level in <AccessLevel>[
        AccessLevel.signedOut,
        AccessLevel.pending,
        AccessLevel.notStaff,
        AccessLevel.failed,
        AccessLevel.mfaSetupRequired,
      ]) {
        expect(
          AdminRouteGuard.redirect(
            access: AccessState(level),
            path: AdminRoutes.dashboard,
            choosePending: true,
          ),
          isNot(AdminRoutes.chooseSystem),
          reason: '$level',
        );
      }
    });

    test('a Fleet-only ticket keeps the user on ChooseSystem and blocks Abra pages', () {
      const signedOut = AccessState(AccessLevel.signedOut);
      expect(
        AdminRouteGuard.redirect(
          access: signedOut,
          path: AdminRoutes.dashboard,
          hasFleetTicket: true,
        ),
        AdminRoutes.chooseSystem,
      );
      expect(
        AdminRouteGuard.redirect(
          access: signedOut,
          path: AdminRoutes.chooseSystem,
          hasFleetTicket: true,
        ),
        isNull,
      );
    });
  });

  group('one admin sign-in', () {
    testWidgets('only Abra Travels: Select an entity still shows, then opens Abra Travels', (tester) async {
      final server = seeded(Persona.superAdmin);
      final app = TestAdmin(server);
      await app.pump(tester);
      await htmlSignIn(tester);
      expect(find.byType(ChooseSystemScreen), findsOneWidget);
      expect(find.byType(AdminShell), findsNothing);

      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'select_entity',
        'entity': 'ABRA_TRAVELS',
      });
      expect(find.byType(AdminShell), findsOneWidget);
      expect(containerOf(tester).read(portalChoicePendingProvider), isFalse);
    });

    for (final link in <String>[
      '/sos/SOS-2026-1912',
      '/reviews/0123456789abcdef01234567',
      '/operators/0123456789abcdef01234567?tab=payout',
    ]) {
      testWidgets('a View Details link opens its page after signing in and choosing: $link', (tester) async {
        final app = TestAdmin(bothSystems());
        await app.pump(tester);
        await open(tester, link);
        await htmlSignIn(tester);
        expect(find.byType(ChooseSystemScreen), findsOneWidget);

        await htmlSend(tester, <String, dynamic>{
          'type': 'abra_welcome',
          'action': 'select_entity',
          'entity': 'ABRA_TRAVELS',
        });
        expect(
          containerOf(tester).read(adminRouterProvider).routerDelegate.currentConfiguration.uri.toString(),
          link,
        );
      });
    }

    testWidgets('both systems: Select an entity shows, Abra Travels opens the app', (tester) async {
      final app = TestAdmin(bothSystems());
      await app.pump(tester);
      await htmlSignIn(tester);
      expect(find.byType(ChooseSystemScreen), findsOneWidget);
      expect(find.byType(AdminShell), findsNothing);

      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'select_entity',
        'entity': 'ABRA_TRAVELS',
      });
      expect(find.byType(AdminShell), findsOneWidget);
      expect(containerOf(tester).read(portalChoicePendingProvider), isFalse);
    });

    testWidgets('the Control Room greeting waits for the choice and shows after Abra Travels', (tester) async {
      final app = TestAdmin(bothSystems());
      await app.pump(tester);
      await htmlSignIn(tester);
      expect(find.byType(ChooseSystemScreen), findsOneWidget);
      expect(find.text('Open dashboard'), findsNothing);

      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'select_entity',
        'entity': 'ABRA_TRAVELS',
      }, settle: false);
      expect(find.text('Open dashboard'), findsOneWidget);
    });

    testWidgets('choosing Corporate travels asks for a pass and opens that address', (tester) async {
      final server = bothSystems();
      server.overrides['POST portal/launch'] = (_) => FakeResponse.ok(<String, Object?>{
        'url': 'https://fleet.example.com/#/sso?token=abcdefghijklmnopqrstuvwxyz',
      });
      final opened = <Uri>[];
      final app = TestAdmin(server);
      await app.pump(
        tester,
        overrides: [
          portalUrlOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
      );
      await htmlSignIn(tester);
      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'select_entity',
        'entity': 'FLEET',
      }, settle: false);
      expect(app.requestsTo('portal/launch'), hasLength(1));
      expect(opened.single.host, 'fleet.example.com');
      expect(opened.single.fragment, startsWith('/sso?token='));
    });

    testWidgets('a refused launch stays on Select an entity', (tester) async {
      final server = bothSystems();
      server.overrides['POST portal/launch'] = (_) => FakeResponse.error(403, 'PERMISSION_DENIED');
      final app = TestAdmin(server);
      await app.pump(tester);
      await htmlSignIn(tester);
      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'select_entity',
        'entity': 'FLEET',
      });
      expect(find.byType(ChooseSystemScreen), findsOneWidget);
      expect(find.byType(AdminShell), findsNothing);
    });

    testWidgets('a server that cannot answer the systems question still shows Select an entity for Abra Travels', (tester) async {
      final server = seeded(Persona.superAdmin);
      server.overrides['GET portal/systems'] = (_) => FakeResponse.error(500, 'INTERNAL');
      final app = TestAdmin(server);
      await app.pump(tester);
      await htmlSignIn(tester);
      expect(find.byType(ChooseSystemScreen), findsOneWidget);
      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'select_entity',
        'entity': 'ABRA_TRAVELS',
      });
      expect(find.byType(AdminShell), findsOneWidget);
    });

    testWidgets('the account menu offers Switch system only with two systems', (tester) async {
      final both = TestAdmin(bothSystems());
      await both.pump(tester);
      await htmlSignIn(tester);
      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'select_entity',
        'entity': 'ABRA_TRAVELS',
      });
      await tapOn(tester, find.byTooltip('Account'));
      expect(find.text('Switch system'), findsOneWidget);
      await tapOn(tester, find.text('Switch system'));
      expect(find.byType(ChooseSystemScreen), findsOneWidget);
    });

    testWidgets('no Switch system with one system', (tester) async {
      final app = TestAdmin(seeded(Persona.superAdmin));
      await app.pump(tester);
      await htmlSignIn(tester);
      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'select_entity',
        'entity': 'ABRA_TRAVELS',
      });
      await tapOn(tester, find.byTooltip('Account'));
      expect(find.text('Switch system'), findsNothing);
    });

    test('only the sign-out address of Corporate Travels counts as signed out', () {
      bool check(String address) => isSignedOutArrival(Uri.parse(address));
      expect(check('https://w.example.com/#/sign-in?signed-out=1'), isTrue);
      expect(check('https://w.example.com/#/sign-in'), isFalse);
      expect(check('https://w.example.com/#/dashboard?signed-out=1'), isFalse);
      expect(check('https://w.example.com/?signed-out=1'), isFalse);
      expect(check('https://w.example.com/'), isFalse);
    });

    testWidgets('signing out of Corporate Travels ends the stored Abra Travels session too', (tester) async {
      final app = TestAdmin.signedIn(bothSystems());
      await app.pump(
        tester,
        passWelcome: false,
        overrides: [signedOutArrivalProvider.overrideWithValue(true)],
      );
      expect(app.requestsTo('auth/logout'), hasLength(1));
      expect(find.byType(AdminShell), findsNothing);
      expect(find.byType(ChooseSystemScreen), findsNothing);
      expect(
        containerOf(tester).read(adminRouterProvider).routerDelegate.currentConfiguration.uri.toString(),
        // The Nexa.AI home page, not the sign-in box.
        AdminRoutes.welcome,
      );
      // Signing in again works as usual.
      await htmlSignIn(tester);
      expect(find.byType(ChooseSystemScreen), findsOneWidget);
    });

    testWidgets('a reload (stored session) does not ask again', (tester) async {
      final app = TestAdmin.signedIn(bothSystems());
      await app.pump(tester);
      expect(find.byType(ChooseSystemScreen), findsNothing);
      expect(find.byType(AdminShell), findsOneWidget);
    });

    testWidgets('Fleet-only admin: shows Select an entity first, exchanges ticket on click, and cancels on sign-out', (tester) async {
      final server = seeded(Persona.superAdmin);
      server.overrides['POST auth/portal/fleet-only'] = (request) {
        final body = request.body! as Map;
        return body['password'] == 'fleet-pass'
            ? FakeResponse.ok(<String, Object?>{
                'ticket': 'ticket-fleet-12345678901234567890',
                'email': 'only@fleet.com',
                'expiresInSeconds': 900,
              })
            : FakeResponse.error(401, 'INVALID_CREDENTIALS');
      };
      server.overrides['POST auth/portal/fleet-launch'] = (_) => FakeResponse.ok(<String, Object?>{
        'url': 'https://fleet.example.com/#/sso?token=abcdefghijklmnopqrstuvwxyz',
      });
      server.overrides['POST auth/portal/fleet-cancel'] = (_) =>
          FakeResponse.ok(<String, Object?>{'cancelled': true});

      final opened = <Uri>[];
      final app = TestAdmin(server);
      await app.pump(
        tester,
        overrides: [
          portalUrlOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
      );
      await htmlSignIn(tester, email: 'only@fleet.com', password: 'fleet-pass');
      expect(find.byType(ChooseSystemScreen), findsOneWidget);
      expect(find.byType(AdminShell), findsNothing);
      expect(opened, isEmpty);

      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'select_entity',
        'entity': 'FLEET',
      }, settle: false);
      expect(app.requestsTo('auth/portal/fleet-launch'), hasLength(1));
      expect(opened.single.host, 'fleet.example.com');
      expect(opened.single.fragment, startsWith('/sso?token='));
    });

    testWidgets('Fleet-only sign-out cancels ticket and returns to sign-in', (tester) async {
      final server = seeded(Persona.superAdmin);
      server.overrides['POST auth/portal/fleet-only'] = (_) =>
          FakeResponse.ok(<String, Object?>{
            'ticket': 'ticket-fleet-12345678901234567890',
            'email': 'only@fleet.com',
            'expiresInSeconds': 900,
          });
      server.overrides['POST auth/portal/fleet-cancel'] = (_) =>
          FakeResponse.ok(<String, Object?>{'cancelled': true});

      final app = TestAdmin(server);
      await app.pump(tester);
      await htmlSignIn(tester, email: 'only@fleet.com', password: 'fleet-pass');
      expect(find.byType(ChooseSystemScreen), findsOneWidget);

      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'sign_out',
      });
      expect(app.requestsTo('auth/portal/fleet-cancel'), hasLength(1));
      expect(containerOf(tester).read(fleetOnlyTicketProvider), isNull);
      expect(find.byType(ChooseSystemScreen), findsNothing);
    });

    testWidgets('a wrong password everywhere shows the normal error', (tester) async {
      final server = seeded(Persona.superAdmin);
      server.overrides['POST auth/portal/fleet-only'] = (_) =>
          FakeResponse.error(401, 'INVALID_CREDENTIALS');
      final app = TestAdmin(server);
      await app.pump(tester);
      await htmlSignIn(tester, password: 'wrong');
      expect(find.byType(AdminShell), findsNothing);
      expect(
        containerOf(tester).read(signInControllerProvider).messageKey,
        AdminStrings.signInErrorCredentials,
      );
      expect(containerOf(tester).read(portalChoicePendingProvider), isFalse);
    });

    testWidgets('Corporate Travels switched off is not called a wrong password', (tester) async {
      final server = seeded(Persona.superAdmin);
      server.overrides['POST auth/portal/fleet-only'] = (_) =>
          FakeResponse.error(503, 'SERVICE_UNAVAILABLE');
      final app = TestAdmin(server);
      await app.pump(tester);
      await htmlSignIn(tester, email: 'only@fleet.com', password: 'fleet-pass');
      expect(
        containerOf(tester).read(signInControllerProvider).messageKey,
        AdminStrings.signInErrorFleetOffline,
      );
      expect(app.requestsTo('auth/portal/fleet-only'), hasLength(1));
      expect(find.byType(ChooseSystemScreen), findsNothing);
      expect(containerOf(tester).read(portalChoicePendingProvider), isFalse);
    });

    testWidgets('the Fleet-only check never runs for a correct Abra Travels password', (tester) async {
      final server = seeded(Persona.superAdmin);
      final app = TestAdmin(server);
      await app.pump(tester);
      await htmlSignIn(tester);
      expect(app.requestsTo('auth/portal/fleet-only'), isEmpty);
    });

    testWidgets('mfa_back from welcome returns to sign-in, not welcome, and valid login does not flash welcome', (tester) async {
      final server = seeded(Persona.superAdmin)..requireMfa = true;
      final app = TestAdmin(server);
      await app.pump(tester, passWelcome: false);

      // Simulate HTML welcome page opening sign-in directly and submitting.
      await htmlSend(tester, <String, dynamic>{'type': 'abra_welcome', 'action': 'ready'});
      await htmlSignIn(tester);
      expect(containerOf(tester).read(signInControllerProvider).needsSecondStep, isTrue);

      // mfa_back stays in sign-in flow (does not navigate back or reset to welcome).
      await htmlSend(tester, <String, dynamic>{'type': 'abra_welcome', 'action': 'mfa_back'});
      expect(containerOf(tester).read(signInControllerProvider).needsSecondStep, isFalse);
      expect(find.byType(ChooseSystemScreen), findsNothing);
    });

    testWidgets('Fleet-only launch failure clears ticket, says Please sign in again, and returns to sign-in', (tester) async {
      final server = seeded(Persona.superAdmin);
      server.overrides['POST auth/portal/fleet-only'] = (_) =>
          FakeResponse.ok(<String, Object?>{
            'ticket': 'ticket-fleet-12345678901234567890',
            'email': 'only@fleet.com',
            'expiresInSeconds': 900,
          });
      server.overrides['POST auth/portal/fleet-launch'] = (_) =>
          FakeResponse.error(401, 'UNAUTHENTICATED');

      final app = TestAdmin(server);
      await app.pump(tester);
      await htmlSignIn(tester, email: 'only@fleet.com', password: 'fleet-pass');
      expect(find.byType(ChooseSystemScreen), findsOneWidget);

      await htmlSend(tester, <String, dynamic>{
        'type': 'abra_welcome',
        'action': 'select_entity',
        'entity': 'FLEET',
      });
      expect(containerOf(tester).read(fleetOnlyTicketProvider), isNull);
      expect(find.byType(ChooseSystemScreen), findsNothing);
      final msg = containerOf(tester).read(signInControllerProvider).customMessage;
      expect(msg, 'Please sign in again.');
      expect(msg, isNot(contains('Abra Travels')));
    });
  });
}
