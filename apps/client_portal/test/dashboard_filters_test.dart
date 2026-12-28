// A dashboard card opens its page with the dashboard's own filters, so the page shows the records
// the card counted.
import 'package:client_portal/core/widgets/portal_kpi_card.dart';
import 'package:client_portal/features/dashboard/dashboard_data.dart';
import 'package:client_portal/features/dashboard/portal_dashboard_scope.dart';
import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'support/dashboard_fixtures.dart';
import 'support/test_portal.dart';

const _owner = Persona(
  name: 'Asha Owner',
  userType: 'OPERATOR_STAFF',
  roleKey: 'OPERATOR_ADMIN',
  operatorId: operatorAId,
  permissions: <String>{
    'bookings.read',
    'fares.read',
    'documents.view',
    'buses.read',
    'trips.read',
    'settlements.read',
    'ratings.read',
  },
);

FakeBackend _backend() => FakeBackend(_owner)
  ..overrides['GET client/dashboard'] = ((_) =>
      FakeResponse.ok(<String, Object?>{'cards': <Object?>[], 'attention': <Object?>[]}))
  ..overrides['GET client/dashboard/rows'] = ((_) => FakeResponse.ok(briefRows()))
  ..overrides['GET client/bookings'] = ((_) => FakeResponse.ok(
    <Object?>[],
    meta: <String, Object?>{'page': 1, 'pageSize': 20, 'total': 0},
  ));

Map<String, dynamic> _asked(TestPortal app, String path) =>
    app.requestsTo(path, 'GET').last.options.queryParameters;

void main() {
  final rows = DashboardRows.fromJson(briefRows());
  final view = DashboardView(
    rows,
    const DashboardFilters(routeId: routeHydBlr, busId: busKa, seatType: 'AC Seater'),
  );

  test('the filters in an address come back the same, without the ones the card does not use', () {
    for (final card in <String>['bookings', 'fare', 'occupancy', 'upcoming', 'buses', 'live', 'captains', 'rating']) {
      final scope = PortalDashboardScope.ofView(card, view);
      expect(PortalDashboardScope.of(Uri.parse(scope.link('/x'))), scope, reason: card);
    }
    expect(PortalDashboardScope.ofView('bookings', view).listFilters, <String, String>{
      'dashboardCard': 'bookings',
      'from': '2026-11-19',
      'to': '2026-12-18',
      'routeId': routeHydBlr,
      'busId': busKa,
      'seatType': 'AC Seater',
    });
    expect(PortalDashboardScope.ofView('occupancy', view).seatType, '');
    expect(PortalDashboardScope.ofView('live', view).listFilters, <String, String>{
      'dashboardCard': 'live',
      'busId': busKa,
    });
    expect(PortalDashboardScope.of(Uri.parse('/bookings')), isNull);
  });

  testWidgets('Bookings: the list and the numbers on top ask for the days of the card', (tester) async {
    final app = TestPortal.signedIn(_backend());
    await app.pump(tester, size: const Size(1600, 1400));
    await open(tester, PortalRoutes.dashboard);
    await tester.tap(find.byKey(const ValueKey('card-bookings')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('sheet-open-full')));
    await settle(tester);
    expect(locationOf(tester), PortalRoutes.bookings);
    for (final path in <String>['client/bookings', 'client/bookings/summary']) {
      final asked = _asked(app, path);
      expect(asked['dashboardCard'], 'bookings', reason: path);
      expect(asked['from'], '2026-11-19', reason: path);
      expect(asked['to'], '2026-12-18', reason: path);
    }
    expect(find.text('No bookings match these filters.'), findsOneWidget);
  });

  testWidgets('Earnings: Your fare of the card, over the settlements', (tester) async {
    final app = TestPortal.signedIn(_backend());
    await app.pump(tester, size: const Size(1600, 1800));
    await open(tester, PortalDashboardScope.ofView('fare', view).link(PortalRoutes.earnings));
    final panel = find.byKey(const Key('dashboard-fare'));
    expect(panel, findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const Key('dashboard-fare-total')), matching: find.text(inr(view.yourFarePaise))),
      findsOneWidget,
    );
    // AC Seater only: one of the two bookings
    expect(find.descendant(of: panel, matching: find.text('PNR-1003A')), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.text('PNR-1001A')), findsNothing);
  });

  testWidgets('Trips: Occupancy lists the trips it was worked out from', (tester) async {
    final app = TestPortal.signedIn(_backend());
    await app.pump(tester, size: const Size(1600, 1400));
    await open(tester, PortalDashboardScope.ofView('occupancy', view).link(PortalRoutes.trips));
    final asked = _asked(app, 'client/trips');
    expect(asked['dashboardCard'], 'occupancy');
    expect(asked['from'], '2026-11-19');
    expect(asked['to'], '2026-12-18');
    expect(asked['routeId'], routeHydBlr);
    expect(asked['busId'], busKa);
    expect(asked.containsKey('when'), isFalse);
  });

  testWidgets('Trips: the four boxes count the card\'s trips, not the whole fleet', (tester) async {
    Object? trip(String id, String status, Duration fromNow, {String? driver}) => <String, Object?>{
      'id': id,
      'code': id,
      'status': status,
      'driver': driver,
      'departureAt': DateTime.now().toUtc().add(fromNow).toIso8601String(),
      'totalSeats': 36,
    };
    var trips = <Object?>[
      trip('T-1', 'SCHEDULED', const Duration(days: 1), driver: 'Captain'),
      trip('T-2', 'SCHEDULED', const Duration(days: 2)),
      trip('T-3', 'IN_TRANSIT', const Duration(hours: -1), driver: 'Captain'),
    ];
    final backend = _backend()
      ..overrides['GET client/trips'] = ((_) => FakeResponse.ok(<String, Object?>{
        'items': trips,
        'total': trips.length,
        'kpis': <String, Object?>{'onSale': 77, 'drafts': 66, 'running': 55, 'noDriver': 44},
      }));
    final app = TestPortal.signedIn(backend);
    await app.pump(tester, size: const Size(1600, 1400));
    final address = PortalDashboardScope.ofView('upcoming', view).link(PortalRoutes.trips);
    await open(tester, address);
    List<String> boxes() => tester.widgetList<PortalKpiCard>(find.byType(PortalKpiCard)).map((c) => c.value).toList();
    expect(boxes(), <String>['2', '0', '1', '1']);

    await open(tester, PortalRoutes.trips);
    expect(boxes(), <String>['77', '66', '55', '44']);

    trips = <Object?>[];
    await open(tester, address);
    expect(find.text('No trips match these filters'), findsOneWidget);
    expect(find.text('No trips yet'), findsNothing);
  });

  testWidgets('from the menu a page keeps its own filters', (tester) async {
    final app = TestPortal.signedIn(_backend());
    await app.pump(tester, size: const Size(1600, 1400));
    await open(tester, PortalDashboardScope.ofView('occupancy', view).link(PortalRoutes.trips));
    await open(tester, PortalRoutes.trips);
    final asked = _asked(app, 'client/trips');
    expect(asked.containsKey('dashboardCard'), isFalse);
    expect(asked['when'], 'up');
  });
}
