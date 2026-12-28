import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../core/format/rupees.dart';
import '../../l10n/customer_strings.dart';
import '../../routing/app_routes.dart';
import '../discovery/controllers/trip_selection_controller.dart';
import 'controllers/booking_context.dart';
import 'controllers/booking_draft_controller.dart';
import 'controllers/fare_calculator.dart';
import 'controllers/payment_controller.dart';
import 'controllers/seat_hold_controller.dart';
import 'controllers/ticket_actions.dart';
import 'controllers/url_launcher_provider.dart';
import 'models/payment_models.dart';
import 'models/ticket_models.dart';
import 'repositories/booking_repository.dart';
import 'widgets/booking_step_loader.dart';
import 'widgets/booking_step_scaffold.dart';
import 'widgets/fare_widgets.dart';
import 'widgets/hold_widgets.dart';
import 'widgets/payment_states.dart';
import 'widgets/payment_widgets.dart';
import '../my_trips/repositories/trips_repository.dart';
import '../../routing/booking_reference.dart';

/// Payment: the four ways to pay, one open at a time, then "processing",
/// and, when it goes wrong, "payment failed" with a way on. The seats stay
/// held meanwhile; when the hold runs out the customer is told the seats
/// were released.
class PaymentScreen extends ConsumerWidget {
  const PaymentScreen({required this.tripId, super.key});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AbraLocalizations.of(context);
    return BookingStepLoader(
      tripId: tripId,
      title: l10n.text(CustomerStrings.payTitle),
      builder: (context, booking) =>
          _PaymentFlow(tripId: tripId, booking: booking),
    );
  }
}

class _PaymentFlow extends ConsumerWidget {
  const _PaymentFlow({required this.tripId, required this.booking});

  final String tripId;
  final BookingContext booking;

  int _totalPaise(WidgetRef ref) => FareCalculator.compute(
    basePaise: booking.basePaise,
    discountPaise: ref.read(couponDiscountProvider(tripId)),
    rates: ref.read(feeRatesProvider).value ?? FeeRates.standard,
  ).totalPaise;

  Future<void> _pay(BuildContext context, WidgetRef ref) async {
    final amount = _totalPaise(ref);
    final draft = ref.read(bookingDraftProvider(tripId));
    final selection = ref.read(tripSelectionProvider(tripId));
    final hold = ref.read(seatHoldProvider(tripId));
    if (hold == null) return;
    // Kept from before the payment: once it is paid the seats count as taken and this page is
    // replaced, and the customer must still reach the ticket.
    final router = GoRouter.of(context);
    final trips = ref.read(tripsRepositoryProvider);
    final seatHold = ref.read(seatHoldProvider(tripId).notifier);
    final result = await ref
        .read(paymentProvider(tripId).notifier)
        .pay(
          request: BookingRequest(
            tripId: tripId,
            lockId: hold.lockId,
            seatIds: booking.seatIds,
            passengers: draft.passengers,
            contact: draft.contact,
            gst: draft.gst,
            boardingPointId: selection.boardingPointId ?? '',
            droppingPointId: selection.droppingPointId ?? '',
            couponCode: draft.coupon.isApplied ? draft.coupon.code : null,
            tripHint: booking.trip,
            expectedAmountPaise: amount,
          ),
          amountPaise: amount,
          now: ref.read(bookingClockProvider)(),
        );
    if (result == null) return;
    switch (result.outcome) {
      case PaymentOutcome.success:
        seatHold.release();
        unawaited(_openConfirmed(router, trips, result.bookingId ?? ''));
      case PaymentOutcome.timeout:
        router.go(AppRoutes.tripHoldExpired(tripId));
      case PaymentOutcome.failed:
        break;
    }
  }

