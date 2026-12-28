import 'package:flutter/material.dart';

import '../welcome/nexa_auth_html_view.dart';

/// Shown after sign-in (and via "Switch system" in the account menu) to
/// choose between Corporate Travels (Fleet) and Abra Travels, hosted in
/// `admin_welcome.html`. Always shown after a valid sign-in, even when only
/// one entity is available.
class ChooseSystemScreen extends StatelessWidget {
  const ChooseSystemScreen({this.from, super.key});

  /// The page asked for before signing in; opened once Abra Travels is chosen.
  final String? from;

  @override
  Widget build(BuildContext context) =>
      NexaAuthHtmlView(initialView: 'pick', from: from);
}
