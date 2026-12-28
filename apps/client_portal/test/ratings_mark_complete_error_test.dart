import 'dart:async';

import 'package:client_portal/routing/portal_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_ui/shared_ui.dart';

import 'support/test_portal.dart';

void main() {
  final manager = Persona(
    name: Persona.owner.name,
    userType: Persona.owner.userType,
    roleKey: Persona.owner.roleKey,
    operatorId: Persona.owner.operatorId,
    permissions: <String>{
      ...Persona.owner.permissions,
      PermissionKeys.ratingsRead,
      PermissionKeys.ratingsManage,
    },
  );

  testWidgets(
    'Mark complete shows error, keeps note, and retries',
    (tester) async {
      var calls = 0;
      var shouldFail = true;
      final backend = FakeBackend(manager);
      backend.overrides['GET client/ratings'] = (_) => FakeResponse.ok(
        <String, Object?>{
          'summary': <String, Object?>{
            'average': 2.0,
            'total': 1,
            'breakdown': {'5': 0, '4': 0, '3': 0, '2': 1, '1': 0},
          },
          'items': <Object?>[
            <String, Object?>{
              'id': 'r1',
              'bookingId': 'b1',
              'pnr': 'ABR123',
              'operatorName': 'Sunrise Coaches',
              'routeName': 'Hyd -> Blr',
              'customerName': 'Ravi',
              'customerPhone': '9999999999',
              'stars': 2,
              'tags': <String>[],
              'comment': 'AC was not cooling',
              'followUpStatus': 'PENDING',
              'createdAt': '2026-12-20T10:00:00.000Z',
            },
          ],
          'total': 1,
        },
      );
      backend.overrides['PATCH client/ratings/r1/complete'] = (_) {
        calls += 1;
        if (shouldFail) {
          return FakeResponse.error(
            400,
            'VALIDATION_FAILED',
            message: 'Server unavailable',
          );
        }
        return FakeResponse.ok(<String, Object?>{
          'id': 'r1',
          'followUpStatus': 'COMPLETED',
        });
      };

      final app = TestPortal.signedIn(backend);
      await app.pump(tester);
      await open(tester, PortalRoutes.ratings);
      await settle(tester);

      await tester.tap(find.text('Mark complete'));
      await settle(tester);

      // Type a note and click confirm while backend fails.
      await tester.enterText(find.byType(TextField).last, 'Called customer');
      await tester.tap(find.byKey(const Key('rating-confirm-complete')));
      await settle(tester);

      expect(calls, 1);
      expect(find.textContaining('Server unavailable'), findsOneWidget);
      // Note is preserved in the open dialog.
      expect(find.text('Called customer'), findsOneWidget);

      // Retry now succeeds and closes the dialog.
      shouldFail = false;
      await tester.tap(find.byKey(const Key('rating-confirm-complete')));
      await settle(tester);

      expect(calls, 2);
      expect(find.byKey(const Key('rating-confirm-complete')), findsNothing);
    },
  );

  testWidgets('Mark complete disables confirm button while request is in flight', (
    tester,
  ) async {
    var calls = 0;
    final completer = Completer<void>();

    final labels = AbraRatingsLabels(
      averageTitle: 'Average rating',
      noRatingsYet: 'No ratings yet',
      ratingsCount: (c) => '$c ratings',
      fromDate: 'From',
      toDate: 'To',
      clearFilters: 'Clear',
      emptyTitle: 'Empty',
      emptyMessage: 'None',
      viewAction: 'View',
      markCompleteAction: 'Mark complete',
      followUpCompleted: 'Completed',
      followUpPending: 'Follow-up pending',
      followUpDialogTitle: 'Complete follow-up',
      followUpNoteLabel: 'Note',
      confirmComplete: 'Confirm',
      cancel: 'Cancel',
      close: 'Close',
      customerLabel: 'Customer',
      pnrLabel: 'PNR',
      commentLabel: 'Comment',
      noteLabel: 'Note',
      allStarsFilter: 'All',
      tagLabels: const {},
    );

    final data = AbraRatingsPageData(
      summary: const AbraRatingsSummary(
        average: 2.0,
        total: 1,
        breakdown: {5: 0, 4: 0, 3: 0, 2: 1, 1: 0},
      ),
      items: [
        AbraRatingItem(
          id: 'r1',
          bookingId: 'b1',
          pnr: 'ABR123',
          operatorName: 'Sunrise Coaches',
          routeName: 'Hyd -> Blr',
          customerName: 'Ravi',
          customerPhone: '9999999999',
          stars: 2,
          tags: const [],
          comment: 'Late',
          followUpStatus: 'PENDING',
          createdAt: DateTime.utc(2026, 12, 20),
        ),
      ],
      total: 1,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AbraRatingsBoard(
            data: data,
            labels: labels,
            canManage: true,
            fromDate: null,
            toDate: null,
            selectedStar: null,
            onPickDateRange: () async {},
            onSelectStar: (_) {},
            onClearFilters: () {},
            onMarkComplete: (_, _) {
              calls += 1;
              return completer.future;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mark complete'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('rating-confirm-complete')));
    await tester.pump();
    // Second tap while in flight should be ignored.
    await tester.tap(find.byKey(const Key('rating-confirm-complete')));
    await tester.pump();

    expect(calls, 1);

    completer.complete();
    await tester.pumpAndSettle();
  });
}
