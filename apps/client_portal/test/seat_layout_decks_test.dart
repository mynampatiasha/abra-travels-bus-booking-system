import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'buses_client_test.dart' show bus, inDialog, openAddBus, openBuses, withBuses;
import 'support/test_portal.dart';

void main() {
  Future<TestPortal> openLayouts(WidgetTester tester) async {
    final backend = withBuses(<Map<String, Object?>>[
      <String, Object?>{...bus(), 'seatLayoutType': '2+1 Sleeper', 'seatCapacity': 30},
      <String, Object?>{...bus(), 'id': 'b-2', 'registrationNumber': 'KA02CD5678', 'seatCapacity': 40},
    ]);
    for (final id in <String>['b-1', 'b-2']) {
      backend.overrides['GET client/seat-layouts/$id'] = (_) => FakeResponse.ok(<String, Object?>{'id': '', 'busId': id, 'map': <Object?>[]});
      backend.overrides['PUT client/seat-layouts/$id'] = (_) => FakeResponse.ok(<String, Object?>{'id': 'l-1', 'busId': id, 'map': <Object?>[]});
    }
    final app = TestPortal.signedIn(backend);
    await app.pump(tester);
    await open(tester, PortalRoutes.seatLayouts);
    return app;
  }

  testWidgets('a sleeper bus starts with berths on two decks and both are saved', (tester) async {
    final app = await openLayouts(tester);
    expect(find.text('Upper deck'), findsOneWidget);
    await tester.ensureVisible(find.text('Save layout'));
    await tester.tap(find.text('Save layout'));
    await settle(tester);
    final sent = app.requestsTo('client/seat-layouts/b-1', 'PUT').single.body! as Map;
    expect(sent['decks'], 2);
    expect(sent['map'], List<String>.filled(5, 'BB_B'));
    expect(sent['upperDeckMap'], List<String>.filled(5, 'BB_B'));
  });

  testWidgets('Fill this deck paints all seats, and another bus asks before losing it', (tester) async {
    final app = await openLayouts(tester);
    await tester.tap(find.text('Fill this deck'));
    await settle(tester);
    await tester.tap(find.textContaining('KA01AB1234 ·').first);
    await settle(tester);
    await tester.tap(find.textContaining('KA02CD5678 ·').last);
    await settle(tester);
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Stay here'));
    await settle(tester);
    await tester.ensureVisible(find.text('Save layout'));
    await tester.tap(find.text('Save layout'));
    await settle(tester);
    final sent = app.requestsTo('client/seat-layouts/b-1', 'PUT').single.body! as Map;
    expect(sent['map'], List<String>.filled(5, 'SS_S'));
    expect(sent['upperDeckMap'], List<String>.filled(5, 'BB_B'));
  });

  testWidgets('Add bus: a problem is shown beside the Save button', (tester) async {
    await openBuses(tester, withBuses(<Map<String, Object?>>[bus()]));
    await openAddBus(tester);
    await tester.tap(find.text('Save bus'));
    await settle(tester);
    final problem = inDialog(find.text('Enter the registration number.'));
    expect(problem, findsOneWidget);
    expect(find.ancestor(of: problem, matching: find.byType(SingleChildScrollView)), findsNothing);
  });
}
