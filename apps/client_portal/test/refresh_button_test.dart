import 'dart:io';

import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ui/shared_ui.dart';

import 'support/test_portal.dart';

void main() {
  test('the refresh button reloads every provider of server data', () {
    final declaration = RegExp(
      r'^final\s+(?:[\w<>, ()?]+\s+)?([a-zA-Z]\w*)\s*=\s*'
      r'(?:FutureProvider|StreamProvider|AsyncNotifierProvider)',
      multiLine: true,
    );
    final refresh = File('lib/shell/portal_refresh_provider.dart')
        .readAsStringSync();
    final missing = <String>[
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final match in declaration.allMatches(file.readAsStringSync()))
            if (!refresh.contains('  ${match[1]},')) match[1]!,
    ];
    expect(missing, isEmpty);
  });

  refreshOnPages();
}

Future<void> pressRefresh(WidgetTester tester) async {
  await tester.tap(find.byType(AbraRefreshButton));
  await settle(tester);
}

void refreshOnPages() {
  testWidgets('every page has the button', (tester) async {
    final app = TestPortal.signedIn(FakeBackend(Persona.owner));
    await app.pump(tester);
    for (final page in <String>[
      PortalRoutes.company,
      PortalRoutes.fares,
      PortalRoutes.notifications,
    ]) {
      await open(tester, page);
      expect(find.byType(AbraRefreshButton), findsOneWidget, reason: page);
    }
  });

  testWidgets('asks the server again and keeps what was typed', (tester) async {
    final app = TestPortal.signedIn(FakeBackend(Persona.owner));
    await app.pump(tester);
    await open(tester, PortalRoutes.company);
    final city = find.widgetWithText(TextFormField, 'City');
    await tester.enterText(city, 'Typed but not saved');
    final before = app.requestsTo('client/company', 'GET').length;

    await pressRefresh(tester);

    expect(app.requestsTo('client/company', 'GET').length, greaterThan(before));
    expect(find.text('Typed but not saved'), findsOneWidget);
  });

  testWidgets('reloads a page that loads its data itself', (tester) async {
    final app = TestPortal.signedIn(FakeBackend(Persona.owner));
    await app.pump(tester);
    await open(tester, PortalRoutes.staffRoles);
    final before = app.requestsTo('client/users/matrix', 'GET').length;

    await pressRefresh(tester);

    expect(
      app.requestsTo('client/users/matrix', 'GET').length,
      greaterThan(before),
    );
  });
}
