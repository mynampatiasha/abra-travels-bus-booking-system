import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'support/test_portal.dart';

void main() {
  group('trips client screen', () {
    testWidgets('renders trips screen with KPIs and action buttons', (
      tester,
    ) async {
      final backend = FakeBackend(Persona.owner);
      backend.overrides['GET client/trips'] = (req) => FakeResponse.ok(<String, Object?>{
        'items': <Object?>[],
        'kpis': <String, Object?>{
          'onSale': 0,
          'drafts': 0,
          'running': 0,
          'noDriver': 0,
        },
      });

      final app = TestPortal.signedIn(backend);
      await app.pump(tester);
      await open(tester, PortalRoutes.trips);

      expect(find.text('Trips'), findsWidgets);
      expect(find.text('On sale'), findsWidgets);
      expect(find.text('Drafts'), findsWidgets);
      expect(find.text('Running now'), findsWidgets);
      expect(find.text('Without a captain'), findsWidgets);
      expect(find.text('New trip'), findsWidgets);
    });
    testWidgets('shows the short trip code, never the database id', (tester) async {
      const databaseId = '6ae41d23bd4329f6a562b9b3';
      final backend = FakeBackend(Persona.owner);
      backend.overrides['GET client/trips'] = (req) => FakeResponse.ok(<String, Object?>{
        'items': <Object?>[
          <String, Object?>{
            'id': databaseId,
            'code': 'TRP-1042',
            'route': 'Bengaluru to Tirupati',
            'bus': 'KA01AB1234',
            'busType': 'AC Sleeper',
            'travelDate': '2026-11-02',
            'departureAt': '2026-11-02T16:00:00.000Z',
            'departureTime': '21:30',
            'startingFarePaise': 120000,
            'status': 'DRAFT',
            'totalSeats': 36,
            'availableSeats': 36,
            'bookedSeats': 0,
          },
        ],
        'kpis': <String, Object?>{'onSale': 0, 'drafts': 1, 'running': 0, 'noDriver': 1},
      });

      final app = TestPortal.signedIn(backend);
      await app.pump(tester);
      await open(tester, PortalRoutes.trips);

      expect(find.text('TRP-1042'), findsOneWidget);
      expect(find.textContaining(databaseId), findsNothing);
    });

    testWidgets('changes the bus of a trip that is on sale', (tester) async {
      final backend = FakeBackend(Persona.owner);
      backend.overrides['GET client/trips'] = (req) => FakeResponse.ok(<String, Object?>{
        'items': <Object?>[
          <String, Object?>{
            'id': 't1',
            'code': 'TRP-1042',
            'route': 'Bengaluru to Tirupati',
            'busId': 'b1',
            'bus': 'KA01AB1234',
            'status': 'SCHEDULED',
            'totalSeats': 36,
          },
        ],
        'kpis': <String, Object?>{'onSale': 1, 'drafts': 0, 'running': 0, 'noDriver': 1},
      });
      backend.overrides['GET client/buses'] = (req) => FakeResponse.ok(<String, Object?>{
        'items': <Object?>[
          <String, Object?>{'id': 'b1', 'registrationNumber': 'KA01AB1234'},
          <String, Object?>{'id': 'b2', 'registrationNumber': 'KA02CD5678'},
        ],
      });
      Object? sent;
      backend.overrides['POST client/trips/t1/bus'] = (req) {
        sent = req.body;
        return FakeResponse.ok(<String, Object?>{});
      };

      final app = TestPortal.signedIn(backend);
      await app.pump(tester);
      await open(tester, PortalRoutes.trips);

      final menu = find.descendant(
        of: find.byType(DataTable),
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change Bus'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('change-bus-bus')));
      await tester.pumpAndSettle();
      // The bus already on the trip is not offered.
      expect(find.text('KA02CD5678'), findsWidgets);
      await tester.tap(find.text('KA02CD5678').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('change-bus-reason')), 'Breakdown');
      await tester.tap(find.byKey(const Key('change-bus-save')));
      await tester.pumpAndSettle();

      expect(sent, <String, Object?>{'busId': 'b2', 'reason': 'Breakdown'});
    });

    testWidgets('renders real 2+1 seat layout with walkway and sleeper/seat shapes in trip modal', (tester) async {
      final backend = FakeBackend(Persona.owner);
      backend.overrides['GET client/trips'] = (req) => FakeResponse.ok(<String, Object?>{
        'items': <Object?>[
          <String, Object?>{
            'id': 't1',
            'code': 'TRP-1015',
            'route': 'Hyderabad to Bengaluru',
            'busId': 'b1',
            'bus': 'TS01AB4321',
            'busType': 'AC Sleeper',
            'travelDate': '2026-12-19',
            'departureAt': '2026-12-19T11:30:00.000Z',
            'departureTime': '17:00',
            'startingFarePaise': 90000,
            'status': 'SCHEDULED',
            'totalSeats': 3,
            'availableSeats': 3,
            'bookedSeats': 0,
          },
        ],
        'kpis': <String, Object?>{'onSale': 1, 'drafts': 0, 'running': 0, 'noDriver': 1},
      });
      backend.overrides['GET client/trips/t1/seats'] = (req) => FakeResponse.ok(<Object?>[
        <String, Object?>{
          'seatNumber': '1',
          'deck': 'LOWER',
          'seatType': 'SEATER',
          'status': 'AVAILABLE',
          'pricePaise': 90000,
          'layout': <String, Object?>{
            'deck': 'LOWER',
            'row': 0,
            'column': 0,
            'type': 'SLEEPER',
            'reservedForLadies': false,
            'columns': 4,
            'aisleColumns': <int>[2],
          },
        },
        <String, Object?>{
          'seatNumber': '2',
          'deck': 'UPPER', // Legacy derived field ignored when layout.deck is LOWER.
          'seatType': 'SEATER',
          'status': 'AVAILABLE',
          'pricePaise': 90000,
          'layout': <String, Object?>{
            'deck': 'LOWER',
            'row': 0,
            'column': 1,
            'type': 'SLEEPER',
            'reservedForLadies': false,
            'columns': 4,
            'aisleColumns': <int>[2],
          },
        },
        <String, Object?>{
          'seatNumber': '3',
          'deck': 'LOWER',
          'seatType': 'SEATER',
          'status': 'AVAILABLE',
          'pricePaise': 90000,
          'layout': <String, Object?>{
            'deck': 'LOWER',
            'row': 0,
            'column': 3,
            'type': 'SEAT',
            'reservedForLadies': false,
            'columns': 4,
            'aisleColumns': <int>[2],
          },
        },
      ]);

      final app = TestPortal.signedIn(backend);
      await app.pump(tester);
      await open(tester, PortalRoutes.trips);

      final viewButton = find.byTooltip('View details & manifest');
      await tester.ensureVisible(viewButton);
      await tester.pumpAndSettle();
      await tester.tap(viewButton);
      await settle(tester);

      final s1 = tester.getRect(find.byKey(const Key('trip-seat-1')));
      final s2 = tester.getRect(find.byKey(const Key('trip-seat-2')));
      final s3 = tester.getRect(find.byKey(const Key('trip-seat-3')));

      // Distinct shapes: sleeper (72 px) vs seat (44 px).
      expect(s1.height, 72);
      expect(s2.height, 72);
      expect(s3.height, 44);

      // Walkway gap between column 1 and column 3 is noticeably larger than gap between 0 and 1.
      final adjGap = s2.left - s1.right;
      final aisleGap = s3.left - s2.right;
      expect(aisleGap, greaterThan(adjGap + 20));

      // All 3 seats stay on the same single Lower deck row (no bogus Upper deck split).
      expect(find.text('Upper deck'), findsNothing);
      expect(s1.top, s2.top);
      expect(s2.top, s3.top);
    });
  });
}
