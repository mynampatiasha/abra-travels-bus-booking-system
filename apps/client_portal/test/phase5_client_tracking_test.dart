import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'support/test_portal.dart';

void main() {
  testWidgets('ClientLiveTrackingScreen displays section title and running fleet', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.owner);
    backend.overrides['GET client/live'] = (req) => FakeResponse.ok(<String, dynamic>{
      'buses': [
        {
          'busRegistration': 'AP 09 TA 1234',
          'route': {'from': 'Hyderabad', 'to': 'Bangalore'},
          'driverName': 'Ramesh Kumar',
          'speed': 65,
          'state': 'LIVE',
          'progress': 40,
        }
      ],
      'sos': [
        {
          'customer': 'Ananya',
          'trip': 'HYD-BLR-01',
          'route': 'Hyderabad to Bangalore',
          'note': 'Medical emergency',
          'status': 'NEW',
          'at': '2026-11-05T08:00:00.000Z',
        }
      ],
    });

    final app = TestPortal.signedIn(backend);
    await app.pump(tester);
    await open(tester, PortalRoutes.liveTracking);

    expect(find.text('Live buses and safety'), findsOneWidget);
    expect(find.text('Where your running buses are, and any SOS from passengers.'), findsOneWidget);
    expect(find.textContaining('AP 09 TA 1234'), findsWidgets);
    expect(find.textContaining('Medical emergency'), findsWidgets);
  });

  testWidgets('ClientLiveTrackingScreen displays empty state when no buses running', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.owner);
    backend.overrides['GET client/live'] = (req) => FakeResponse.ok(<String, dynamic>{
      'buses': <Map<String, dynamic>>[],
      'sos': <Map<String, dynamic>>[],
    });

    final app = TestPortal.signedIn(backend);
    await app.pump(tester);
    await open(tester, PortalRoutes.liveTracking);

    expect(find.text('Live buses and safety'), findsOneWidget);
    expect(find.text('No active live buses right now.'), findsOneWidget);
  });

  testWidgets('ClientLiveTrackingScreen displays active SOS banner with emergency notice', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.owner);
    backend.overrides['GET client/live'] = (req) => FakeResponse.ok(<String, dynamic>{
      'buses': [
        {
          'busRegistration': 'TS 09 AB 8888',
          'route': {'from': 'Hyderabad', 'to': 'Vijayawada'},
          'driverName': 'Driver Suresh',
          'speed': 70,
          'state': 'LIVE',
          'progress': 60,
        }
      ],
      'sos': [
        {
          'customer': 'Kavita Devi',
          'trip': 'HYD-VIJ-02',
          'route': 'Hyderabad to Vijayawada',
          'note': 'Vehicle breakdown on highway',
          'status': 'ESCALATED',
          'at': '2026-11-05T09:30:00.000Z',
        }
      ],
    });

    final app = TestPortal.signedIn(backend);
    await app.pump(tester);
    await open(tester, PortalRoutes.liveTracking);

    expect(find.textContaining('SOS from'), findsWidgets);
    expect(find.textContaining('Kavita Devi'), findsWidgets);
    expect(find.textContaining('Vehicle breakdown on highway'), findsWidgets);
  });

  Map<String, dynamic> openSos([Map<String, dynamic> more = const {}]) => {
    'id': 'sos-1',
    'alertNumber': 'SOS-2026-1',
    'customer': 'Asha',
    'raisedBy': 'DRIVER',
    'trip': 'TS 01 AB 4321',
    'route': 'Hyderabad to Bengaluru',
    'note': 'Threat or fight',
    'status': 'ESCALATED',
    'at': '2026-12-24T11:01:00.000Z',
    ...more,
  };

  testWidgets('The operator says they handle an SOS and sends an update', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.owner);
    var alert = openSos();
    backend.overrides['GET client/live'] = (req) => FakeResponse.ok(<String, dynamic>{'buses': <dynamic>[]});
    backend.overrides['GET client/sos'] = (req) => FakeResponse.ok([alert]);
    backend.overrides['POST client/sos/sos-1/handling'] = (req) {
      alert = openSos({
        'operatorHandling': {'byName': 'Tester', 'at': '2026-12-24T11:05:00.000Z'},
      });
      return FakeResponse.ok(<String, dynamic>{'operatorUpdates': <dynamic>[]});
    };
    backend.overrides['POST client/sos/sos-1/updates'] = (req) {
      alert = {
        ...alert,
        'operatorUpdates': [
          {'note': 'All safe', 'authorName': 'Tester', 'createdAt': '2026-12-24T11:06:00.000Z'},
        ],
      };
      return FakeResponse.ok(<String, dynamic>{'operatorUpdates': <dynamic>[]});
    };

    final app = TestPortal.signedIn(backend);
    await app.pump(tester);
    await open(tester, PortalRoutes.liveTracking);

    await tester.tap(find.text('I am handling this'));
    await settle(tester);
    expect(app.requestsTo('client/sos/sos-1/handling', 'POST').length, 1);
    expect(find.textContaining('Handled by Tester'), findsOneWidget);
    expect(find.text('I am handling this'), findsNothing);

    await tester.tap(find.text('Add update'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, '  All safe ');
    await tester.pump();
    await tester.tap(find.text('Send update'));
    await settle(tester);
    expect(app.requestsTo('client/sos/sos-1/updates', 'POST').single.body, {'note': 'All safe'});
    expect(find.textContaining('Tester: All safe'), findsOneWidget);
    expect(find.text('Send update'), findsNothing);
  });

  testWidgets('A failed update keeps the text, and the police are only called after a yes', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.owner);
    backend.overrides['GET client/live'] = (req) => FakeResponse.ok(<String, dynamic>{'buses': <dynamic>[]});
    backend.overrides['GET client/sos'] = (req) => FakeResponse.ok([openSos()]);

    final app = TestPortal.signedIn(backend);
    await app.pump(tester);
    await open(tester, PortalRoutes.liveTracking);

    await tester.tap(find.text('Add update'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Bus stopped');
    await tester.pump();
    // The fake backend has no answer for this address
    await tester.tap(find.text('Send update'));
    await settle(tester);
    expect(find.text('Bus stopped'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);

    await tester.tap(find.text('Call police (112)'));
    await settle(tester);
    expect(find.text('Call the police (112)?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.text('Call the police (112)?'), findsNothing);
  });
}
