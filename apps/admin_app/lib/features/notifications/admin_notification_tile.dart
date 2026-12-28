import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_notifications/shared_notifications.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../safety/admin_sos_page.dart' show adminSosListProvider;

const _closedSos = <String>{'RESOLVED', 'FALSE_ALARM', 'CANCELLED'};

/// Every SOS alert by its id and by its number: true once it is closed. Null until the list is
/// known. Asks again whenever something happens to an alert.
final sosClosedProvider = Provider.autoDispose<Map<String, bool>?>((ref) {
  final sub = ref.watch(appDependenciesProvider).notifications.liveEvents.listen((event) {
    if ('${event['type']}'.startsWith('sos.')) ref.invalidate(adminSosListProvider);
  });
  ref.onDispose(sub.cancel);
  final alerts = ref.watch(adminSosListProvider).value;
  if (alerts == null) return null;
  return <String, bool>{
    for (final alert in alerts)
      for (final key in <Object?>[alert['id'] ?? alert['_id'], alert['alertNumber']])
        if (key != null) '$key': _closedSos.contains('${alert['status']}'.toUpperCase()),
  };
});

/// Whether a notification is about an SOS alert.
bool isSosNotification(NotificationItem item) => item.type.toLowerCase().startsWith('sos');

/// The alert a notification is about: its id, or the last part of its `/sos/...` address.
String? sosAlertOf(NotificationItem item) {
  final id = item.data['sosId'] ?? '';
  if (id.isNotEmpty) return id;
  final parts = Uri.tryParse(item.route ?? '')?.pathSegments ?? const <String>[];
  return parts.length == 2 && parts.first == 'sos' ? parts.last : null;
}

/// How a notification looks in the admin portal.
@immutable
class AdminNotificationLook {
  const AdminNotificationLook({
    required this.icon,
    required this.color,
    required this.soft,
    required this.tag,
    required this.highlighted,
  });

  /// The colours of the pop-up notices ([AbraPushNoticeSpec]), so a notification is the same colour
  /// when it arrives, in the bell and in the list. An SOS stays red, read or not, until its alert
  /// is closed; [sosClosed] is null while that is not known, and then it stays red too.
  factory AdminNotificationLook.of(NotificationItem item, {bool? sosClosed}) {
    final spec = AbraPushNoticeSpec.fromNotification(
      type: item.type,
      title: item.title,
      body: item.body,
      data: item.data,
    );
    if (isSosNotification(item)) {
      final closed = sosClosed ?? false;
      return AdminNotificationLook(
        icon: closed ? Icons.check_circle_outline : Icons.warning_amber_rounded,
        color: closed ? const Color(0xFF475569) : const Color(0xFFB91C1C),
        soft: closed ? const Color(0xFFE2E8F0) : const Color(0xFFFEE2E2),
        tag: closed ? 'SOS closed' : 'SOS',
        highlighted: !closed || !item.read,
      );
    }
    final (color, soft) = switch (spec.kind) {
      AbraPushNoticeKind.success => (const Color(0xFF15803D), const Color(0xFFDCFCE7)),
      AbraPushNoticeKind.info => (const Color(0xFF1D63D8), const Color(0xFFDBEAFE)),
      AbraPushNoticeKind.warning => (const Color(0xFFB45309), const Color(0xFFFEF3C7)),
      AbraPushNoticeKind.error => (const Color(0xFFB91C1C), const Color(0xFFFEE2E2)),
    };
    return AdminNotificationLook(
      icon: spec.icon,
      color: color,
      soft: soft,
      tag: spec.tag,
      highlighted: !item.read,
    );
  }

  final IconData icon;
  final Color color;
  final Color soft;
  final String tag;

  /// Coloured background: unread, or an SOS alert still open.
  final bool highlighted;
}

/// One notification of the admin portal, the same in the bell's panel and on the page.
class AdminNotificationTile extends ConsumerWidget {
  const AdminNotificationTile({
    required this.item,
    required this.onTap,
    this.compact = false,
    super.key,
  });

  final NotificationItem item;
  final VoidCallback onTap;

  /// In the bell's panel: smaller, without a border.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    bool? sosClosed;
    if (isSosNotification(item) && ref.watch(accessProvider).can(PermissionKeys.safetyRead)) {
      sosClosed = ref.watch(sosClosedProvider)?[sosAlertOf(item) ?? ''];
    }
    final look = AdminNotificationLook.of(item, sosClosed: sosClosed);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final surface = theme.colorScheme.surface;
    final background = look.highlighted
        ? Color.alphaBlend(look.color.withAlpha(dark ? 60 : 18), surface)
        : surface;
    final colour = dark ? Color.lerp(look.color, Colors.white, 0.45)! : look.color;
    final muted = dark ? const Color(0xFF9FB6C9) : AbraColors.textSecondary;
    return Semantics(
      label: '${look.tag}. ${item.title}. ${item.body}${item.read ? '' : '. Unread'}',
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        key: Key('notification-${item.id}'),
        color: background,
        shape: compact
            ? null
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: look.highlighted ? look.color.withAlpha(90) : theme.dividerColor),
              ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: look.color, width: 4)),
            ),
            child: Padding(
              padding: EdgeInsets.all(compact ? 12 : 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: compact ? 34 : 44,
                    height: compact ? 34 : 44,
                    decoration: BoxDecoration(
                      color: dark ? look.color.withAlpha(80) : look.soft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(look.icon, size: compact ? 20 : 24, color: colour),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          item.title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: item.read ? FontWeight.w600 : FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.body,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                        ),
                        const SizedBox(height: 4),
                        Text.rich(
                          TextSpan(
                            children: <InlineSpan>[
                              TextSpan(
                                text: look.tag,
                                style: TextStyle(color: colour, fontWeight: FontWeight.w800),
                              ),
                              TextSpan(text: '  ·  ${timeAgo(item.createdAt)}'),
                            ],
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(color: muted),
                        ),
                      ],
                    ),
                  ),
                  if (!item.read)
                    Container(
                      width: 10,
                      height: 10,
                      margin: const EdgeInsets.only(top: 6, left: 8),
                      decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
