import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ui/shared_ui.dart';

/// The welcome page is an HTML file shown in a web view (phones) or an iframe
/// (browsers). A widget test has neither, so these helpers stand in for the
/// page: they do exactly what its "signin" / "skip" message does in the app.
/// The HTML side (that its buttons send those messages) is covered by
/// packages/shared_ui/test/html_welcome_pages_test.dart.
Finder get htmlWelcome => find.byType(AbraHtmlWelcome);

/// The asset the welcome page on screen loads.
String htmlWelcomeAsset(WidgetTester tester) => tester.widget<AbraHtmlWelcome>(htmlWelcome).asset;

/// The person pressed "Sign in" on the HTML welcome page.
Future<void> welcomeSignIn(WidgetTester tester) async {
  tester.widget<AbraHtmlWelcome>(htmlWelcome).onSignIn();
  await tester.pumpAndSettle();
}

/// The person pressed "Skip" on the HTML welcome page.
Future<void> welcomeSkip(WidgetTester tester) async {
  final page = tester.widget<AbraHtmlWelcome>(htmlWelcome);
  (page.onSkip ?? page.onSignIn)();
  await tester.pumpAndSettle();
}

/// What the app tells the HTML page to show now: which view (`signin`, `mfa`,
/// `pick`, `welcome`) and the `error` or `notice` text on it.
Future<Map<String, Object?>> htmlPageState(WidgetTester tester) async {
  final page = tester.widget<AbraHtmlWelcome>(htmlWelcome);
  var state = <String, Object?>{};
  page.controller!.attach((message) => state = message);
  page.onMessage?.call(<String, dynamic>{'type': 'abra_welcome', 'action': 'ready'});
  await tester.pump();
  page.controller!.detach();
  return state;
}

/// Sends a message from the HTML page into Flutter's [AbraHtmlWelcome.onMessage].
Future<void> htmlSend(
  WidgetTester tester,
  Map<String, dynamic> message, {
  bool settle = true,
}) async {
  tester.widget<AbraHtmlWelcome>(htmlWelcome).onMessage?.call(message);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
}
