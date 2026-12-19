import 'dart:async';

import 'package:flutter/material.dart';

/// What a notification card says about the thing that happened.
enum AbraToastKind { success, error, warning, info }

/// An optional button on a notification card, such as Undo or View.
@immutable
class AbraToastAction {
  const AbraToastAction({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;
}

/// The notification cards of the web apps: a card at the top right, below
/// the top bar (across the top on phones), that closes by itself.
///
/// ```dart
/// AbraToast.success(context, 'Staff member added');
/// AbraToast.error(context, 'Could not save the trip', message: reason);
/// AbraToast.info(
///   context,
///   'Bus deleted',
///   action: AbraToastAction(label: 'Undo', onPressed: undo),
/// );
/// ```
///
/// When the message is shown after an `await`, take the handle first, the
/// same way as `ScaffoldMessenger.of(context)`:
///
/// ```dart
/// final toast = AbraToast.of(context);
/// await save();
/// toast.success('Saved');
/// ```
///
/// Success and info stay 4 seconds, warnings 5, errors 7 and a card with a
/// button 6, unless [duration] says otherwise. Pointing at a card pauses its
/// time. At most [maxVisible] cards show at once; a new one pushes out the
/// oldest. The cards sit in the app's top-level [Overlay], so they show
/// above open dialogs and can be called from inside one.
abstract final class AbraToast {
  /// The most cards on screen at once.
  static const int maxVisible = 3;

  /// Whether the shared widgets (refresh, share) say their messages with
  /// these cards. Off by default, so apps that still use SnackBars keep
  /// them; the admin app and the client portal turn it on at start-up.
  static bool replacesSnackBars = false;

  /// How long a card of [kind] stays when nothing else is said.
  static Duration durationOf(AbraToastKind kind, {bool hasAction = false}) {
    if (hasAction) return const Duration(seconds: 6);
    return switch (kind) {
      AbraToastKind.success => const Duration(seconds: 4),
      AbraToastKind.info => const Duration(seconds: 4),
      AbraToastKind.warning => const Duration(seconds: 5),
      AbraToastKind.error => const Duration(seconds: 7),
    };
  }

  /// The handle for [context]'s app. It keeps working after [context] has
  /// gone (for example after a dialog closed), as long as the app is open.
  static AbraToaster of(BuildContext context) =>
      AbraToaster._(Overlay.maybeOf(context, rootOverlay: true));

  static void success(
    BuildContext context,
    String title, {
    String? message,
    AbraToastAction? action,
    Duration? duration,
  }) => show(
    context,
    AbraToastKind.success,
    title,
    message: message,
    action: action,
    duration: duration,
  );

  static void error(
    BuildContext context,
    String title, {
    String? message,
    AbraToastAction? action,
    Duration? duration,
  }) => show(
    context,
    AbraToastKind.error,
    title,
    message: message,
    action: action,
    duration: duration,
  );

  static void warning(
    BuildContext context,
    String title, {
    String? message,
    AbraToastAction? action,
    Duration? duration,
  }) => show(
    context,
    AbraToastKind.warning,
    title,
    message: message,
    action: action,
    duration: duration,
  );

  static void info(
    BuildContext context,
    String title, {
    String? message,
    AbraToastAction? action,
    Duration? duration,
  }) => show(
    context,
    AbraToastKind.info,
    title,
    message: message,
    action: action,
    duration: duration,
  );

  /// Shows a card of [kind]. Nothing happens when [context] is no longer
  /// on screen.
  static void show(
    BuildContext context,
    AbraToastKind kind,
    String title, {
    String? message,
    AbraToastAction? action,
    Duration? duration,
  }) {
    if (!context.mounted) return;
    of(
      context,
    ).show(kind, title, message: message, action: action, duration: duration);
  }

  /// Closes every card at once.
  static void dismissAll(BuildContext context) {
    if (!context.mounted) return;
    of(context).dismissAll();
  }
}

/// Shows notification cards in one app; see [AbraToast.of].
class AbraToaster {
  AbraToaster._(this._overlay);

  final OverlayState? _overlay;

  void success(
    String title, {
    String? message,
    AbraToastAction? action,
    Duration? duration,
  }) => show(
    AbraToastKind.success,
    title,
    message: message,
    action: action,
    duration: duration,
  );

  void error(
    String title, {
    String? message,
    AbraToastAction? action,
    Duration? duration,
  }) => show(
    AbraToastKind.error,
    title,
    message: message,
    action: action,
    duration: duration,
  );

  void warning(
    String title, {
    String? message,
    AbraToastAction? action,
    Duration? duration,
  }) => show(
    AbraToastKind.warning,
    title,
    message: message,
    action: action,
    duration: duration,
  );

  void info(
    String title, {
    String? message,
    AbraToastAction? action,
    Duration? duration,
  }) => show(
    AbraToastKind.info,
    title,
    message: message,
    action: action,
    duration: duration,
  );

  void show(
    AbraToastKind kind,
    String title, {
    String? message,
    AbraToastAction? action,
    Duration? duration,
  }) {
    final overlay = _overlay;
    if (overlay == null || !overlay.mounted) return;
    _ToastStack.of(overlay).add(
      _ToastData(
        kind: kind,
        title: title,
        message: (message == null || message.isEmpty) ? null : message,
        action: action,
        duration:
            duration ?? AbraToast.durationOf(kind, hasAction: action != null),
      ),
    );
  }

  /// Closes every card at once.
  void dismissAll() {
    final overlay = _overlay;
    if (overlay == null || !overlay.mounted) return;
    _ToastStack._stacks[overlay]?.clear();
  }
}

class _ToastData {
  _ToastData({
    required this.kind,
    required this.title,
    required this.message,
    required this.action,
    required this.duration,
  });

  final AbraToastKind kind;
  final String title;
  final String? message;
  final AbraToastAction? action;
  final Duration duration;
  final GlobalKey<_AbraToastCardState> key = GlobalKey<_AbraToastCardState>();
}

/// The cards of one overlay, drawn by one overlay entry.
class _ToastStack {
  _ToastStack._(this.overlay);

  static final Expando<_ToastStack> _stacks = Expando<_ToastStack>();

  static _ToastStack of(OverlayState overlay) =>
      _stacks[overlay] ??= _ToastStack._(overlay);

  final OverlayState overlay;
  final GlobalKey<_ToastHostState> _hostKey = GlobalKey<_ToastHostState>();
  final List<_ToastData> toasts = <_ToastData>[];
  OverlayEntry? _entry;

  void add(_ToastData toast) {
    toasts.add(toast);
    while (toasts.length > AbraToast.maxVisible) {
      toasts.removeAt(0);
    }
    // Put the cards on top again, so they show above a dialog that opened
    // after the first card. The host keeps its state (GlobalKey), so cards
    // already on screen keep their time and do not slide in again.
    _entry?.remove();
    _entry = OverlayEntry(
      builder: (_) => _ToastHost(key: _hostKey, stack: this),
    );
    overlay.insert(_entry!);
  }

  void remove(_ToastData toast) {
    if (!toasts.remove(toast)) return;
    if (toasts.isEmpty) {
      _entry?.remove();
      _entry = null;
    } else {
      _hostKey.currentState?.changed();
    }
  }

  void clear() {
    toasts.clear();
    _entry?.remove();
    _entry = null;
  }
}

class _ToastHost extends StatefulWidget {
  const _ToastHost({required this.stack, super.key});

  final _ToastStack stack;

  @override
  State<_ToastHost> createState() => _ToastHostState();
}

class _ToastHostState extends State<_ToastHost> {
  void changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final narrow = media.size.width < 640;
    final top = media.padding.top + (narrow ? 72.0 : 84.0);
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (i, toast) in widget.stack.toasts.indexed)
          Padding(
            key: ObjectKey(toast),
            padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
            child: AbraToastCard(
              key: toast.key,
              kind: toast.kind,
              title: toast.title,
              message: toast.message,
              action: toast.action,
              duration: toast.duration,
              onClosed: () => widget.stack.remove(toast),
            ),
          ),
      ],
    );
    return Stack(
      children: <Widget>[
        if (narrow)
          Positioned(top: top, left: 12, right: 12, child: column)
        else
          Positioned(top: top, right: 24, width: 380, child: column),
      ],
    );
  }
}

