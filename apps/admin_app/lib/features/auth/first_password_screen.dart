import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_core/shared_core.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';

import '../../app/providers.dart';
import '../../core/failure_text.dart';

/// First sign-in with a password somebody else made ("Ask to change password
/// on first login"): the person chooses their own before anything opens.
class FirstPasswordScreen extends ConsumerStatefulWidget {
  const FirstPasswordScreen({super.key});

  @override
  ConsumerState<FirstPasswordScreen> createState() => _FirstPasswordScreenState();
}

class _FirstPasswordScreenState extends ConsumerState<FirstPasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final problem = _current.text.isEmpty
        ? 'Type your current password.'
        : _next.text.length < 10
        ? 'The new password needs at least 10 characters.'
        : _next.text == _current.text
        ? 'Choose a password that is different from the current one.'
        : _next.text != _again.text
        ? 'The two new passwords are not the same.'
        : null;
    setState(() {
      _problem = problem;
      _busy = problem == null;
    });
    if (problem != null) return;
    final l10n = AbraLocalizations.of(context);
    try {
      await ref.read(appDependenciesProvider).apiClient.post(
        'me/password',
        body: <String, Object?>{'currentPassword': _current.text, 'newPassword': _next.text},
      );
      // The account no longer asks for a new password: the pages open.
      await ref.read(sessionManagerProvider).reloadUser();
    } on AppException catch (exception) {
      if (!mounted) return;
      final failure = exception.failure;
      setState(
        () => _problem = failure is ApiFailure && failure.code == ApiErrorCodes.invalidCredentials
            ? 'The current password is not right.'
            : failure is ApiFailure && failure.message.isNotEmpty
            ? failure.message
            : failureText(l10n, failure),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String label, TextEditingController controller, {bool last = false}) => Padding(
    padding: const EdgeInsets.only(bottom: AbraSpacing.md),
    child: TextField(
      controller: controller,
      obscureText: true,
      enabled: !_busy,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onSubmitted: last ? (_) => _save() : null,
      decoration: InputDecoration(labelText: label),
    ),
  );

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(AbraSpacing.xl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Choose your own password', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: AbraSpacing.sm),
            const Text('Your password was made by someone else. Choose a new one that only you know.'),
            const SizedBox(height: AbraSpacing.lg),
            _field('Current password', _current),
            _field('New password (at least 10 characters)', _next),
            _field('New password again', _again, last: true),
            if (_problem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AbraSpacing.md),
                child: Text(_problem!, style: const TextStyle(color: AbraColors.danger)),
              ),
            FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save password')),
            TextButton(
              onPressed: _busy ? null : ref.read(sessionManagerProvider).signOut,
              child: Text(AbraLocalizations.of(context).text(AbraStrings.commonSignOut)),
            ),
          ],
        ),
      ),
    ),
  );
}
