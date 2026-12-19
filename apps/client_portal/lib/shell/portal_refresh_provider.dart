import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import '../app/providers.dart';
import '../features/bookings/client_bookings_screen.dart' show clientBookingsProvider, clientBookingSummaryProvider, clientBookingDetailProvider, operatorCancelQuoteProvider;
import '../features/buses/bus_documents_client_screen.dart' show busDocumentsProvider, busDocumentJsonProvider, busDocTypesProvider, busCrewChoicesProvider;
import '../features/buses/buses_client_manage_screen.dart' show clientBusesProvider, clientBusLayoutProvider;
import '../features/commission/client_commission_screen.dart' show clientCommissionProvider;
import '../features/company/client_company_profile_screen.dart' show companyProvider;
import '../features/crew/crew_client_manage_screen.dart' show clientCrewProvider, crewDocumentsProvider;
import '../features/dashboard/operator_dashboard_api.dart' show operatorDashboardProvider;
import '../features/earnings/client_earnings_screen.dart' show earningsProvider, earningSummaryProvider, earningDetailProvider;
import '../features/fares/fares_client_manage_screen.dart' show clientFaresProvider;
import '../features/kyc/kyc_client_manage_screen.dart' show clientKycProvider, kycSubmissionProvider, busKycProvider, kycHistoryProvider;
import '../features/live/client_live_tracking_screen.dart' show clientLiveBusesProvider, clientSosProvider;
import '../features/offers/client_campaigns_screen.dart' show clientCampaignsProvider;
import '../features/offers/client_offers_screen.dart' show offerRequestsProvider;
import '../features/onboarding/onboarding_repository.dart' show onboardingFileProvider, dashboardProvider;
import '../features/places/places_client_manage_screen.dart' show placesListProvider, placeCitiesProvider;
import '../features/ratings/client_ratings_screen.dart' show clientRatingsProvider;
import '../features/routes/routes_client_manage_screen.dart' show clientRoutesProvider;
import '../features/schedules/schedules_client_manage_screen.dart' show clientSchedulesProvider;
import '../features/staff/operator_roles_panel.dart' show operatorRolesProvider;
import '../features/trips/trips_client_manage_screen.dart' show clientTripsProvider;
import 'portal_sidebar_badges.dart' show portalSidebarBadgesProvider;

/// Counts the presses of the top bar's refresh button.
class PortalRefreshSignal extends Notifier<int> {
  @override
  int build() => 0;

  void press() => state++;
}

final portalRefreshSignalProvider = NotifierProvider<PortalRefreshSignal, int>(
  PortalRefreshSignal.new,
);

/// Every provider that holds data from the server. A test fails when a new one
/// is missing here.
final _loadedData = <ProviderOrFamily>[
  clientBookingsProvider,
  clientBookingSummaryProvider,
  clientBookingDetailProvider,
  operatorCancelQuoteProvider,
  busDocumentsProvider,
  busDocumentJsonProvider,
  busDocTypesProvider,
  busCrewChoicesProvider,
  clientBusesProvider,
  clientBusLayoutProvider,
  clientCommissionProvider,
  companyProvider,
  clientCrewProvider,
  crewDocumentsProvider,
  operatorDashboardProvider,
  earningsProvider,
  earningSummaryProvider,
  earningDetailProvider,
  clientFaresProvider,
  clientKycProvider,
  kycSubmissionProvider,
  busKycProvider,
  kycHistoryProvider,
  clientLiveBusesProvider,
  clientSosProvider,
  clientCampaignsProvider,
  offerRequestsProvider,
  onboardingFileProvider,
  dashboardProvider,
  placesListProvider,
  placeCitiesProvider,
  clientRatingsProvider,
  clientRoutesProvider,
  clientSchedulesProvider,
  operatorRolesProvider,
  clientTripsProvider,
  portalSidebarBadgesProvider,
];

/// Asks the server again for everything on screen, without leaving the page.
///
/// Each provider of server data is invalidated: one in use keeps showing what it had until
/// the new answer is in, so forms stay open and typed text stays. A page that
/// loads its data itself wraps its content in [PortalPageRefreshHook].
void refreshPortalPage(BuildContext context) {
  final container = ProviderScope.containerOf(context, listen: false);
  _loadedData.forEach(container.invalidate);
  container.read(portalRefreshSignalProvider.notifier).press();
  unawaited(container.read(notificationCenterProvider).refresh());
  // Whether the company is approved decides which pages are open.
  unawaited(container.read(accessProvider.notifier).refreshApproval());
}

/// Calls [onRefresh] when the top bar's refresh button is pressed, for data a
/// page loads itself. A page may have several of these.
class PortalPageRefreshHook extends ConsumerWidget {
  const PortalPageRefreshHook({
    required this.onRefresh,
    required this.child,
    super.key,
  });

  final VoidCallback onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(portalRefreshSignalProvider, (_, _) => onRefresh());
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
