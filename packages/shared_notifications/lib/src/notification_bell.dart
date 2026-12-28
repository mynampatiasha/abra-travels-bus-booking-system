import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_theme/shared_theme.dart';

import 'device_push.dart' show PushPermission;
import 'notification_center.dart';
import 'notification_item.dart';

/// How long ago, in words, for the list ("just now", "5 min ago", "3 h ago", a date).
String timeAgo(DateTime time, {DateTime? now}) {
  final difference = (now ?? DateTime.now()).difference(time);
  if (difference.inMinutes < 1) return 'just now';
  if (difference.inMinutes < 60) return '${difference.inMinutes} min ago';
  if (difference.inHours < 24) return '${difference.inHours} h ago';
  if (difference.inDays < 7) return '${difference.inDays} d ago';
  return '${time.day.toString().padLeft(2, '0')}/'
      '${time.month.toString().padLeft(2, '0')}/${time.year}';
}

/// Builds one notification of the panel; `open` marks it read and opens it.
typedef NotificationItemBuilder =
    Widget Function(BuildContext context, NotificationItem item, VoidCallback open);

/// The bell for the top bar: a badge with the unread count and a panel with
/// the latest notifications. Tapping one marks it read and calls [onOpen] so
/// the app can go to the screen it is about.
class NotificationBell extends StatefulWidget {
  const NotificationBell({
    required this.center,
    required this.onOpen,
    this.color,
    this.title = 'Notifications',
    this.unreadLabel,
    this.itemBuilder,
    super.key,
  });

  final NotificationCenter center;
  final void Function(NotificationItem item) onOpen;
  final Color? color;

  /// The bell's tooltip with nothing unread, and the panel's heading. The
  /// app passes it in its own language.
  final String title;

  /// The tooltip with [int] unread notifications, in the app's language
  /// (English when not given).
  final String Function(int unread)? unreadLabel;

  /// An app's own row for a notification in the panel; the plain row when not given.
  final NotificationItemBuilder? itemBuilder;

