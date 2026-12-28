import 'dart:math' as math;

import 'package:admin_app/features/common_modules/common_menu_tree.dart';
import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_theme/shared_theme.dart';

import 'support/test_admin.dart';

/// The approved menu design of HRM, TMS and Sales & Marketing: groups that open
/// and close, icon colours, and no "Corporate Travels" in the names.
const _hub = <String>['Screening Hub'];
const _exit = <String>['Screening Hub', 'Exit Process'];
const _kpi = <String>['KPI'];
const _dm = <String>['Digital Marketing'];

/// The real pages, as Corporate Travels sends them to a super admin.
const _all = <(String, String, List<(String, String, List<String>)>)>[
  ('hrm', 'HRM', <(String, String, List<String>)>[
    ('hrm_workforce_journey', 'Workforce Journey', _hub),
    ('hrm_hiring_process', 'Screening', _hub),
    ('hrm_screening_kpq', 'Screening KPQ', _hub),
    ('hrm_onboarding', 'Onboarding', _hub),
    ('hrm_training_oje', 'Training and OJE', _hub),
    ('hrm_employee_checklist', 'Employee Checklist', _hub),
    ('hrm_employee_evaluation', 'Employee Evaluation', _hub),
    ('hrm_exit_initiation', 'Exit Initiation', _exit),
    ('hrm_exit_handover', 'Exit Handover', _exit),
    ('hrm_exit_interview', 'Exit Interview', _exit),
    ('hrm_exit_settlement', 'Settlement & Clearance', _exit),
    ('hrm_employees', 'Employees', <String>[]),
    ('hrm_departments', 'Departments', <String>[]),
    ('hrm_attendance', 'Attendance', <String>[]),
    ('hrm_leave_requests', 'Leave Requests', <String>[]),
    ('hrm_payroll', 'Payroll', <String>[]),
    ('hrm_kpq', 'KPQ', _kpi),
    ('hrm_kpi_evaluation', 'KPI Evaluation', _kpi),
    ('hrm_notice_board', 'Notice Board', <String>[]),
    ('expense_tracker', 'Expense Tracker', <String>[]),
    ('essential_purchases', 'Essential Purchases', <String>[]),
    ('hrm_team_chat', 'Team Chat', <String>[]),
  ]),
  ('tms', 'TMS', <(String, String, List<String>)>[
    ('raise_ticket', 'Raise a Ticket', <String>[]),
    ('my_tickets', 'My Tickets', <String>[]),
    ('all_tickets', 'All Tickets', <String>[]),
    ('closed_tickets', 'Closed Tickets', <String>[]),
  ]),
  ('sales_marketing', 'Sales & Marketing', <(String, String, List<String>)>[
    ('wa_lead_qualifier', 'WLQ (WhatsApp Lead Qualifier)', _dm),
    ('customer_analytics', 'Customer Analytics', _dm),
    ('meta_ads_analytics', 'Meta Ads Analytics', _dm),
    ('google_ads_analytics', 'Google Ads Analytics', _dm),
    ('search_console', 'Search Console', _dm),
    ('video_content_studio', 'Content Studio', <String>[..._dm, 'AI Video Studio']),
    ('video_insights', 'Video Insights', <String>[..._dm, 'AI Video Studio']),
    ('social_content', 'Content & Posts', <String>[..._dm, 'Social Media']),
    ('social_reports', 'Reports & Insights', <String>[..._dm, 'Social Media']),
    ('budget_planning', 'Budget Planning', _dm),
    ('at_sales_dashboard', 'AT Sales Dashboard', <String>['Sales']),
    ('at_sale_leads', 'Sale Leads', <String>['Sales', 'AT Leads']),
    ('at_customer_database', 'Customer Database', <String>['Sales', 'AT Leads']),
  ]),
];

