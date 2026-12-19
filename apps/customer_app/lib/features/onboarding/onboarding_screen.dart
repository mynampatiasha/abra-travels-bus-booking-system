import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../routing/app_routes.dart';

/// The first-launch welcome of the customer app: the customer HTML welcome
/// page and its tour (assets/images/customer_welcome.html), the same kind of
/// page the driver, admin and client portal apps show. A web view on phones,
/// an iframe in the browser.
///
/// "Sign in" and "Skip" on the page both lead to the language step, the last
/// step of the first launch, which marks the welcome as seen. After "Skip" it
/// opens Home; after "Sign in" it opens the sign-in screen
/// ([signInNextParameter]).
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  /// The HTML page shown.
  static const asset = 'assets/images/customer_welcome.html';

  /// Query parameter of the language step that says where "Continue" goes:
  /// [signInNextValue] for the sign-in screen, otherwise Home.
  static const signInNextParameter = 'next';
  static const signInNextValue = 'login';

  @override
  Widget build(BuildContext context) => AbraHtmlWelcome(
    asset: asset,
    onSignIn: () => context.go(
      '${AppRoutes.languageFirstLaunch}&$signInNextParameter=$signInNextValue',
    ),
    onSkip: () => context.go(AppRoutes.languageFirstLaunch),
  );
}
