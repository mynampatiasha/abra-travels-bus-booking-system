import 'package:admin_app/features/auth/first_password_screen.dart';
import 'package:admin_app/shell/admin_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_network/shared_network.dart';

import 'admin_app_test.dart' show seeded, tapOn;
import 'support/test_admin.dart';

void main() {
  testWidgets('a password made by someone else is replaced before anything opens', (tester) async {
    final server = seeded(Persona.superAdmin);
    var mustChange = true;
    Object? sent;
    server.overrides['GET me'] = (_) => FakeResponse.ok(<String, Object?>{
      'user': <String, Object?>{...Persona.superAdmin.userJson, 'mustChangePassword': mustChange},
      'session': <String, Object?>{'id': 'session-1', 'mfaEnrollmentRequired': false},
    });
    server.overrides['POST me/password'] = (request) {
      sent = request.body;
      if ((request.body! as Map)['currentPassword'] != 'given-password') {
        return FakeResponse.error(401, 'INVALID_CREDENTIALS');
      }
      mustChange = false;
      return FakeResponse.ok(<String, Object?>{'otherSessionsSignedOut': 0});
    };
    await TestAdmin.signedIn(server).pump(tester);
    await tester.pumpAndSettle();
    expect(find.byType(FirstPasswordScreen), findsOneWidget);
    expect(find.byType(AdminShell), findsNothing);

    Future<void> fill(String current, String next, String again) async {
      await tester.enterText(find.byType(TextField).at(0), current);
      await tester.enterText(find.byType(TextField).at(1), next);
      await tester.enterText(find.byType(TextField).at(2), again);
      await tapOn(tester, find.text('Save password'));
      await tester.pumpAndSettle();
    }

    await fill('given-password', 'short', 'short');
    expect(find.textContaining('at least 10 characters.'), findsOneWidget);
    await fill('given-password', 'my-own-password', 'my-own-passw0rd');
    expect(find.textContaining('not the same'), findsOneWidget);
    expect(sent, isNull);
    await fill('wrong', 'my-own-password', 'my-own-password');
    expect(find.textContaining('not right'), findsOneWidget);
    expect(find.byType(AdminShell), findsNothing);

    await fill('given-password', 'my-own-password', 'my-own-password');
    expect(find.byType(FirstPasswordScreen), findsNothing);
  });

  testWidgets('an account with its own password is not asked', (tester) async {
    await TestAdmin.signedIn(seeded(Persona.superAdmin)).pump(tester);
    await tester.pumpAndSettle();
    expect(find.byType(FirstPasswordScreen), findsNothing);
  });
}