JsonMap _menu([Set<String>? only]) => <String, Object?>{
  'enabled': true,
  'available': true,
  'frameUrl': 'https://fleet.example.com/common.html',
  'modules': <Object?>[
    for (final (id, title, pages) in _all)
      if (pages.any((p) => only == null || only.contains(p.$1)))
        <String, Object?>{
          'id': id,
          'title': title,
          'pages': <Object?>[
            for (final (id, title, groups) in pages)
              if (only == null || only.contains(id))
                <String, Object?>{'id': id, 'title': title, 'groups': groups},
          ],
        },
  ],
};

Future<void> tick(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> start(
  WidgetTester tester, {
  Set<String>? only,
  Size size = const Size(1600, 1000),
}) async {
  final backend = FakeBackend(Persona.superAdmin);
  backend.overrides['GET portal/common-modules'] = (_) =>
      FakeResponse.ok(_menu(only));
  backend.overrides['POST portal/common-modules/code'] = (_) =>
      FakeResponse.ok(<String, Object?>{'code': 'one-time', 'expiresInSeconds': 60});
  await TestAdmin.signedIn(backend).pump(tester, size: size);
  await open(tester, AdminRoutes.dashboard);
}

Future<void> goPage(WidgetTester tester, String id) async {
  await open(tester, AdminRoutes.commonOf(id), settleDown: false);
  await tick(tester);
}

Future<void> finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 61));
}

Finder groupRow(String key) => find.byKey(Key('nav-group-common-$key'));
Finder get sidebar => find.byKey(const Key('admin-sidebar'));
Finder inMenu(String text) =>
    find.descendant(of: sidebar, matching: find.text(text));

Future<void> tapRow(WidgetTester tester, Finder row) async {
  await tester.ensureVisible(row);
  await tester.tap(row);
  await tick(tester);
}

