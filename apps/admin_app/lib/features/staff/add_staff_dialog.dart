import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../core/browser_files.dart';
import '../../core/failure_text.dart';
import 'staff_admin_manage_screen.dart';

/// The server's password rule for every login (password-policy.ts).
const int staffPasswordMinLength = 10;

/// Add staff: the account is made at once with the password the admin types
/// (no invitation email). After it is made the dialog shows a summary with
/// WhatsApp, Share… and Copy so the admin can hand the details over.
Future<void> showAddStaffDialog(
  BuildContext context, {
  required List<StaffRole> roles,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AddStaffDialog(roles: roles),
  );
}

/// A strong random password: [length] characters with at least one upper
/// case letter, lower case letter, number and symbol. Look-alike characters
/// (O/0, l/1/I) are left out so it can be read off a phone.
String generateStaffPassword({int length = 12, Random? random}) {
  const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  const lower = 'abcdefghijkmnpqrstuvwxyz';
  const digits = '23456789';
  const symbols = '!@#\$%&*?-_=+';
  const all = upper + lower + digits + symbols;
  final rng = random ?? Random.secure();
  String pick(String from) => from[rng.nextInt(from.length)];
  final chars = <String>[
    pick(upper),
    pick(lower),
    pick(digits),
    pick(symbols),
    for (var i = 4; i < length; i++) pick(all),
  ]..shuffle(rng);
  return chars.join();
}

/// Why the admin is handing a password over: a new account, or a new
/// password for an existing one (Edit staff → Set new password).
enum StaffCredentialsKind { created, passwordReset }

/// The message the admin sends with the login. Holds no sign-in link.
String staffWelcomeMessage({
  required String name,
  required String email,
  required String password,
  required String role,
  required bool askToChangePassword,
  StaffCredentialsKind kind = StaffCredentialsKind.created,
}) {
  final firstName = name.trim().split(RegExp(r'\s+')).first;
  final lines = <String>[
    if (kind == StaffCredentialsKind.created) ...<String>[
      'Hi $firstName, welcome to Abra Travels! 🎉',
      'Your staff account is ready.',
    ] else ...<String>[
      'Hi $firstName, your Abra Travels password has been reset.',
      'Please sign in with these details.',
    ],
    '',
    'Email: $email',
    'Password: $password',
    'Role: $role',
    if (askToChangePassword) ...<String>[
      '',
      if (kind == StaffCredentialsKind.created)
        'Please change your password after your first login.'
      else
        'You will be asked to choose a new password when you sign in.',
    ],
  ];
  return lines.join('\n');
}

class AddStaffDialog extends ConsumerStatefulWidget {
  const AddStaffDialog({required this.roles, super.key});

  final List<StaffRole> roles;

  @override
  ConsumerState<AddStaffDialog> createState() => _AddStaffDialogState();
}

