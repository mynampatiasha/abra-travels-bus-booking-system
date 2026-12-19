import 'package:flutter/material.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../../core/ui/responsive.dart';
import '../../../l10n/customer_strings.dart';

/// The bottom sheet of the seat screen (or the card beside the map on wide
/// screens): who runs the bus, its rating and type, then the chosen seats,
/// their total and "Continue".
class SeatBookingSummary extends StatelessWidget {
  const SeatBookingSummary({
    required this.operatorName,
    required this.busType,
    required this.summary,
    required this.total,
    required this.onContinue,
    this.rating,
    this.ratingCount,
    this.asCard = false,
    super.key,
  });

  final String operatorName;
  final String busType;

  /// Average of the operator's ratings; null with none yet.
  final double? rating;

  /// How many ratings; null while the seat map loads.
  final int? ratingCount;

  /// "2 seats • L1, L2" or "No seats selected".
  final String summary;
  final String total;
  final VoidCallback? onContinue;

  /// Drawn as a card beside the map instead of a sheet at the bottom.
  final bool asCard;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final count = ratingCount;
    final average = rating;
    final operatorLine = Wrap(
      key: const ValueKey<String>('seat-summary-operator'),
      spacing: AbraSpacing.sm,
      runSpacing: AbraSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Text(
          operatorName,
          style: textTheme.titleSmall?.copyWith(color: AbraColors.navy),
        ),
        if (count != null)
          if (count > 0 && average != null)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.star_rounded, size: 16, color: AbraColors.tealDark),
                const SizedBox(width: 2),
                Text(
                  l10n.text(CustomerStrings.seatRatingSummary, <String, Object?>{
                    'rating': average.toStringAsFixed(1),
                    'count': count,
                  }),
                  style: textTheme.bodySmall,
                ),
              ],
            )
          else
            Text(
              l10n.text(CustomerStrings.seatNoRatings),
              style: textTheme.bodySmall?.copyWith(color: AbraColors.textSecondary),
            ),
        if (busType.trim().isNotEmpty)
          Text(
            busType,
            style: textTheme.bodySmall?.copyWith(color: AbraColors.textSecondary),
          ),
      ],
    );
    final seats = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          summary,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: textTheme.bodySmall?.copyWith(color: AbraColors.textSecondary),
        ),
        Text(total, style: textTheme.titleMedium?.copyWith(color: AbraColors.navy)),
      ],
    );
    final stack = asCard || CustomerLayout.shouldStack(context);
    final button = AbraButton(
      label: l10n.text(CustomerStrings.seatContinue),
      variant: AbraButtonVariant.callToAction,
      expand: stack,
      onPressed: onContinue,
    );
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        operatorLine,
        const Divider(height: AbraSpacing.lg),
        if (stack) ...<Widget>[
          seats,
          const SizedBox(height: AbraSpacing.sm),
          button,
        ] else
          Row(
            children: <Widget>[
              Expanded(child: seats),
              const SizedBox(width: AbraSpacing.lg),
              button,
            ],
          ),
      ],
    );
    if (asCard) return AbraCard(child: content);
    final gutter = AbraResponsive.gutter(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AbraColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AbraRadius.lg)),
        boxShadow: AbraShadows.raised,
      ),
      child: SafeArea(
        top: false,
        child: CenteredContent(
          padding: EdgeInsets.fromLTRB(gutter, AbraSpacing.md, gutter, AbraSpacing.md),
          child: content,
        ),
      ),
    );
  }
}
