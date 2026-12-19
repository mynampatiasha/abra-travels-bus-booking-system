import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/async_value_view.dart';
import '../../core/failure_text.dart';
import '../safety/admin_safety_settings_page.dart' show adminSafetySettingsProvider;

/// Who is told about each kind of work (`GET admin/approvers`).
final adminApproversProvider =
    FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
      final client = ref.watch(appDependenciesProvider).apiClient;
      final res = await client.get('admin/approvers');
      return Map<String, dynamic>.from(res.data! as Map);
    });

const _lists = <(String, String, String)>[
  (
    'kyc',
    'KYC approvers',
    'Told when company or bus documents arrive. Nobody ticked: everyone who '
        'can review documents is told.',
  ),
  (
    'bank',
    'Bank approvers',
    'Told when a bank account needs a person to check it. Nobody ticked: '
        'everyone who can approve operators is told.',
  ),
  (
    'sosL1',
    'SOS level 1',
    'Told at once. Nobody ticked: everyone who can see SOS alerts is told.',
  ),
  (
    'sosL2',
    'SOS level 2',
    'Told after {ack} if nobody has acknowledged.',
  ),
  (
    'sosL3',
    'SOS level 3',
    'Told after {esc} if nobody has acknowledged.',
  ),
];

/// "3 minutes" from Safety settings; "the time set in Safety settings" when they
/// could not be read, so the page never states a wrong number.
String _minutesText(Object? value) {
  final minutes = int.tryParse('${value ?? ''}');
  if (minutes == null) return 'the time set in Safety settings';
  return minutes == 1 ? '1 minute' : '$minutes minutes';
}

/// The level hint with the real times from Safety settings filled in.
String approverHint(String hint, Map<String, dynamic>? settings) => hint
    .replaceAll('{ack}', _minutesText(settings?['acknowledgeWithinMinutes']))
    .replaceAll('{esc}', _minutesText(settings?['escalateAfterMinutes']));

class AdminApproversPage extends ConsumerStatefulWidget {
  const AdminApproversPage({super.key});

  @override
  ConsumerState<AdminApproversPage> createState() => _AdminApproversPageState();
}

class _AdminApproversPageState extends ConsumerState<AdminApproversPage> {
  /// Only the lists changed here; the others follow the server, so a refresh
  /// shows new data without undoing what was ticked.
  final _changed = <String, Set<String>>{};
  bool _saving = false;

  Future<void> _save() async {
    final messenger = AbraToast.of(context);
    final l10n = AbraLocalizations.of(context);
    setState(() => _saving = true);
    try {
      await ref.read(appDependenciesProvider).apiClient.put(
        'admin/approvers',
        body: <String, Object?>{
          for (final entry in _changed.entries) entry.key: entry.value.toList(),
        },
      );
      ref.invalidate(adminApproversProvider);
      await ref.read(adminApproversProvider.future);
      if (mounted) setState(_changed.clear);
      messenger.success('Approvers saved');
    } catch (error) {
      messenger.error(failureText(l10n, error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(accessProvider).can(PermissionKeys.settingsUpdate);
    final safety = ref.watch(adminSafetySettingsProvider).value;
    return AsyncValueView<Map<String, dynamic>>(
      value: ref.watch(adminApproversProvider),
      onRetry: () => ref.invalidate(adminApproversProvider),
      data: (context, data) => ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          for (final (key, title, hint) in _lists)
            _card(key, title, approverHint(hint, safety), data[key] as Map?, canEdit),
          if (canEdit)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const Key('approvers-save'),
                onPressed: _changed.isEmpty || _saving ? null : _save,
                child: const Text('Save approvers'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card(
    String key,
    String title,
    String hint,
    Map<dynamic, dynamic>? list,
    bool canEdit,
  ) {
    final people = (list?['people'] as List? ?? const <Object?>[])
        .whereType<Map<dynamic, dynamic>>()
        .toList();
    final selected =
        _changed[key] ??
        (list?['selected'] as List? ?? const <Object?>[])
            .map((id) => '$id')
            .toSet();
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              hint,
              style: const TextStyle(
                color: AbraColors.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            if (people.isEmpty)
              const Text('No staff member has the permission for this.')
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final person in people)
                    FilterChip(
                      key: Key('approver-$key-${person['id']}'),
                      label: Text(_label(person)),
                      selected: selected.contains('${person['id']}'),
                      onSelected: canEdit
                          ? (on) => setState(() {
                              final next = <String>{...selected};
                              on
                                  ? next.add('${person['id']}')
                                  : next.remove('${person['id']}');
                              _changed[key] = next;
                            })
                          : null,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// The name, and a warning when there is no number for WhatsApp.
  String _label(Map<dynamic, dynamic> person) {
    final name = '${person['name'] ?? ''}'.trim();
    final shown = name.isEmpty ? '${person['email'] ?? ''}' : name;
    return '${person['phone'] ?? ''}'.isEmpty ? '$shown (no phone)' : shown;
  }
}