class _AddStaffDialogState extends ConsumerState<AddStaffDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _countryCode = TextEditingController(text: '+91');
  final _phone = TextEditingController();
  final _password = TextEditingController();

  late String _role = widget.roles.any((r) => r.key == 'SUPPORT')
      ? 'SUPPORT'
      : (widget.roles.isNotEmpty ? widget.roles.first.key : 'SUPPORT');
  bool _askToChangePassword = true;
  bool _submitting = false;
  bool _showErrors = false;
  String? _error;

  /// Set once the account is made: the dialog then shows the summary.
  StaffMember? _created;
  String? _createdPassword;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _countryCode.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  // ----- Validation -------------------------------------------------------

  static final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  String get _countryDigits => _countryCode.text.replaceAll(RegExp(r'\D'), '');

  String? _validatePhone(String? value) {
    final digits = (value ?? '').trim();
    if (digits.isEmpty) return 'Phone number is required';
    if (!RegExp(r'^\d+$').hasMatch(digits)) return 'Digits only';
    final cc = _countryDigits;
    if (cc.isEmpty || cc.length > 3 || cc.startsWith('0')) {
      return 'Enter a valid country code';
    }
    if (cc == '91') {
      if (digits.length != 10) return 'Enter a 10-digit mobile number';
      if (!RegExp(r'^[6-9]').hasMatch(digits)) {
        return 'Indian mobile numbers start with 6, 7, 8 or 9';
      }
      return null;
    }
    final total = cc.length + digits.length;
    if (total < 8 || total > 15) return 'Enter a valid phone number';
    return null;
  }

  String get _fullPhone => '+$_countryDigits${_phone.text.trim()}';

  // ----- Actions ----------------------------------------------------------

  Future<void> _create() async {
    if (_submitting) return;
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) {
      // From now on each message goes away as soon as its box is right.
      setState(() => _showErrors = true);
      return;
    }
    setState(() => _submitting = true);
    final password = _password.text;
    try {
      final created = await ref.read(staffApiProvider).create(
            name: _name.text.trim(),
            email: _email.text.trim().toLowerCase(),
            phone: _fullPhone,
            role: _role,
            password: password,
            mustChangePassword: _askToChangePassword,
          );
      if (!mounted) return;
      setState(() {
        _created = created;
        _createdPassword = password;
        _submitting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = failureText(AbraLocalizations.of(context), e);
      });
    }
  }

  // ----- Build ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final created = _created;
    if (created == null) return _buildForm(context);
    return StaffCredentialsSummary(
      member: created,
      password: _createdPassword!,
      askToChangePassword: _askToChangePassword,
      fallbackPhone: _fullPhone,
    );
  }

  Widget _buildForm(BuildContext context) {
    return AlertDialog(
      title: const Text('Add staff'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          autovalidateMode: _showErrors
              ? AutovalidateMode.always
              : AutovalidateMode.disabled,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  key: const Key('add-staff-name'),
                  controller: _name,
                  enabled: !_submitting,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final name = (v ?? '').trim();
                    if (name.isEmpty) return 'Full name is required';
                    if (name.length < 2) return 'Enter the full name';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('add-staff-email'),
                  controller: _email,
                  enabled: !_submitting,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    helperText: 'This is their login ID',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final email = (v ?? '').trim();
                    if (email.isEmpty) return 'Email is required';
                    if (!_emailPattern.hasMatch(email)) {
                      return 'Enter a valid email';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 84,
                      child: TextFormField(
                        key: const Key('add-staff-country-code'),
                        controller: _countryCode,
                        enabled: !_submitting,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[+\d]')),
                          LengthLimitingTextInputFormatter(4),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Code',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        key: const Key('add-staff-phone'),
                        controller: _phone,
                        enabled: !_submitting,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(14),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Phone / WhatsApp number',
                          border: OutlineInputBorder(),
                        ),
                        validator: _validatePhone,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('add_role_$_role'),
                  initialValue: _role,
                  decoration: const InputDecoration(
                    labelText: 'Role',
                    border: OutlineInputBorder(),
                  ),
                  items: widget.roles
                      .map((r) => DropdownMenuItem(value: r.key, child: Text(r.name)))
                      .toList(),
                  onChanged: _submitting
                      ? null
                      : (v) => setState(() => _role = v ?? _role),
                ),
                const SizedBox(height: 12),
                StaffPasswordFields(
                  keyPrefix: 'add-staff',
                  controller: _password,
                  enabled: !_submitting,
                  required: true,
                  askToChangePassword: _askToChangePassword,
                  onAskToChangePasswordChanged: (v) =>
                      setState(() => _askToChangePassword = v),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  StaffFormError(key: const Key('add-staff-error'), message: _error!),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('add-staff-create'),
          onPressed: _submitting ? null : _create,
          style: ElevatedButton.styleFrom(
            backgroundColor: AbraColors.blue,
            foregroundColor: Colors.white,
          ),
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Create staff'),
        ),
      ],
    );
  }
}

