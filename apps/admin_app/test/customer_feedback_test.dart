import 'package:admin_app/features/ratings/admin_ratings_page.dart';
import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_notifications/shared_notifications.dart';
import 'package:shared_permissions/shared_permissions.dart';

import 'support/test_admin.dart';

/// Someone who may read ratings, and the same person without that right.
final reader = Persona.superAdmin;
final nonReader = Persona(
  name: reader.name,
  userType: reader.userType,
  roleKey: reader.roleKey,
  operatorId: reader.operatorId,
  permissions: reader.permissions.difference(const <String>{
    PermissionKeys.ratingsRead,
    PermissionKeys.ratingsManage,
  }),
);

const pnr = 'ABR9Z4K1PQ';
final rating = <String, Object?>{
  'id': 'r1',
  'bookingId': 'b1',
  'pnr': pnr,
  'operatorName': 'Sunrise Coaches',
  'routeName': 'Hyderabad to Bengaluru',
  'customerName': 'Ananya',
  'customerPhone': '',
  'stars': 1,
  'tags': <String>[],
  'comment': 'The bus was two hours late',
  'followUpStatus': 'PENDING',
  'createdAt': '2026-11-21T02:00:00.000Z',
};

/// The list stays empty, so the words can only come from the opened feedback.
FakeBackend backendFor(Persona persona) {
  final backend = FakeBackend(persona);
  backend.overrides['GET admin/ratings'] = (_) => FakeResponse.ok(<String, Object?>{
    'items': <Object?>[],
    'total': 0,
  });
  backend.overrides['GET admin/ratings/$pnr'] = (_) => FakeResponse.ok(rating);
  return backend;
}

Future<void> openSearch(WidgetTester tester, String words) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await settle(tester);
  await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), words);
  await tester.pump(const Duration(milliseconds: 300));
  await settle(tester);
}

void main() {
  final entry = find.byIcon(Icons.rate_review_outlined);
  const size = Size(1600, 1400);

  testWidgets('the menu has Customer feedback and it opens the page of the same name', (tester) async {
    await TestAdmin.signedIn(backendFor(reader)).pump(tester, size: size);
    await open(tester, AdminRoutes.tickets);
    expect(entry, findsOneWidget);
    await tester.tap(entry);
    await settle(tester);
    expect(find.byType(AdminRatingsPage), findsOneWidget);
    expect(
      find.descendant(of: find.byType(AdminRatingsPage), matching: find.text('Customer feedback')),
      findsOneWidget,
    );
    expect(find.text('Customer ratings'), findsNothing);
  });

  testWidgets('without ratings.read there is no menu entry and search does not find it', (tester) async {
    await TestAdmin.signedIn(backendFor(nonReader)).pump(tester, size: size);
    await open(tester, AdminRoutes.tickets);
    expect(entry, findsNothing);
    await openSearch(tester, 'feedback');
    expect(entry, findsNothing);
  });

  for (final words in <String>['feedback', 'feed', 'rating', 'review']) {
    testWidgets('search finds it by "$words"', (tester) async {
      await TestAdmin.signedIn(backendFor(reader)).pump(tester, size: size);
      await open(tester, AdminRoutes.dashboard);
      await openSearch(tester, words);
      final result = find.descendant(of: find.byType(Dialog), matching: entry);
      expect(result, findsOneWidget);
      await tester.tap(result);
      await settle(tester);
      expect(find.byType(AdminRatingsPage), findsOneWidget);
    });
  }

  testWidgets('a tapped notification shows that feedback, also the second time', (tester) async {
    final backend = backendFor(reader);
    backend.overrides['GET notifications/unread-count'] = (_) => FakeResponse.ok({'count': 1});
    backend.overrides['POST notifications/n1/read'] = (_) => FakeResponse.ok({'id': 'n1', 'read': true});
    backend.overrides['GET notifications'] = (_) => FakeResponse(200, {
      'success': true,
      'data': [
        {
          'id': 'n1',
          'type': 'rating.submitted',
          'title': 'Low customer rating',
          'body': '1 of 5 stars for Hyderabad to Bengaluru ($pnr).',
          'data': {'route': '/ratings?open=$pnr', 'ratingId': 'r1', 'pnr': pnr},
          'read': false,
          'createdAt': DateTime.now().toIso8601String(),
        },
      ],
      'meta': {'page': 1, 'pageSize': 20, 'total': 1},
    });
    await TestAdmin.signedIn(backend).pump(tester, size: size);
    for (var time = 1; time <= 2; time++) {
      await tester.tap(find.byType(NotificationBell));
      await settle(tester);
      await tester.tap(find.text('Low customer rating').last);
      await settle(tester);
      expect(find.byType(AdminRatingsPage), findsOneWidget);
      expect(find.text('The bus was two hours late'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await settle(tester);
      expect(find.text('The bus was two hours late'), findsNothing);
    }
  });

  testWidgets('feedback that cannot be opened says so and leaves the list', (tester) async {
    final backend = backendFor(reader);
    backend.overrides['GET admin/ratings/$pnr'] = (_) => FakeResponse.error(404, 'RESOURCE_NOT_FOUND');
    await TestAdmin.signedIn(backend).pump(tester, size: size);
    await open(tester, '/ratings?open=$pnr');
    expect(find.text('Not found'), findsOneWidget);
    expect(find.byType(AdminRatingsPage), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
  });
}
