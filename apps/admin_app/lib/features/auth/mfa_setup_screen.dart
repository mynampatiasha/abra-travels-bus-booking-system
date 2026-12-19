import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_core/shared_core.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/failure_text.dart';
import '../../l10n/admin_strings.dart';

/// First-time setup of two-step verification, for a staff account that must
/// have it: scan the QR code, type the app's code, keep the recovery codes.
///
/// The key and the recovery codes live only in this widget and are shown
/// once; the server never returns them again.
class MfaSetupScreen extends ConsumerStatefulWidget {
  const MfaSetupScreen({super.key});

  @override
  ConsumerState<MfaSetupScreen> createState() => _MfaSetupScreenState();
}

class _MfaSetupScreenState extends ConsumerState<MfaSetupScreen> {
  final _code = TextEditingController();
  String? _secret;
  String? _keyUri;
  List<String>? _recoveryCodes;
  AppFailure? _failure;
  bool _codeRefused = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// Runs one request at a time and keeps its failure for the screen.
  Future<void> _run(Future<void> Function() request) async {
    setState(() {
      _busy = true;
      _failure = null;
      _codeRefused = false;
    });
    try {
      await request();
    } on AppException catch (exception) {
      final failure = exception.failure;
      if (!mounted) return;
      if (failure is ApiFailure && failure.code == ApiErrorCodes.mfaInvalid) {
        _codeRefused = true;
      } else {
        _failure = failure;
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _start() => _run(() async {
    final client = ref.read(appDependenciesProvider).apiClient;
    final setup = (await client.post(
      'me/mfa/totp/enroll',
    )).decodeObject((json) => json);
    _secret = setup['secret']! as String;
    _keyUri = setup['keyUri']! as String;
  });

  Future<void> _turnOn() async {
    final code = _code.text.replaceAll(' ', '');
    if (code.isEmpty || _busy) return;
    await _run(() async {
      final client = ref.read(appDependenciesProvider).apiClient;
      final result = (await client.post(
        'me/mfa/totp/activate',
        body: <String, Object?>{'code': code},
      )).decodeObject((json) => json);
      _recoveryCodes = (result['recoveryCodes']! as List<Object?>)
          .cast<String>();
    });
  }

  /// The server asks for a new access token once two-step verification is on.
  Future<void> _continue() => _run(() async {
    final session = ref.read(sessionManagerProvider);
    if (await session.refreshAccessToken()) await session.reloadUser();
  });

  Future<void> _copy(String text) async {
    final l10n = AbraLocalizations.of(context);
    final messenger = AbraToast.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger.success(l10n.text(AdminStrings.mfaSetupCopied));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final codes = _recoveryCodes;
    final secret = _secret;
    final error = _codeRefused
        ? l10n.text(AdminStrings.mfaErrorInvalid)
        : _failure == null
        ? null
        : failureText(l10n, _failure!);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AbraSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Semantics(
                header: true,
                child: Text(
                  l10n.text(
                    codes == null
                        ? AdminStrings.accessMfaSetupTitle
                        : AdminStrings.mfaSetupRecoveryTitle,
                  ),
                  style: textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: AbraSpacing.sm),
              Text(
                l10n.text(
                  codes == null
                      ? AdminStrings.accessMfaSetupMessage
                      : AdminStrings.mfaSetupRecoveryMessage,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AbraSpacing.lg),
              if (error != null) ...<Widget>[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: AbraSpacing.md),
              ],
              if (codes != null) ...<Widget>[
                SelectableText(
                  codes.join('\n'),
                  style: textTheme.titleMedium?.copyWith(
                    fontFamily: 'monospace',
                  ),
                  textAlign: TextAlign.center,
                ),
                TextButton.icon(
                  onPressed: () => _copy(codes.join('\n')),
                  icon: const Icon(Icons.copy),
                  label: Text(l10n.text(AdminStrings.mfaSetupCopyCodes)),
                ),
                const SizedBox(height: AbraSpacing.md),
                AbraButton(
                  label: l10n.text(AdminStrings.mfaSetupContinue),
                  onPressed: _busy ? null : _continue,
                ),
              ] else if (secret != null) ...<Widget>[
                Center(
                  child: Container(
                    color: Colors.white,
                    child: QrImageView(data: _keyUri!, size: 200),
                  ),
                ),
                const SizedBox(height: AbraSpacing.sm),
                Text(
                  l10n.text(AdminStrings.mfaSetupManualKey),
                  textAlign: TextAlign.center,
                ),
                SelectableText(
                  secret,
                  style: textTheme.titleSmall?.copyWith(
                    fontFamily: 'monospace',
                  ),
                  textAlign: TextAlign.center,
                ),
                TextButton.icon(
                  onPressed: () => _copy(secret),
                  icon: const Icon(Icons.copy),
                  label: Text(l10n.text(AdminStrings.mfaSetupCopyKey)),
                ),
                const SizedBox(height: AbraSpacing.md),
                TextField(
                  controller: _code,
                  enabled: !_busy,
                  keyboardType: TextInputType.number,
                  autofillHints: const <String>[AutofillHints.oneTimeCode],
                  decoration: InputDecoration(
                    labelText: l10n.text(AdminStrings.mfaCode),
                    prefixIcon: const Icon(Icons.pin_outlined),
                  ),
                  onSubmitted: (_) => _turnOn(),
                ),
                const SizedBox(height: AbraSpacing.lg),
                AbraButton(
                  label: l10n.text(AdminStrings.mfaSetupTurnOn),
                  onPressed: _busy ? null : _turnOn,
                ),
              ] else if (_busy)
                const AbraLoadingView()
              else
                AbraButton(
                  label: l10n.text(AbraStrings.commonRetry),
                  onPressed: _start,
                ),
              const SizedBox(height: AbraSpacing.md),
              TextButton(
                onPressed: ref.read(sessionManagerProvider).signOut,
                child: Text(l10n.text(AbraStrings.commonSignOut)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
