import 'package:admin_app/features/settings/admin_feature_flags_page.dart';
import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ui/shared_ui.dart';

import 'support/test_admin.dart';

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await settle(tester);
  await tester.ensureVisible(finder);
  await settle(tester);
  await tester.tap(finder);
  await settle(tester);
}

Future<TestAdmin> openFeatureFlags(
  WidgetTester tester,
  Persona persona, {
  void Function(FakeBackend backend)? prepare,
}) async {
  final backend = FakeBackend(persona);
  prepare?.call(backend);
  final app = TestAdmin.signedIn(backend);
  await app.pump(tester, size: const Size(1440, 1000));
  await open(tester, AdminRoutes.featureFlags);
  return app;
}

/// Picks [day] of this month and a time in the box labelled [label].
Future<void> pickMoment(
  WidgetTester tester,
  String label, {
  required int day,
  required String hour,
  required String minute,
}) async {
  await tapOn(tester, find.widgetWithText(TextField, label));
  await tapOn(
    tester,
    find.descendant(of: find.byType(DatePickerDialog), matching: find.text('$day')),
  );
  await tapOn(tester, find.text('OK'));
  await tapOn(tester, find.byIcon(Icons.keyboard_outlined));
  final parts = find.descendant(
    of: find.byType(TimePickerDialog),
    matching: find.byType(TextFormField),
  );
  await tester.enterText(parts.first, hour);
  await tester.enterText(parts.last, minute);
  await tapOn(tester, find.text('OK'));
}

