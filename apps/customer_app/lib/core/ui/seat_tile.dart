import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_theme/shared_theme.dart';

/// How a seat looks. Not the booking status itself: the screen maps its
/// seat status and selection to one of these.
enum SeatTileState {
  available,
  selected,
  booked,

  /// Booked, and the passenger is a woman.
  bookedByWoman,

  /// Free, but only a woman may take it (beside a woman's seat).
  ladiesOnly,

  /// Free, and marked for ladies in the operator's layout.
  reservedForLadies,
  blocked;

  /// Taken: drawn grey, never chosen.
  bool get isBooked => this == booked || this == bookedByWoman;
}

/// The shape of a seat: an upright seat, a reclining semi-sleeper (longer,
/// with a deep backrest) or a lying berth (long, with the pillow marked).
enum SeatTileShape { seat, semiSleeper, berth }

/// Colours of seats and of their legend, kept here so that the seat map and
/// its legend always agree. They follow the approved design.
abstract final class SeatColors {
  static const Color border = Color(0xFF9FB3C3);
  static const Color booked = Color(0xFFE5EAEE);
  static const Color bookedText = Color(0xFF8A9AA7);
  static const Color blockedText = Color(0xFFB7C4CF);

  /// The outline of ladies-only seats.
  static const Color ladies = Color(0xFFE0559A);

  /// The fill of a seat booked by a woman, and of a seat marked for ladies.
  static const Color ladiesTint = Color(0xFFFBE3EF);

  /// Text on a seat booked by a woman.
  static const Color ladiesText = Color(0xFFB03A78);
}

/// One seat or berth of a bus. Selected, booked, ladies-only and blocked
/// differ by more than colour: a selected seat is filled and shows a check,
/// a blocked one is hatched with a dashed outline, a ladies-only one has a
/// thick outline, and every one has a text label for screen readers.
///
/// [width] and [height] come from the available width of the seat map, so
/// the grid always fits. A booked seat answers a tap with a tooltip
/// ([bookedMessage]); a blocked seat does not react.
class SeatTile extends StatefulWidget {
  const SeatTile({
    required this.id,
    required this.state,
    required this.width,
    required this.height,
    required this.semanticsLabel,
    this.price,
    this.shape = SeatTileShape.seat,
    this.bookedMessage,
    this.onTap,
    this.minHitSize = AbraSizes.minTouchTarget,
    super.key,
  });

  final String id;
  final SeatTileState state;
  final double width;
  final double height;

  /// "Seat L6, available, 1,150 rupees" in the user's language.
  final String semanticsLabel;

  /// The formatted fare; not shown on booked and blocked seats.
  final String? price;
  final SeatTileShape shape;

  /// Shown above a booked seat when it is tapped.
  final String? bookedMessage;

  /// Called when an available, selected or ladies-only seat is tapped.
  final VoidCallback? onTap;

  /// Smallest width and height of the area that reacts to a tap, even when
  /// the seat is drawn smaller. 0 for decorations that are not tapped.
  final double minHitSize;

  @override
  State<SeatTile> createState() => _SeatTileState();
}

class _SeatTileState extends State<SeatTile> {
  final GlobalKey<TooltipState> _tooltip = GlobalKey<TooltipState>();

  static const double _radius = 8;

