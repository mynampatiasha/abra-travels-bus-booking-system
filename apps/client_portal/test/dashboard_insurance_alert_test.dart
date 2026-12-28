import 'dart:ui';

import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'support/test_portal.dart';

void main() {
  testWidgets(
    'expired insurance shows expired date, upcoming shows days left, and bus with INSURANCE doc is not duplicated',
    (tester) async {
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));
      final in5Days = now.add(const Duration(days: 5));

      final backend = FakeBackend(Persona.owner);
      backend.overrides['GET onboarding/submissions'] = (_) =>
          FakeResponse.ok(<Object?>[
            <String, Object?>{
              'subjectType': 'OPERATOR',
              'companyName': 'Sunrise Travels',
              'status': 'APPROVED',
            },
          ]);
      backend.overrides['GET catalogue/buses'] = (_) => FakeResponse.ok(<Object?>[
        <String, Object?>{
          'id': 'bus-expired',
          'registrationNumber': 'TS09AB1111',
          'status': 'ACTIVE',
          'insuranceExpiry': yesterday.toIso8601String(),
        },
        <String, Object?>{
          'id': 'bus-soon',
          'registrationNumber': 'TS09AB2222',
          'status': 'ACTIVE',
          'insuranceExpiry': in5Days.toIso8601String(),
        },
        <String, Object?>{
          'id': 'bus-has-doc',
          'registrationNumber': 'TS09AB3333',
          'status': 'ACTIVE',
          'insuranceExpiry': yesterday.toIso8601String(),
        },
        <String, Object?>{
          'id': 'bus-expired-doc',
          'registrationNumber': 'TS09AB4444',
          'status': 'ACTIVE',
          'insuranceExpiry': yesterday.toIso8601String(),
        },
      ]);
      backend.overrides['GET client/dashboard'] = (_) => FakeResponse.ok(
        <String, Object?>{
          'cards': <Object?>[],
          'attention': <Object?>[
            <String, Object?>{
              'key': 'expiredPapers',
              'title': 'Expired bus documents',
              'count': 1,
              'goTo': '/buses',
            },
          ],
          'insuranceDocBusIds': <String>['bus-has-doc', 'bus-expired-doc'],
          'expiredInsuranceDocBusIds': <String>['bus-expired-doc'],
        },
      );

      final app = TestPortal.signedIn(backend);
      await app.pump(tester, size: const Size(1600, 2200));
      await open(tester, PortalRoutes.dashboard);
      await settle(tester);

      expect(
        find.textContaining('Bus TS09AB1111 insurance expired on'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Bus TS09AB2222 insurance expires in 5 days'),
        findsOneWidget,
      );
      // bus-has-doc has a valid INSURANCE doc, but its bus insuranceExpiry is expired -> never hidden!
      expect(
        find.textContaining('Bus TS09AB3333 insurance expired on'),
        findsOneWidget,
      );
      // bus-expired-doc already has an expired INSURANCE doc in expiredPapers -> not shown twice.
      expect(find.textContaining('TS09AB4444'), findsNothing);
    },
  );
}
