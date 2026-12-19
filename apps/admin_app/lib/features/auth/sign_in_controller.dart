import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';
import 'package:shared_core/shared_core.dart';
import 'package:shared_models/shared_models.dart';

import '../../app/providers.dart';
import '../../l10n/admin_strings.dart';
import '../portal/portal_choice.dart';

@immutable
class SignInState {
  const SignInState({
    this.isBusy = false,
    this.challenge,
    this.messageKey,
    this.failure,
  });

  final bool isBusy;

  /// Set while the second step (two-step verification) is pending.
  final MfaChallenge? challenge;

  /// Message key of a problem the user can act on.
  final String? messageKey;

  /// A failure without a specific message (connection, server).
  final AppFailure? failure;

  bool get needsSecondStep => challenge != null;
}

final signInControllerProvider =
    NotifierProvider<SignInController, SignInState>(SignInController.new);

/// Staff sign-in: password, then two-step verification when the account has
/// it. The shared session manager stores the session; the router then
/// leaves the sign-in screen. Passwords and codes are never kept or logged.
class SignInController extends Notifier<SignInState> {
  @override
  SignInState build() => const SignInState();

  Future<void> signIn(String email, String password) async {
    if (state.isBusy) return;
    state = const SignInState(isBusy: true);
    // One admin sign-in: after this sign-in the admin may be asked which system to open.
    // Set before signing in so the choice is ready when the session is.
    ref.read(portalChoicePendingProvider.notifier).set(true);
    try {
      final result = await ref
          .read(sessionManagerProvider)
          .signInWithPassword(identifier: email.trim(), password: password);
      if (!ref.mounted) return;
      state = switch (result) {
        MfaChallenge() => SignInState(challenge: result),
        AuthenticatedSession() => const SignInState(),
      };
    } on AppException catch (exception) {
      if (!ref.mounted) return;
      ref.read(portalChoicePendingProvider.notifier).set(false);
      final failure = exception.failure;
      // Not an Abra Travels admin: maybe an admin of Corporate travels (Fleet) only.
      if (failure is ApiFailure &&
          failure.code == ApiErrorCodes.invalidCredentials &&
          email.contains('@') &&
          await _openFleetOnly(email.trim(), password)) {
        return;
      }
      if (ref.mounted) state = _failed(failure, null);
    }
  }

  /// Asks the server whether this email and password are a Corporate travels
  /// admin, and if so opens it. Any problem means "no": the normal sign-in
  /// error is shown.
  Future<bool> _openFleetOnly(String email, String password) async {
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final response = await client.post(
        'auth/portal/fleet-only',
        body: <String, Object?>{'identifier': email, 'password': password},
        authenticated: false,
      );
      final data = response.data;
      final url = data is Map ? data['url'] : null;
      final uri = url is String ? Uri.tryParse(url) : null;
      if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
        return false;
      }
      return await ref.read(portalUrlOpenerProvider)(uri);
    } on Object {
      return false;
    }
  }

  /// Completes the sign-in with a code from the authenticator app, or with
  /// a recovery code.
  Future<void> verify({String? code, String? recoveryCode}) async {
    final challenge = state.challenge;
    if (challenge == null || state.isBusy) return;
    state = SignInState(isBusy: true, challenge: challenge);
    try {
      await ref
          .read(sessionManagerProvider)
          .completeMfa(challenge, code: code, recoveryCode: recoveryCode);
      if (ref.mounted) state = const SignInState();
    } on AppException catch (exception) {
      if (!ref.mounted) return;
      final failure = exception.failure;
      // The challenge itself has expired: start again from the password.
      final expired =
          failure is ApiFailure &&
          failure.isUnauthenticated &&
          failure.code != ApiErrorCodes.mfaInvalid;
      state = _failed(failure, expired ? null : challenge);
    }
  }

  void backToPassword() {
    ref.read(portalChoicePendingProvider.notifier).set(false);
    state = const SignInState();
  }

  SignInState _failed(AppFailure failure, MfaChallenge? challenge) {
    final key = failure is ApiFailure
        ? switch (failure.code) {
            ApiErrorCodes.invalidCredentials ||
            ApiErrorCodes.validationFailed =>
              AdminStrings.signInErrorCredentials,
            ApiErrorCodes.accountLocked ||
            ApiErrorCodes.rateLimited => AdminStrings.signInErrorLocked,
            ApiErrorCodes.accountDisabled => AdminStrings.signInErrorDisabled,
            ApiErrorCodes.mfaInvalid => AdminStrings.mfaErrorInvalid,
            _ when failure.isUnauthenticated => AdminStrings.mfaErrorInvalid,
            _ => null,
          }
        : null;
    return SignInState(
      challenge: challenge,
      messageKey: key,
      failure: key == null ? failure : null,
    );
  }
}
