import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'support/test_portal.dart';

const laptop = Size(1366, 768);

void main() {
  testWidgets('fare Edit and Delete are on screen on a 1366px window', (
    tester,
  ) async {
    final backend = FakeBackend(Persona.owner);
    backend.overrides['GET client/fares'] = (req) =>
        FakeResponse.ok(<String, Object?>{
          'items': <Object?>[
            <String, Object?>{
              'id': 'f1',
              'route': 'Bengaluru Majestic to Tirupati Central Bus Stand',
              'seatType': 'Lower sleeper (window)',
              'weekday': 120000,
              'weekend': 140000,
              'festival': 160000,
              'status': 'ACTIVE',
            },
          ],
        });

    final app = TestPortal.signedIn(backend);
    await app.pump(tester, size: laptop);
    await open(tester, PortalRoutes.fares);

    for (final tooltip in <String>['Edit fare', 'Delete fare']) {
      final button = find.byTooltip(tooltip);
      expect(button.hitTestable(), findsOneWidget);
      expect(tester.getRect(button).right, lessThanOrEqualTo(laptop.width));
    }
    // The pinned cell is on the same line as its row.
    expect(
      tester.getCenter(find.byTooltip('Edit fare')).dy,
      closeTo(tester.getCenter(find.text('Lower sleeper (window)')).dy, 1),
    );
  });

  for (final status in <String>['DRAFT', 'SCHEDULED']) {
    testWidgets('Edit Trip is offered for a draft only: $status', (
      tester,
    ) async {
      final backend = FakeBackend(Persona.owner);
      backend.overrides['GET client/trips'] = (req) =>
          FakeResponse.ok(<String, Object?>{
            'items': <Object?>[
              <String, Object?>{
                'id': 't1',
                'code': 'TRP-1042',
                'route': 'Bengaluru to Tirupati',
                'travelDate': '2026-11-02',
                'departureTime': '21:30',
                'startingFarePaise': 120000,
                'status': status,
                'totalSeats': 36,
              },
            ],
            'kpis': <String, Object?>{},
          });
      Object? sent;
      backend.overrides['PUT client/trips/t1'] = (req) {
        sent = req.body;
        return FakeResponse.ok(<String, Object?>{});
      };

      final app = TestPortal.signedIn(backend);
      await app.pump(tester, size: laptop);
      await open(tester, PortalRoutes.trips);

      final menu = find.descendant(
        of: find.byType(DataTable),
        matching: find.byType(PopupMenuButton<String>),
      );
      expect(menu.hitTestable(), findsOneWidget);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      if (status != 'DRAFT') {
        expect(find.text('Edit Trip'), findsNothing);
        return;
      }
      await tester.tap(find.text('Edit Trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('edit-trip-time')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      final timeParts = find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(timeParts.first, '22');
      await tester.enterText(timeParts.last, '15');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('edit-trip-save')));
      await tester.pumpAndSettle();

      expect(sent, <String, Object?>{
        'travelDate': '2026-11-02',
        'departureTime': '22:15',
        'startingFarePaise': 120000,
      });
    });
  }
}
