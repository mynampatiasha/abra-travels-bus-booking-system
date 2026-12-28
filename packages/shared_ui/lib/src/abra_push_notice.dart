import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'abra_motion.dart';

/// Semantic kind for a live push notice card.
enum AbraPushNoticeKind { success, info, warning, error }

/// Visual and content specification for a live push notice.
@immutable
class AbraPushNoticeSpec {
  const AbraPushNoticeSpec({
    required this.kind,
    required this.tag,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.icon,
    this.boldTerms = const <String>[],
    this.timeLabel = 'just now',
    this.urgent = false,
  });

  /// Classifies a notification payload into the matching visual kind, tag,
  /// icon, primary action label, and bolded key terms.
  factory AbraPushNoticeSpec.fromNotification({
    required String type,
    required String title,
    required String body,
    Map<String, String> data = const <String, String>{},
    String? primaryLabel,
    String? timeLabel,
    String? fallbackTitle,
    String? tag,
  }) {
    final normalizedType = type.toLowerCase();
    final trimmedTitle = title.trim();
    final trimmedBody = body.trim();

    String resolvedTitle = trimmedTitle;
    String resolvedMessage = trimmedBody;
    if (resolvedMessage.isEmpty && resolvedTitle.contains(':')) {
      final idx = resolvedTitle.indexOf(':');
      resolvedTitle = trimmedTitle.substring(0, idx).trim();
      resolvedMessage = trimmedTitle.substring(idx + 1).trim();
    } else if (resolvedTitle.isEmpty && resolvedMessage.contains(':')) {
      final idx = resolvedMessage.indexOf(':');
      resolvedTitle = resolvedMessage.substring(0, idx).trim();
      resolvedMessage = resolvedMessage.substring(idx + 1).trim();
    }
    if (resolvedTitle.isEmpty) {
      resolvedTitle = fallbackTitle ?? 'Notification';
    }

    final combined = '$normalizedType ${resolvedTitle.toLowerCase()} ${resolvedMessage.toLowerCase()}';
    final resolvedTag = tag ?? _resolveTag(normalizedType, combined);
    final kind = _resolveKind(normalizedType, combined);
    final urgent = kind == AbraPushNoticeKind.error &&
        (normalizedType.contains('sos') || combined.contains('sos'));

    final resolvedPrimaryLabel = primaryLabel ?? switch (kind) {
      AbraPushNoticeKind.error when urgent => 'Acknowledge',
      AbraPushNoticeKind.warning => 'Review',
      AbraPushNoticeKind.info when resolvedTag == 'KYC' || combined.contains('review') => 'Review',
      _ => 'Open',
    };

    final icon = switch (kind) {
      AbraPushNoticeKind.success => Icons.check_rounded,
      AbraPushNoticeKind.error when urgent => Icons.warning_amber_rounded,
      AbraPushNoticeKind.error => Icons.error_outline_rounded,
      AbraPushNoticeKind.warning when resolvedTag == 'Offers' => Icons.local_offer_outlined,
      AbraPushNoticeKind.warning => Icons.pending_actions_rounded,
      AbraPushNoticeKind.info when resolvedTag == 'KYC' => Icons.description_outlined,
      AbraPushNoticeKind.info when resolvedTag == 'Fleet' => Icons.directions_bus_outlined,
      AbraPushNoticeKind.info when resolvedTag == 'Offers' => Icons.local_offer_outlined,
      AbraPushNoticeKind.info when resolvedTag == 'Bank' => Icons.account_balance_outlined,
      AbraPushNoticeKind.info => Icons.notifications_none_rounded,
    };

    final boldTerms = <String>{
      for (final key in const <String>[
        'operatorName',
        'companyName',
        'busNumber',
        'registrationNumber',
        'offerCode',
        'code',
        'driverName',
        'captainName',
        'location',
        'placeName',
        'pnr',
        'alertNumber',
        'ticketNumber',
      ])
        if ((data[key] ?? '').trim().isNotEmpty) data[key]!.trim(),
    }.toList(growable: false);

    return AbraPushNoticeSpec(
      kind: kind,
      tag: resolvedTag,
      title: resolvedTitle,
      message: resolvedMessage,
      primaryLabel: resolvedPrimaryLabel,
      icon: icon,
      boldTerms: boldTerms,
      timeLabel: timeLabel ?? 'just now',
      urgent: urgent,
    );
  }

