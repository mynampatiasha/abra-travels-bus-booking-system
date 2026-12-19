import 'package:flutter/material.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../../core/format/dates.dart';
import '../../../core/format/rupees.dart';
import '../../../core/ui/route_label.dart';
import '../../../core/ui/tonal_button.dart';
import '../../../l10n/customer_strings.dart';
import '../../discovery/controllers/travel_dates.dart';
import '../../discovery/models/discovery_models.dart';
import '../../discovery/widgets/discovery_text.dart';
import '../models/booking_models.dart';

/// The trip on the brand gradient: route, operator, date and times.
class ReviewTripHeader extends StatelessWidget {
  const ReviewTripHeader({required this.trip, super.key});

  final TripDetail trip;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final text = DiscoveryText(l10n);
    final textTheme = Theme.of(context).textTheme;
    final date = DateTime.tryParse(trip.travelDate);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: AbraGradients.brand,
        borderRadius: AbraRadius.large,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AbraSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            RouteLabel(
              from: trip.origin.name,
              to: trip.destination.name,
              style: textTheme.titleLarge?.copyWith(color: AbraColors.white),
            ),
            const SizedBox(height: AbraSpacing.xs),
            Text(
              l10n.text(CustomerStrings.reviewRouteLine, <String, Object?>{
                'operator': trip.operator.name,
                'date': date == null
                    ? trip.travelDate
                    : formatShortDate(l10n, TravelDates.asLocalDate(date)),
                'departure': text.time(trip.departureAt, trip.timezone),
                'arrival': text.time(trip.arrivalAt, trip.timezone),
              }),
              style: textTheme.bodySmall?.copyWith(
                color: AbraColors.white.withValues(alpha: 0.9),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Names and seats, one row each.
class ReviewPassengersCard extends StatelessWidget {
  const ReviewPassengersCard({required this.rows, super.key});

  /// (name, seat id) in seat order.
  final List<(String name, String seatId)> rows;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AbraCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text(
              l10n.text(CustomerStrings.reviewPassengers),
              style: textTheme.titleSmall,
            ),
          ),
          const SizedBox(height: AbraSpacing.sm),
          for (final (name, seat) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AbraSpacing.xs),
              child: Row(
                children: <Widget>[
                  Expanded(child: Text(name)),
                  const SizedBox(width: AbraSpacing.md),
                  Text(
                    seat,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Where the customer gets on and off.
class ReviewPointsCard extends StatelessWidget {
  const ReviewPointsCard({
    required this.trip,
    required this.boarding,
    required this.dropping,
    super.key,
  });

  final TripDetail trip;
  final TripPoint? boarding;
  final TripPoint? dropping;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final text = DiscoveryText(l10n);
    final textTheme = Theme.of(context).textTheme;
    Widget row(TripPoint? point, String labelKey) => point == null
        ? const SizedBox.shrink()
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Icon(Icons.place_outlined, size: AbraSizes.icon),
              const SizedBox(width: AbraSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(point.name, style: textTheme.titleSmall),
                    Text(
                      l10n.text(labelKey, <String, Object?>{
                        'time': text.time(point.time, trip.timezone),
                      }),
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          );
    return AbraCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          row(boarding, CustomerStrings.reviewBoarding),
          const SizedBox(height: AbraSpacing.md),
          row(dropping, CustomerStrings.reviewDropping),
        ],
      ),
    );
  }
}

/// The coupon box: a field with "Apply", the full server error when a code is
/// refused, the coupons the customer can use on this booking as tappable cards,
/// and the applied state with "Remove".
class CouponCard extends StatefulWidget {
  const CouponCard({
    required this.coupon,
    required this.eligibleCoupons,
    required this.isChecking,
    required this.onApply,
    required this.onRemove,
    this.onClearError,
    this.currencyCode = 'INR',
    super.key,
  });

  final CouponState coupon;
  final List<EligibleCoupon> eligibleCoupons;
  final bool isChecking;
  final ValueChanged<String> onApply;
  final VoidCallback onRemove;
  final VoidCallback? onClearError;
  final String currencyCode;

  @override
  State<CouponCard> createState() => _CouponCardState();
}

class _CouponCardState extends State<CouponCard> {
  late final TextEditingController _code = TextEditingController(
    text: widget.coupon.code,
  );

  @override
  void didUpdateWidget(covariant CouponCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.coupon.isApplied &&
        !oldWidget.coupon.isApplied &&
        _code.text != widget.coupon.code) {
      _code.value = TextEditingValue(
        text: widget.coupon.code,
        selection: TextSelection.collapsed(offset: widget.coupon.code.length),
      );
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _pickCoupon(String code) {
    if (widget.isChecking) return;
    _code.value = TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: code.length),
    );
    if (widget.coupon.status == CouponStatus.invalid) {
      widget.onClearError?.call();
    }
    widget.onApply(code);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final errorColor = theme.colorScheme.error;
    final coupon = widget.coupon;
    final isInvalid = coupon.status == CouponStatus.invalid;
    final errorMessage = isInvalid
        ? (coupon.message?.trim().isNotEmpty == true
              ? coupon.message!.trim()
              : l10n.text(CustomerStrings.couponInvalid))
        : null;

    return AbraCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text(
              l10n.text(CustomerStrings.couponTitle),
              style: textTheme.titleSmall,
            ),
          ),
          const SizedBox(height: AbraSpacing.sm),
          if (coupon.isApplied)
            Row(
              children: <Widget>[
                const Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: AbraColors.tealDark,
                ),
                const SizedBox(width: AbraSpacing.sm),
                Expanded(
                  child: Text(
                    l10n.text(CustomerStrings.couponApplied, <String, Object?>{
                      'code': coupon.code,
                      'amount': formatRupees(
                        l10n,
                        coupon.discountPaise,
                        currencyCode: widget.currencyCode,
                      ),
                    }),
                    style: textTheme.bodyMedium?.copyWith(
                      color: AbraColors.tealDark,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    _code.clear();
                    widget.onRemove();
                  },
                  child: Text(l10n.text(CustomerStrings.couponRemove)),
                ),
              ],
            )
          else ...<Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: l10n.text(CustomerStrings.couponCodeLabel),
                      enabledBorder: isInvalid
                          ? OutlineInputBorder(
                              borderRadius: AbraRadius.medium,
                              borderSide: BorderSide(color: errorColor),
                            )
                          : null,
                      focusedBorder: isInvalid
                          ? OutlineInputBorder(
                              borderRadius: AbraRadius.medium,
                              borderSide: BorderSide(
                                color: errorColor,
                                width: 1.5,
                              ),
                            )
                          : null,
                    ),
                    onChanged: (_) {
                      if (widget.coupon.status == CouponStatus.invalid) {
                        widget.onClearError?.call();
                      }
                    },
                    onSubmitted: widget.onApply,
                  ),
                ),
                const SizedBox(width: AbraSpacing.md),
                Padding(
                  padding: const EdgeInsets.only(top: AbraSpacing.xs),
                  child: TonalButton(
                    label: l10n.text(CustomerStrings.couponApply),
                    isLoading: widget.isChecking,
                    onPressed: () => widget.onApply(_code.text),
                  ),
                ),
              ],
            ),
            if (errorMessage != null) ...<Widget>[
              const SizedBox(height: AbraSpacing.xs + 2),
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: errorColor,
                      ),
                    ),
                    const SizedBox(width: AbraSpacing.xs),
                    Expanded(
                      child: Text(
                        errorMessage,
                        softWrap: true,
                        style: textTheme.bodySmall?.copyWith(color: errorColor),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (widget.eligibleCoupons.isNotEmpty) ...<Widget>[
              const SizedBox(height: AbraSpacing.md),
              Text(
                l10n.text(CustomerStrings.couponForYouTitle),
                style: textTheme.labelLarge?.copyWith(
                  color: AbraColors.textSecondary,
                ),
              ),
              const SizedBox(height: AbraSpacing.sm),
              for (var i = 0; i < widget.eligibleCoupons.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: AbraSpacing.sm),
                _EligibleCouponTile(
                  coupon: widget.eligibleCoupons[i],
                  currencyCode: widget.currencyCode,
                  enabled: !widget.isChecking,
                  onTap: () => _pickCoupon(widget.eligibleCoupons[i].code),
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

class _EligibleCouponTile extends StatelessWidget {
  const _EligibleCouponTile({
    required this.coupon,
    required this.currencyCode,
    required this.enabled,
    required this.onTap,
  });

  final EligibleCoupon coupon;
  final String currencyCode;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final saved = formatRupees(
      l10n,
      coupon.discountPaise,
      currencyCode: currencyCode,
    );
    final conditions = coupon.terms.join(' ');

    return Material(
      color: AbraColors.tealDark.withValues(alpha: 0.04),
      borderRadius: AbraRadius.medium,
      child: InkWell(
        borderRadius: AbraRadius.medium,
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.all(AbraSpacing.md),
          decoration: BoxDecoration(
            borderRadius: AbraRadius.medium,
            border: Border.all(
              color: AbraColors.tealDark.withValues(alpha: 0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: AbraSpacing.sm,
                runSpacing: AbraSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: <Widget>[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: AbraColors.white,
                      borderRadius: AbraRadius.small,
                      border: Border.all(
                        color: AbraColors.tealDark.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AbraSpacing.sm,
                        vertical: AbraSpacing.xs,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.local_offer_outlined,
                            size: 14,
                            color: AbraColors.tealDark,
                          ),
                          const SizedBox(width: AbraSpacing.xs),
                          Text(
                            coupon.code,
                            style: textTheme.labelLarge?.copyWith(
                              color: AbraColors.tealDark,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Text(
                    l10n.text(CustomerStrings.couponYouSave, <String, Object?>{
                      'amount': saved,
                    }),
                    style: textTheme.bodySmall?.copyWith(
                      color: AbraColors.tealDark,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (coupon.offer.isNotEmpty) ...<Widget>[
                const SizedBox(height: AbraSpacing.xs + 2),
                Text(
                  coupon.offer,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (conditions.isNotEmpty) ...<Widget>[
                const SizedBox(height: AbraSpacing.xs),
                Text(
                  conditions,
                  style: textTheme.bodySmall?.copyWith(
                    color: AbraColors.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: AbraSpacing.xs + 2),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  l10n.text(CustomerStrings.couponTapToApply),
                  style: textTheme.labelMedium?.copyWith(
                    color: AbraColors.tealDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The cancellation policy as an accordion.
class CancellationPolicyCard extends StatelessWidget {
  const CancellationPolicyCard({required this.rules, super.key});

  final List<CancellationRule> rules;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    String window(CancellationRule rule) {
      final from = rule.fromHoursBefore;
      if (from == null) {
        return l10n.text(CustomerStrings.cancelPolicyBefore, <String, Object?>{
          'hours': rule.toHoursBefore,
        });
      }
      if (rule.toHoursBefore == 0) {
        return l10n.text(CustomerStrings.cancelPolicyUnder, <String, Object?>{
          'hours': from,
        });
      }
      return l10n.text(CustomerStrings.cancelPolicyBetween, <String, Object?>{
        'from': rule.toHoursBefore,
        'to': from,
      });
    }

    return AbraCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: AbraSpacing.lg),
          childrenPadding: const EdgeInsets.fromLTRB(
            AbraSpacing.lg,
            0,
            AbraSpacing.lg,
            AbraSpacing.md,
          ),
          title: Text(
            l10n.text(CustomerStrings.cancelPolicyTitle),
            style: textTheme.titleSmall,
          ),
          children: <Widget>[
            for (final rule in rules)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AbraSpacing.xs + 2,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(child: Text(window(rule))),
                    const SizedBox(width: AbraSpacing.md),
                    Text(
                      rule.refundPercent == 0
                          ? l10n.text(CustomerStrings.cancelPolicyNoRefund)
                          : l10n.text(
                              CustomerStrings.cancelPolicyRefund,
                              <String, Object?>{'percent': rule.refundPercent},
                            ),
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "I agree to the Terms and the cancellation policy", as a checkbox row.
class TermsCheckbox extends StatelessWidget {
  const TermsCheckbox({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    return CheckboxListTile(
      value: value,
      onChanged: (checked) => onChanged(checked ?? false),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      title: Text(l10n.text(CustomerStrings.termsAgree)),
    );
  }
}
