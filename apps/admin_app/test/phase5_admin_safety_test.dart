import 'dart:typed_data';

import 'package:admin_app/features/safety/admin_incidents_page.dart';
import 'package:admin_app/features/safety/admin_sos_page.dart';
import 'package:admin_app/features/sales/admin_refunds_page.dart';
import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'support/test_admin.dart';

void main() {
  testWidgets('Super Admin sees SOS alert and can acknowledge it', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    backend.overrides['GET admin/sos'] = (req) => FakeResponse.ok(<String, dynamic>{
      'alerts': [
        {
          'id': 'alert-1',
          'customerName': 'Meera Rao',
          'phone': '9876543210',
          'tripId': 'TRIP-HYD-01',
          'busRegistration': 'AP 09 TA 1234',
          'driverName': 'Suresh',
          'operatorName': 'Alpha Lines',
          'status': 'NEW',
          'note': 'Medical emergency',
          'reportedAt': '2026-11-05T08:00:00.000Z',
        }
      ],
    });
    backend.overrides['POST admin/sos/alert-1/acknowledge'] = (req) => FakeResponse.ok(<String, dynamic>{
      'success': true,
      'status': 'ACKNOWLEDGED',
    });

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.sos);

    expect(find.byType(AdminSosPage), findsOneWidget);
    expect(find.text('Meera Rao'), findsWidgets);
    expect(find.text('Acknowledge'), findsOneWidget);

    await tester.tap(find.text('Acknowledge'));
    await settle(tester);

    expect(app.requestsTo('admin/sos/alert-1/acknowledge', 'POST').length, 1);
  });

  testWidgets('The SOS alert shows what the operator answered', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    Map<String, dynamic> alert(Map<String, dynamic> more) => {
      'id': 'alert-9',
      'alertNumber': 'SOS-2026-9',
      'raisedByName': 'Asha',
      'raisedBy': 'DRIVER',
      'status': 'ESCALATED',
      'createdAt': '2026-12-24T11:01:00.000Z',
      ...more,
    };
    var current = alert({});
    backend.overrides['GET admin/sos'] = (req) => FakeResponse.ok(<String, dynamic>{'alerts': [current]});

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.sos);
    expect(find.text('The operator has not said they are handling it yet.'), findsOneWidget);

    current = alert({
      'operatorHandling': {'byName': 'Tester', 'at': '2026-12-24T11:05:00.000Z'},
      'operatorUpdates': [
        {'note': 'All safe', 'authorName': 'Tester', 'createdAt': '2026-12-24T11:06:00.000Z'},
      ],
    });
    // The page's own 30-second refresh
    await tester.pump(const Duration(seconds: 31));
    await settle(tester);
    expect(find.text('Operator is handling it: Tester'), findsOneWidget);
    expect(find.text('Tester: All safe'), findsOneWidget);
    expect(find.text('The operator has not said they are handling it yet.'), findsNothing);
  });

  testWidgets('View-only Support user cannot see SOS action buttons', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.support);
    backend.overrides['GET admin/sos'] = (req) => FakeResponse.ok(<String, dynamic>{
      'alerts': [
        {
          'id': 'alert-2',
          'customerName': 'Kiran Varma',
          'phone': '9876543211',
          'tripId': 'TRIP-BLR-02',
          'busRegistration': 'KA 01 MG 5678',
          'driverName': 'Ramesh',
          'operatorName': 'Beta Travels',
          'status': 'NEW',
          'note': 'Engine smoke',
          'reportedAt': '2026-11-05T09:00:00.000Z',
        }
      ],
    });

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.sos);

    expect(find.byType(AdminSosPage), findsOneWidget);
    expect(find.text('Kiran Varma'), findsWidgets);
    // View-only support should NOT see manage actions
    expect(find.text('Acknowledge'), findsNothing);
    expect(find.text('Escalate'), findsNothing);
    expect(find.text('Resolve'), findsNothing);
    expect(find.text('False alarm'), findsNothing);
  });

  testWidgets('Live Tracking page displays fleet telemetry', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    backend.overrides['GET admin/tracking/trips'] = (req) => FakeResponse.ok(<String, dynamic>{
      'trips': [
        {
          'tripId': 'TRIP-101',
          'busRegistration': 'TS 08 UB 9999',
          'route': 'Hyderabad to Vijayawada',
          'operator': 'Delta Tours',
          'driverName': 'Praveen',
          'speed': 72,
          'progress': 55,
          'state': 'LIVE',
          'checkedIn': 24,
          'totalPax': 32,
        }
      ],
    });

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.tracking);

    expect(find.text('Live tracking'), findsWidgets);
    expect(find.text('TS 08 UB 9999'), findsWidgets);
    expect(find.text('72 km/h'), findsWidgets);
    expect(find.text('Replay route'), findsOneWidget);
  });

  testWidgets('Incidents page lists incidents from API and shows Log Incident button for Admin', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    backend.overrides['GET admin/incidents'] = (req) => FakeResponse.ok(<String, dynamic>{
      'incidents': [
        {
          'id': 'inc-1',
          'title': 'Minor luggage theft',
          'severity': 'MEDIUM',
          'status': 'OPEN',
          'operatorName': 'Express Line',
          'tripId': 'TRIP-55',
          'createdAt': '2026-11-05T10:00:00.000Z',
          'reportedBy': 'Passenger Asha',
        }
      ],
      'shares': <Map<String, dynamic>>[],
    });

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.incidents);

    // The page title is in the top bar; the page has no second heading.
    expect(find.byType(AdminIncidentsPage), findsOneWidget);
    expect(find.text('Minor luggage theft'), findsWidgets);
    expect(find.text('Log incident'), findsOneWidget);
  });

  testWidgets('Log incident sends who it is about and no made-up phone', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    backend.overrides['GET admin/incidents'] = (req) => FakeResponse.ok(<String, dynamic>{
      'incidents': <Map<String, dynamic>>[],
    });
    Object? sent;
    backend.overrides['POST admin/incidents'] = (req) {
      sent = req.body;
      return FakeResponse.ok(<String, dynamic>{});
    };

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.incidents);
    await tester.tap(find.text('Log incident'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('incident-title')), 'Rude behaviour');
    await tester.ensureVisible(find.byKey(const Key('incident-about')));
    await tester.tap(find.byKey(const Key('incident-about')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Co-passenger').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('incident-log')));
    await tester.pumpAndSettle();

    final body = sent! as Map;
    expect(body['about'], 'CO_PASSENGER');
    expect(body.containsKey('reporterPhone'), isFalse);
  });

  testWidgets('Incident list and details show who it is about; old records show a dash', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    backend.overrides['GET admin/incidents'] = (req) => FakeResponse.ok(<String, dynamic>{
      'incidents': [
        {'id': 'inc-1', 'title': 'New record', 'about': 'CONDUCTOR', 'category': 'OTHER'},
        {'id': 'inc-2', 'title': 'Old record', 'category': 'OTHER'},
      ],
    });

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.incidents);

    expect(find.text('Conductor'), findsOneWidget);
    expect(find.text('Driver'), findsNothing);
    await tester.tap(find.text('New record'));
    await tester.pumpAndSettle();
    expect(find.text('Conductor'), findsNWidgets(2));
  });

  testWidgets('Revoke link calls the server address and the link then shows as revoked', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    var revoked = false;
    backend.overrides['GET admin/incidents'] = (req) => FakeResponse.ok(<String, dynamic>{
      'incidents': <Map<String, dynamic>>[],
    });
    // The fields the server really sends: no "status".
    backend.overrides['GET admin/trip-shares'] = (req) => FakeResponse.ok(<String, dynamic>{
      'shares': [
        {'_id': 's1', 'isRevoked': revoked, 'expiresAt': '2099-01-01T00:00:00.000Z'},
        {'_id': 's2', 'isRevoked': false, 'expiresAt': '2020-01-01T00:00:00.000Z'},
      ],
    });
    backend.overrides['DELETE admin/trip-shares/s1'] = (req) {
      revoked = true;
      return FakeResponse.ok(<String, dynamic>{'success': true});
    };

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.incidents);
    await tester.tap(find.textContaining('Trip sharing audit'));
    await tester.pumpAndSettle();

    // Only the link that is still open can be revoked.
    expect(find.text('Revoke link'), findsOneWidget);
    expect(find.text('Expired'), findsOneWidget);
    await tester.ensureVisible(find.text('Revoke link'));
    await tester.tap(find.text('Revoke link'));
    await tester.pumpAndSettle();

    expect(revoked, isTrue);
    expect(find.text('Revoked'), findsOneWidget);
    expect(find.text('Revoke link'), findsNothing);
  });

  testWidgets('Safety settings page loads settings and saves changes', (WidgetTester tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    backend.overrides['GET admin/safety/settings'] = (req) => FakeResponse.ok(<String, dynamic>{
      'acknowledgeWithinMinutes': 3,
      'escalateAfterMinutes': 7,
      'policeNumber': '112',
      'smsAlertsEnabled': true,
      'whatsappAlertsEnabled': true,
      'notifyOperatorOnSos': true,
      'team': <Map<String, dynamic>>[],
    });
    backend.overrides['PUT admin/safety/settings'] = (req) => FakeResponse.ok(<String, dynamic>{
      'success': true,
    });

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.safetySettings);

    expect(find.text('Safety settings'), findsWidgets);
    expect(find.text('Save'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await settle(tester);

    expect(app.requestsTo('admin/safety/settings', 'PUT').length, 1);
  });

  testWidgets('Resolving an SOS alert sends the attached proof file', (WidgetTester tester) async {
    final original = pickRefundProof;
    pickRefundProof = () async => ('call-log.png', Uint8List.fromList(<int>[1, 2, 3]));
    addTearDown(() => pickRefundProof = original);

    final backend = FakeBackend(Persona.superAdmin);
    backend.overrides['GET admin/sos'] = (req) => FakeResponse.ok(<String, dynamic>{
      'alerts': [
        {'id': 'alert-3', 'customerName': 'Meera Rao', 'status': 'ACKNOWLEDGED'},
      ],
    });
    backend.overrides['POST files/proofs'] = (req) => FakeResponse.ok(<String, dynamic>{'id': 'proof-1'});
    backend.overrides['POST admin/sos/alert-3/resolve'] = (req) => FakeResponse.ok(<String, dynamic>{'success': true});

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.sos);

    await tester.ensureVisible(find.text('Resolve'));
    await tester.tap(find.text('Resolve'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'CALL-1');
    await tester.enterText(find.widgetWithText(TextField, 'How was it resolved?'), 'Passenger is safe');
    await tester.tap(find.text('Add proof'));
    await settle(tester);
    expect(find.text('call-log.png'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await settle(tester);

    expect(app.requestsTo('admin/sos/alert-3/resolve', 'POST').single.body, {
      'reason': 'Passenger is safe (Reference: CALL-1)',
      'proofFileIds': ['proof-1'],
    });
  });

}
