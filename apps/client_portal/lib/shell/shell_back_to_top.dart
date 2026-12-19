import 'package:flutter/material.dart';
import 'package:shared_theme/shared_theme.dart';

/// A small "back to top" button over the page on phones, shown once the page
/// itself has been scrolled down more than a screen. It follows the page's
/// own vertical scroll (the one at least half the screen tall), not small
/// lists inside it.
class ShellBackToTop extends StatefulWidget {
  const ShellBackToTop({
    required this.enabled,
    required this.pageKey,
    required this.child,
    super.key,
  });

  /// Only on phones; on wider screens nothing changes.
  final bool enabled;

  /// The current page: the button hides when the person goes to another one.
  final String pageKey;
  final Widget child;

  @override
  State<ShellBackToTop> createState() => _ShellBackToTopState();
}

class _ShellBackToTopState extends State<ShellBackToTop> {
  BuildContext? _scrollContext;
  bool _visible = false;

  @override
  void didUpdateWidget(ShellBackToTop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageKey != widget.pageKey ||
        oldWidget.enabled != widget.enabled) {
      _scrollContext = null;
      _visible = false;
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (!widget.enabled) return false;
    final m = n.metrics;
    if (m.axis != Axis.vertical) return false;
    final screen = MediaQuery.sizeOf(context).height;
    // Small boxes (a list in a card, a dialog) are not the page.
    if (m.viewportDimension < screen * 0.5) return false;
    _scrollContext = n.context;
    final show = m.pixels > m.viewportDimension;
    if (show != _visible) setState(() => _visible = show);
    return false;
  }

  void _toTop() {
    final scrollContext = _scrollContext;
    if (scrollContext == null || !scrollContext.mounted) return;
    final position = Scrollable.maybeOf(scrollContext)?.position;
    if (position == null || !position.hasPixels) return;
    position.animateTo(
      0,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final show = widget.enabled && _visible;
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(
        children: <Widget>[
          Positioned.fill(child: widget.child),
          Positioned(
            right: 14,
            bottom: 14 + MediaQuery.paddingOf(context).bottom,
            child: IgnorePointer(
              ignoring: !show,
              child: AnimatedOpacity(
                opacity: show ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: AnimatedScale(
                  scale: show ? 1 : 0.8,
                  duration: const Duration(milliseconds: 180),
                  child: show
                      ? Material(
                          key: const Key('back-to-top'),
                          color: AbraColors.deepBlue,
                          elevation: 4,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: _toTop,
                            child: const Tooltip(
                              message: 'Back to top',
                              child: SizedBox(
                                width: 44,
                                height: 44,
                                child: Icon(
                                  Icons.keyboard_arrow_up_rounded,
                                  color: Colors.white,
                                  size: 26,
                                ),
                              ),
                            ),
                          ),
                        )
                      : const SizedBox(width: 44, height: 44),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
