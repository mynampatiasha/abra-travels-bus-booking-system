import 'package:flutter/material.dart';

/// The gradient a summary card is drawn in (the approved list page design).
enum PortalKpiTone {
  blue(Color(0xFF1D63D8), Color(0xFF3B82F6)),
  green(Color(0xFF15803D), Color(0xFF22C55E)),
  amber(Color(0xFFB45309), Color(0xFFF59E0B)),
  violet(Color(0xFF6D28D9), Color(0xFFA78BFA));

  const PortalKpiTone(this.start, this.end);

  final Color start;
  final Color end;

  /// Blue, green, amber, violet, then round again: the card at [index] in a
  /// row of cards.
  static PortalKpiTone at(int index) => values[index % values.length];
}

/// Summary card: a gradient card about 80 px tall with white text, the icon
/// in a soft white rounded square beside the number and its label.
///
/// Tapping it calls [onTap]; [isHighlighted] outlines it (for a card that is
/// the filter in use).
class PortalKpiCard extends StatelessWidget {
  const PortalKpiCard({
    required this.icon,
    required this.value,
    required this.label,
    this.iconColor,
    this.tone = PortalKpiTone.blue,
    this.isHighlighted = false,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String value;
  final String label;

  /// Kept for callers written for the earlier white card; the gradient
  /// [tone] now sets the colours.
  final Color? iconColor;
  final PortalKpiTone tone;
  final bool isHighlighted;
  final VoidCallback? onTap;

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(14));

  @override
  Widget build(BuildContext context) {
    final card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: _radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[tone.start, tone.end],
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x1A0F172A),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: _radius,
          onTap: onTap,
          child: ClipRRect(
            borderRadius: _radius,
            child: Stack(
              children: <Widget>[
                // The soft circle in the top right corner.
                Positioned(
                  right: -26,
                  top: -26,
                  width: 90,
                  height: 90,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 80),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(icon, color: Colors.white, size: 22),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  value,
                                  style: const TextStyle(
                                    fontSize: 26,
                                    height: 1,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.white.withValues(alpha: 0.95),
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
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
    );
    if (!isHighlighted) return card;
    // The card in use: a dark outline just outside it (the card keeps its
    // size).
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        card,
        Positioned(
          left: -5,
          top: -5,
          right: -5,
          bottom: -5,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.all(Radius.circular(19)),
                border: Border.all(color: const Color(0xFF0F172A), width: 3),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A row of summary cards: four to a row on wide screens; under 760 px one
/// row that swipes sideways and snaps to each card.
///
/// Each card's [PortalKpiCard.tone] is left as the page set it.
class PortalKpiRow extends StatefulWidget {
  const PortalKpiRow({required this.cards, super.key});

  final List<Widget> cards;

  /// Below this width the cards swipe instead of sharing the row.
  static const double swipeBelow = 760;

  @override
  State<PortalKpiRow> createState() => _PortalKpiRowState();
}

class _PortalKpiRowState extends State<PortalKpiRow> {
  PageController? _pages;

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  PageController _pagesFor(double fraction) {
    final current = _pages;
    if (current != null && current.viewportFraction == fraction) {
      return current;
    }
    // Disposed after this frame: the old PageView may still hold it now.
    if (current != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => current.dispose());
    }
    return _pages = PageController(viewportFraction: fraction);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final cards = widget.cards;
      final width = constraints.maxWidth;
      if (width >= PortalKpiRow.swipeBelow) {
        const gap = 14.0;
        return Column(
          children: <Widget>[
            for (var start = 0; start < cards.length; start += 4) ...<Widget>[
              if (start > 0) const SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (var i = start; i < start + 4; i++) ...<Widget>[
                      if (i > start) const SizedBox(width: gap),
                      Expanded(
                        child: i < cards.length
                            ? cards[i]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      }
      const gap = 12.0;
      final cardWidth = (width * 0.72).clamp(0.0, 220.0);
      final fraction = width <= 0
          ? 1.0
          : ((cardWidth + gap) / width).clamp(0.1, 1.0);
      return SizedBox(
        height: 104,
        child: PageView(
          controller: _pagesFor(fraction),
          padEnds: false,
          clipBehavior: Clip.none,
          children: <Widget>[
            for (final card in cards)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, gap - 6, 10),
                child: card,
              ),
          ],
        ),
      );
    },
  );
}
