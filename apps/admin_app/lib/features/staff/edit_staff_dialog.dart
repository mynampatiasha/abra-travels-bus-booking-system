import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';

import '../../app/providers.dart';
import '../../core/failure_text.dart';
import 'add_staff_dialog.dart';
import 'staff_admin_manage_screen.dart';

/// How Edit staff ended.
enum EditStaffResult {
  /// Nothing was saved.
  cancelled,

  /// Name and role saved, no new password.
  updated,

  /// A new password was set (the summary was shown).
  passwordSet,
}

/// Edit staff: the name and role, and an optional new password. Email and
/// phone are locked. With a new password, Save stores the details and then
/// sets the password (POST admin/staff/:id/password); the dialog then shows
/// the same summary as Add staff, with Share on WhatsApp to the person's
/// saved number. The old password is never shown: only its hash is stored.
Future<EditStaffResult> showEditStaffDialog(
  BuildContext context, {
  required StaffMember member,
  required List<StaffRole> roles,
}) async {
  final result = await showDialog<EditStaffResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => EditStaffDialog(member: member, roles: roles),
  );
  return result ?? EditStaffResult.cancelled;
}

class EditStaffDialog extends ConsumerStatefulWidget {
  const EditStaffDialog({required this.member, required this.roles, super.key});

  final StaffMember member;
  final List<StaffRole> roles;

  @override
  ConsumerState<EditStaffDialog> createState() => _EditStaffDialogState();
}

class _EditStaffDialogState extends ConsumerState<EditStaffDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.member.name);
  late final _email = TextEditingController(text: widget.member.email);
  late final _phone = TextEditingController(text: widget.member.phone ?? '');
  final _password = TextEditingController();

  late String _role = widget.member.role;
  bool _askToChangePassword = true;
  bool _saving = false;
  String? _error;

  /// The name and role reached the server (a later password error keeps the
  /// dialog open, but the list still has to be reloaded).
  bool _detailsSaved = false;

  /// Set once the new password is stored: the dialog then shows the summary.
  StaffMember? _saved;
  String? _newPassword;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Your own password is changed from your profile (it asks for the current
  /// one); the server refuses it here.
  bool get _isSelf => ref.read(accessProvider).user?.id == widget.member.id;

  String _updateErrorText(Object error) {
    final text = error.toString();
    if (text.contains('at least one Super Admin')) {
      return 'There must be at least one Super Admin';
    }
    if (text.contains('own role')) return 'You cannot change your own role';
    return failureText(AbraLocalizations.of(context), error);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final api = ref.read(staffApiProvider);
    final password = _isSelf ? '' : _password.text;

    StaffMember updated;
    try {
      updated = await api.update(
        widget.member.id,
        name: _name.text.trim(),
        role: _role,
      );
      _detailsSaved = true;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _updateErrorText(e);
      });
      return;
    }

    if (password.isEmpty) {
      if (mounted) Navigator.of(context).pop(EditStaffResult.updated);
      return;
    }

    try {
      await api.setPassword(
        widget.member.id,
        password: password,
        mustChangePassword: _askToChangePassword,
      );
      if (!mounted) return;
      setState(() {
        _saved = updated;
        _newPassword = password;
        _saving = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = failureText(AbraLocalizations.of(context), e);
      });
    }
  }

  void _cancel() => Navigator.of(context).pop(
        _detailsSaved ? EditStaffResult.updated : EditStaffResult.cancelled,
      );

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    if (saved != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.of(context).pop(EditStaffResult.passwordSet);
        },
        child: StaffCredentialsSummary(
          key: const Key('edit-staff-summary'),
          member: saved,
          password: _newPassword!,
          askToChangePassword: _askToChangePassword,
          kind: StaffCredentialsKind.passwordReset,
          fallbackPhone: widget.member.phone,
          onDone: () => Navigator.of(context).pop(EditStaffResult.passwordSet),
        ),
      );
    }
    return _buildForm(context);
  }

  Widget _buildForm(BuildContext context) {
    final member = widget.member;
    return AlertDialog(
      scrollable: true,
      title: const Text('Edit staff'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                key: const Key('edit-staff-name'),
                controller: _name,
                enabled: !_saving,
                decoration: const InputDecoration(
                  labelText: 'Full name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _email,
                enabled: false,
                decoration: const InputDecoration(
                  labelText: 'Email (locked)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (member.phone != null) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _phone,
                  enabled: false,
                  decoration: const InputDecoration(
                    labelText: 'Phone / WhatsApp (locked)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('edit_role_$_role'),
                initialValue: _role,
                decoration: const InputDecoration(
                  labelText: 'Role',
                  border: OutlineInputBorder(),
                ),
                items: widget.roles
                    .map((r) => DropdownMenuItem(value: r.key, child: Text(r.name)))
                    .toList(),
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _role = v ?? 'SUPPORT'),
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Text(
                'Set new password',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              if (_isSelf)
                Text(
                  'To change your own password, use Change password in your profile.',
                  key: const Key('edit-staff-password-self'),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                )
              else ...[
                Text(
                  'Optional. Leave empty to keep their current password. '
                  'Saving a new one signs them out on every device.',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 12),
                StaffPasswordFields(
                  keyPrefix: 'edit-staff',
                  label: 'New password',
                  controller: _password,
                  enabled: !_saving,
                  required: false,
                  askToChangePassword: _askToChangePassword,
                  onAskToChangePasswordChanged: (v) =>
                      setState(() => _askToChangePassword = v),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                StaffFormError(key: const Key('edit-staff-error'), message: _error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('edit-staff-cancel'),
          onPressed: _saving ? null : _cancel,
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('edit-staff-save'),
          onPressed: _saving ? null : _save,
          style: ElevatedButton.styleFrom(
            backgroundColor: AbraColors.blue,
            foregroundColor: Colors.white,
          ),
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}