  /// A booked seat only explains itself; it is never passed on as a tap.
  void _tap() {
    if (widget.state.isBooked) {
      _tooltip.currentState?.ensureTooltipVisible();
      return;
    }
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final state = widget.state;
    final (
      Color background,
      Color foreground,
      Color border,
      double thickness,
    ) = switch (state) {
      SeatTileState.available => (
        AbraColors.white,
        AbraColors.navy,
        SeatColors.border,
        1.5,
      ),
      SeatTileState.selected => (
        AbraColors.blue,
        AbraColors.white,
        AbraColors.deepBlue,
        1.5,
      ),
      SeatTileState.booked => (
        SeatColors.booked,
        SeatColors.bookedText,
        SeatColors.booked,
        1.5,
      ),
      SeatTileState.bookedByWoman => (
        SeatColors.ladiesTint,
        SeatColors.ladiesText,
        SeatColors.ladies,
        1.5,
      ),
      SeatTileState.ladiesOnly => (
        AbraColors.white,
        AbraColors.navy,
        SeatColors.ladies,
        2,
      ),
      SeatTileState.reservedForLadies => (
        SeatColors.ladiesTint,
        AbraColors.navy,
        SeatColors.ladies,
        1.5,
      ),
      SeatTileState.blocked => (
        AbraColors.white,
        SeatColors.blockedText,
        SeatColors.border,
        1.5,
      ),
    };
    final isBlocked = state == SeatTileState.blocked;
    final showsPrice = widget.price != null && !state.isBooked && !isBlocked;
    final womanMark =
        state == SeatTileState.bookedByWoman ||
        state == SeatTileState.ladiesOnly ||
        state == SeatTileState.reservedForLadies;
    final radius = BorderRadius.circular(_radius);

    // The seat is drawn at its own size; the area that reacts to a tap is at
    // least [minHitSize] square, centred on it. The grid leaves room for it,
    // so the areas of neighbouring seats never overlap.
    final hitWidth = math.max(widget.width, widget.minHitSize);
    final hitHeight = math.max(widget.height, widget.minHitSize);

    Widget tile = SizedBox(
      width: hitWidth,
      height: hitHeight,
      child: Material(
        color: Colors.transparent,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            SizedBox(
              width: widget.width,
              height: widget.height,
              child: CustomPaint(
                painter: _SeatPainter(
                  shape: widget.shape,
                  fill: isBlocked ? null : background,
                  border: border,
                  thickness: thickness,
                ),
                child: Padding(
                  // Keeps the words clear of the armrests, backrest and pillow
                  padding: switch (widget.shape) {
                    SeatTileShape.seat => EdgeInsets.only(
                      left: widget.width * 0.12,
                      right: widget.width * 0.12,
                      bottom: widget.height * 0.2,
                    ),
                    SeatTileShape.semiSleeper => EdgeInsets.only(
                      left: widget.width * 0.12,
                      right: widget.width * 0.12,
                      bottom: widget.height * 0.3,
                    ),
                    SeatTileShape.berth => EdgeInsets.only(
                      top: widget.height * 0.22,
                    ),
                  },
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (state == SeatTileState.selected)
                                    Icon(
                                      Icons.check_rounded,
                                      size: 12,
                                      color: foreground,
                                    )
                                  else if (womanMark)
                                    Icon(
                                      Icons.female_rounded,
                                      key: const ValueKey<String>(
                                        'seat-woman-mark',
                                      ),
                                      size: 12,
                                      color: SeatColors.ladies,
                                    ),
                                  Text(
                                    widget.id,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: foreground,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                              if (showsPrice)
                                Text(
                                  widget.price!,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: foreground,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: InkWell(
                borderRadius: radius,
                onTap: isBlocked ? null : _tap,
              ),
            ),
          ],
        ),
      ),
    );

    if (state.isBooked && widget.bookedMessage != null) {
      tile = Tooltip(
        key: _tooltip,
        message: widget.bookedMessage,
        triggerMode: TooltipTriggerMode.manual,
        showDuration: const Duration(milliseconds: 1600),
        child: tile,
      );
    }

    final tappable = !isBlocked && !state.isBooked;
    return Semantics(
      container: true,
      button: tappable,
      enabled: tappable,
      selected: state == SeatTileState.selected,
      label: widget.semanticsLabel,
      excludeSemantics: true,
      onTap: tappable ? _tap : null,
      child: tile,
    );
  }
}

/// A seat seen from above, the front of the bus at the top: a chair with its
/// backrest and two armrests, or a long berth with its pillow. [fill] is null
/// for a seat that is not for sale: stripes and a dashed outline.
class _SeatPainter extends CustomPainter {
  const _SeatPainter({
    required this.shape,
    required this.fill,
    required this.border,
    required this.thickness,
  });

  final SeatTileShape shape;
  final Color? fill;
  final Color border;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final parts = <RRect>[];
    final RRect body;
    if (shape == SeatTileShape.semiSleeper) {
      // A longer chair with a deep, reclined backrest and a footrest line.
      final arm = w * 0.12;
      body = RRect.fromLTRBAndCorners(
        arm * 0.6, 0, w - arm * 0.6, h * 0.8,
        topLeft: const Radius.circular(8),
        topRight: const Radius.circular(8),
        bottomLeft: const Radius.circular(4),
        bottomRight: const Radius.circular(4),
      );
      parts
        ..add(RRect.fromLTRBR(0, h * 0.4, arm, h * 0.9, const Radius.circular(4)))
        ..add(RRect.fromLTRBR(w - arm, h * 0.4, w, h * 0.9, const Radius.circular(4)))
        ..add(RRect.fromLTRBR(arm * 0.5, h * 0.68, w - arm * 0.5, h, const Radius.circular(6)))
        ..add(RRect.fromLTRBR(w * 0.22, h * 0.04, w * 0.78, h * 0.1, const Radius.circular(3)));
    } else if (shape == SeatTileShape.seat) {
      final arm = w * 0.13;
      body = RRect.fromLTRBAndCorners(
        arm * 0.6, 0, w - arm * 0.6, h * 0.84,
        topLeft: const Radius.circular(10),
        topRight: const Radius.circular(10),
        bottomLeft: const Radius.circular(4),
        bottomRight: const Radius.circular(4),
      );
      parts
        // Armrests, then the backrest across the rear.
        ..add(RRect.fromLTRBR(0, h * 0.34, arm, h * 0.92, const Radius.circular(4)))
        ..add(RRect.fromLTRBR(w - arm, h * 0.34, w, h * 0.92, const Radius.circular(4)))
        ..add(RRect.fromLTRBR(arm * 0.5, h * 0.76, w - arm * 0.5, h, const Radius.circular(6)));
    } else {
      body = RRect.fromLTRBR(0, 0, w, h, const Radius.circular(10));
      // The pillow.
      parts.add(RRect.fromLTRBR(w * 0.16, h * 0.07, w * 0.84, h * 0.2, const Radius.circular(5)));
    }

    final outline = Paint()
      ..color = border
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness;
    final color = fill;
    if (color == null) {
      canvas
        ..save()
        ..clipRRect(body);
      final stripe = Paint()
        ..color = SeatColors.booked
        ..strokeWidth = 3;
      for (double x = -h; x < w; x += 7) {
        canvas.drawLine(Offset(x, h), Offset(x + h, 0), stripe);
      }
      canvas.restore();
      final path = Path()..addRRect(body.deflate(thickness / 2));
      for (final part in parts) {
        path.addRRect(part.deflate(thickness / 2));
      }
      for (final metric in path.computeMetrics()) {
        for (double d = 0; d < metric.length; d += 6) {
          canvas.drawPath(metric.extractPath(d, d + 3), outline);
        }
      }
      return;
    }

    final inside = Paint()..color = color;
    // Armrests, backrest and pillow are a shade darker than the cushion.
    final raised = Paint()
      ..color = Color.alphaBlend(border.withValues(alpha: 0.28), color);
    canvas
      ..drawRRect(body, inside)
      ..drawRRect(body.deflate(thickness / 2), outline);
    for (final part in parts) {
      canvas
        ..drawRRect(part, raised)
        ..drawRRect(part.deflate(thickness / 2), outline);
    }
  }

  @override
  bool shouldRepaint(_SeatPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.fill != fill ||
      oldDelegate.border != border ||
      oldDelegate.thickness != thickness;
}
