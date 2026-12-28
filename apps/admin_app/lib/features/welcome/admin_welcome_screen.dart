import 'package:flutter/material.dart';

import 'nexa_auth_html_view.dart';

/// Welcome + tour for the Admin app, shown from admin_welcome.html.
/// "Sign in" and "Skip" both lead to sign-in.
class AdminWelcomeScreen extends StatelessWidget {
  const AdminWelcomeScreen({this.from, super.key});

  /// The page the person was heading to; kept through sign-in.
  final String? from;

  @override
  Widget build(BuildContext context) =>
      NexaAuthHtmlView(initialView: 'welcome', from: from);
}
