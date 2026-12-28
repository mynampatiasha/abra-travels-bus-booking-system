import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_permissions/shared_permissions.dart';

import 'support/test_portal.dart';

void main() {
  final ratingsReader = Persona(
    name: Persona.owner.name,
    userType: Persona.owner.userType,
    roleKey: Persona.owner.roleKey,
    operatorId: Persona.owner.operatorId,
    permissions: <String>{
      ...Persona.owner.permissions,
      PermissionKeys.ratingsRead,
      PermissionKeys.ratingsManage,
    },
  );
  final nonRatingsReader = Persona(
    name: Persona.owner.name,
    userType: Persona.owner.userType,
    roleKey: Persona.owner.roleKey,
    operatorId: Persona.owner.operatorId,
    permissions: Persona.owner.permissions.difference(const <String>{
      PermissionKeys.ratingsRead,
      PermissionKeys.ratingsManage,
    }),
  );

  Map<String, Object?> ratingItem(
    String id, {
    int stars = 5,
    String status = 'NO_FOLLOW_UP_NEEDED',
  }) => <String, Object?>{
    'id': id,
    'bookingId': 'b-$id',
    'pnr': 'PNR$id',
    'operatorName': 'Sunrise',
    'routeName': 'Hyd -> Blr',
    'customerName': 'Customer $id',
    'customerPhone': '9999999999',
    'stars': stars,
    'tags': <String>[],
    'followUpStatus': status,
    'createdAt': '2026-12-20T10:00:00.000Z',
  };

  testWidgets('1-3 star pending alert shows only for ratingsRead users and opens filtered ratings', (
    tester,
  ) async {
    final hiddenBackend = FakeBackend(nonRatingsReader);
    hiddenBackend.overrides['GET client/dashboard'] = (_) => FakeResponse.ok(
      <String, Object?>{
        'cards': <Object?>[],
        'attention': <Object?>[
          <String, Object?>{
            'key': 'lowRatings',
            'title': '1-3 star ratings needing follow-up',
            'count': 2,
            'goTo': '/ratings?maxStars=3&followUpStatus=PENDING',
          },
          <String, Object?>{
            'key': 'refunds',
            'title': 'Refunds being processed by Abra',
            'count': 1,
            'goTo': '/bookings',
            'info': true,
          },
        ],
      },
    );
    final hiddenApp = TestPortal.signedIn(hiddenBackend);
    await hiddenApp.pump(tester, size: const Size(1600, 2200));
    await open(tester, PortalRoutes.dashboard);
    await settle(tester);

    expect(find.textContaining('1-3 star ratings needing follow-up'), findsNothing);
    expect(find.textContaining('Refunds being processed by Abra: 1'), findsOneWidget);

    final visibleBackend = FakeBackend(ratingsReader);
    visibleBackend.overrides['GET client/dashboard'] =
        hiddenBackend.overrides['GET client/dashboard']!;
    visibleBackend.overrides['GET client/ratings'] = (req) {
      return FakeResponse.ok(<String, Object?>{
        'summary': <String, Object?>{
          'average': 2.0,
          'total': 1,
          'breakdown': {'5': 0, '4': 0, '3': 0, '2': 1, '1': 0},
        },
        'items': <Object?>[ratingItem('r1', stars: 2, status: 'PENDING')],
        'total': 1,
      });
    };

    final visibleApp = TestPortal.signedIn(visibleBackend);
    await visibleApp.pump(tester, size: const Size(1600, 2200));
    await open(tester, PortalRoutes.dashboard);
    await settle(tester);

    await tester.tap(find.textContaining('1-3 star ratings needing follow-up: 2'));
    await settle(tester);

    final req = visibleApp.requestsTo('client/ratings', 'GET').last;
    expect(req.options.queryParameters['maxStars'], 3);
    expect(req.options.queryParameters['followUpStatus'], 'PENDING');
  });

  testWidgets('hides Mark complete for NO_FOLLOW_UP_NEEDED, supports follow-up filter and Load more', (
    tester,
  ) async {
    final backend = FakeBackend(ratingsReader);
    backend.overrides['GET client/ratings'] = (req) {
      final page = req.options.queryParameters['page'] ?? 1;
      if (page == 2) {
        return FakeResponse.ok(<String, Object?>{
          'summary': <String, Object?>{
            'average': 4.5,
            'total': 2,
            'breakdown': {'5': 1, '4': 1, '3': 0, '2': 0, '1': 0},
          },
          'items': <Object?>[
            ratingItem('r2', stars: 4, status: 'NO_FOLLOW_UP_NEEDED'),
          ],
          'total': 2,
        });
      }
      return FakeResponse.ok(<String, Object?>{
        'summary': <String, Object?>{
          'average': 4.5,
          'total': 2,
          'breakdown': {'5': 1, '4': 1, '3': 0, '2': 0, '1': 0},
        },
        'items': <Object?>[
          ratingItem('r1', stars: 5, status: 'NO_FOLLOW_UP_NEEDED'),
        ],
        'total': 2,
      });
    };

    final app = TestPortal.signedIn(backend);
    await app.pump(tester, size: const Size(1280, 900));
    await open(tester, PortalRoutes.ratings);
    await settle(tester);

    // NO_FOLLOW_UP_NEEDED label shown, Mark complete hidden.
    expect(find.text('No follow-up needed'), findsNWidgets(2)); // filter chip + item pill
    expect(find.byKey(const Key('rating-complete-r1')), findsNothing);

    // Load more appends page 2.
    await tester.tap(find.byKey(const Key('ratings-load-more')));
    await settle(tester);
    expect(find.byKey(const Key('rating-row-r2')), findsOneWidget);

    // Selecting follow-up filter sends followUpStatus query param.
    await tester.tap(find.byKey(const Key('ratings-followup-PENDING')));
    await settle(tester);
    final req = app.requestsTo('client/ratings', 'GET').last;
    expect(req.options.queryParameters['followUpStatus'], 'PENDING');
  });
}