/// The colours of one kind of card.
@immutable
class _KindStyle {
  const _KindStyle(this.accent, this.soft, this.icon);

  final Color accent;
  final Color soft;
  final IconData icon;

  static _KindStyle of(AbraToastKind kind) => switch (kind) {
    AbraToastKind.success => const _KindStyle(
      Color(0xFF16A34A),
      Color(0xFFDCFCE7),
      Icons.check_rounded,
    ),
    AbraToastKind.error => const _KindStyle(
      Color(0xFFDC2626),
      Color(0xFFFEE2E2),
      Icons.warning_amber_rounded,
    ),
    AbraToastKind.warning => const _KindStyle(
      Color(0xFFD97706),
      Color(0xFFFEF3C7),
      Icons.error_outline_rounded,
    ),
    AbraToastKind.info => const _KindStyle(
      Color(0xFF1D63D8),
      Color(0xFFDBEAFE),
      Icons.info_outline_rounded,
    ),
  };
}

/// One notification card. [AbraToast] shows these; a test can find them by
/// this type.
class AbraToastCard extends StatefulWidget {
  const AbraToastCard({
    required this.kind,
    required this.title,
    required this.duration,
    required this.onClosed,
    this.message,
    this.action,
    super.key,
  });

  final AbraToastKind kind;
  final String title;
  final String? message;
  final AbraToastAction? action;

