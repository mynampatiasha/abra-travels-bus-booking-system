// The small faults found in the full test of December 2026, one test for each.
import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'support/test_admin.dart';

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settle(tester);
}

Finder inDialog(Finder finder) => find.descendant(of: find.byType(AlertDialog), matching: finder);

Future<TestAdmin> openAt(WidgetTester tester, FakeBackend backend, String path) async {
  final app = TestAdmin.signedIn(backend);
  await app.pump(tester, size: const Size(1600, 1200));
  await open(tester, path);
  return app;
}

FakeResponse paged(List<Object?> rows) =>
    FakeResponse.ok(rows, meta: <String, Object?>{'page': 1, 'pageSize': 20, 'total': rows.length});

Map<String, Object?> placeRequest({double? latitude, String name = 'Hosur Gate 2'}) => <String, Object?>{
  'operatorName': 'Kaveri Express',
  'cityName': 'Hosur',
  'name': name,
  'address': 'Hosur Main Road',
  'status': 'PENDING',
  'reason': null,
  'latitude': latitude,
  'longitude': latitude == null ? null : 77.8253,
  'requestedAt': DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
};

void main() {
  testWidgets('the KYC number in the menu is asked for again after a decision', (tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    final file = backend.addSubmission();
    ((file['documents']! as List).first as Map)['status'] = 'APPROVED';
    final app = await openAt(tester, backend, AdminRoutes.reviewOf('${file['id']}'));
    int asked() => app
        .requestsTo('onboarding/submissions', 'GET')
        .where((r) => r.options.queryParameters['pageSize'] == 1)
        .length;
    final before = asked();
    await tapOn(tester, find.text('Approve').first);
    await tapOn(tester, find.widgetWithText(FilledButton, 'Approve').last);
    expect(file['status'], 'APPROVED');
    expect(asked(), greaterThan(before));
  });

  testWidgets('approving bus papers names the bus, not only the company', (tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    final file = backend.addSubmission()
      ..['subjectType'] = 'BUS'
      ..['busId'] = 'b1'
      ..['busRegistrationNumber'] = 'KA01AB1234'
      ..['busName'] = 'Night Rider';
    ((file['documents']! as List).first as Map)['status'] = 'APPROVED';
    await openAt(tester, backend, AdminRoutes.reviewOf('${file['id']}'));
    await tapOn(tester, find.text('Approve').first);
    expect(inDialog(find.textContaining('KA01AB1234')), findsWidgets);
    expect(inDialog(find.textContaining('Night Rider')), findsWidgets);
  });

  testWidgets('an owner who signed up by phone shows the phone, not "No owner yet"', (tester) async {
    final backend = FakeBackend(Persona.superAdmin)
      ..add('operators', <String, Object?>{
        'name': 'Sunrise Coaches',
        'city': 'Vijayawada',
        'owner': <String, Object?>{'name': null, 'email': null, 'phone': '+919876543210'},
        'status': 'ACTIVE',
        'joinedAt': '2026-02-01T00:00:00.000Z',
      });
    await openAt(tester, backend, AdminRoutes.operators);
    expect(find.textContaining('9876543210'), findsWidgets);
    expect(find.textContaining(RegExp('name not added', caseSensitive: false)), findsWidgets);
    expect(find.textContaining('No owner yet'), findsNothing);
  });

  group('places', () {
    testWidgets('a request without a map position is approved only after a question', (tester) async {
      final backend = FakeBackend(Persona.superAdmin)..add('place-requests', placeRequest());
      final app = await openAt(tester, backend, '${AdminRoutes.places}?tab=requests');
      final id = backend.of('place-requests').single['id'];
      await tapOn(tester, find.byTooltip('Approve').first);
      expect(find.text('Approve without a map position?'), findsOneWidget);
      expect(app.requestsTo('admin/place-requests/$id/approve', 'POST'), isEmpty);
      await tapOn(tester, inDialog(find.byType(FilledButton)).last);
      expect(app.requestsTo('admin/place-requests/$id/approve', 'POST'), hasLength(1));
      expect(app.requestsTo('admin/place-requests/pending-count', 'GET').length, greaterThan(1));
    });

    testWidgets('a request with a map position is approved at once', (tester) async {
      final backend = FakeBackend(Persona.superAdmin)..add('place-requests', placeRequest(latitude: 12.7409));
      final app = await openAt(tester, backend, '${AdminRoutes.places}?tab=requests');
      final id = backend.of('place-requests').single['id'];
      await tapOn(tester, find.byTooltip('Approve').first);
      expect(app.requestsTo('admin/place-requests/$id/approve', 'POST'), hasLength(1));
    });

    testWidgets('a very long name keeps the Approve button on the screen', (tester) async {
      final backend = FakeBackend(Persona.superAdmin)
        ..add('place-requests', placeRequest(latitude: 1, name: 'Very long stop name ' * 12));
      await openAt(tester, backend, '${AdminRoutes.places}?tab=requests');
      expect(tester.getTopRight(find.byTooltip('Approve').first).dx, lessThan(1600));
    });
  });

  testWidgets('a ticket shows its subject, and OTHER in words', (tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    final ticket = <String, Object?>{
      'id': 't1', 'ticketNumber': 'TK-1', 'customerId': 'c1', 'customerName': 'Zainab Khan',
      'category': 'OTHER', 'subject': 'Seat was broken', 'message': 'The seat did not move.',
      'bookingRef': '', 'status': 'OPEN', 'priority': 'NORMAL', 'assignedToName': '', 'assignedToMe': false,
      'respondBy': null, 'overdue': false, 'lastReplyBy': 'CUSTOMER', 'repliesCount': 0,
      'createdAt': '2026-10-28T08:00:00.000Z', 'updatedAt': '2026-10-28T08:00:00.000Z',
    };
    backend.overrides['GET admin/support/tickets'] = (_) => paged(<Object?>[ticket]);
    backend.overrides['GET admin/support/tickets/t1'] = (_) =>
        FakeResponse.ok(<String, Object?>{...ticket, 'replies': <Object?>[], 'proofs': <Object?>[]});
    backend.overrides['GET admin/support/availability'] = (_) =>
        FakeResponse.ok(<String, Object?>{'available': false, 'capacity': 5, 'open': 0});
    await openAt(tester, backend, AdminRoutes.tickets);
    expect(find.textContaining('General app query'), findsWidgets);
    await tapOn(tester, find.text('TK-1'));
    expect(find.textContaining('Seat was broken'), findsWidgets);
  });

  testWidgets('a settlement shows seat fare, coupon and commission apart', (tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    const settlement = <String, Object?>{
      'id': 's1', 'settlementNo': 'ST-1', 'operatorId': 'op1', 'operator': 'Kaveri Express',
      'cycleKey': '2026-10-01..2026-10-07', 'cycleFrom': '2026-10-01', 'cycleTo': '2026-10-07',
      'mode': 'MANUAL', 'status': 'DRAFT', 'grossPaise': 90000, 'commissionPaise': 9000, 'refundsPaise': 0,
      'adjustmentsPaise': 0, 'carriedForwardPaise': 0, 'netPaise': 81000, 'lineCount': 1, 'paidAt': null,
      'paymentReference': null, 'queryOpen': false,
    };
    backend.overrides['GET admin/settlements'] = (_) => paged(<Object?>[settlement]);
    backend.overrides['GET admin/settlements/s1'] = (_) => FakeResponse.ok(<String, Object?>{
      ...settlement,
      'lines': <Object?>[
        <String, Object?>{
          'kind': 'BOOKING', 'pnr': 'ABRP1', 'route': 'A to B', 'farePaise': 90000, 'couponSharePaise': 10000,
          'commissionPaise': 9000, 'refundPaise': 0, 'operatorGetsPaise': 81000,
        },
      ],
      'queries': <Object?>[],
      'hold': null,
    });
    await openAt(tester, backend, AdminRoutes.settlements);
    await tapOn(tester, find.text('View').first);
    expect(find.text("Coupon (operator's share)"), findsOneWidget);
    expect(find.text('Coupon share'), findsOneWidget);
    expect(find.text('₹1,000'), findsWidgets);
  });
}
