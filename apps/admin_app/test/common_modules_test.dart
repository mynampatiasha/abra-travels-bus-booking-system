import 'dart:async';

import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_ui/shared_ui.dart';

import 'support/test_admin.dart';

/// HRM, TMS and Sales & Marketing of Corporate Travels inside this app.
JsonMap _page(String id, String title, [List<String> groups = const []]) =>
    <String, Object?>{'id': id, 'title': title, 'groups': groups};

final JsonMap _hrm = <String, Object?>{
  'id': 'hrm',
  'title': 'HRM',
  'pages': <Object?>[
    _page('hrm_onboarding', 'Onboarding', <String>['Screening Hub']),
    _page('hrm_exit_interview', 'Exit Interview', <String>[
      'Screening Hub',
      'Exit Process',
    ]),
    _page('hrm_employees', 'Employees'),
  ],
};
final JsonMap _tms = <String, Object?>{
  'id': 'tms',
  'title': 'TMS',
  'pages': <Object?>[
    _page('my_tickets', 'My Tickets'),
    _page('raise_ticket', 'Raise a Ticket'),
  ],
};

JsonMap _menu(List<JsonMap> modules, {bool available = true}) =>
    <String, Object?>{
      'enabled': true,
      'available': available,
      'modules': modules,
      'frameUrl': available ? 'https://fleet.example.com/common.html' : null,
    };

const _label = 'Common modules';
const _down = 'This page is not available right now';

