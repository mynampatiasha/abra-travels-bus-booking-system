import 'package:admin_app/features/portal/portal_choice.dart';
import 'package:admin_app/routing/admin_route_guard.dart';
import 'package:admin_app/routing/admin_routes.dart';
import 'package:admin_app/app/providers.dart';
import 'package:admin_app/shell/admin_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_ui/shared_ui.dart';

import 'admin_app_test.dart' show seeded, signIn, tapOn;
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

/// The page keeps its spinner until the browser leaves it, so it never settles.
Future<void> pumpBriefly(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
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
  });

  group('one admin sign-in', () {
    testWidgets('only Abra Travels: goes straight in, no choice shown', (tester) async {
      final server = seeded(Persona.superAdmin);
      final app = TestAdmin(server);
      await app.pump(tester);
      await signIn(tester);
      expect(find.byType(AdminShell), findsOneWidget);
      expect(find.text('Where do you want to go?'), findsNothing);
      expect(locationOf(tester), isNot(AdminRoutes.chooseSystem));
    });

    testWidgets('both systems: the choice is shown, Abra Travels opens the app', (tester) async {
      final app = TestAdmin(bothSystems());
      await app.pump(tester);
      await signIn(tester);
      expect(find.text('Where do you want to go?'), findsOneWidget);
      expect(find.byKey(const Key('choose-abra-travels')), findsOneWidget);
      expect(find.byKey(const Key('choose-fleet')), findsOneWidget);
      expect(find.byType(AdminShell), findsNothing);

      await tapOn(tester, find.byKey(const Key('choose-abra-travels')));
      expect(find.byType(AdminShell), findsOneWidget);
      expect(containerOf(tester).read(portalChoicePendingProvider), isFalse);
    });

    testWidgets('the Control Room greeting waits for the choice and shows after Abra Travels', (tester) async {
      final app = TestAdmin(bothSystems());
      await app.pump(tester);
      await signIn(tester);
      expect(find.text('Where do you want to go?'), findsOneWidget);
      expect(find.text('Open dashboard'), findsNothing);

      await tester.tap(find.byKey(const Key('choose-abra-travels')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Open dashboard'), findsOneWidget);
    });

    testWidgets('choosing Corporate travels asks for a pass and opens that address', (tester) async {
      final server = bothSystems();
      server.overrides['POST portal/launch'] = (request) {
        expect((request.body! as Map)['system'], 'FLEET');
        return FakeResponse.ok(<String, Object?>{
          'url': 'https://fleet.example.com/#/sso?token=abcdefghijklmnopqrstuvwxyz',
        });
      };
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
      await signIn(tester);
      await tester.tap(find.byKey(const Key('choose-fleet')));
      await pumpBriefly(tester);
      expect(opened.single.host, 'fleet.example.com');
      expect(opened.single.fragment, startsWith('/sso?token='));
    });

    testWidgets('a refused launch shows a message and stays on the choice', (tester) async {
      final server = bothSystems();
      server.overrides['POST portal/launch'] = (_) => FakeResponse.error(403, 'PERMISSION_DENIED');
      final app = TestAdmin(server);
      await app.pump(tester);
      await signIn(tester);
      await tapOn(tester, find.byKey(const Key('choose-fleet')));
      expect(find.byKey(const Key('choose-fleet-failed')), findsOneWidget);
      expect(find.byKey(const Key('choose-abra-travels')), findsOneWidget);
    });

    testWidgets('a server that cannot answer the systems question means Abra Travels only', (tester) async {
      final server = seeded(Persona.superAdmin);
      server.overrides['GET portal/systems'] = (_) => FakeResponse.error(500, 'INTERNAL');
      final app = TestAdmin(server);
      await app.pump(tester);
      await signIn(tester);
      expect(find.byType(AdminShell), findsOneWidget);
    });

    testWidgets('the account menu offers Switch system only with two systems', (tester) async {
      final both = TestAdmin(bothSystems());
      await both.pump(tester);
      await signIn(tester);
      await tapOn(tester, find.byKey(const Key('choose-abra-travels')));
      await tapOn(tester, find.byTooltip('Account'));
      expect(find.text('Switch system'), findsOneWidget);
      await tapOn(tester, find.text('Switch system'));
      expect(find.text('Where do you want to go?'), findsOneWidget);
    });

    testWidgets('no Switch system with one system', (tester) async {
      final app = TestAdmin(seeded(Persona.superAdmin));
      await app.pump(tester);
      await signIn(tester);
      await tapOn(tester, find.byTooltip('Account'));
      expect(find.text('Switch system'), findsNothing);
    });

    testWidgets('a reload (stored session) does not ask again', (tester) async {
      final app = TestAdmin.signedIn(bothSystems());
      await app.pump(tester);
      expect(find.text('Where do you want to go?'), findsNothing);
      expect(find.byType(AdminShell), findsOneWidget);
    });

    testWidgets('Fleet-only admin: wrong Abra password, Fleet accepts, Fleet opens', (tester) async {
      final server = seeded(Persona.superAdmin);
      server.overrides['POST auth/portal/fleet-only'] = (request) {
        final body = request.body! as Map;
        expect(request.header('Authorization'), isNull);
        return body['password'] == 'fleet-pass'
            ? FakeResponse.ok(<String, Object?>{
                'url': 'https://fleet.example.com/#/sso?token=abcdefghijklmnopqrstuvwxyz',
              })
            : FakeResponse.error(401, 'INVALID_CREDENTIALS');
      };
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
      await tester.enterText(find.widgetWithText(TextField, 'Email'), 'only@fleet.com');
      await tester.enterText(find.widgetWithText(TextField, 'Password'), 'fleet-pass');
      await tester.tap(find.widgetWithText(AbraButton, 'Sign in'));
      await pumpBriefly(tester);
      expect(opened.single.host, 'fleet.example.com');
      expect(find.byType(AdminShell), findsNothing);
    });

    testWidgets('a wrong password everywhere shows the normal error', (tester) async {
      final server = seeded(Persona.superAdmin);
      server.overrides['POST auth/portal/fleet-only'] = (_) =>
          FakeResponse.error(401, 'INVALID_CREDENTIALS');
      final app = TestAdmin(server);
      await app.pump(tester);
      await signIn(tester, password: 'wrong');
      expect(find.byType(AdminShell), findsNothing);
      expect(find.textContaining('incorrect'), findsWidgets);
      expect(containerOf(tester).read(portalChoicePendingProvider), isFalse);
    });

    testWidgets('the Fleet-only check never runs for a correct Abra Travels password', (tester) async {
      final server = seeded(Persona.superAdmin);
      final app = TestAdmin(server);
      await app.pump(tester);
      await signIn(tester);
      expect(app.requestsTo('auth/portal/fleet-only'), isEmpty);
    });
  });
}
