import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'admin_app_test.dart';
import 'support/test_admin.dart';

void main() {
  testWidgets('AdminTripsPage renders header, filters, and trip table', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final app = TestAdmin.signedIn(seeded(Persona.superAdmin));
    await app.pump(tester);
    await open(tester, AdminRoutes.trips);

    // Verify header has no description line per list-page spec
    expect(find.text('Trips'), findsWidgets);
    expect(
      find.text(
        'Every trip. Operators publish their own; here you can step in when something goes wrong.',
      ),
      findsNothing,
    );
    expect(find.text('Add'), findsOneWidget);

    // Verify filter bar & KPI cards
    expect(find.text('Operator'), findsWidgets);
    expect(find.text('Status'), findsWidgets);
    expect(find.text('Export Excel'), findsOneWidget);
    expect(find.text('On sale'), findsOneWidget);
    expect(find.text('Drafts'), findsOneWidget);
    expect(find.text('Running now'), findsOneWidget);
    expect(find.text('Without a captain'), findsOneWidget);

    // Verify table headers
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('Route'), findsWidgets);
    expect(find.text('Bus'), findsWidgets);
    expect(find.text('Departs'), findsWidgets);
    expect(find.text('Booked'), findsOneWidget);
    expect(find.text('Fare'), findsOneWidget);

    // Verify seeded trips are visible
    expect(find.text('Draft'), findsWidgets);
    expect(find.text('Scheduled'), findsWidgets);
  });

  testWidgets('AdminTripsPage shows the short trip code, never the database id', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final backend = seeded(Persona.superAdmin);
    final trip = backend.of('trips').first;
    trip['code'] = 'TRP-2001';
    trip['departureAt'] = DateTime.now().add(const Duration(days: 2)).toIso8601String();
    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.trips);

    expect(find.text('TRP-2001'), findsOneWidget);
    expect(find.textContaining('${trip['id']}'), findsNothing);
  });
}