  /// How long the card stays while nobody points at it.
  final Duration duration;

  /// Called once the card has closed (after it slid out).
  final VoidCallback onClosed;

  @override
  State<AbraToastCard> createState() => _AbraToastCardState();
}

class _AbraToastCardState extends State<AbraToastCard>
    with SingleTickerProviderStateMixin {
  // A plain timer, not an animation, counts the time: it does not keep
  // frames coming, so `pumpAndSettle` in tests behaves as with a SnackBar.
  static const Duration _tick = Duration(milliseconds: 100);

  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    reverseDuration: const Duration(milliseconds: 200),
  );
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _slide,
    curve: Curves.easeOut,
    reverseCurve: Curves.easeIn,
  );
  Timer? _timer;
  Duration _elapsed = Duration.zero;
  bool _hovered = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_tick, (_) {
      if (_hovered || _closing) return;
      _elapsed += _tick;
      if (_elapsed >= widget.duration) _close();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_slide.status == AnimationStatus.dismissed && !_closing) {
      if (_reducedMotion) {
        _slide.value = 1;
      } else {
        _slide.forward();
      }
    }
  }

  bool get _reducedMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void dispose() {
    _timer?.cancel();
    _curved.dispose();
    _slide.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();
    if (!_reducedMotion && mounted) {
      await _slide.reverse().orCancel.catchError((Object _) {});
    }
    widget.onClosed();
  }

  void _pressAction() {
    final action = widget.action;
    unawaited(_close());
    action?.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final style = _KindStyle.of(widget.kind);
    final card = dark ? const Color(0xFF1E293B) : Colors.white;
    final text = dark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final muted = dark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
    final border = dark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final action = widget.action;

    final body = Material(
      type: MaterialType.transparency,
      child: Container(
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x380F172A),
              blurRadius: 32,
              offset: Offset(0, 12),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(14, 14, 10, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ExcludeSemantics(
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: style.soft,
                  shape: BoxShape.circle,
                ),
                child: Icon(style.icon, size: 20, color: style.accent),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    widget.title,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: text,
                    ),
                  ),
                  if (widget.message != null) ...<Widget>[
                    const SizedBox(height: 3),
                    Text(
                      widget.message!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        height: 1.45,
                        color: muted,
                      ),
                    ),
                  ],
                  if (action != null) ...<Widget>[
                    const SizedBox(height: 6),
                    OutlinedButton(
                      onPressed: _pressAction,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: style.accent,
                        side: BorderSide(color: style.accent),
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(action.label),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 4),
            Semantics(
              container: true,
              button: true,
              label: 'Close notification',
              excludeSemantics: true,
              child: SizedBox.square(
                dimension: 32,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  iconSize: 16,
                  color: muted,
                  onPressed: () => unawaited(_close()),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final curved = _curved;
    return Semantics(
      container: true,
      liveRegion: true,
      child: MouseRegion(
        onEnter: (_) => _hovered = true,
        onExit: (_) => _hovered = false,
        child: FadeTransition(
          opacity: curved,
          // Screen readers get the words at once, not after the fade-in
          alwaysIncludeSemantics: true,
          child: AnimatedBuilder(
            animation: curved,
            builder: (context, child) => Transform.translate(
              offset: Offset(28 * (1 - curved.value), 0),
              child: child,
            ),
            child: body,
          ),
        ),
      ),
    );
  }
}