  final AbraPushNoticeKind kind;
  final String tag;
  final String title;
  final String message;
  final String primaryLabel;
  final IconData icon;
  final List<String> boldTerms;
  final String timeLabel;
  final bool urgent;

  static String _resolveTag(String type, String combined) {
    // First: the words name a company or a route, so 'Bus' in a name must not decide the tag
    if (type.startsWith('rating')) return 'Feedback';
    if (type.contains('sos') || combined.contains('sos')) return 'SOS';
    if (type.contains('kyc') ||
        type.contains('onboarding') ||
        combined.contains('document') ||
        combined.contains('kyc')) {
      return 'KYC';
    }
    if (type.contains('offer') ||
        type.contains('coupon') ||
        combined.contains('offer')) {
      return 'Offers';
    }
    if (type.contains('bank') ||
        type.contains('payout') ||
        type.contains('settlement') ||
        type.contains('refund') ||
        combined.contains('bank')) {
      return 'Bank';
    }
    if (type.contains('bus') ||
        type.contains('fleet') ||
        combined.contains('bus')) {
      return 'Fleet';
    }
    if (type.contains('trip') || combined.contains('trip')) return 'Trips';
    if (type.contains('booking') || combined.contains('booking')) return 'Bookings';
    if (type.contains('ticket') || combined.contains('ticket')) return 'Support';
    if (type.contains('report') || combined.contains('report')) return 'Reports';
    return 'Notice';
  }

  static AbraPushNoticeKind _resolveKind(String type, String combined) {
    if (type.contains('sos') ||
        combined.contains('sos') ||
        type.contains('reject') ||
        type.contains('fail') ||
        combined.contains('rejected') ||
        combined.contains('failed') ||
        combined.contains('declined')) {
      return AbraPushNoticeKind.error;
    }
    if (type.contains('approv') ||
        type.contains('verif') ||
        combined.contains('approved') ||
        combined.contains('verified') ||
        combined.contains('ready for trips') ||
        combined.contains('settled')) {
      return AbraPushNoticeKind.success;
    }
    if (combined.contains('needs approval') ||
        combined.contains('waiting for approval') ||
        type.contains('offer.request') ||
        type.contains('offer-request') ||
        combined.contains('offer request') ||
        type.contains('pending') ||
        type.contains('expir') ||
        type.contains('report')) {
      return AbraPushNoticeKind.warning;
    }
    return AbraPushNoticeKind.info;
  }
}

/// Interactive top-right live push notice stack matching the approved Abra
/// Travels push notice design.
abstract final class AbraPushNotice {
  /// Maximum cards visible at once; older notices collapse into "+N more".
  static const int maxVisible = 3;

  /// Default auto-dismiss duration per kind (`Duration.zero` = sticky).
  static Duration durationOf(AbraPushNoticeKind kind) => switch (kind) {
        AbraPushNoticeKind.success => const Duration(seconds: 6),
        AbraPushNoticeKind.info => const Duration(seconds: 7),
        AbraPushNoticeKind.warning => const Duration(seconds: 7),
        AbraPushNoticeKind.error => Duration.zero,
      };

  /// Shows a live push notice in the app's root overlay.
  static void show(
    BuildContext context, {
    required AbraPushNoticeSpec spec,
    VoidCallback? onOpen,
    VoidCallback? onMarkRead,
    VoidCallback? onClose,
    VoidCallback? onOpenNotificationsPanel,
    Duration? duration,
    String? markReadLabel,
    String? closeLabel,
    String Function(int count)? moreLabel,
  }) {
    if (!context.mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || !overlay.mounted) return;
    _PushNoticeStack.of(overlay).add(
      _PushNoticeEntryData(
        id: _nextId++,
        spec: spec,
        duration: duration ?? durationOf(spec.kind),
        onOpen: onOpen,
        onMarkRead: onMarkRead,
        onClose: onClose,
        onOpenNotificationsPanel: onOpenNotificationsPanel,
        markReadLabel: markReadLabel,
        closeLabel: closeLabel,
        moreLabel: moreLabel,
      ),
    );
  }

