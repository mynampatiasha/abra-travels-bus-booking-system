// The partner dashboard on screen: filters on the page, 8 cards in 4 or 2 a row, card pop-ups that
// agree with the card, and the 6 charts with empty states.
import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'support/dashboard_fixtures.dart';
import 'support/test_portal.dart';

const _owner = Persona(
  name: 'Asha Owner',
  userType: 'OPERATOR_STAFF',
  roleKey: 'OPERATOR_ADMIN',
  operatorId: operatorAId,
  permissions: <String>{'bookings.read', 'fares.read', 'documents.view', 'buses.read', 'trips.read'},
);

FakeBackend backendWith(Map<String, Object?> Function(RecordedRequest r) rows) {
  final backend = FakeBackend(_owner);
  backend.overrides['GET client/dashboard'] = (_) =>
      FakeResponse.ok(<String, Object?>{'cards': <Object?>[], 'attention': <Object?>[]});
  backend.overrides['GET client/dashboard/rows'] = (r) => FakeResponse.ok(rows(r));
  return backend;
}

String cardValue(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey('card-value-$key'))).data!;

void main() {
  testWidgets('cards show the rows\' totals; a card opens its pop-up, which agrees and closes on Esc', (tester) async {
    final app = TestPortal.signedIn(backendWith((_) => briefRows()));
    await app.pump(tester, size: const Size(1600, 1400));
    await open(tester, PortalRoutes.dashboard);

    expect(app.requestsTo('client/dashboard/rows', 'GET').last.options.queryParameters['period'], '30d');
    expect(cardValue(tester, 'bookings'), '2');
    expect(cardValue(tester, 'fare'), '₹1,600');
    expect(cardValue(tester, 'occupancy'), '1.2%');
    expect(find.text('Bookings, last 30 days'), findsOneWidget);
    expect(find.textContaining('Seat type applies to bookings and fare only'), findsOneWidget);

    // 4 a row on a wide screen
    final ys = [for (final k in ['bookings', 'fare', 'occupancy', 'upcoming']) tester.getTopLeft(find.byKey(ValueKey('card-$k'))).dy];
    expect(ys.toSet().length, 1);
    expect(tester.getTopLeft(find.byKey(const ValueKey('card-buses'))).dy, greaterThan(ys.first));

    await tester.tap(find.byKey(const ValueKey('card-fare')));
    await settle(tester);
    expect(find.byKey(const ValueKey('sheet-total')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('sheet-total'))).data, '₹1,600');
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('sheet-filters'))).data,
      'Using the dashboard filters: Last 30 days · All routes · All buses · All seat types',
    );
    expect(find.text('PNR-1001A'), findsOneWidget);
    expect(find.text('Open the Earnings page →'), findsOneWidget);
    expect(find.text('2 rows · the number above is added up from these rows'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byKey(const ValueKey('sheet-total')), findsNothing);
  });

  testWidgets('"Open full page" goes to the page the card used to open', (tester) async {
    final app = TestPortal.signedIn(backendWith((_) => briefRows()));
    await app.pump(tester, size: const Size(1600, 1400));
    await open(tester, PortalRoutes.dashboard);
    await tester.tap(find.byKey(const ValueKey('card-bookings')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('sheet-open-full')));
    await settle(tester);
    expect(locationOf(tester), PortalRoutes.bookings);
  });

  testWidgets('phone width: 2 cards a row, the pop-up is a bottom sheet closed by ✕', (tester) async {
    final app = TestPortal.signedIn(backendWith((_) => briefRows()));
    await app.pump(tester, size: const Size(420, 2600));
    await open(tester, PortalRoutes.dashboard);
    final a = tester.getTopLeft(find.byKey(const ValueKey('card-bookings')));
    final b = tester.getTopLeft(find.byKey(const ValueKey('card-fare')));
    final c = tester.getTopLeft(find.byKey(const ValueKey('card-occupancy')));
    expect(a.dy, b.dy);
    expect(c.dy, greaterThan(a.dy));
    await tester.tap(find.byKey(const ValueKey('card-bookings')));
    await settle(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sheet-close')));
    await settle(tester);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('no data: cards read 0 or –, every chart shows its empty state', (tester) async {
    final app = TestPortal.signedIn(
      backendWith(
        (_) => <String, Object?>{
          ...briefRows(),
          'bookings': <Object?>[],
          'trips': <Object?>[],
          'buses': <Object?>[],
          'captains': <Object?>[],
        },
      ),
    );
    await app.pump(tester, size: const Size(1600, 2400));
    await open(tester, PortalRoutes.dashboard);
    expect(cardValue(tester, 'bookings'), '0');
    expect(cardValue(tester, 'fare'), '₹0');
    expect(cardValue(tester, 'occupancy'), '–');
    expect(cardValue(tester, 'rating'), '–');
    expect(find.text('No bookings in this period.'), findsNWidgets(2));
    expect(find.text('No fare earned in this period.'), findsOneWidget);
    expect(find.text('No sales in this period.'), findsOneWidget);
    expect(find.text('No trips ran in this period.'), findsNWidgets(2));
  });

  testWidgets('changing the period asks the server again; Clear goes back to the default', (tester) async {
    final app = TestPortal.signedIn(backendWith((r) => briefRows(period: '${r.options.queryParameters['period']}')));
    await app.pump(tester, size: const Size(1600, 1400));
    await open(tester, PortalRoutes.dashboard);
    await tester.tap(find.byKey(const ValueKey('filter-period-30d')));
    await settle(tester);
    await tester.tap(find.text('All time').last);
    await settle(tester);
    expect(app.requestsTo('client/dashboard/rows', 'GET').last.options.queryParameters['period'], 'all');
    expect(find.text('Bookings, all time'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('filter-clear')));
    await settle(tester);
    expect(find.text('Bookings, last 30 days'), findsOneWidget);
  });
}
