import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The welcome pages of the four apps are HTML files. A widget test cannot run
/// them, so this checks the part the apps depend on: every page sends the
/// "signin" and "skip" messages through the bridge AbraHtmlWelcome listens on
/// (the AbraBridge channel in a phone web view, postMessage in a browser).
/// The look of the pages is checked in a browser, at phone and desktop sizes.
void main() {
  const pages = <String, String>{
    'driver': '../../apps/driver_app/assets/images/driver_welcome.html',
    'customer': '../../apps/customer_app/assets/images/customer_welcome.html',
    'client': '../../apps/client_portal/assets/images/client_welcome.html',
  };

  for (final MapEntry(key: app, value: path) in pages.entries) {
    group('$app welcome page', () {
      late String html;
      setUpAll(() => html = File(path).readAsStringSync());

      test('sends the abra_welcome message with its app name', () {
        expect(html, contains('type:"abra_welcome"'));
        expect(html, contains('const APP="$app"'));
      });

      test('uses the phone web view channel and the browser iframe message', () {
        expect(html, contains('window.AbraBridge.postMessage(m)'));
        expect(html, contains('window.parent.postMessage(m,"*")'));
      });

      test('has a Sign in and a Skip action', () {
        expect(html, matches(RegExp(r'''["']signin["']''')));
        expect(html, matches(RegExp(r'''["']skip["']''')));
      });
    });
  }

  // The admin page has its own sign-in form, so it speaks another set of messages.
  group('admin welcome page', () {
    late String html;
    setUpAll(() => html = File('../../apps/admin_app/assets/images/admin_welcome.html').readAsStringSync());

    test('sends abra_welcome messages to the phone web view and the browser host', () {
      expect(html, contains("type:'abra_welcome'"));
      expect(html, contains('window.AbraBridge.postMessage(msg)'));
    });

    test('sends the sign-in details only to its own site', () {
      expect(html, contains("action:'submit_login'"));
      expect(html, contains('window.parent.postMessage(msg,window.location.origin)'));
      expect(html, isNot(contains('postMessage(msg,"*")')));
      expect(html, isNot(contains("postMessage(msg,'*')")));
    });
  });
}
