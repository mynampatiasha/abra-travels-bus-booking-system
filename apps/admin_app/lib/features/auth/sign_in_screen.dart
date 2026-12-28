import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../welcome/nexa_auth_html_view.dart';

/// Shown while the stored session is checked; offers a retry when the
/// server cannot be reached.
class StartupScreen extends ConsumerWidget {
  const StartupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failure = ref.watch(startupProvider);
    return Scaffold(
      body: failure == null
          ? const AbraBrandSurface(child: AbraLoadingView(onDark: true))
          : AbraFailureView(
              failure: failure,
              onRetry: ref.read(startupProvider.notifier).restore,
            ),
    );
  }
}

/// Staff sign-in: email and password, then the two-step verification code
/// when the account uses it, hosted in `admin_welcome.html`.
class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const NexaAuthHtmlView(initialView: 'signin');
}
