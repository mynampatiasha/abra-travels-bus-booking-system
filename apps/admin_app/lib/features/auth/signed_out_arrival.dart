import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Corporate Travels opens `<this app>/#/sign-in?signed-out=1` when someone
/// signs out of its admin portal. The Abra Travels session of this browser
/// then ends too, so the Nexa.AI page really asks for the password again.
bool isSignedOutArrival(Uri address) {
  final page = Uri.tryParse(address.fragment);
  return page != null &&
      page.path == '/sign-in' &&
      page.queryParameters['signed-out'] == '1';
}

/// Whether this visit began with a sign-out in Corporate Travels. Read from
/// the address the app was opened with. Replaced in tests.
final signedOutArrivalProvider = Provider<bool>(
  (ref) => isSignedOutArrival(Uri.base),
);
