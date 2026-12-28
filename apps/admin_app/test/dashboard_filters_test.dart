// A dashboard card opens its page with the dashboard's own filters, on the right tab, and the
// notifications of the admin portal have the colours of what they say.
import 'package:admin_app/features/dashboard/dashboard_scope.dart';
import 'package:admin_app/features/notifications/admin_notification_tile.dart';
import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_notifications/shared_notifications.dart';

import 'support/test_admin.dart';

Map<String, Object?> _card(String key, num value, String unit, String goTo) => <String, Object?>{
  'key': key,
  'label': 'Card $key',
  'value': value,
  'unit': unit,
  'goTo': goTo,
};

FakeBackend _dashboard() {
  final backend = FakeBackend(Persona.superAdmin);
  backend.overrides['GET admin/dashboard'] = (_) => FakeResponse.ok(<String, Object?>{
    'cards': <Object?>[
      _card('bookings', 4, 'count', '/bookings'),
      _card('gross', 110001, 'paise', '/reports?type=sales'),
      _card('commission', 5000, 'paise', '/reports?type=commission'),
      _card('occupancy', 50, 'percent', '/reports?type=occupancy'),
      _card('refunds', 1, 'count', '/refunds'),
    ],
    'attention': <Object?>[],
    'bookingsByDay': <Object?>[],
    'bookingStatus': <Object?>[],
    'topRoutes': <Object?>[],
    'topOperators': <Object?>[],
    'latestActivity': <Object?>[],
  });
  for (final type in <String>['sales', 'commission', 'occupancy']) {
    backend.overrides['GET admin/reports/$type'] = (r) => FakeResponse.ok(<String, Object?>{
      'type': type,
      'range': 'custom',
      'fromDay': r.options.queryParameters['from'],
      'toDay': r.options.queryParameters['to'],
      'rows': <Object?>[],
      'byDay': <Object?>[],
      'totals': <String, Object?>{'commissionPaise': 5000},
    });
  }
  return backend;
}

const _scope = DashboardScope(
  card: '',
  from: '2026-12-20',
  to: '2026-12-20',
  operatorId: 'op1',
  operatorName: 'Asha Travels',
  routeId: 'r1',
  routeName: 'Hyderabad to Pune',
  busType: 'AC_SLEEPER',
  busTypeName: 'AC Sleeper',
);

NotificationItem _notice(
  String type,
  String title, {
  String body = '',
  bool read = false,
  Map<String, String> data = const <String, String>{},
}) => NotificationItem(
  id: 'n-$type',
  type: type,
  title: title,
  body: body,
  data: data,
  read: read,
  createdAt: DateTime(2026, 12, 26),
);

