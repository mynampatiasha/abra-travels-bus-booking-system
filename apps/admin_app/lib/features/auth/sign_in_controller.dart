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
    this.customMessage,
    this.failure,
  });

  final bool isBusy;

  /// Set while the second step (two-step verification) is pending.
  final MfaChallenge? challenge;

  /// Message key of a problem the user can act on.
  final String? messageKey;

  /// Plain message shown on sign-in (e.g. after a single-use Fleet ticket fails).
  final String? customMessage;

  /// A failure without a specific message (connection, server).
  final AppFailure? failure;

  bool get needsSecondStep => challenge != null;
}

/// What Corporate travels (Fleet) said about an email and password.
/// [offline]: it could not be reached, so nothing is known about them.
enum _FleetAnswer { accepted, refused, offline }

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
    ref.read(fleetOnlyTicketProvider.notifier).set(null);
    // One admin sign-in: after this sign-in the admin is asked which entity to open.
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
      // Locked/disabled Abra accounts never fall through to Fleet.
      if (failure is ApiFailure &&
          failure.code == ApiErrorCodes.invalidCredentials &&
          email.contains('@')) {
        final fleet = await _startFleetOnly(email.trim(), password);
        if (!ref.mounted) return;
        if (fleet != _FleetAnswer.refused) {
          state = fleet == _FleetAnswer.accepted
              ? const SignInState()
              : const SignInState(
                  messageKey: AdminStrings.signInErrorFleetOffline,
                );
          return;
        }
      }
      if (ref.mounted) state = _failed(failure, null);
    }
  }

  /// Asks the server whether this email and password are a Corporate travels
  /// admin, and if so stores a short-lived single-use ticket so "Select an
  /// entity" can be shown before launching Fleet.
  Future<_FleetAnswer> _startFleetOnly(String email, String password) async {
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final response = await client.post(
        'auth/portal/fleet-only',
        body: <String, Object?>{'identifier': email, 'password': password},
        authenticated: false,
      );
      final data = response.data;
      final ticket = data is Map ? data['ticket'] : null;
      final resolvedEmail = data is Map && data['email'] is String
          ? data['email'] as String
          : email;
      if (ticket is! String || ticket.isEmpty) {
        return _FleetAnswer.refused;
      }
      ref
          .read(fleetOnlyTicketProvider.notifier)
          .set(FleetOnlyTicket(ticket: ticket, email: resolvedEmail));
      return _FleetAnswer.accepted;
    } on AppException catch (exception) {
      final failure = exception.failure;
      return failure is ApiFailure &&
              failure.code == ApiErrorCodes.serviceUnavailable
          ? _FleetAnswer.offline
          : _FleetAnswer.refused;
    } on Object {
      return _FleetAnswer.refused;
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
    ref.read(fleetOnlyTicketProvider.notifier).set(null);
    state = const SignInState();
  }

  void requireReSignIn(String message) {
    ref.read(portalChoicePendingProvider.notifier).set(false);
    ref.read(fleetOnlyTicketProvider.notifier).set(null);
    state = SignInState(customMessage: message);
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