  /// Closes all visible push notices and clears the "+N more" counter.
  static void dismissAll(BuildContext context) {
    if (!context.mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null || !overlay.mounted) return;
    _PushNoticeStack._stacks[overlay]?.clear();
  }

  static int _nextId = 0;
}

class _PushNoticePalette {
  const _PushNoticePalette({
    required this.c,
    required this.c2,
    required this.soft,
  });

  final Color c;
  final Color c2;
  final Color soft;

  static _PushNoticePalette of(AbraPushNoticeKind kind) => switch (kind) {
        AbraPushNoticeKind.success => const _PushNoticePalette(
            c: Color(0xFF15803D),
            c2: Color(0xFF22C55E),
            soft: Color(0xFFDCFCE7),
          ),
        AbraPushNoticeKind.info => const _PushNoticePalette(
            c: Color(0xFF1D63D8),
            c2: Color(0xFF3B82F6),
            soft: Color(0xFFDBEAFE),
          ),
        AbraPushNoticeKind.warning => const _PushNoticePalette(
            c: Color(0xFFB45309),
            c2: Color(0xFFF59E0B),
            soft: Color(0xFFFEF3C7),
          ),
        AbraPushNoticeKind.error => const _PushNoticePalette(
            c: Color(0xFFB91C1C),
            c2: Color(0xFFEF4444),
            soft: Color(0xFFFEE2E2),
          ),
      };
}

class _PushNoticeEntryData {
  _PushNoticeEntryData({
    required this.id,
    required this.spec,
    required this.duration,
    this.onOpen,
    this.onMarkRead,
    this.onClose,
    this.onOpenNotificationsPanel,
    this.markReadLabel,
    this.closeLabel,
    this.moreLabel,
  });

  final int id;
  final AbraPushNoticeSpec spec;
  final Duration duration;
  final VoidCallback? onOpen;
  final VoidCallback? onMarkRead;
  final VoidCallback? onClose;
  final VoidCallback? onOpenNotificationsPanel;
  final String? markReadLabel;
  final String? closeLabel;
  final String Function(int count)? moreLabel;
}

class _PushNoticeStack {
  _PushNoticeStack._(this._overlay);

  static final Map<OverlayState, _PushNoticeStack> _stacks =
      <OverlayState, _PushNoticeStack>{};

  static _PushNoticeStack of(OverlayState overlay) =>
      _stacks.putIfAbsent(overlay, () => _PushNoticeStack._(overlay));

  final OverlayState _overlay;
  final List<_PushNoticeEntryData> _items = <_PushNoticeEntryData>[];
  int _hiddenCount = 0;
  OverlayEntry? _entry;
  VoidCallback? _onOpenPanel;
  String Function(int count)? _moreLabel;

  void add(_PushNoticeEntryData item) {
    _items.insert(0, item);
    if (item.onOpenNotificationsPanel != null) {
      _onOpenPanel = item.onOpenNotificationsPanel;
    }
    if (item.moreLabel != null) {
      _moreLabel = item.moreLabel;
    }
    if (_items.length > AbraPushNotice.maxVisible) {
      _hiddenCount += _items.length - AbraPushNotice.maxVisible;
      _items.removeRange(AbraPushNotice.maxVisible, _items.length);
    }
    _ensureEntry();
    _entry?.markNeedsBuild();

    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    if (view != null) {
      final announcement = '${item.spec.title}: ${item.spec.message}';
      unawaited(
        SemanticsService.sendAnnouncement(
          view,
          announcement,
          TextDirection.ltr,
          assertiveness: item.spec.kind == AbraPushNoticeKind.error
              ? Assertiveness.assertive
              : Assertiveness.polite,
        ),
      );
    }
  }

  /// Bound to the notice's own id: its place in the list may change while it is closing.
  VoidCallback _dismissed(int id) => () => remove(id);

  void remove(int id) {
    _items.removeWhere((item) => item.id == id);
    _cleanupOrRebuild();
  }

  void openPanel() {
    final cb = _onOpenPanel;
    _hiddenCount = 0;
    _cleanupOrRebuild();
    cb?.call();
  }

  void clear() {
    _items.clear();
    _hiddenCount = 0;
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    _stacks.remove(_overlay);
  }