void main() {
  group('The filters in an address', () {
    test('come back the same', () {
      for (final card in <String>['bookings', 'refunds', 'occupancy', 'live', 'papers', 'sos']) {
        final scope = _scope.forCard(card);
        expect(DashboardScope.of(Uri.parse(scope.link('/x?type=sales'))), scope, reason: card);
      }
      expect(Uri.parse(_scope.forCard('gross').link('/reports?type=sales')).queryParameters['type'], 'sales');
      expect(DashboardScope.of(Uri.parse('/bookings')), isNull);
    });

    test('leave out what a card does not use', () {
      expect(_scope.forCard('bookings').listFilters, <String, String>{
        'dashboardCard': 'bookings',
        'from': '2026-12-20',
        'to': '2026-12-20',
        'operatorId': 'op1',
        'routeId': 'r1',
        'busType': 'AC_SLEEPER',
      });
      expect(_scope.forCard('live').reportFilters.keys, isNot(contains('from')));
      expect(_scope.forCard('settlements').reportFilters, <String, String>{'operatorId': 'op1'});
      expect(_scope.forCard('sos').reportFilters, isEmpty);
    });
  });

  group('A card on the dashboard', () {
    testWidgets('Commission earned opens the Commission tab for the same days', (tester) async {
      final app = TestAdmin.signedIn(_dashboard());
      await app.pump(tester, size: const Size(1440, 1400));
      await open(tester, AdminRoutes.dashboard);
      final asked = app.requestsTo('admin/dashboard', 'GET').last.options.queryParameters;

      await tester.tap(find.byKey(const Key('card-commission')));
      await settle(tester);
      expect(app.requestsTo('admin/reports/sales', 'GET'), isEmpty);
      final report = app.requestsTo('admin/reports/commission', 'GET').last.options.queryParameters;
      expect(report['from'], asked['from']);
      expect(report['to'], asked['to']);
      expect(find.textContaining('Commission earned'), findsWidgets);
      expect(find.text('Nothing in this period with these filters.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('overlay-open-full')));
      await settle(tester);
      expect(locationOf(tester), AdminRoutes.reports);
      final full = app.requestsTo('admin/reports/commission', 'GET').last.options.queryParameters;
      expect(full['from'], asked['from']);
      expect(full['to'], asked['to']);
      expect(app.requestsTo('admin/reports/sales', 'GET'), isEmpty);
    });

    testWidgets('Bookings asks the list for exactly what the card counted', (tester) async {
      final app = TestAdmin.signedIn(_dashboard());
      await app.pump(tester, size: const Size(1440, 1400));
      await open(tester, _scope.forCard('bookings').link(AdminRoutes.bookings));
      final asked = app.requestsTo('admin/bookings', 'GET').last.options.queryParameters;
      for (final e in _scope.forCard('bookings').listFilters.entries) {
        expect('${asked[e.key]}', e.value, reason: e.key);
      }
      expect(find.textContaining('Hyderabad to Pune'), findsWidgets);
      expect(find.textContaining('AC Sleeper'), findsWidgets);
    });

    testWidgets('a page opened from the menu keeps its own filters', (tester) async {
      final app = TestAdmin.signedIn(_dashboard());
      await app.pump(tester, size: const Size(1440, 1400));
      await open(tester, _scope.forCard('bookings').link(AdminRoutes.bookings));
      await open(tester, AdminRoutes.bookings);
      final asked = app.requestsTo('admin/bookings', 'GET').last.options.queryParameters;
      expect(asked.containsKey('dashboardCard'), isFalse);
      expect(asked.containsKey('routeId'), isFalse);
    });
  });

  group('The colour of a notification', () {
    AdminNotificationLook look(NotificationItem n, {bool? closed}) => AdminNotificationLook.of(n, sosClosed: closed);
    const red = Color(0xFFB91C1C);

    test('says what kind it is', () {
      final colours = <Color>{
        look(_notice('refund.failed', 'Refund failed')).color,
        look(_notice('payout.approved', 'Payout approved')).color,
      };
      expect(colours, hasLength(2));
      expect(look(_notice('refund.failed', 'Refund failed')).color, red);
    });

    test('of an SOS stays red, read or not, until the alert is closed', () {
      final read = _notice('sos.created', 'SOS', read: true, data: const <String, String>{'sosId': 's1'});
      expect(look(read, closed: false).color, red);
      expect(look(read, closed: false).highlighted, isTrue);
      expect(look(read).color, red, reason: 'not known yet: never look safe');
      expect(look(read).highlighted, isTrue);
      expect(look(read, closed: true).color, isNot(red));
      expect(look(read, closed: true).tag, 'SOS closed');
    });

    testWidgets('on the page: an open SOS is red, a resolved one is not', (tester) async {
      final backend = _dashboard();
      Map<String, Object?> sos(String id) => <String, Object?>{
        'id': 'n-$id',
        'type': 'sos.created',
        'title': 'SOS $id',
        'body': 'Help',
        'data': <String, Object?>{'sosId': id, 'route': '/sos/$id'},
        'read': true,
        'createdAt': '2026-12-26T06:00:00.000Z',
      };
      backend.overrides['GET notifications'] = (_) => FakeResponse(200, <String, Object?>{
        'success': true,
        'data': <Object?>[sos('open1'), sos('done1')],
        'meta': <String, Object?>{'page': 1, 'pageSize': 20, 'total': 2},
      });
      backend.overrides['GET admin/sos'] = (_) => FakeResponse.ok(<Object?>[
        <String, Object?>{'id': 'open1', 'status': 'OPEN'},
        <String, Object?>{'id': 'done1', 'status': 'RESOLVED'},
      ]);
      final app = TestAdmin.signedIn(backend);
      await app.pump(tester);
      await open(tester, AdminRoutes.notifications);
      final icons = <String, Color?>{
        for (final id in <String>['open1', 'done1'])
          id: tester
              .widget<Icon>(find.descendant(of: find.byKey(Key('notification-n-$id')), matching: find.byType(Icon)).first)
              .color,
      };
      expect(icons['open1'], red);
      expect(icons['done1'], isNot(red));
      expect(find.textContaining('SOS closed'), findsOneWidget);
    });
  });
}
