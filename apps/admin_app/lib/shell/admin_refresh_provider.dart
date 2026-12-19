import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import '../app/providers.dart';
import '../features/assistant/assistant_insights_page.dart' show assistantInsightsProvider;
import '../features/audit/audit_admin_manage_screen.dart' show auditListProvider, auditFilterChoicesProvider;
import '../features/buses/buses_admin_manage_screen.dart' show adminBusesListProvider, adminOperatorsOptionsProvider, adminBusTypesOptionsProvider;
import '../features/catalogue/catalogue_repository.dart' show resourceListProvider, choicesProvider, optionsProvider;
import '../features/catalogue/widgets/amenities_card.dart' show amenitiesProvider;
import '../features/catalogue/widgets/bus_type_requests_tab.dart' show busTypeRequestsPendingProvider;
import '../features/marketing/admin_coupons_api.dart' show adminCouponsProvider, adminCouponUsageProvider;
import '../features/marketing/admin_offer_requests_tab.dart' show adminOfferRequestsProvider;
import '../features/marketing/welcome_offer_section.dart' show adminWelcomeOfferProvider;
import '../features/operations/admin_tracking_page.dart' show adminTrackingTripsProvider;
import '../features/operators/operators_admin_manage_screen.dart' show operatorDetailProvider, operatorBusesProvider, operatorActivityProvider;
import '../features/places/places_admin_manage_screen.dart' show placesTabCountsProvider;
import '../features/ratings/admin_ratings_page.dart' show adminRatingsProvider;
import '../features/reviews/review_detail_page.dart' show kycFileHistoryProvider;
import '../features/reviews/review_repository.dart' show reviewDetailProvider;
import '../features/safety/admin_incidents_page.dart' show adminIncidentsProvider, adminTripSharesProvider;
import '../features/safety/admin_safety_settings_page.dart' show adminSafetySettingsProvider;
import '../features/safety/admin_sos_page.dart' show adminSosListProvider;
import '../features/sales/admin_refunds_page.dart' show adminRefundsProvider, adminRefundSummaryProvider;
import '../features/sales/admin_settlements_page.dart' show adminSettlementsProvider, adminSettlementSummaryProvider, settlementOperatorsProvider;
import '../features/sales/sales_api.dart' show adminBookingsProvider, adminBookingDetailProvider, adminPaymentsProvider;
import '../features/settings/admin_approvers_page.dart' show adminApproversProvider;
import '../features/settings/settings_page.dart' show platformRulesProvider;
import '../features/settings/settings_repository.dart' show settingsProvider;
import '../features/staff/staff_admin_manage_screen.dart' show staffRolesProvider, staffListFutureProvider;

/// Counts the presses of the top bar's refresh button.
class AdminRefreshSignal extends Notifier<int> {
  @override
  int build() => 0;

  void press() => state++;
}

final adminRefreshSignalProvider = NotifierProvider<AdminRefreshSignal, int>(
  AdminRefreshSignal.new,
);

/// Every provider that holds data from the server. A test fails when a new one
/// is missing here.
final _loadedData = <ProviderOrFamily>[
  adminApproversProvider,
  navBadgeCountsProvider,
  assistantInsightsProvider,
  auditListProvider,
  auditFilterChoicesProvider,
  adminBusesListProvider,
  adminOperatorsOptionsProvider,
  adminBusTypesOptionsProvider,
  resourceListProvider,
  choicesProvider,
  optionsProvider,
  amenitiesProvider,
  busTypeRequestsPendingProvider,
  adminCouponsProvider,
  adminCouponUsageProvider,
  adminOfferRequestsProvider,
  adminWelcomeOfferProvider,
  adminTrackingTripsProvider,
  operatorDetailProvider,
  operatorBusesProvider,
  operatorActivityProvider,
  placesTabCountsProvider,
  adminRatingsProvider,
  kycFileHistoryProvider,
  reviewDetailProvider,
  adminIncidentsProvider,
  adminTripSharesProvider,
  adminSafetySettingsProvider,
  adminSosListProvider,
  adminRefundsProvider,
  adminRefundSummaryProvider,
  adminSettlementsProvider,
  adminSettlementSummaryProvider,
  settlementOperatorsProvider,
  adminBookingsProvider,
  adminBookingDetailProvider,
  adminPaymentsProvider,
  platformRulesProvider,
  settingsProvider,
  staffRolesProvider,
  staffListFutureProvider,
];

/// Asks the server again for everything on screen, without leaving the page.
///
/// Each provider of server data is invalidated: one in use keeps showing what it had until
/// the new answer is in, so forms stay open and typed text stays. A page that
/// loads its data itself wraps its content in [AdminPageRefreshHook].
void refreshAdminPage(BuildContext context) {
  final container = ProviderScope.containerOf(context, listen: false);
  _loadedData.forEach(container.invalidate);
  container.read(adminRefreshSignalProvider.notifier).press();
  unawaited(container.read(notificationCenterProvider).refresh());
}

/// Calls [onRefresh] when the top bar's refresh button is pressed, for data a
/// page loads itself. A page may have several of these.
class AdminPageRefreshHook extends ConsumerWidget {
  const AdminPageRefreshHook({
    required this.onRefresh,
    required this.child,
    super.key,
  });

  final VoidCallback onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(adminRefreshSignalProvider, (_, _) => onRefresh());
    return child;
  }
}

/// After a refresh: shows the server's new value in a form field, unless the
/// person has typed something else there.
void followServerValue(
  TextEditingController controller,
  Object? before,
  Object? after,
) {
  final next = '${after ?? ''}';
  if (controller.text == '${before ?? ''}' && controller.text != next) {
    controller.text = next;
  }
}

/// For a form that copies the server's values when it is first shown: it is
/// made again when [data] changes, as long as the person has not used it.
class FollowsServer extends StatefulWidget {
  const FollowsServer({required this.data, required this.child, super.key});

  final Object data;
  final Widget child;

  @override
  State<FollowsServer> createState() => _FollowsServerState();
}

class _FollowsServerState extends State<FollowsServer> {
  bool _used = false;
  int _version = 0;

  @override
  void didUpdateWidget(FollowsServer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_used && '${oldWidget.data}' != '${widget.data}') _version++;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _used = true,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (focused) _used = true;
      },
      child: KeyedSubtree(key: ValueKey<int>(_version), child: widget.child),
    ),
  );
}
