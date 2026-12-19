// On a short screen the whole page scrolls: filters, rows and page buttons move
// together, and no list keeps a small scrolling area of its own.
import 'package:admin_app/routing/admin_routes.dart';
import 'package:admin_app/shell/admin_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'admin_app_test.dart' as main_tests;
import 'audit_test.dart' as audit;
import 'banners_test.dart' as banners;
import 'bus_type_requests_test.dart' as requests;
import 'content_test.dart' as content;
import 'offers_page_test.dart' as offers;
import 'partners_test.dart' as partners;
import 'places_test.dart' as places;
import 'support/test_admin.dart';

/// The vertical scrolling areas right of the side menu that have somewhere to go.
List<(Rect, ScrollableState)> scrolling(WidgetTester tester) => [
  for (final element in find.byType(Scrollable).evaluate())
    if ((element as StatefulElement).state case final ScrollableState state
        when state.position.axis == Axis.vertical &&
            state.position.maxScrollExtent > 0)
      if (element.renderObject! case final RenderBox box
          when box.localToGlobal(Offset.zero).dx >= AdminShell.sidebarWidth)
        (box.localToGlobal(Offset.zero) & box.size, state),
];

Future<void> expectPageScrolls(WidgetTester tester) async {
  // Nearly everything under the top bar.
  final height = tester.view.physicalSize.height - 100;
  expect(tester.takeException(), isNull);
  final areas = scrolling(tester);
  expect(areas, hasLength(1), reason: 'only the page itself scrolls');
  final (rect, state) = areas.single;
  expect(rect.height, greaterThan(height), reason: 'the whole page, not a strip');
  state.position.jumpTo(state.position.maxScrollExtent);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  FakeBackend seeded() => main_tests.seeded(Persona.superAdmin);
  final pages = <String, (String, FakeBackend Function())>{
    'KYC reviews': (AdminRoutes.reviews, seeded),
    'Operators': (AdminRoutes.operators, seeded),
    'Invitations': (AdminRoutes.invitations, seeded),
    'Required documents': (AdminRoutes.documentTypes, seeded),
    'Places': (AdminRoutes.places, () => places.withPlaces(Persona.superAdmin)),
    'Places, cities tab': ('${AdminRoutes.places}?tab=cities', seeded),
    'Places, requests tab': ('${AdminRoutes.places}?tab=requests', seeded),
    'Bus types': (AdminRoutes.busTypes, seeded),
    'Bus type requests': (
      '${AdminRoutes.busTypes}?tab=requests',
      () => requests.withRequests(Persona.superAdmin),
    ),
    'Banners': (
      AdminRoutes.banners,
      () => banners.withBanner(Persona.superAdmin),
    ),
    'Audit log': (AdminRoutes.audit, () => audit.withAudit(Persona.superAdmin)),
  };

  pages.addAll(<String, (String, FakeBackend Function())>{
    'Locations': (AdminRoutes.locations, seeded),
    'Routes': (AdminRoutes.routes, seeded),
    'Offers': (AdminRoutes.offers, offers.withCoupons),
    'Incidents': (AdminRoutes.incidents, seeded),
  });

  for (final MapEntry(key: name, value: (route, backend)) in pages.entries) {
    testWidgets('$name scrolls as a whole page', (tester) async {
      final app = TestAdmin.signedIn(backend());
      await app.pump(
        tester,
        // The Routes fixture is short enough to fit a taller screen.
        size: Size(1440, name == 'Routes' ? 300 : 420),
      );
      await open(tester, route);
      await expectPageScrolls(tester);
    });
  }

  testWidgets('Banners analytics scrolls as a whole page', (tester) async {
    final app = TestAdmin.signedIn(banners.withBanner(Persona.superAdmin));
    await app.pump(tester, size: const Size(1440, 280));
    await open(tester, AdminRoutes.banners);
    await tester.tap(find.text('Analytics'));
    await settle(tester);
    await expectPageScrolls(tester);
  });

  testWidgets('Partners, with one chosen, scrolls as a whole page', (
    tester,
  ) async {
    final app = TestAdmin.signedIn(partners.withPartners(Persona.superAdmin));
    await app.pump(tester, size: const Size(1440, 420));
    await open(tester, AdminRoutes.partners);
    await tester.tap(find.textContaining('Yatra Agents').first);
    await settle(tester);
    await expectPageScrolls(tester);
  });

  for (final tab in <String>[
    'Contact details',
    'Frequently asked questions',
    'Policy pages',
    'Website enquiries',
  ]) {
    testWidgets('Help content, $tab, scrolls as a whole page', (tester) async {
      final app = TestAdmin.signedIn(content.withContent(Persona.superAdmin));
      await app.pump(tester, size: const Size(1440, 260));
      await open(tester, AdminRoutes.content);
      await tester.ensureVisible(find.widgetWithText(Tab, tab));
      await tester.tap(find.widgetWithText(Tab, tab));
      await settle(tester);
      await expectPageScrolls(tester);
    });
  }

  testWidgets('Notifications scrolls as a whole page', (tester) async {
    final app = TestAdmin.signedIn(seeded());
    await app.pump(tester, size: const Size(1440, 420));
    await open(tester, AdminRoutes.notifications);
    await expectPageScrolls(tester);
  });

  testWidgets('a pop-up can be scrolled on a short screen', (tester) async {
    final app = TestAdmin.signedIn(
      partners.withPartners(Persona.superAdmin),
    );
    await app.pump(tester, size: const Size(1440, 300));
    await open(tester, AdminRoutes.partners);
    await tester.tap(find.byKey(const Key('add-partner')));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<AlertDialog>(find.byType(AlertDialog)).scrollable,
      isTrue,
    );
  });

  testWidgets('Ratings scrolls as a whole page', (tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    backend.overrides['GET admin/ratings'] = (_) =>
        FakeResponse.ok(<String, Object?>{
          'summary': <String, Object?>{
            'average': 4.3,
            'total': 0,
            'breakdown': <String, Object?>{},
          },
          'items': <Object?>[],
          'total': 0,
        });
    final app = TestAdmin.signedIn(backend);
    await app.pump(tester, size: const Size(1440, 300));
    await open(tester, AdminRoutes.ratings);
    await expectPageScrolls(tester);
  });
}