  /// Makes the payment link and hands the request to the share sheet, or
  /// with [whatsApp] opens WhatsApp with it written.
  Future<void> _share(
    BuildContext context,
    WidgetRef ref, {
    bool whatsApp = false,
  }) async {
    final l10n = AbraLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final amount = _totalPaise(ref);
    final draft = ref.read(bookingDraftProvider(tripId));
    final selection = ref.read(tripSelectionProvider(tripId));
    final hold = ref.read(seatHoldProvider(tripId));
    if (hold == null) return;
    try {
      final link = await ref
          .read(paymentProvider(tripId).notifier)
          .shareLink(
            request: BookingRequest(
              tripId: tripId,
              lockId: hold.lockId,
              seatIds: booking.seatIds,
              passengers: draft.passengers,
              contact: draft.contact,
              gst: draft.gst,
              boardingPointId: selection.boardingPointId ?? '',
              droppingPointId: selection.droppingPointId ?? '',
              couponCode: draft.coupon.isApplied ? draft.coupon.code : null,
              tripHint: booking.trip,
              expectedAmountPaise: amount,
            ),
          );
      final total = formatRupees(
        l10n,
        amount,
        currencyCode: booking.trip.currency,
      );
      final message = l10n.text(
        CustomerStrings.payShareMessage,
        <String, Object?>{'amount': total, 'link': link},
      );
      if (whatsApp) {
        if (!context.mounted) return;
        await AbraShare.whatsApp(
          context,
          message: message,
          opener: ref.read(urlLauncherProvider),
        );
      } else {
        await ref.read(shareTextProvider)(message);
      }
    } on Object {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.text(CustomerStrings.payShareFailed))),
      );
    }
  }

  void _backToReview(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.tripReview(tripId));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AbraLocalizations.of(context);
    final state = ref.watch(paymentProvider(tripId));
    final notifier = ref.read(paymentProvider(tripId).notifier);
    final currency = booking.trip.currency;
    // Someone else paid the shared link: on to the ticket
    ref.listen(paymentProvider(tripId).select((s) => s.sharedResult), (_, paid) {
      if (paid == null) return;
      final router = GoRouter.of(context);
      final trips = ref.read(tripsRepositoryProvider);
      ref.read(seatHoldProvider(tripId).notifier).release();
      if (paid.outcome == PaymentOutcome.success) {
        unawaited(_openConfirmed(router, trips, paid.bookingId ?? ''));
      } else {
        router.go(AppRoutes.tripHoldExpired(tripId));
      }
    });
    final amount = formatRupees(
      l10n,
      FareCalculator.compute(
        basePaise: booking.basePaise,
        discountPaise: ref.watch(couponDiscountProvider(tripId)),
        rates: ref.watch(feeRatesProvider).value ?? FeeRates.standard,
      ).totalPaise,
      currencyCode: currency,
    );

    if (state.phase == PaymentPhase.processing) {
      // Nothing to press and no way out until the answer comes.
      return PopScope(
        canPop: false,
        child: Scaffold(
          appBar: AbraTopBar(
            title: l10n.text(CustomerStrings.payProcessingBarTitle),
            subtitle: l10n.text(CustomerStrings.payProcessingBarSubtitle),
            automaticallyImplyLeading: false,
          ),
          body: PaymentStatePage(child: PaymentProcessingCard(amount: amount)),
        ),
      );
    }

    if (state.phase == PaymentPhase.failed) {
      return Scaffold(
        appBar: AbraTopBar(
          title: l10n.text(CustomerStrings.payFailedBarTitle),
          subtitle: l10n.text(CustomerStrings.payFailedBarSubtitle),
          actions: <Widget>[HoldChip(tripId: tripId)],
        ),
        body: PaymentStatePage(
          child: PaymentFailedCard(
            failureCode: state.failureCode,
            reference: state.reference,
            onRetry: () => _pay(context, ref),
            onChangeMethod: notifier.changeMethod,
            onBack: () => _backToReview(context),
          ),
        ),
      );
    }

    void pay() => _pay(context, ref);
    final payLabel = l10n.text(CustomerStrings.payAction, <String, Object?>{
      'amount': amount,
    });
    final left = ref.watch(holdSecondsProvider(tripId)).value ?? 0;

    return BookingStepScaffold(
      tripId: tripId,
      title: l10n.text(CustomerStrings.payTitle),
      subtitle: l10n.text(CustomerStrings.paySubtitle, <String, Object?>{
        'amount': amount,
      }),
      barTotal: amount,
      barCaption: l10n.text(CustomerStrings.payHoldCaption, <String, Object?>{
        'time': formatHold(left),
      }),
      actionLabel: payLabel,
      onAction: pay,
      sideSummary: TotalActionCard(
        caption: l10n.text(CustomerStrings.payHoldCaption, <String, Object?>{
          'time': formatHold(left),
        }),
        total: amount,
        actionLabel: payLabel,
        onAction: pay,
      ),
      children: <Widget>[
        HoldBanner(tripId: tripId, messageKey: CustomerStrings.holdBannerShort),
        PaymentChooseNextCard(text: l10n.text(CustomerStrings.payChooseNext)),
        const SecureNote(),
        const SizedBox(height: AbraSpacing.md),
        OutlinedButton.icon(
          onPressed: () => _share(context, ref),
          icon: const Icon(Icons.share_outlined, size: 18),
          label: Text(l10n.text(CustomerStrings.payShareAction)),
        ),
        const SizedBox(height: AbraSpacing.xs),
        OutlinedButton.icon(
          key: const Key('pay-share-whatsapp'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(AbraSizes.minTouchTarget),
            foregroundColor: const Color(0xFF128C7E),
          ),
          onPressed: () => _share(context, ref, whatsApp: true),
          icon: const Icon(Icons.chat_rounded, size: 18),
          label: Text(l10n.text(CustomerStrings.payShareWhatsApp)),
        ),
      ],
    );
  }
}

/// Opens the confirmation page at the booking's PNR, so the address never shows the database id.
/// Uses the id only when the PNR cannot be read. Takes the router, not the payment page: that page
/// is already gone while the PNR is read.
Future<void> _openConfirmed(GoRouter router, TripsRepository trips, String bookingId) async {
  var reference = bookingId;
  try {
    final booking = await trips.booking(bookingId);
    reference = bookingAddressPart(pnr: booking.ticket.pnr, bookingId: bookingId);
  } catch (_) {
    // The page opens by id instead
  }
  router.go(AppRoutes.bookingConfirmed(reference));
}