  void _cleanupOrRebuild() {
    if (_items.isEmpty && _hiddenCount == 0) {
      clear();
    } else {
      _entry?.markNeedsBuild();
    }
  }

  void _ensureEntry() {
    if (_entry != null) return;
    _entry = OverlayEntry(
      builder: (context) {
        final size = MediaQuery.sizeOf(context);
        final isPhone = size.width < 640;
        final topOffset = isPhone ? 70.0 : 76.0;
        return Positioned(
          top: topOffset,
          right: isPhone ? 10 : 20,
          left: isPhone ? 10 : null,
          width: isPhone ? null : 400,
          child: Material(
            type: MaterialType.transparency,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.max(200, size.height - topOffset - 12),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    for (var i = 0; i < _items.length; i++) ...<Widget>[
                      if (i > 0) const SizedBox(height: 12),
                      AbraPushNoticeCard(
                        key: ValueKey<int>(_items[i].id),
                        spec: _items[i].spec,
                        duration: _items[i].duration,
                        onOpen: _items[i].onOpen,
                        onMarkRead: _items[i].onMarkRead,
                        onClose: _items[i].onClose,
                        onDismissed: _dismissed(_items[i].id),
                        markReadLabel: _items[i].markReadLabel,
                        closeLabel: _items[i].closeLabel,
                      ),
                    ],
                    if (_hiddenCount > 0) ...<Widget>[
                      const SizedBox(height: 10),
                      _MoreNoticesPill(
                        count: _hiddenCount,
                        onTap: openPanel,
                        label: _moreLabel?.call(_hiddenCount),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    _overlay.insert(_entry!);
  }
}

class _MoreNoticesPill extends StatelessWidget {
  const _MoreNoticesPill({
    required this.count,
    required this.onTap,
    this.label,
  });

  final int count;
  final VoidCallback onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(99),
      elevation: 4,
      shadowColor: const Color(0x1F0F172A),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label ?? '+$count more in notifications',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1D63D8),
            ),
          ),
        ),
      ),
    );
  }
}

/// Visual card for a single live push notice.
class AbraPushNoticeCard extends StatefulWidget {
  const AbraPushNoticeCard({
    required this.spec,
    required this.duration,
    required this.onDismissed,
    this.onOpen,
    this.onMarkRead,
    this.onClose,
    this.markReadLabel,
    this.closeLabel,
    super.key,
  });

  final AbraPushNoticeSpec spec;
  final Duration duration;
  final VoidCallback? onOpen;
  final VoidCallback? onMarkRead;
  final VoidCallback? onClose;
  final VoidCallback onDismissed;
  final String? markReadLabel;
  final String? closeLabel;

  @override
  State<AbraPushNoticeCard> createState() => _AbraPushNoticeCardState();
}