/// The password box with show/hide and copy, **Generate**, and "Ask to change
/// password on first login". Used by Add staff (a password is required) and
/// Edit staff → Set new password (left empty, nothing changes). Keys start
/// with [keyPrefix]: `<prefix>-password`, `-generate`, `-must-change`.
class StaffPasswordFields extends StatefulWidget {
  const StaffPasswordFields({
    required this.keyPrefix,
    required this.controller,
    required this.askToChangePassword,
    required this.onAskToChangePasswordChanged,
    this.required = true,
    this.enabled = true,
    this.label = 'Password',
    super.key,
  });

  final String keyPrefix;
  final TextEditingController controller;
  final bool askToChangePassword;
  final ValueChanged<bool> onAskToChangePasswordChanged;

  /// When false an empty box is valid (no new password).
  final bool required;
  final bool enabled;
  final String label;

  @override
  State<StaffPasswordFields> createState() => _StaffPasswordFieldsState();
}

class _StaffPasswordFieldsState extends State<StaffPasswordFields> {
  bool _showPassword = false;

  void _generate() {
    setState(() {
      widget.controller.text = generateStaffPassword();
      _showPassword = true;
    });
  }

  Future<void> _copy() async {
    if (widget.controller.text.isEmpty) return;
    await AbraShare.copy(context, widget.controller.text, confirmation: 'Password copied');
  }

  String? _validate(String? value) {
    final password = value ?? '';
    if (password.isEmpty) {
      return widget.required ? 'Password is required' : null;
    }
    if (password.length < staffPasswordMinLength) {
      return 'Use at least $staffPasswordMinLength characters';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final prefix = widget.keyPrefix;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          key: Key('$prefix-password'),
          controller: widget.controller,
          enabled: widget.enabled,
          obscureText: !_showPassword,
          autofillHints: const [AutofillHints.newPassword],
          decoration: InputDecoration(
            labelText: widget.label,
            helperText: 'At least $staffPasswordMinLength characters',
            border: const OutlineInputBorder(),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: Key('$prefix-password-visibility'),
                  tooltip: _showPassword ? 'Hide password' : 'Show password',
                  icon: Icon(
                    _showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    size: 20,
                  ),
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                ),
                IconButton(
                  key: Key('$prefix-password-copy'),
                  tooltip: 'Copy password',
                  icon: const Icon(Icons.content_copy_rounded, size: 18),
                  onPressed: _copy,
                ),
              ],
            ),
          ),
          validator: _validate,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: Key('$prefix-generate'),
            onPressed: widget.enabled ? _generate : null,
            icon: const Icon(Icons.autorenew_rounded, size: 18),
            label: const Text('Generate'),
            style: TextButton.styleFrom(foregroundColor: AbraColors.blue),
          ),
        ),
        CheckboxListTile(
          key: Key('$prefix-must-change'),
          value: widget.askToChangePassword,
          onChanged: widget.enabled
              ? (v) => widget.onAskToChangePasswordChanged(v ?? true)
              : null,
          title: const Text('Ask to change password on first login'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
        ),
      ],
    );
  }
}

/// The red box under a staff form with the server's answer (for example the
/// password rules: "Password: must not contain your email address or phone
/// number").
class StaffFormError extends StatelessWidget {
  const StaffFormError({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: Colors.red.shade700, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, color: Colors.red.shade900),
            ),
          ),
        ],
      ),
    );
  }
}

/// The login details just handed out (Add staff, or Edit staff → Set new
/// password): name, email, role and the password (masked until shown), with
/// Share on WhatsApp (to the person's saved number), Share… and Copy. The
/// password lives only in this dialog: the server keeps a hash.
class StaffCredentialsSummary extends StatefulWidget {
  const StaffCredentialsSummary({
    required this.member,
    required this.password,
    required this.askToChangePassword,
    this.kind = StaffCredentialsKind.created,
    this.fallbackPhone,
    this.onDone,
    super.key,
  });

  /// Done; closes the dialog when not given.
  final VoidCallback? onDone;

  final StaffMember member;
  final String password;
  final bool askToChangePassword;
  final StaffCredentialsKind kind;

