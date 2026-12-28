import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_permissions/shared_permissions.dart';

import 'support/test_portal.dart';

void main() {
  final reviewer = Persona(
    name: Persona.owner.name,
    userType: Persona.owner.userType,
    roleKey: Persona.owner.roleKey,
    operatorId: Persona.owner.operatorId,
    permissions: <String>{
      ...Persona.owner.permissions,
      PermissionKeys.driverReportsRead,
      PermissionKeys.driverReportsManage,
    },
  );

  FakeBackend makeBackend() {
    final backend = FakeBackend(reviewer);
    backend.overrides['GET client/driver-reports/stats'] = (_) =>
        FakeResponse.ok(<String, Object?>{
          'waitingReview': 1,
          'sentBack': 0,
          'tripsPastFailedCheck': 0,
          'missing': 0,
        });
    backend.overrides['GET client/driver-reports/missing'] = (_) =>
        FakeResponse.ok(<Object?>[]);
    backend.overrides['GET client/trip-checks'] = (_) =>
        FakeResponse.ok(<Object?>[]);
    backend.overrides['GET client/driver-reports'] = (_) => FakeResponse.ok(
      <String, Object?>{
        'items': <Object?>[
          <String, Object?>{
            'id': 'rep-1',
            'driver': 'Ramesh',
            'typeName': 'Trip Expense',
            'period': '2026-12-26',
            'status': 'SUBMITTED',
            'snapshot': <String, Object?>{},
            'answers': <String, Object?>{},
          },
        ],
        'total': 1,
      },
    );
    backend.overrides['GET client/driver-reports/rep-1'] = (_) =>
        FakeResponse.ok(<String, Object?>{
          'id': 'rep-1',
          'driver': 'Ramesh',
          'typeName': 'Trip Expense',
          'period': '2026-12-26',
          'status': 'SUBMITTED',
          'snapshot': <String, Object?>{},
          'answers': <String, Object?>{},
        });
    backend.overrides['POST client/driver-reports/rep-1/approve'] = (_) =>
        FakeResponse.ok(<String, Object?>{'id': 'rep-1', 'status': 'APPROVED'});
    backend.overrides['POST client/driver-reports/rep-1/return'] = (_) =>
        FakeResponse.ok(<String, Object?>{'id': 'rep-1', 'status': 'RETURNED'});
    return backend;
  }

  testWidgets('Approve asks for confirmation saying it cannot be undone', (
    tester,
  ) async {
    final backend = makeBackend();
    final app = TestPortal.signedIn(backend);
    await app.pump(tester, size: const Size(1280, 900));
    await open(tester, PortalRoutes.driverReports);
    await settle(tester);

    await tester.tap(find.byKey(const Key('report-rep-1')));
    await settle(tester);

    await tester.tap(find.byKey(const Key('approve')));
    await settle(tester);

    expect(find.textContaining('cannot be undone'), findsOneWidget);
    expect(app.requestsTo('client/driver-reports/rep-1/approve', 'POST'), isEmpty);

    await tester.tap(find.byKey(const Key('confirm-approve')));
    await settle(tester);
    expect(app.requestsTo('client/driver-reports/rep-1/approve', 'POST'), hasLength(1));
  });

  testWidgets('Send back with empty reason keeps dialog open and shows error', (
    tester,
  ) async {
    final backend = makeBackend();
    final app = TestPortal.signedIn(backend);
    await app.pump(tester, size: const Size(1280, 900));
    await open(tester, PortalRoutes.driverReports);
    await settle(tester);

    await tester.tap(find.byKey(const Key('report-rep-1')));
    await settle(tester);

    await tester.tap(find.byKey(const Key('send-back')));
    await settle(tester);

    // Tap Send back with empty reason -> dialog stays open with error message.
    await tester.tap(find.byKey(const Key('confirm-send-back')));
    await settle(tester);

    expect(find.byKey(const Key('send-back-reason')), findsOneWidget);
    expect(find.textContaining('Please enter a reason'), findsOneWidget);
    expect(app.requestsTo('client/driver-reports/rep-1/return', 'POST'), isEmpty);

    // Enter a reason and submit -> sends request.
    await tester.enterText(
      find.byKey(const Key('send-back-reason')),
      'Missing toll receipt',
    );
    await tester.tap(find.byKey(const Key('confirm-send-back')));
    await settle(tester);
    expect(app.requestsTo('client/driver-reports/rep-1/return', 'POST'), hasLength(1));
  });
}