class _AbraPushNoticeCardState extends State<AbraPushNoticeCard>
    with TickerProviderStateMixin {
  Timer? _timer;
  bool _hovered = false;
  bool _closing = false;
  bool _reducedMotion = false;
  bool _initialized = false;

  late final AnimationController _slideController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    reverseDuration: const Duration(milliseconds: 350),
  );
  late final Animation<double> _slideProgress = CurvedAnimation(
    parent: _slideController,
    curve: const Cubic(0.2, 0.9, 0.25, 1.15),
    reverseCurve: Curves.easeIn,
  );

  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  late final AnimationController _blinkController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late final AnimationController _shakeController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );

  final FocusNode _focusNode = FocusNode();
  int _pulseCount = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = AbraMotion.isReduced(context);
    if (_initialized) return;
    _initialized = true;

    if (_reducedMotion) {
      _slideController.value = 1;
    } else {
      unawaited(_slideController.forward());
      _pulseController.addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted && !_closing) {
          _pulseCount++;
          if (_pulseCount < 2) {
            _pulseController.forward(from: 0);
          }
        }
      });
      unawaited(_pulseController.forward());
      unawaited(_blinkController.repeat(reverse: true));

      if (widget.spec.urgent) {
        Future<void>.delayed(const Duration(milliseconds: 500), () {
          if (mounted && !_closing) {
            unawaited(_shakeController.forward(from: 0));
          }
        });
      }
    }

    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    if (widget.duration <= Duration.zero || _hovered || _closing) return;
    _timer = Timer(widget.duration, () => _close(markRead: false, open: false));
  }

  void _pauseTimer() {
    _timer?.cancel();
  }

  Future<void> _close({required bool markRead, required bool open}) async {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();

    if (open) {
      widget.onOpen?.call();
    } else if (markRead) {
      widget.onMarkRead?.call();
    } else {
      widget.onClose?.call();
    }

    if (!_reducedMotion && mounted) {
      await _slideController.reverse();
    }
    if (mounted) {
      widget.onDismissed();
    }
  }

  void _handleCardTap() {
    if (widget.onOpen == null) return;
    unawaited(_close(markRead: true, open: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _focusNode.dispose();
    _slideController.dispose();
    _pulseController.dispose();
    _blinkController.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = _PushNoticePalette.of(widget.spec.kind);
    final borderColor = Color.lerp(Colors.white, palette.c, 0.25)!;
    final hasTarget = widget.onOpen != null;

    return Semantics(
      container: true,
      liveRegion: true,
      label: '${widget.spec.tag}. ${widget.spec.title}. ${widget.spec.message}',
      child: Focus(
        focusNode: _focusNode,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
            if (hasTarget) {
              _handleCardTap();
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          cursor: hasTarget ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) {
            if (!_hovered) {
              setState(() => _hovered = true);
              _pauseTimer();
            }
          },
          onExit: (_) {
            if (_hovered) {
              setState(() => _hovered = false);
              _startTimer();
            }
          },
          child: AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[
              _slideProgress,
              _shakeController,
            ]),
            builder: (context, child) {
              final slideT = _slideProgress.value;
              final slideX = (1.0 - slideT) * 440.0;
              final scale = _closing ? 1.0 : (0.96 + 0.04 * slideT);
              final shakeX = _shakeController.isAnimating
                  ? math.sin(_shakeController.value * math.pi * 4) * 6.0
                  : 0.0;
              final hoverY = (!_reducedMotion && _hovered && !_closing) ? -3.0 : 0.0;
              final hoverScale =
                  (!_reducedMotion && _hovered && !_closing) ? 1.01 : 1.0;

              return Opacity(
                opacity: slideT.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(slideX + shakeX, hoverY),
                  child: Transform.scale(
                    scale: scale * hoverScale,
                    child: child,
                  ),
                ),
              );
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: hasTarget ? _handleCardTap : null,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                  boxShadow: _hovered
                      ? const <BoxShadow>[
                          BoxShadow(
                            color: Color(0x3D0F172A),
                            blurRadius: 50,
                            offset: Offset(0, 24),
                          ),
                        ]
                      : const <BoxShadow>[
                          BoxShadow(
                            color: Color(0x2E0F172A),
                            blurRadius: 40,
                            offset: Offset(0, 18),
                          ),
                          BoxShadow(
                            color: Color(0x140F172A),
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  children: <Widget>[
                    // Left 5px gradient strip
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: 5,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[palette.c2, palette.c],
                          ),
                        ),
                      ),
                    ),
                    // Top-right soft radial glow
                    Positioned(
                      right: -40,
                      top: -40,
                      width: 130,
                      height: 130,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: <Color>[
                                palette.c2.withValues(alpha: 0.18),
                                palette.c2.withValues(alpha: 0),
                              ],
                              stops: const <double>[0, 0.7],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _NoticeIcon(
                            icon: widget.spec.icon,
                            palette: palette,
                            pulseAnimation: _pulseController,
                            reducedMotion: _reducedMotion,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    _NoticeTag(
                                      tag: widget.spec.tag,
                                      palette: palette,
                                      blinkAnimation: _blinkController,
                                      reducedMotion: _reducedMotion,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      widget.spec.timeLabel,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  widget.spec.title,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                if (widget.spec.message.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 2),
                                  _RichNoticeMessage(
                                    message: widget.spec.message,
                                    boldTerms: widget.spec.boldTerms,
                                  ),
                                ],
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: <Widget>[
                                    if (hasTarget)
                                      _PrimaryNoticeButton(
                                        label: widget.spec.primaryLabel,
                                        palette: palette,
                                        onPressed: _handleCardTap,
                                      ),
                                    _MarkReadButton(
                                      label: widget.markReadLabel,
                                      onPressed: () => unawaited(
                                        _close(markRead: true, open: false),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Semantics(
                            button: true,
                            label: widget.closeLabel ?? 'Close',
                            child: SizedBox(
                              width: 32,
                              height: 32,
                              child: IconButton(
                                padding: EdgeInsets.zero,
                                tooltip: widget.closeLabel ?? 'Close',
                                onPressed: () => unawaited(
                                  _close(markRead: false, open: false),
                                ),
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoticeIcon extends StatelessWidget {
  const _NoticeIcon({
    required this.icon,
    required this.palette,
    required this.pulseAnimation,
    required this.reducedMotion,
  });

  final IconData icon;
  final _PushNoticePalette palette;
  final Animation<double> pulseAnimation;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 46,
      height: 46,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          if (!reducedMotion)
            AnimatedBuilder(
              animation: pulseAnimation,
              builder: (context, _) {
                final t = pulseAnimation.value;
                if (t == 0 || t >= 1) return const SizedBox.shrink();
                final scale = 0.9 + (0.35 * t);
                final opacity = 0.7 * (1.0 - t);
                return Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(
                        color: palette.c2.withValues(alpha: opacity),
                        width: 2,
                      ),
                    ),
                  ),
                );
              },
            ),
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[palette.c2, palette.c],
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: palette.c.withValues(alpha: 0.4),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ],
      ),
    );
  }
}

class _NoticeTag extends StatelessWidget {
  const _NoticeTag({
    required this.tag,
    required this.palette,
    required this.blinkAnimation,
    required this.reducedMotion,
  });

  final String tag;
  final _PushNoticePalette palette;
  final Animation<double> blinkAnimation;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: palette.soft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (reducedMotion)
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: palette.c,
                shape: BoxShape.circle,
              ),
            )
          else
            AnimatedBuilder(
              animation: blinkAnimation,
              builder: (context, _) {
                final opacity = 0.25 + 0.75 * blinkAnimation.value;
                return Opacity(
                  opacity: opacity,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: palette.c,
                      shape: BoxShape.circle,
                    ),
                  ),
                );
              },
            ),
          const SizedBox(width: 6),
          Text(
            tag.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.44,
              color: palette.c,
            ),
          ),
        ],
      ),
    );
  }
}