void main() {
  group('Feature flags and maintenance', () {
    testWidgets('a Super Admin sees flags with status badges and maintenance scopes', (
      tester,
    ) async {
      await openFeatureFlags(tester, Persona.superAdmin);

      expect(locationOf(tester), AdminRoutes.featureFlags);
      // The page title is in the top bar; the page has no second heading.
      expect(find.byType(AdminFeatureFlagsPage), findsOneWidget);
      expect(find.text('Feature flags'), findsWidgets);
      expect(find.widgetWithText(SwitchListTile, 'Live tracking'), findsOneWidget);
      expect(find.text('Active'), findsWidgets);
      expect(find.text('Disabled'), findsWidgets);
      expect(find.text('Maintenance mode'), findsOneWidget);
      expect(
        find.text(
          'Staff with the maintenance permission can always sign in, so nobody gets locked out.',
        ),
        findsOneWidget,
      );
      expect(find.text('Global maintenance (All apps & APIs)'), findsOneWidget);
      expect(find.text('Save message and schedule'), findsOneWidget);
    });

    testWidgets('toggling a feature flag opens confirmation dialog and updates on submit', (
      tester,
    ) async {
      final app = await openFeatureFlags(tester, Persona.superAdmin);

      // Find switch for 'WhatsApp chatbot' (initial value is false)
      final chatbotTile = find.widgetWithText(SwitchListTile, 'WhatsApp chatbot');
      expect(chatbotTile, findsOneWidget);

      await tapOn(tester, find.descendant(of: chatbotTile, matching: find.byType(Switch)));
      expect(find.text('Turn on WhatsApp chatbot'), findsOneWidget);
      expect(
        find.text('Customers get this feature on their next app refresh.'),
        findsOneWidget,
      );

      // Confirm dialog button
      await tapOn(tester, find.widgetWithText(ElevatedButton, 'Turn on'));

      final requests = app.requestsTo('admin/feature-flags/whatsapp_chatbot', 'PUT');
      expect(requests, hasLength(1));
      expect((requests.single.body as Map)['on'], isTrue);
      expect(find.text('WhatsApp chatbot is now enabled.'), findsOneWidget);
    });

    testWidgets('toggling global maintenance shows confirmation dialog and sends PUT', (
      tester,
    ) async {
      final app = await openFeatureFlags(tester, Persona.superAdmin);

      final globalTile = find.widgetWithText(
        SwitchListTile,
        'Global maintenance (All apps & APIs)',
      );
      expect(globalTile, findsOneWidget);

      await tapOn(tester, find.descendant(of: globalTile, matching: find.byType(Switch)));
      expect(find.text('Global maintenance'), findsOneWidget);
      expect(
        find.text(
          'Customer, operator and partner apps stop working. Admin staff still get in.',
        ),
        findsOneWidget,
      );

      await tapOn(tester, find.widgetWithText(ElevatedButton, 'Turn on'));

      final requests = app.requestsTo('admin/maintenance', 'PUT');
      expect(requests, hasLength(1));
      expect((requests.single.body as Map)['scopes'], {'global': true});
      expect(find.text('Global maintenance mode enabled.'), findsOneWidget);
      expect(find.text('On'), findsOneWidget);
    });

    testWidgets('toggling a scope updates maintenance directly', (tester) async {
      final app = await openFeatureFlags(tester, Persona.superAdmin);

      final customerTile = find.widgetWithText(
        SwitchListTile,
        'Customer app maintenance',
      );
      expect(customerTile, findsOneWidget);

      await tapOn(tester, find.descendant(of: customerTile, matching: find.byType(Switch)));

      final requests = app.requestsTo('admin/maintenance', 'PUT');
      expect(requests, hasLength(1));
      expect((requests.single.body as Map)['scopes'], {'customer': true});
      expect(find.text('Customer app maintenance enabled.'), findsOneWidget);
    });

    testWidgets('saving schedule validates that ends is after starts', (tester) async {
      final app = await openFeatureFlags(tester, Persona.superAdmin);

      await pickMoment(tester, 'Starts', day: 15, hour: '10', minute: '00');
      await pickMoment(tester, 'Ends', day: 10, hour: '10', minute: '00');
      await tapOn(tester, find.text('Save message and schedule'));

      expect(find.text('End must be after start'), findsOneWidget);
      expect(app.requestsTo('admin/maintenance', 'PUT'), isEmpty);
    });

    testWidgets('a schedule is picked in India time and sent as the exact moment', (tester) async {
      final app = await openFeatureFlags(tester, Persona.superAdmin);

      await tester.enterText(
        find.widgetWithText(TextField, 'Message customers see'),
        'Scheduled upgrade on Saturday midnight.',
      );
      await pickMoment(tester, 'Starts', day: 10, hour: '10', minute: '00');
      await pickMoment(tester, 'Ends', day: 15, hour: '01', minute: '30');
      await tapOn(tester, find.text('Save message and schedule'));

      final requests = app.requestsTo('admin/maintenance', 'PUT');
      expect(requests, hasLength(1));
      final body = requests.single.body as Map;
      final month = DateTime.now().toString().substring(0, 7);
      expect(body['message'], 'Scheduled upgrade on Saturday midnight.');
      // 10:00 in India is 04:30 UTC; 01:30 in India is 20:00 UTC the day before.
      expect(body['from'], '$month-10T04:30:00.000Z');
      expect(body['to'], '$month-14T20:00:00.000Z');
      expect(find.text('Saved'), findsOneWidget);
      // The boxes still show the India time that was picked.
      expect(find.text('$month-10 10:00'), findsOneWidget);
      expect(find.text('$month-15 01:30'), findsOneWidget);
    });

    testWidgets('an administrator without settings.update has read-only access', (
      tester,
    ) async {
      final app = await openFeatureFlags(tester, Persona.admin);

      expect(locationOf(tester), AdminRoutes.featureFlags);
      // Save button should not be present
      expect(find.text('Save message and schedule'), findsNothing);

      // Switches are disabled (onChanged is null)
      final switches = tester.widgetList<Switch>(find.byType(Switch));
      for (final s in switches) {
        expect(s.onChanged, isNull);
      }
      expect(app.requestsTo('admin/feature-flags/live_tracking', 'PUT'), isEmpty);
    });

    testWidgets('a user without settings.read cannot open feature flags and sees forbidden', (
      tester,
    ) async {
      final app = await openFeatureFlags(tester, Persona.support);

      // Permission gate shows forbidden state, feature flags card is not displayed
      expect(find.byType(AbraStateView), findsOneWidget);
      expect(find.text('Message customers see'), findsNothing);
      expect(app.requestsTo('admin/feature-flags'), isEmpty);
    });
  });
}