void main() {
  testWidgets('HRM opens short: groups are closed, the rest keeps its order', (tester) async {
    await start(tester);
    await tapRow(tester, inMenu('HRM'));
    const order = <String>[
      'Screening Hub', 'Employees', 'Departments', 'Attendance', 'Leave Requests',
      'Payroll', 'KPI', 'Notice Board', 'Expense Tracker', 'Essential Purchases', 'Team Chat',
    ];
    var last = double.negativeInfinity;
    for (final name in order) {
      final y = tester.getTopLeft(inMenu(name)).dy;
      expect(y, greaterThan(last), reason: name);
      last = y;
    }
    expect(inMenu('Screening'), findsNothing);
    expect(inMenu('KPQ'), findsNothing);

    await tapRow(tester, groupRow('hrm/Screening Hub'));
    expect(inMenu('Screening'), findsOneWidget);
    expect(inMenu('Exit Process'), findsOneWidget);
    expect(inMenu('Exit Interview'), findsNothing, reason: 'a closed group inside');
    await tapRow(tester, groupRow('hrm/Screening Hub/Exit Process'));
    expect(inMenu('Exit Interview'), findsOneWidget);
    await tapRow(tester, groupRow('hrm/Screening Hub'));
    expect(inMenu('Screening'), findsNothing);
    expect(inMenu('Exit Interview'), findsNothing);
    await finish(tester);
  });

  testWidgets('TMS stays a plain list; Sales & Marketing has its groups', (tester) async {
    await start(tester);
    await tapRow(tester, inMenu('TMS'));
    expect(inMenu('Raise a Ticket'), findsOneWidget);
    expect(inMenu('Closed Tickets'), findsOneWidget);
    await tapRow(tester, inMenu('SALES & MARKETING'));
    expect(inMenu('Digital Marketing'), findsOneWidget);
    expect(inMenu('Sales'), findsOneWidget);
    expect(inMenu('AI Video Studio'), findsNothing);
    await tapRow(tester, groupRow('sales_marketing/Digital Marketing'));
    expect(inMenu('AI Video Studio'), findsOneWidget);
    expect(inMenu('Social Media'), findsOneWidget);
    expect(inMenu('Budget Planning'), findsOneWidget);
    await tapRow(tester, groupRow('sales_marketing/Sales'));
    expect(inMenu('AT Leads'), findsOneWidget);
    expect(inMenu('AT Sales Dashboard'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('opening a page opens its groups, in view; they still close by hand', (tester) async {
    await start(tester, size: const Size(1600, 700));
    await goPage(tester, 'at_customer_database');
    expect(inMenu('Customer Database'), findsOneWidget);
    expect(inMenu('Customer Database').hitTestable(), findsOneWidget, reason: 'scrolled into view');
    expect(find.text('Sales & Marketing › Sales › AT Leads'), findsOneWidget, reason: 'under the title');

    await tapRow(tester, groupRow('sales_marketing/Sales/AT Leads'));
    expect(inMenu('Customer Database'), findsNothing);
    await tester.pump(const Duration(seconds: 61)); // the menu is read again
    await tick(tester);
    expect(inMenu('Customer Database'), findsNothing, reason: 'stays closed');

    await goPage(tester, 'hrm_exit_settlement');
    expect(inMenu('Settlement & Clearance').hitTestable(), findsOneWidget);
    await goPage(tester, 'at_customer_database');
    expect(inMenu('Customer Database'), findsOneWidget, reason: 'opening the page opens it again');
    await finish(tester);
  });

  testWidgets('limited staff: a group without an allowed page is not there', (tester) async {
    await start(tester, only: <String>{'hrm_attendance', 'hrm_exit_interview', 'raise_ticket'});
    await tapRow(tester, inMenu('HRM'));
    expect(inMenu('Attendance'), findsOneWidget);
    expect(inMenu('KPI'), findsNothing);
    expect(inMenu('Payroll'), findsNothing);
    await tapRow(tester, groupRow('hrm/Screening Hub'));
    expect(inMenu('Exit Process'), findsOneWidget);
    expect(inMenu('Onboarding'), findsNothing);
    expect(inMenu('SALES & MARKETING'), findsNothing);
    await finish(tester);
  });

  testWidgets('the search finds a page in a closed group, and only allowed ones', (tester) async {
    await start(tester, only: <String>{'hrm_exit_interview', 'hrm_attendance'});
    Future<void> search(String text) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tick(tester);
      await tester.enterText(find.byType(TextField).last, text);
      await tick(tester);
    }

    await search('payroll');
    expect(find.text('Payroll'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tick(tester);
    await search('exit interview');
    expect(find.textContaining('HRM › Screening Hub › Exit Process'), findsWidgets);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tick(tester);
    expect(inMenu('Exit Interview'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('groups are buttons that say open or closed, and work with the keyboard', (tester) async {
    final semantics = tester.ensureSemantics();
    await start(tester);
    await tapRow(tester, inMenu('HRM'));
    final row = groupRow('hrm/Screening Hub');
    expect(
      find.semantics.byLabel('Screening Hub').evaluate().single,
      isSemantics(label: 'Screening Hub', isButton: true, hasExpandedState: true, isExpanded: false, hasTapAction: true),
    );
    Focus.of(tester.element(find.descendant(of: row, matching: find.text('Screening Hub')))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tick(tester);
    expect(inMenu('Onboarding'), findsOneWidget);
    expect(find.semantics.byLabel('Screening Hub').evaluate().single, isSemantics(hasExpandedState: true, isExpanded: true));
    semantics.dispose();
    await finish(tester);
  });

  testWidgets('icons-only menu: the flyout has the same groups and stays open', (tester) async {
    await start(tester, size: const Size(800, 900));
    await goPage(tester, 'hrm_exit_interview');
    await tester.tap(find.byKey(const Key('nav-rail-group-common-hrm')));
    await tick(tester);
    expect(find.text('Exit Process'), findsOneWidget, reason: 'open at the current page');
    expect(find.text('KPQ'), findsNothing);
    await tapRow(tester, groupRow('hrm/KPI'));
    expect(find.text('KPQ'), findsOneWidget);
    await tapRow(tester, find.text('KPQ'));
    expect(groupRow('hrm/KPI'), findsNothing, reason: 'the flyout closes with the choice');
    expect(find.text('KPQ'), findsOneWidget, reason: 'the title of the opened page');
    await finish(tester);
  });

  for (final (name, size) in <(String, Size)>[
    ('computer', Size(1366, 768)),
    ('phone', Size(360, 740)),
  ]) {
    testWidgets('long names have three lines and stay on screen: $name', (tester) async {
      await start(tester, size: size);
      for (final (page, long) in <(String, String)>[
        ('wa_lead_qualifier', 'WLQ (WhatsApp Lead Qualifier)'),
        ('hrm_exit_settlement', 'Settlement & Clearance'),
        ('at_customer_database', 'Customer Database'),
      ]) {
        await goPage(tester, page);
        if (size.width < 600) {
          tester
              .firstState<ScaffoldState>(find.byWidgetPredicate((w) => w is Scaffold && w.drawer != null))
              .openDrawer();
          await tick(tester);
        }
        final text = find.byWidgetPredicate((w) => w is Text && w.data == long && w.maxLines == 3);
        expect(text.hitTestable(), findsOneWidget, reason: long);
        if (size.width < 600) {
          await tester.tapAt(Offset(size.width - 4, 400));
          await tick(tester);
        }
      }
      expect(tester.takeException(), isNull);
      await finish(tester);
    });
  }

  testWidgets('loading names the page, and nothing names Corporate Travels', (tester) async {
    await start(tester);
    await goPage(tester, 'hrm_screening_kpq');
    expect(find.text('Opening Screening KPQ...'), findsOneWidget);
    expect(find.textContaining('Corporate Travels'), findsNothing);
    expect(inMenu('Common modules'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('the icon colour is the same for everybody, white on the open page', (tester) async {
    Color iconOf(String title) => tester
        .widget<Icon>(find.descendant(
          of: find.ancestor(of: inMenu(title), matching: find.byType(Row)).first,
          matching: find.byType(Icon),
        ).first)
        .color!;
    await start(tester);
    await tapRow(tester, inMenu('HRM'));
    final attendance = iconOf('Attendance');
    expect(attendance, commonPageColor('hrm_attendance'));
    await goPage(tester, 'hrm_attendance');
    expect(iconOf('Attendance'), Colors.white);
    await finish(tester);
    await start(tester, only: <String>{'hrm_attendance', 'hrm_payroll'});
    await tapRow(tester, inMenu('HRM'));
    expect(iconOf('Attendance'), attendance);
    await finish(tester);
  });

  test('every page has its own readable colour, unlike the row next to it', () {
    double light(Color c) {
      double part(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      return 0.2126 * part(c.r) + 0.7152 * part(c.g) + 0.0722 * part(c.b);
    }

    double apart(Color a, Color b) => math.sqrt(
      math.pow(a.r - b.r, 2) + math.pow(a.g - b.g, 2) + math.pow(a.b - b.b, 2),
    );
    for (final (_, module, pages) in _all) {
      final colors = <Color>[for (final page in pages) commonPageColor(page.$1)];
      expect(colors.toSet().length, colors.length, reason: '$module: no colour twice');
      expect(colors, isNot(contains(commonPageColor('a new page'))), reason: '$module: none forgotten');
      for (final color in colors) {
        final contrast = (light(color) + 0.05) / (light(AbraSidebar.openGroupColor) + 0.05);
        expect(contrast, greaterThanOrEqualTo(4.5), reason: '$module $color');
      }
      for (var i = 1; i < colors.length; i++) {
        expect(apart(colors[i], colors[i - 1]), greaterThan(0.25), reason: '$module ${pages[i].$2}');
      }
    }
  });
}
