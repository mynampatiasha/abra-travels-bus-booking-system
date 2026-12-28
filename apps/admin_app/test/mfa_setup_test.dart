import 'package:admin_app/shell/admin_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_network/shared_network.dart';

import 'admin_app_test.dart' show chooseAbraTravels, seeded, signIn, tapOn;
import 'support/test_admin.dart';

void main() {
  testWidgets('a staff account sets up two-step verification and gets in', (
    tester,
  ) async {
    final server = seeded(Persona.superAdmin)..mfaEnrollmentRequired = true;
    server.overrides['POST me/mfa/totp/enroll'] = (_) => FakeResponse.ok(
      <String, Object?>{
        'secret': 'TESTSECRET',
        'keyUri': 'otpauth://totp/Abra:test?secret=TESTSECRET',
      },
    );
    server.overrides['POST me/mfa/totp/activate'] = (request) {
      final body = request.body! as Map;
      if (body['code'] != '123456') {
        return FakeResponse.error(401, 'MFA_INVALID');
      }
      server.mfaEnrollmentRequired = false;
      return FakeResponse.ok(<String, Object?>{
        'recoveryCodes': <String>['AAAA-BBBB', 'CCCC-DDDD'],
      });
    };
    server.overrides['POST auth/refresh'] = (_) =>
        FakeResponse.ok(Persona.superAdmin.sessionJson());

    final app = TestAdmin(server);
    await app.pump(tester);
    await signIn(tester);

    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('TESTSECRET'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '000000');
    await tapOn(tester, find.text('Turn on and continue'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.byType(AdminShell), findsNothing);

    await tester.enterText(find.byType(TextField), '123456');
    await tapOn(tester, find.text('Turn on and continue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('AAAA-BBBB'), findsOneWidget);
    expect(find.byType(AdminShell), findsNothing);

    await tapOn(tester, find.text('I have saved them, continue'));
    await tester.pumpAndSettle();
    await chooseAbraTravels(tester);
    expect(find.byType(AdminShell), findsOneWidget);
  });
}
