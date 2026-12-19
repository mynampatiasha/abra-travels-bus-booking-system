import 'package:admin_app/routing/admin_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'support/test_admin.dart';

void main() {
  testWidgets('Approvers: ticking a person saves only that list', (tester) async {
    final backend = FakeBackend(Persona.superAdmin);
    var selected = <String>[];
    Map<String, Object?> view() => <String, Object?>{
      for (final key in <String>['kyc', 'bank', 'sosL1', 'sosL2', 'sosL3'])
        key: <String, Object?>{
          'selected': key == 'bank' ? selected : <String>[],
          'people': <Object?>[
            <String, Object?>{'id': 'u1', 'name': 'Asha', 'phone': ''},
          ],
        },
    };
    backend.overrides['GET admin/approvers'] = (req) => FakeResponse.ok(view());
    Object? sent;
    backend.overrides['PUT admin/approvers'] = (req) {
      sent = req.body;
      selected = <String>['u1'];
      return FakeResponse.ok(view());
    };

    final app = TestAdmin.signedIn(backend);
    await app.pump(tester);
    await open(tester, AdminRoutes.approvers);

    expect(find.text('KYC approvers'), findsOneWidget);
    expect(find.text('Asha (no phone)'), findsWidgets);
    final chip = find.byKey(const Key('approver-bank-u1'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('approvers-save'));
    await tester.scrollUntilVisible(save, 300, scrollable: find.byType(Scrollable).last);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(sent, <String, Object?>{
      'bank': <String>['u1'],
    });
    expect(find.text('Approvers saved'), findsOneWidget);
  });
}