class _RichNoticeMessage extends StatelessWidget {
  const _RichNoticeMessage({
    required this.message,
    required this.boldTerms,
  });

  final String message;
  final List<String> boldTerms;

  @override
  Widget build(BuildContext context) {
    const baseStyle = TextStyle(
      fontSize: 13,
      color: Color(0xFF334155),
      height: 1.45,
    );
    const boldStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: Color(0xFF0F172A),
      height: 1.45,
    );

    if (boldTerms.isEmpty) {
      return Text(message, style: baseStyle);
    }

    final escaped = boldTerms
        .where((t) => t.isNotEmpty)
        .map(RegExp.escape)
        .toList(growable: false);
    if (escaped.isEmpty) {
      return Text(message, style: baseStyle);
    }

    final pattern = RegExp('(${escaped.join('|')})');
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in pattern.allMatches(message)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: message.substring(cursor, match.start)));
      }
      spans.add(TextSpan(text: match.group(0), style: boldStyle));
      cursor = match.end;
    }
    if (cursor < message.length) {
      spans.add(TextSpan(text: message.substring(cursor)));
    }

    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }
}

class _PrimaryNoticeButton extends StatelessWidget {
  const _PrimaryNoticeButton({
    required this.label,
    required this.palette,
    required this.onPressed,
  });

  final String label;
  final _PushNoticePalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[palette.c2, palette.c],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: palette.c.withValues(alpha: 0.35),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            constraints: const BoxConstraints(minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MarkReadButton extends StatelessWidget {
  const _MarkReadButton({required this.onPressed, this.label});

  final VoidCallback onPressed;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          constraints: const BoxConstraints(minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          alignment: Alignment.center,
          child: Text(
            label ?? 'Mark read',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF334155),
            ),
          ),
        ),
      ),
    );
  }
}