/// The page shows a spinner until the frame is ready, so pumpAndSettle would wait forever.
Future<void> tick(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> go(WidgetTester tester, String location) async {
  await open(tester, location, settleDown: false);
  await tick(tester);
}

void main() {
  late FakeBackend backend;
  JsonMap answer = const <String, Object?>{};
  var menuCalls = 0;

  Future<void> start(
    WidgetTester tester,
    JsonMap menu, {
    Size size = const Size(1600, 1000),
  }) async {
    answer = menu;
    menuCalls = 0;
    backend = FakeBackend(Persona.superAdmin);
    backend.overrides['GET portal/common-modules'] = (_) {
      menuCalls++;
      return FakeResponse.ok(answer);
    };
    backend.overrides['POST portal/common-modules/code'] = (_) =>
        FakeResponse.ok(<String, Object?>{'code': 'one-time', 'expiresInSeconds': 60});
    await TestAdmin.signedIn(backend).pump(tester, size: size);
    await open(tester, AdminRoutes.dashboard);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 61));
  }

  AbraModuleFrame frame(WidgetTester tester) =>
      tester.widget<AbraModuleFrame>(find.byType(AbraModuleFrame));

  testWidgets('switched off, or an older server: nothing changes', (tester) async {
    for (final menu in <JsonMap>[
      <String, Object?>{'enabled': false, 'available': true, 'modules': <Object?>[], 'frameUrl': null},
      const <String, Object?>{},
    ]) {
      await start(tester, menu);
      expect(find.text(_label), findsNothing);
      expect(find.text('HRM'), findsNothing);
      final before = menuCalls;
      await tester.pump(const Duration(minutes: 3));
      expect(menuCalls, before, reason: 'does not ask again while it is off');
      await finish(tester);
    }
  });

  testWidgets('shows only the modules of this person, apart from the own menus', (tester) async {
    await start(tester, _menu(<JsonMap>[_hrm, _tms]));
    expect(find.text(_label), findsOneWidget);
    expect(find.text('HRM'), findsOneWidget);
    expect(find.text('TMS'), findsOneWidget);
    expect(find.text('SALES & MARKETING'), findsNothing);
    expect(find.text('MARKETING'), findsOneWidget, reason: "this app's own group");
    await tester.tap(find.text('HRM'));
    await tick(tester);
    expect(find.text('Screening Hub'), findsOneWidget);
    expect(find.text('Exit Process'), findsNothing, reason: 'groups are closed at first');
    expect(find.text('Employees'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a tick added or removed shows within a minute', (tester) async {
    await start(tester, _menu(<JsonMap>[_tms]));
    expect(find.text('HRM'), findsNothing);
    answer = _menu(<JsonMap>[_hrm, _tms]);
    await tester.pump(const Duration(seconds: 61));
    await tick(tester);
    expect(find.text('HRM'), findsOneWidget);
    answer = _menu(const <JsonMap>[]);
    await tester.pump(const Duration(seconds: 61));
    await tick(tester);
    expect(find.text('HRM'), findsNothing);
    expect(find.text(_label), findsNothing);
    await finish(tester);
  });

  testWidgets('signs the frame in with a one-time code and keeps it between pages', (tester) async {
    await start(tester, _menu(<JsonMap>[_hrm, _tms]));
    await go(tester, AdminRoutes.commonOf('my_tickets'));
    final first = frame(tester);
    expect(first.url, 'https://fleet.example.com/common.html');
    expect(first.url, isNot(contains('one-time')));

    final sent = <Map<String, Object?>>[];
    first.controller.attach(sent.add);
    first.onMessage(<String, dynamic>{'type': 'ready'});
    await tick(tester);
    expect(sent.single, <String, Object?>{'type': 'start', 'code': 'one-time', 'page': 'my_tickets'});

    final state = tester.state(find.byType(AbraModuleFrame));
    await go(tester, AdminRoutes.commonOf('hrm_employees'));
    expect(tester.state(find.byType(AbraModuleFrame)), same(state));
    expect(sent.last, <String, Object?>{'type': 'open', 'page': 'hrm_employees'});

    first.onMessage(<String, dynamic>{'type': 'closed'});
    await tick(tester);
    expect(find.byType(AbraModuleFrame), findsNothing);
    expect(sent.last, <String, Object?>{'type': 'end'}, reason: 'leaving ends the frame');
    await finish(tester);
  });

  testWidgets('a typed address without access is refused', (tester) async {
    await start(tester, _menu(<JsonMap>[_tms]));
    await go(tester, AdminRoutes.commonOf('hrm_payroll'));
    expect(find.byType(AbraModuleFrame), findsNothing);
    expect(find.byType(AbraStateView), findsOneWidget);
    await finish(tester);
  });

  testWidgets('Corporate Travels down: a clear message there, the rest works', (tester) async {
    await start(
      tester,
      _menu(<JsonMap>[
        <String, Object?>{'id': 'tms', 'title': 'TMS', 'pages': <Object?>[]},
      ], available: false),
    );
    await tester.tap(find.text('TMS'));
    await tick(tester);
    await tester.tap(find.text('Not available now'));
    await tick(tester);
    expect(find.text(_down), findsOneWidget);

    answer = _menu(<JsonMap>[_tms]);
    await tester.tap(find.text('Try again'));
    await tick(tester);
    expect(find.text(_down), findsNothing);
    expect(frame(tester).url, startsWith('https://fleet.example.com'));
    await open(tester, AdminRoutes.dashboard);
    expect(find.text(_down), findsNothing);
    await finish(tester);
  });

  testWidgets('the frame takes no clicks under a dialog; works on a phone', (tester) async {
    await start(tester, _menu(<JsonMap>[_tms]), size: const Size(390, 844));
    await go(tester, AdminRoutes.commonOf('my_tickets'));
    expect(frame(tester).interactive, isTrue);
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(AbraModuleFrame)),
        builder: (_) => const Text('over the page'),
      ),
    );
    await tick(tester);
    expect(frame(tester).interactive, isFalse);
    Navigator.of(tester.element(find.text('over the page'))).pop();
    await tick(tester);
    expect(frame(tester).interactive, isTrue);
    tester.firstState<ScaffoldState>(find.byWidgetPredicate((w) => w is Scaffold && w.drawer != null)).openDrawer();
    await tick(tester);
    expect(frame(tester).interactive, isFalse);
    expect(find.text(_label), findsOneWidget);
    await finish(tester);
  });
}
