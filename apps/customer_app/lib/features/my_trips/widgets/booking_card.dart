import 'package:flutter/material.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../../core/format/dates.dart';
import '../../../core/format/rupees.dart';
import '../../../core/ui/route_label.dart';
import '../../../l10n/customer_strings.dart';
import '../../discovery/controllers/travel_dates.dart';
import '../../discovery/widgets/discovery_text.dart';
import '../models/trip_models.dart';

/// The status of a booking as a coloured badge with words (never colour
/// alone): Confirmed (green), Completed (navy), Cancelled (red) and Refund
/// processing (amber).
class BookingStatusBadge extends StatelessWidget {
  const BookingStatusBadge({
    required this.booking,
    this.cancelledPart = false,
    super.key,
  });

  final Booking booking;

  /// The badge of the cancelled seats of a booking whose other seats stand
  /// (the card in the Cancelled list): Cancelled, Refund processing or Refunded.
  final bool cancelledPart;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final status = cancelledPart ? BookingStatus.cancelled : booking.status;
    final (String key, AbraStatusTone tone) = switch (status) {
      BookingStatus.confirmed => (
        CustomerStrings.statusConfirmed,
        AbraStatusTone.success,
      ),
      BookingStatus.completed => (
        CustomerStrings.statusCompleted,
        AbraStatusTone.neutral,
      ),
      BookingStatus.cancelled =>
        booking.refund == null
            ? (CustomerStrings.statusCancelled, AbraStatusTone.danger)
            : booking.refund!.stage == RefundStage.refunded
            ? (CustomerStrings.statusRefunded, AbraStatusTone.success)
            : (CustomerStrings.statusRefundProcessing, AbraStatusTone.warning),
    };
    return AbraStatusBadge(label: l10n.text(key), tone: tone);
  }
}

/// One booking in a My trips list: date and status, route, times, seats and
/// the amount. The whole card opens the booking.
///
/// A booking with some seats cancelled shows twice: in Upcoming or Completed
/// with the seats that stand and what the customer paid less the refund, and
/// in Cancelled ([cancelledPart]) with only the cancelled seats and the
/// refund.
class BookingCard extends StatelessWidget {
  const BookingCard({
    required this.booking,
    required this.now,
    required this.onTap,
    this.cancelledPart = false,
    super.key,
  });

  final Booking booking;
  final DateTime now;
  final VoidCallback onTap;
  final bool cancelledPart;

  /// The seats this card is about, and the amount it shows.
  static ({List<String> seats, int amountPaise}) shownFor(
    Booking booking, {
    required bool cancelledPart,
  }) {
    final all = booking.ticket.seatIds;
    final cancelled = booking.cancelledSeatIds;
    final refundPaise = booking.refund != null && !booking.refund!.failed
        ? booking.refund!.amountPaise
        : 0;
    final whole = booking.status == BookingStatus.cancelled || cancelled.isEmpty;
    if (whole) {
      return (seats: all, amountPaise: booking.ticket.paidPaise);
    }
    if (cancelledPart) {
      return (
        seats: <String>[for (final id in all) if (cancelled.contains(id)) id],
        amountPaise: refundPaise,
      );
    }
    final paid = booking.ticket.paidPaise - refundPaise;
    return (
      seats: <String>[for (final id in all) if (!cancelled.contains(id)) id],
      amountPaise: paid < 0 ? 0 : paid,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final text = DiscoveryText(l10n);
    final textTheme = Theme.of(context).textTheme;
    final ticket = booking.ticket;
    final date = DateTime.tryParse(ticket.travelDate);
    final isToday =
        date != null &&
        TravelDates.format(date) == TravelDates.format(TravelDates.today(now));
    final dateText = date == null
        ? ticket.travelDate
        : formatShortDate(l10n, TravelDates.asLocalDate(date));
    final shown = shownFor(booking, cancelledPart: cancelledPart);
    final seats = l10n.text(CustomerStrings.tripsCardSeats, <String, Object?>{
      'count': shown.seats.length,
      'seats': shown.seats.join(', '),
    });
    final times = l10n.text(CustomerStrings.tripsCardTimes, <String, Object?>{
      'departure': text.time(ticket.departureAt, ticket.timezone),
      'arrival': text.time(ticket.arrivalAt, ticket.timezone),
      'operator': ticket.operatorName,
    });
    return AbraCard(
      onTap: onTap,
      semanticLabel:
          '$dateText, ${ticket.originName}, ${ticket.destinationName}, '
          '$times, $seats',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AbraSpacing.md,
            runSpacing: AbraSpacing.xs,
            children: <Widget>[
              Text(
                isToday
                    ? '$dateText • ${l10n.text(CustomerStrings.tripsToday)}'
                    : dateText,
                style: textTheme.bodySmall,
              ),
              BookingStatusBadge(
                booking: booking,
                cancelledPart: cancelledPart,
              ),
            ],
          ),
          const SizedBox(height: AbraSpacing.sm),
          Row(
            children: <Widget>[
              Expanded(
                child: RouteLabel(
                  from: ticket.originName,
                  to: ticket.destinationName,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, size: AbraSizes.icon),
            ],
          ),
          const SizedBox(height: AbraSpacing.xs),
          Text(times, style: textTheme.bodySmall),
          const SizedBox(height: AbraSpacing.sm),
          Row(
            children: <Widget>[
              Expanded(child: Text(seats, style: textTheme.bodyMedium)),
              Text(
                formatRupees(
                  l10n,
                  shown.amountPaise,
                  currencyCode: ticket.currency,
                ),
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
