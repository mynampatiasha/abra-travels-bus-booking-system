import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_authentication/shared_authentication.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/failure_text.dart';
import '../../l10n/admin_strings.dart';
import '../../routing/admin_routes.dart';
import '../auth/sign_in_controller.dart';
import '../portal/portal_choice.dart';

/// Hosts `assets/images/admin_welcome.html` and connects its two-way JSON
/// bridge to [SignInController], [portalSystemsProvider], and
/// [fleetOnlyTicketProvider].
///
/// The HTML page is presentation-only; all real authentication and session
/// management runs in Flutter.
class NexaAuthHtmlView extends ConsumerStatefulWidget {
  const NexaAuthHtmlView({
    required this.initialView,
    this.from,
    super.key,
  });

  /// Initial view inside `admin_welcome.html`: `'welcome'`, `'signin'`, or `'pick'`.
  final String initialView;
  final String? from;

  @override
  ConsumerState<NexaAuthHtmlView> createState() => _NexaAuthHtmlViewState();
}

class _NexaAuthHtmlViewState extends ConsumerState<NexaAuthHtmlView> {
  final AbraHtmlWelcomeController _html = AbraHtmlWelcomeController();
  bool _htmlReady = false;
  bool _inAuthFlow = false;
  bool _launching = false;
  String? _launchError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.initialView == 'pick') {
        _syncState();
      }
    });
  }

  void _syncState() {
    if (!mounted) return;
    final l10n = AbraLocalizations.of(context);
    final signInState = ref.read(signInControllerProvider);
    final authState = ref.read(authStateProvider);
    final access = ref.read(accessProvider);
    final fleetTicket = ref.read(fleetOnlyTicketProvider);

    if (signInState.needsSecondStep) {
      final err = _errorMessage(l10n, signInState);
      _html.send(<String, Object?>{
        'type': 'abra_welcome_state',
        'view': 'mfa',
        'busy': signInState.isBusy,
        if (err != null) 'error': err,
      });
      return;
    }

    if (fleetTicket != null) {
      _html.send(<String, Object?>{
        'type': 'abra_welcome_state',
        'view': 'pick',
        'email': fleetTicket.email,
        'entities': const <String>['FLEET'],
        'busy': _launching,
        if (_launching) 'opening': 'FLEET',
        if (_launchError != null) 'launchError': _launchError,
      });
      return;
    }

    if (access.level == AccessLevel.granted) {
      if (widget.initialView != 'pick') {
        // Already authenticated and transitioning to /choose-system: never
        // flash the welcome page in between.
        return;
      }
      final systemsAsync = ref.read(portalSystemsProvider);
      if (systemsAsync.isLoading && !systemsAsync.hasValue) {
        // Keeps the loading sign up; the home page must not show meanwhile.
        _html.send(const <String, Object?>{
          'type': 'abra_welcome_state',
          'view': 'loading',
        });
        return;
      }
      final list = systemsAsync.value ?? const <PortalSystem>[PortalSystem.abraTravels];
      final entities = <String>[
        if (list.contains(PortalSystem.fleet)) 'FLEET',
        if (list.contains(PortalSystem.abraTravels)) 'ABRA_TRAVELS',
      ];
      final email = access.user?.email ?? '';
      _html.send(<String, Object?>{
        'type': 'abra_welcome_state',
        'view': 'pick',
        'email': email,
        'entities': entities,
        'busy': _launching,
        if (_launching) 'opening': 'FLEET',
        if (_launchError != null) 'launchError': _launchError,
      });
      return;
    }

    if (widget.initialView == 'welcome' &&
        !_inAuthFlow &&
        !signInState.isBusy &&
        signInState.messageKey == null &&
        signInState.customMessage == null &&
        signInState.failure == null) {
      _html.send(<String, Object?>{
        'type': 'abra_welcome_state',
        'view': 'welcome',
      });
      return;
    }

    final sessionEnded =
        authState == const AuthSignedOut(SignedOutReason.sessionExpired);
    final err = _errorMessage(l10n, signInState);
    _html.send(<String, Object?>{
      'type': 'abra_welcome_state',
      'view': 'signin',
      'busy': signInState.isBusy,
      if (sessionEnded && err == null)
        'notice': l10n.text(AdminStrings.sessionEndedNotice),
      if (err != null) 'error': err,
    });
  }

  String? _errorMessage(AbraLocalizations l10n, SignInState s) {
    if (s.customMessage != null) return s.customMessage;
    if (s.messageKey != null) return l10n.text(s.messageKey!);
    if (s.failure != null) return failureText(l10n, s.failure!);
    return null;
  }

  Future<void> _onMessage(Map<String, dynamic> data) async {
    final action = data['action'];
    if (action == 'ready') {
      _htmlReady = true;
      _syncState();
      return;
    }
    if (action == 'close_signin') {
      _inAuthFlow = false;
      return;
    }
    if (action == 'submit_login') {
      _inAuthFlow = true;
      final email = (data['email'] as String? ?? '').trim();
      final password = data['password'] as String? ?? '';
      if (email.isEmpty || password.isEmpty) return;
      await ref.read(signInControllerProvider.notifier).signIn(email, password);
      if (mounted) _syncState();
      return;
    }
    if (action == 'submit_mfa') {
      _inAuthFlow = true;
      final code = (data['code'] as String? ?? '').trim();
      final isRecovery = data['isRecovery'] == true;
      if (code.isEmpty) return;
      await ref
          .read(signInControllerProvider.notifier)
          .verify(
            code: isRecovery ? null : code,
            recoveryCode: isRecovery ? code : null,
          );
      if (mounted) _syncState();
      return;
    }
    if (action == 'mfa_back') {
      _inAuthFlow = true;
      ref.read(signInControllerProvider.notifier).backToPassword();
      _syncState();
      return;
    }
    if (action == 'select_entity') {
      final entity = data['entity'];
      if (entity == 'ABRA_TRAVELS') {
        _enterAbra();
      } else if (entity == 'FLEET') {
        await _enterFleet();
      }
      return;
    }
    if (action == 'sign_out') {
      await _signOut();
    }
  }

  void _enterAbra() {
    ref.read(portalChoicePendingProvider.notifier).set(false);
    final from = widget.from;
    // Through the start-up address, so the route guard checks the page asked
    // for and the user's permission before opening it.
    context.go(
      from == null
          ? AdminRoutes.home
          : Uri(
              path: AdminRoutes.splash,
              queryParameters: <String, String>{AdminRoutes.fromParameter: from},
            ).toString(),
    );
    ref.read(pendingWelcomeProvider).release();
  }

  Future<void> _enterFleet() async {
    if (_launching) return;
    setState(() {
      _launching = true;
      _launchError = null;
    });
    _syncState();
    final ticket = ref.read(fleetOnlyTicketProvider);
    final wasFleetOnly = ticket != null;
    final opened = ticket != null
        ? await openFleetWithTicket(ref, ticket.ticket)
        : await openFleet(ref);
    if (!mounted) return;
    if (!opened) {
      if (wasFleetOnly) {
        _inAuthFlow = true;
        setState(() => _launching = false);
        ref
            .read(signInControllerProvider.notifier)
            .requireReSignIn('Please sign in again.');
        context.go(AdminRoutes.signIn);
        return;
      }
      setState(() {
        _launching = false;
        _launchError =
            'Corporate Travels could not be opened right now. Try again or open Abra Travels.';
      });
      _syncState();
    }
  }

  Future<void> _signOut() async {
    final ticket = ref.read(fleetOnlyTicketProvider);
    if (ticket != null) {
      await cancelFleetTicket(ref, ticket.ticket);
    }
    ref.read(portalChoicePendingProvider.notifier).set(false);
    if (ref.read(accessProvider).level == AccessLevel.granted) {
      await ref.read(sessionManagerProvider).signOut();
    }
    if (mounted) {
      context.go(AdminRoutes.welcome);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(signInControllerProvider, (_, _) {
      if (_htmlReady) _syncState();
    });
    ref.listen(fleetOnlyTicketProvider, (_, _) {
      if (_htmlReady) _syncState();
    });
    if (widget.initialView == 'pick') {
      ref.listen(portalSystemsProvider, (_, _) {
        if (_htmlReady) _syncState();
      });
    }

    final signInPath = widget.from == null
        ? AdminRoutes.signIn
        : Uri(
            path: AdminRoutes.signIn,
            queryParameters: <String, String>{AdminRoutes.fromParameter: widget.from!},
          ).toString();

    return AbraHtmlWelcome(
      asset: 'assets/images/admin_welcome.html',
      controller: _html,
      onSignIn: () => context.go(signInPath),
      onMessage: _onMessage,
    );
  }
}