  /// Opens the notifications panel using [center] and [onOpen].
  static Future<void> showPanel(
    BuildContext context, {
    required NotificationCenter center,
    required void Function(NotificationItem item) onOpen,
    String title = 'Notifications',
    NotificationItemBuilder? itemBuilder,
  }) {
    unawaited(center.refresh());
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close notifications',
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (dialogContext, _, _) => SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.only(top: 56, right: 12, left: 12),
            child: _NotificationPanel(
              center: center,
              title: title,
              itemBuilder: itemBuilder,
              onOpen: (item) {
                Navigator.of(dialogContext).pop();
                onOpen(item);
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell>
    with TickerProviderStateMixin {
  late final AnimationController _ringController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final AnimationController _popController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  late final Animation<double> _ringAngle = TweenSequence<double>(
    <TweenSequenceItem<double>>[
      TweenSequenceItem<double>(tween: Tween<double>(begin: 0, end: 0.28), weight: 15),
      TweenSequenceItem<double>(tween: Tween<double>(begin: 0.28, end: -0.24), weight: 15),
      TweenSequenceItem<double>(tween: Tween<double>(begin: -0.24, end: 0.17), weight: 15),
      TweenSequenceItem<double>(tween: Tween<double>(begin: 0.17, end: -0.10), weight: 15),
      TweenSequenceItem<double>(tween: Tween<double>(begin: -0.10, end: 0.05), weight: 15),
      TweenSequenceItem<double>(tween: Tween<double>(begin: 0.05, end: 0), weight: 25),
    ],
  ).animate(CurvedAnimation(parent: _ringController, curve: Curves.ease));

  late final Animation<double> _badgeScale = TweenSequence<double>(
    <TweenSequenceItem<double>>[
      TweenSequenceItem<double>(tween: Tween<double>(begin: 1.0, end: 1.45), weight: 50),
      TweenSequenceItem<double>(tween: Tween<double>(begin: 1.45, end: 1.0), weight: 50),
    ],
  ).animate(CurvedAnimation(parent: _popController, curve: Curves.ease));

  StreamSubscription<NotificationItem>? _arrivalsSub;
  int _lastUnread = 0;

  @override
  void initState() {
    super.initState();
    _lastUnread = widget.center.unreadCount;
    _arrivalsSub = widget.center.arrivals.listen((_) => _triggerArrival());
    widget.center.addListener(_onCenterChanged);
  }

  @override
  void didUpdateWidget(NotificationBell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.center != widget.center) {
      unawaited(_arrivalsSub?.cancel());
      oldWidget.center.removeListener(_onCenterChanged);
      _lastUnread = widget.center.unreadCount;
      _arrivalsSub = widget.center.arrivals.listen((_) => _triggerArrival());
      widget.center.addListener(_onCenterChanged);
    }
  }

  void _onCenterChanged() {
    final current = widget.center.unreadCount;
    if (current > _lastUnread) {
      _triggerArrival();
    }
    _lastUnread = current;
  }

  void _triggerArrival() {
    if (!mounted) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    unawaited(_ringController.forward(from: 0));
    unawaited(_popController.forward(from: 0));
  }

  @override
  void dispose() {
    unawaited(_arrivalsSub?.cancel());
    widget.center.removeListener(_onCenterChanged);
    _ringController.dispose();
    _popController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.center,
    builder: (context, _) {
      final unread = widget.center.unreadCount;
      return IconButton(
        tooltip: unread == 0
            ? widget.title
            : widget.unreadLabel?.call(unread) ?? '$unread unread notifications',
        onPressed: () => NotificationBell.showPanel(
          context,
          center: widget.center,
          onOpen: widget.onOpen,
          title: widget.title,
          itemBuilder: widget.itemBuilder,
        ),
        icon: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: <Widget>[
            AnimatedBuilder(
              animation: _ringAngle,
              builder: (context, child) => Transform.rotate(
                angle: _ringAngle.value,
                alignment: const Alignment(0, -0.8),
                child: child,
              ),
              child: Icon(Icons.notifications_outlined, color: widget.color),
            ),
            if (unread > 0)
              Positioned(
                top: -4,
                right: -6,
                child: AnimatedBuilder(
                  animation: _badgeScale,
                  builder: (context, child) => Transform.scale(
                    scale: _badgeScale.value,
                    child: child,
                  ),
                  child: Badge(
                    label: Text(unread > 99 ? '99+' : '$unread'),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _NotificationPanel extends StatelessWidget {
  const _NotificationPanel({
    required this.center,
    required this.onOpen,
    required this.title,
    this.itemBuilder,
  });

  final NotificationCenter center;
  final NotificationItemBuilder? itemBuilder;
  final String title;
  final void Function(NotificationItem item) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 8,
      borderRadius: AbraRadius.medium,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 540),
        child: ListenableBuilder(
          listenable: center,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    TextButton(
                      onPressed: center.unreadCount == 0
                          ? null
                          : center.markAllRead,
                      child: const Text('Mark all read'),
                    ),
                  ],
                ),
              ),
              if (center.pushAvailable && !center.pushEnabled)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: const Text('Get alerts even when this page is closed'),
                  trailing: TextButton(
                    onPressed: center.enablePush,
                    child: const Text('Turn on'),
                  ),
                ),
              const Divider(height: 1),
              Flexible(child: _body(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (center.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Text(
            center.isLoading
                ? 'Loading...'
                : center.error != null
                ? 'Could not load notifications.'
                : 'No notifications yet.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      itemCount: center.items.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final item = center.items[index];
        void open() {
          center.markRead(item);
          onOpen(item);
        }

        if (itemBuilder case final build?) return build(context, item, open);
        return ListTile(
          onTap: open,
          leading: Icon(
            Icons.circle,
            size: 10,
            color: item.read ? Colors.transparent : AbraColors.blue,
          ),
          title: Text(
            item.title,
            style: TextStyle(
              fontWeight: item.read ? FontWeight.w400 : FontWeight.w700,
            ),
          ),
          subtitle: Text(
            '${item.body}\n${timeAgo(item.createdAt)}',
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
          ),
          isThreeLine: true,
        );
      },
    );
  }
}

/// Asks the person to allow notifications (a button, because some browsers
/// only show the question after a tap), or explains how to undo a refusal.
/// Shows nothing when push is already on or not possible here.
class PushPermissionBanner extends StatelessWidget {
  const PushPermissionBanner({
    required this.center,
    this.blockedMessage =
        'Notifications are blocked on this device, so you will not be told when '
        'the app is closed. Allow them in your browser or phone settings.',
    this.askMessage =
        'Turn on notifications to hear about decisions even when the app is closed.',
    this.turnOnLabel = 'Turn on',
    super.key,
  });

  final NotificationCenter center;

  /// The app's own words for the warning, the question and its button.
  final String blockedMessage;
  final String askMessage;
  final String turnOnLabel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: center,
    builder: (context, _) {
      if (!center.pushAvailable) return const SizedBox.shrink();
      final denied = center.pushPermission == PushPermission.denied;
      if (center.pushPermission != PushPermission.notAsked && !denied) {
        return const SizedBox.shrink();
      }
      final theme = Theme.of(context);
      return Semantics(
        container: true,
        liveRegion: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: AbraSpacing.lg,
            vertical: AbraSpacing.sm,
          ),
          color: denied ? AbraColors.orangeContainer : AbraColors.lightBlue,
          child: Wrap(
            spacing: AbraSpacing.md,
            runSpacing: AbraSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Icon(
                denied
                    ? Icons.notifications_off_outlined
                    : Icons.notifications_active_outlined,
                color: denied ? AbraColors.orangeDark : AbraColors.deepBlue,
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Text(
                  denied ? blockedMessage : askMessage,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: denied ? AbraColors.orangeDark : AbraColors.deepBlue,
                  ),
                ),
              ),
              if (!denied)
                FilledButton(
                  onPressed: () => unawaited(center.enablePush()),
                  child: Text(turnOnLabel),
                ),
            ],
          ),
        ),
      );
    },
  );
}
