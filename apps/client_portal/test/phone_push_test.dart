import 'package:client_portal/bootstrap/app_dependencies.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_core/shared_core.dart';
import 'package:shared_notifications/shared_notifications.dart';

void main() {
  testWidgets('phone notifications are on, and stay quiet without the Firebase file', (tester) async {
    const storage = MethodChannel('plugins.flutter.io/shared_preferences');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      storage,
      (call) async => call.method == 'getAll' ? <String, Object>{} : true,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(storage, null),
    );
    await tester.runAsync(() async {
      final dependencies = await AppDependencies.create(
        config: AppConfig(
          environment: AppEnvironment.test,
          appKind: AppKind.operator,
          apiBaseUrl: Uri.parse('http://localhost:1'),
          clientType: ClientType.mobile,
        ),
        logger: DeveloperLogger(),
      );
      expect(dependencies.notifications.pushAvailable, isTrue);
      dependencies.notifications.dispose();
      // No Firebase file in a test: push says so instead of failing
      expect(await FirebaseDevicePush().permission(), PushPermission.unsupported);
      expect(await FirebaseDevicePush().enable(), isNull);
    });
  });
}