  /// The WhatsApp number when the record has none (E.164).
  final String? fallbackPhone;

  @override
  State<StaffCredentialsSummary> createState() => _StaffCredentialsSummaryState();
}

class _StaffCredentialsSummaryState extends State<StaffCredentialsSummary> {
  bool _showPassword = false;

  String get _message => staffWelcomeMessage(
        name: widget.member.name,
        email: widget.member.email,
        password: widget.password,
        role: widget.member.roleLabel,
        askToChangePassword: widget.askToChangePassword,
        kind: widget.kind,
      );

  String get _shareSubject => widget.kind == StaffCredentialsKind.created
      ? 'Your Abra Travels staff account'
      : 'Your new Abra Travels password';

  Future<void> _shareWhatsApp() => AbraShare.whatsApp(
        context,
        message: _message,
        phone: widget.member.phone ?? widget.fallbackPhone,
      );

  /// The system share sheet; a browser without one copies the message.
  Future<void> _shareSystem() async {
    final message = _message;
    if (kIsWeb && !browserCanShare(message)) {
      await AbraShare.copy(
        context,
        message,
        confirmation: 'Sharing is not available here. Message copied.',
      );
      return;
    }
    try {
      await Share.share(message, subject: _shareSubject);
    } catch (_) {
      if (!mounted) return;
      await AbraShare.copy(
        context,
        message,
        confirmation: 'Could not open sharing. Message copied.',
      );
    }
  }

  Future<void> _copyMessage() => AbraShare.copy(context, _message, confirmation: 'Copied');

  @override
  Widget build(BuildContext context) {
    final member = widget.member;
    final password = widget.password;
    final labelStyle = TextStyle(fontSize: 12, color: Colors.grey.shade600);
    const valueStyle = TextStyle(fontWeight: FontWeight.w600);
    final created = widget.kind == StaffCredentialsKind.created;

    Widget row(String label, Widget value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(width: 90, child: Text(label, style: labelStyle)),
              Expanded(child: value),
            ],
          ),
        );

    return AlertDialog(
      scrollable: true,
      title: Row(
        children: [
          const Icon(Icons.check_circle, color: Colors.green),
          const SizedBox(width: 8),
          Text(created ? 'Staff created' : 'Password changed'),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Column(
                children: [
                  row('Name', SelectableText(member.name, style: valueStyle)),
                  row('Email', SelectableText(member.email, style: valueStyle)),
                  row('Role', Text(member.roleLabel, style: valueStyle)),
                  row(
                    'Password',
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            _showPassword ? password : '•' * password.length,
                            key: const Key('add-staff-created-password'),
                            style: valueStyle.copyWith(fontFamily: 'monospace'),
                          ),
                        ),
                        IconButton(
                          tooltip: _showPassword ? 'Hide password' : 'Show password',
                          icon: Icon(
                            _showPassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 20,
                          ),
                          onPressed: () => setState(() => _showPassword = !_showPassword),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              created
                  ? 'Share the login details with them. This password is not shown again.'
                  : 'They have been signed out on every device. Share the new login '
                      'details with them. This password is not shown again.',
              style: labelStyle,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('add-staff-whatsapp'),
                  onPressed: _shareWhatsApp,
                  icon: const Icon(Icons.chat_rounded, size: 18),
                  label: const Text('Share on WhatsApp'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF128C7E),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('add-staff-share'),
                  onPressed: _shareSystem,
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: const Text('Share…'),
                ),
                OutlinedButton.icon(
                  key: const Key('add-staff-copy'),
                  onPressed: _copyMessage,
                  icon: const Icon(Icons.content_copy_rounded, size: 18),
                  label: const Text('Copy message'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          key: const Key('add-staff-done'),
          onPressed: widget.onDone ?? () => Navigator.of(context).pop(),
          style: ElevatedButton.styleFrom(
            backgroundColor: AbraColors.blue,
            foregroundColor: Colors.white,
          ),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
