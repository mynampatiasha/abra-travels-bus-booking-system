import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_authentication/shared_authentication.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_notifications/shared_notifications.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';
import '../app/providers.dart';
import '../features/assistant/assistant_client.dart';
import '../features/notifications/client_notification_opener.dart';
import '../l10n/portal_strings.dart';
import '../routing/portal_routes.dart';
import 'portal_refresh_provider.dart';
import 'portal_sidebar_badges.dart';
import 'shell_back_to_top.dart';
import 'shell_page_search.dart';

const _navGroups = [
  _NavGroup(
    id: 'overview',
    kind: AbraNavKind.overview,
    label: 'OVERVIEW',
    icon: Icons.dashboard_outlined,
    items: [
      _NavItem('Dashboard', PortalRoutes.dashboard, Icons.home_outlined, labelKey: PortalStrings.navDashboard, keywords: <String>['home', 'overview']),
    ],
    labelKey: PortalStrings.navGroupOverview,
  ),
  _NavGroup(
    id: 'company',
    kind: AbraNavKind.partners,
    label: 'COMPANY',
    icon: Icons.business_outlined,
    items: [
      _NavItem('KYC verification', PortalRoutes.kycVerification, Icons.verified_user_outlined, labelKey: PortalStrings.navKycVerification, badgeKey: 'kycVerification', keywords: <String>['kyc', 'documents', 'verify']),
      _NavItem('Company details', PortalRoutes.companyProfile, Icons.business_outlined, labelKey: PortalStrings.navCompanyDetails, keywords: <String>['company', 'profile', 'bank account', 'gst']),
    ],
    labelKey: PortalStrings.navGroupCompany,
  ),
  _NavGroup(
    id: 'fleet',
    kind: AbraNavKind.operations,
    label: 'FLEET',
    icon: Icons.directions_bus_outlined,
    items: [
      _NavItem('Buses', PortalRoutes.buses, Icons.directions_bus_outlined, labelKey: PortalStrings.navBuses, badgeKey: 'buses', keywords: <String>['fleet', 'vehicle', 'coach']),
      _NavItem('Seat layouts', PortalRoutes.seatLayouts, Icons.grid_view_outlined, labelKey: PortalStrings.navSeatLayouts, keywords: <String>['seats', 'seating', 'sleeper', 'seat map']),
      _NavItem('Captains and crew', PortalRoutes.crew, Icons.people_outlined, labelKey: PortalStrings.navCrew, badgeKey: 'crew', keywords: <String>['driver', 'captain', 'crew', 'conductor', 'helper']),
      _NavItem('Captain reports', PortalRoutes.driverReports, Icons.bar_chart_outlined, labelKey: PortalStrings.navDriverReports, badgeKey: 'driverReports', keywords: <String>['driver', 'captain', 'daily report']),
      _NavItem('Captain rules', PortalRoutes.driverRules, Icons.rule_outlined, labelKey: PortalStrings.navDriverRules, keywords: <String>['driver', 'captain', 'checklist']),
    ],
    labelKey: PortalStrings.navGroupFleet,
  ),
  _NavGroup(
    id: 'network',
    kind: AbraNavKind.catalogue,
    label: 'NETWORK',
    icon: Icons.route_outlined,
    items: [
      _NavItem('Routes and stops', PortalRoutes.routes, Icons.route_outlined, labelKey: PortalStrings.navRoutes, keywords: <String>['route', 'stop', 'boarding', 'dropping']),
      _NavItem('Places', PortalRoutes.places, Icons.place_outlined, labelKey: PortalStrings.navPlaces, keywords: <String>['city', 'cities', 'location']),
    ],
    labelKey: PortalStrings.navGroupNetwork,
  ),
  _NavGroup(
    id: 'salesSetup',
    kind: AbraNavKind.operations,
    label: 'SALES SETUP',
    icon: Icons.calendar_today_outlined,
    items: [
      _NavItem('Fares', PortalRoutes.fares, Icons.local_offer_outlined, labelKey: PortalStrings.navFares, keywords: <String>['fare', 'price', 'pricing', 'ticket price', 'rate']),
      _NavItem('Schedules', PortalRoutes.schedules, Icons.calendar_today_outlined, labelKey: PortalStrings.navSchedules, keywords: <String>['timetable', 'timing', 'departure']),
      _NavItem('Trips', PortalRoutes.trips, Icons.directions_outlined, labelKey: PortalStrings.navTrips, badgeKey: 'trips', keywords: <String>['journey', 'departure', 'run']),
    ],
    labelKey: PortalStrings.navGroupSalesSetup,
  ),
  _NavGroup(
    id: 'sales',
    kind: AbraNavKind.sales,
    label: 'SALES',
    icon: Icons.confirmation_number_outlined,
    items: [
      _NavItem('Bookings', PortalRoutes.bookings, Icons.confirmation_number_outlined, labelKey: PortalStrings.navBookings, badgeKey: 'bookings', keywords: <String>['pnr', 'ticket', 'reservation', 'passenger']),
      _NavItem('Offers', PortalRoutes.offers, Icons.discount_outlined, labelKey: PortalStrings.navOffers, keywords: <String>['discount', 'coupon', 'promo']),
      _NavItem('Customer feedback', PortalRoutes.ratings, Icons.rate_review_outlined, labelKey: PortalStrings.ratingsTitle, keywords: <String>['feedback', 'rating', 'review', 'stars']),
    ],
    labelKey: PortalStrings.navGroupSales,
  ),
  _NavGroup(
    id: 'money',
    kind: AbraNavKind.money,
    label: 'MONEY',
    icon: Icons.account_balance_wallet_outlined,
    items: [
      _NavItem('Earnings', PortalRoutes.earnings, Icons.account_balance_wallet_outlined, labelKey: PortalStrings.navEarnings, keywords: <String>['payout', 'settlement', 'revenue', 'money', 'income']),
      _NavItem('Commission', PortalRoutes.commission, Icons.percent_outlined, labelKey: PortalStrings.navCommission, keywords: <String>['fee', 'margin', 'abra share']),
    ],
    labelKey: PortalStrings.navGroupMoney,
  ),
  _NavGroup(
    id: 'operations',
    kind: AbraNavKind.operations,
    label: 'OPERATIONS',
    icon: Icons.near_me_outlined,
    items: [
      _NavItem('Live tracking', PortalRoutes.liveTracking, Icons.near_me_outlined, labelKey: PortalStrings.navLiveTracking, keywords: <String>['gps', 'map', 'location', 'sos', 'tracking']),
    ],
    labelKey: PortalStrings.navGroupOperations,
  ),
  _NavGroup(
    id: 'system',
    kind: AbraNavKind.system,
    label: 'SYSTEM',
    icon: Icons.settings_outlined,
    items: [
      _NavItem('Notifications', PortalRoutes.notifications, Icons.notifications_outlined, labelKey: PortalStrings.navNotifications, keywords: <String>['alerts', 'messages']),
      _NavItem('Staff and roles', PortalRoutes.staffRoles, Icons.manage_accounts_outlined, labelKey: PortalStrings.navStaffRoles, keywords: <String>['users', 'team', 'permissions', 'access', 'roles']),
    ],
    labelKey: PortalStrings.navGroupSystem,
  ),
];

class _NavGroup {
  const _NavGroup({
    required this.id,
    required this.label,
    required this.icon,
    required this.items,
    this.labelKey,
    this.kind = AbraNavKind.system,
  });

  final String id;

  /// The colour family of the group's icons, shared with the admin app.
  final AbraNavKind kind;
  final String label;
  final IconData icon;
  final String? labelKey;
  final List<_NavItem> items;

  String localizedLabel(AbraLocalizations l10n) =>
      labelKey != null ? l10n.text(labelKey!) : label;
}

class _NavItem {
  const _NavItem(
    this.label,
    this.route,
    this.icon, {
    this.labelKey,
    this.badgeKey,
    this.keywords = const <String>[],
  });

  final String label;
  final String? labelKey;

  /// Other words people search for this page with (top search, Ctrl K).
  final List<String> keywords;
  final String route;
  final IconData icon;
  final String? badgeKey;

  String localizedLabel(AbraLocalizations l10n) =>
      labelKey != null ? l10n.text(labelKey!) : label;
}

/// The full-sidebar shell for the operator portal.
class PortalShell extends ConsumerStatefulWidget {
  const PortalShell({
    required this.currentPath,
    required this.child,
    super.key,
  });

  final String currentPath;
  final Widget child;

  @override
  ConsumerState<PortalShell> createState() => _PortalShellState();
}

class _PortalShellState extends ConsumerState<PortalShell> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _sidebarCollapsed = false;

  /// Id of the open sidebar group (one at a time), or null when every group
  /// is closed. The group holding the current page opens by itself.
  String? _openGroupId;

  StreamSubscription<NotificationItem>? _toasts;
  StreamSubscription<String>? _pushSub;
  late final NotificationCenter _notificationCenter;

  @override
  void initState() {
    super.initState();
    _openGroupId = _groupIdOf(_activeSection);
    _notificationCenter = ref.read(notificationCenterProvider);
    // Live notifications for as long as someone is signed in (the shell is
    // only shown then): the socket, with a short refresh as a backup.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        _notificationCenter.start(ref.read(sessionManagerProvider).accessToken),
      );
      _toasts = _notificationCenter.arrivals.listen((item) {
        _toast(item);
        ref.invalidate(portalSidebarBadgesProvider);
      });
      _pushSub = _notificationCenter.routeOpens.listen((route) {
        if (mounted) ClientNotificationOpener.openRoute(context, route);
      });
      markClientSectionSeen(ref, widget.currentPath);
      _loadState();
    });
  }

  /// The id of the group that holds [section], or null.
  String? _groupIdOf(String section) {
    for (final g in _navGroups) {
      if (g.items.any((i) => i.route == section)) return g.id;
    }
    return null;
  }

  /// Only the "sidebar shrunk to icons" choice is remembered. The groups
  /// always start closed, apart from the one holding the current page.
  void _loadState() {
    try {
      final prefs = ref.read(appDependenciesProvider).preferences;
      final savedCollapsed = prefs.getBool('portal_sidebar_collapsed');
      if (savedCollapsed != null && mounted) {
        setState(() => _sidebarCollapsed = savedCollapsed);
      }
    } catch (_) {}
  }

  /// Opens the group of the current page. A page that is in no group keeps
  /// the current state.
  void _autoExpandActiveGroup() {
    final id = _groupIdOf(_activeSection);
    if (id != null) _openGroupId = id;
  }

  @override
  void didUpdateWidget(PortalShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentPath != widget.currentPath) {
      markClientSectionSeen(ref, widget.currentPath);
      _autoExpandActiveGroup();
    }
  }

  void _toggleSidebarCollapsed() {
    setState(() {
      _sidebarCollapsed = !_sidebarCollapsed;
      try {
        final prefs = ref.read(appDependenciesProvider).preferences;
        unawaited(prefs.setBool('portal_sidebar_collapsed', value: _sidebarCollapsed));
      } catch (_) {}
    });
  }

  /// Opens [groupId] and closes the one that was open; tapping the open
  /// group closes it.
  void _toggleGroup(String groupId) {
    setState(() => _openGroupId = _openGroupId == groupId ? null : groupId);
  }

  @override
  void dispose() {
    _toasts?.cancel();
    _pushSub?.cancel();
    unawaited(_notificationCenter.stop());
    super.dispose();
  }

  void _toast(NotificationItem item) {
    if (!mounted) return;
    final center = ref.read(notificationCenterProvider);
    final hasTarget =
        (item.route != null && item.route!.trim().isNotEmpty) ||
        item.data.isNotEmpty ||
        NotificationDestination.fromItem(item).path != '/dashboard';
    AbraPushNotice.show(
      context,
      spec: AbraPushNoticeSpec.fromNotification(
        type: item.type,
        title: item.title,
        body: item.body,
        data: item.data,
      ),
      onOpen: hasTarget
          ? () => ClientNotificationOpener.open(context, item)
          : null,
      onMarkRead: () => unawaited(center.markRead(item)),
      onOpenNotificationsPanel: () {
        if (!mounted) return;
        unawaited(
          NotificationBell.showPanel(
            context,
            center: center,
            onOpen: (n) => ClientNotificationOpener.open(context, n),
            title: AbraLocalizations.of(context).text(
              AbraStrings.commonNotifications,
            ),
          ),
        );
      },
    );
  }

  int get _notifCount => ref.watch(notificationCenterProvider).unreadCount;

  String get _activeSection {
    final p = widget.currentPath;
    if (p.startsWith(PortalRoutes.dashboard)) return PortalRoutes.dashboard;
    if (p.startsWith(PortalRoutes.kycVerification)) return PortalRoutes.kycVerification;
    if (p.startsWith(PortalRoutes.companyProfile)) return PortalRoutes.companyProfile;
    if (p.startsWith(PortalRoutes.buses)) return PortalRoutes.buses;
    if (p.startsWith(PortalRoutes.seatLayouts)) return PortalRoutes.seatLayouts;
    if (p.startsWith(PortalRoutes.crew)) return PortalRoutes.crew;
    if (p.startsWith(PortalRoutes.driverReports)) return PortalRoutes.driverReports;
    if (p.startsWith(PortalRoutes.driverRules)) return PortalRoutes.driverRules;
    if (p.startsWith(PortalRoutes.routes)) return PortalRoutes.routes;
    if (p.startsWith(PortalRoutes.places)) return PortalRoutes.places;
    if (p.startsWith(PortalRoutes.fares)) return PortalRoutes.fares;
    if (p.startsWith(PortalRoutes.schedules)) return PortalRoutes.schedules;
    if (p.startsWith(PortalRoutes.trips)) return PortalRoutes.trips;
    if (p.startsWith(PortalRoutes.bookings)) return PortalRoutes.bookings;
    if (p.startsWith(PortalRoutes.offers)) return PortalRoutes.offers;
    if (p.startsWith(PortalRoutes.ratings)) return PortalRoutes.ratings;
    if (p.startsWith(PortalRoutes.earnings)) return PortalRoutes.earnings;
    if (p.startsWith(PortalRoutes.commission)) return PortalRoutes.commission;
    if (p.startsWith(PortalRoutes.liveTracking)) return PortalRoutes.liveTracking;
    if (p.startsWith(PortalRoutes.notifications)) return PortalRoutes.notifications;
    if (p.startsWith(PortalRoutes.staffRoles)) return PortalRoutes.staffRoles;
    return PortalRoutes.dashboard;
  }

  String _pageTitle(AbraLocalizations l10n) {
    // Pages opened from another page, with no place of their own in the menu.
    final p = widget.currentPath;
    if (p.startsWith(PortalRoutes.busKycPrefix)) return 'Bus papers';
    if (p.startsWith('/kyc') || p.startsWith(PortalRoutes.onboardingPrefix)) {
      return l10n.text(PortalStrings.navKycVerification);
    }
    if (p.startsWith(PortalRoutes.campaigns)) return 'Campaigns';
    final section = _activeSection;
    for (final g in _navGroups) {
      for (final i in g.items) {
        if (i.route == section) return i.localizedLabel(l10n);
      }
    }
    return l10n.text(PortalStrings.navDashboard);
  }

  SidebarCountBadge? _badgeFor(_NavItem item, Map<String, SidebarCountBadge> badges) {
    if (item.badgeKey != null && badges.containsKey(item.badgeKey)) {
      return badges[item.badgeKey];
    }
    if (item.route == PortalRoutes.notifications && _notifCount > 0) {
      return SidebarCountBadge(count: _notifCount, severity: SidebarBadgeSeverity.blue);
    }
    return null;
  }

  SidebarCountBadge? _groupBadge(_NavGroup group, Map<String, SidebarCountBadge> badges) {
    int total = 0;
    bool hasUrgent = false;
    bool hasWarning = false;
    bool hasAny = false;

    for (final item in group.items) {
      final b = _badgeFor(item, badges);
      if (b != null && b.count > 0) {
        total += b.count;
        hasAny = true;
        if (b.severity == SidebarBadgeSeverity.red) {
          hasUrgent = true;
        } else if (b.severity == SidebarBadgeSeverity.orange) {
          hasWarning = true;
        }
      }
    }

    if (!hasAny || total <= 0) return null;
    return SidebarCountBadge(
      count: total,
      severity: hasUrgent
          ? SidebarBadgeSeverity.red
          : hasWarning
              ? SidebarBadgeSeverity.orange
              : SidebarBadgeSeverity.blue,
    );
  }

  List<_NavGroup> _visibleGroups(AccessState access) {
    final list = <_NavGroup>[];
    for (final group in _navGroups) {
      final items = group.items.where((item) {
        final perm = PortalRoutes.requiredPermission[item.route];
        return perm == null || access.can(perm);
      }).toList();
      if (items.isNotEmpty) {
        list.add(_NavGroup(
          id: group.id,
          label: group.label,
          icon: group.icon,
          labelKey: group.labelKey,
          kind: group.kind,
          items: items,
        ));
      }
    }
    return list;
  }

  /// The side menu. [isRail]: the icons-only rail of tablets and narrow
  /// laptops; on desktop the person can also shrink the menu to the rail.
  Widget _buildSidebar(
    BuildContext context, {
    required bool isDrawer,
    bool isRail = false,
  }) {
    final access = ref.watch(accessProvider);
    final badges = ref.watch(portalSidebarBadgesProvider).value ??
        const <String, SidebarCountBadge>{};
    final visibleGroups = _visibleGroups(access);
    final isCollapsed = !isDrawer && (isRail || _sidebarCollapsed);

    if (isCollapsed) {
      return Container(
        width: AbraSidebar.railWidth,
        color: AbraColors.navy,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: const AbraLogo(size: 38),
            ),
            // On a tablet the full menu is in the drawer (menu button).
            if (!isRail)
              IconButton(
                icon: const Icon(Icons.chevron_right, color: Colors.white70),
                tooltip: 'Expand sidebar',
                onPressed: _toggleSidebarCollapsed,
              ),
            const Divider(color: AbraColors.navyDivider, height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final group in visibleGroups) ...[
                    Builder(
                      builder: (ctx) {
                        final isGroupActive = group.items.any((i) => i.route == _activeSection);
                        final groupBadge = _groupBadge(group, badges);

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                          child: PopupMenuButton<_NavItem>(
                            tooltip: group.localizedLabel(AbraLocalizations.of(context)),
                            offset: const Offset(56, 0),
                            color: AbraColors.navy,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: const BorderSide(color: Color(0x33FFFFFF)),
                            ),
                            itemBuilder: (context) => <PopupMenuEntry<_NavItem>>[
                              PopupMenuItem<_NavItem>(
                                enabled: false,
                                child: Row(
                                  children: [
                                    Icon(group.icon, size: 16, color: group.kind.iconColor),
                                    const SizedBox(width: 8),
                                    Text(
                                      group.localizedLabel(AbraLocalizations.of(context)).toUpperCase(),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const PopupMenuDivider(height: 1),
                              for (final item in group.items)
                                PopupMenuItem<_NavItem>(
                                  value: item,
                                  child: Row(
                                    children: [
                                      Icon(
                                        item.icon,
                                        size: 18,
                                        color: group.kind.iconColor,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          item.localizedLabel(AbraLocalizations.of(context)),
                                          style: TextStyle(
                                            color: item.route == _activeSection
                                                ? Colors.white
                                                : const Color(0xFFD3E2EE),
                                            fontWeight: item.route == _activeSection
                                                ? FontWeight.w800
                                                : FontWeight.w400,
                                          ),
                                        ),
                                      ),
                                      if (_badgeFor(item, badges) != null) ...[
                                        const SizedBox(width: 6),
                                        SidebarBadgeWidget(badge: _badgeFor(item, badges)!),
                                      ],
                                    ],
                                  ),
                                ),
                            ],
                            onSelected: (item) {
                              context.go(item.route);
                              if (_scaffoldKey.currentState?.isDrawerOpen == true) {
                                Navigator.of(context).pop();
                              }
                            },
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: isGroupActive
                                    ? Colors.white.withOpacity(0.12)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Icon(
                                    group.icon,
                                    color: group.kind.iconColor,
                                    size: 22,
                                  ),
                                  if (groupBadge != null)
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: groupBadge.color,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: AbraSidebar.width,
      color: AbraColors.navy,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 8, 16),
            child: Row(
              children: [
                const AbraLogo(size: 44),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Abra Travels',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 19,
                          letterSpacing: 0.2,
                        ),
                      ),
                      Text(
                        'Partner Portal',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(0xFFD3E2EE),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isDrawer)
                  IconButton(
                    icon: const Icon(Icons.chevron_left, color: Colors.white, size: 20),
                    tooltip: 'Collapse sidebar',
                    onPressed: _toggleSidebarCollapsed,
                  ),
              ],
            ),
          ),
          const Divider(color: Color(0x1FFFFFFF), height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              children: [
                for (final group in visibleGroups)
                  // A group with a single page has nothing to collapse:
                  // show that page as a plain item.
                  group.items.length == 1
                      ? Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: _buildNavItem(
                            context,
                            group.items.first,
                            _badgeFor(group.items.first, badges),
                            group.kind.iconColor,
                          ),
                        )
                      : _buildCollapsibleGroup(context, group, badges),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildCollapsibleGroup(
    BuildContext context,
    _NavGroup group,
    Map<String, SidebarCountBadge> badges,
  ) {
    final isExpanded = _openGroupId == group.id;
    final isGroupActive = group.items.any((i) => i.route == _activeSection);
    final groupBadge = _groupBadge(group, badges);
    final duration = MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 220);

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: AbraSidebarGroupBlock(
        open: isExpanded,
        duration: duration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header: always white. An open group is a lighter block with
            // its pages on a guide line (shared with the admin app); a
            // closed group that holds the current page gets a soft
            // highlight on its header.
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Material(
                color: !isExpanded && isGroupActive
                    ? const Color(0x1AFFFFFF)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  key: Key('portal-group-${group.id}'),
                  onTap: () => _toggleGroup(group.id),
                  borderRadius: BorderRadius.circular(10),
                  hoverColor: const Color(0x14FFFFFF),
                  splashColor: const Color(0x14FFFFFF),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                    child: Row(
                      children: [
                        Icon(group.icon, size: 22, color: group.kind.iconColor),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            group.localizedLabel(AbraLocalizations.of(context)).toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        // Closed group that holds the current page: a small dot.
                        if (!isExpanded && isGroupActive)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFF60A5FA),
                              shape: BoxShape.circle,
                            ),
                          ),
                        // If closed, show aggregate badge
                        if (!isExpanded && groupBadge != null) ...[
                          const SizedBox(width: 8),
                          SidebarBadgeWidget(badge: groupBadge),
                        ],
                        const SizedBox(width: 6),
                        AnimatedRotation(
                          turns: isExpanded ? 0.5 : 0,
                          duration: duration,
                          child: const Icon(Icons.expand_more, size: 24, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Child items when expanded (slides open and closed)
            AnimatedSize(
              duration: duration,
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: isExpanded
                  ? SizedBox(
                      width: double.infinity,
                      child: AbraSidebarChildList(
                        children: [
                          for (final item in group.items)
                            _buildNavItem(context, item, _badgeFor(item, badges), group.kind.iconColor, nested: true),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity, height: 0),
            ),
          ],
        ),
      ),
    );
  }

  /// One page in the full menu. Its icon has the group's [iconColor]; the
  /// current page shows it white on the blue highlight.
  Widget _buildNavItem(
    BuildContext context,
    _NavItem item,
    SidebarCountBadge? badge,
    Color iconColor, {
    bool nested = false,
  }) {
    final isActive = _activeSection == item.route;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: isActive ? AbraColors.blue : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          hoverColor: const Color(0x14FFFFFF),
          splashColor: const Color(0x14FFFFFF),
          onTap: () {
            context.go(item.route);
            if (_scaffoldKey.currentState?.isDrawerOpen == true) {
              Navigator.of(context).pop();
            }
          },
          child: Container(
            // A page inside an open group is smaller, in the softer colour.
            constraints: BoxConstraints(minHeight: nested ? AbraSidebar.childMinHeight : 48),
            padding: nested
                ? AbraSidebar.childPadding
                : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(item.icon, color: isActive ? Colors.white : iconColor, size: nested ? 20 : 22),
                SizedBox(width: nested ? 10 : 12),
                Expanded(
                  child: Text(
                    item.localizedLabel(AbraLocalizations.of(context)),
                    style: TextStyle(
                      color: nested && !isActive ? AbraSidebar.childTextColor : Colors.white,
                      fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                      fontSize: nested ? AbraSidebar.childFontSize : 15,
                    ),
                    // One line at 250px; a long (translated) name shortens.
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (badge != null && badge.count > 0)
                  SidebarBadgeWidget(badge: badge),
              ],
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildTopBar(BuildContext context, bool isMobile) {
    final l10n = AbraLocalizations.of(context);
    // Only the hidden light/dark switch below used this.
    // final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;

    // On a phone the icons left room for one letter of the title: it gets its
    // own line there, as in the Admin app.
    final isPhone = MediaQuery.sizeOf(context).width < 600;
    return AbraTopBar(
      title: isPhone ? '' : _pageTitle(l10n),
      bottom: isPhone ? _PhonePageTitle(_pageTitle(l10n)) : null,
      automaticallyImplyLeading: isMobile,
      onRefresh: () => refreshPortalPage(context),
      actions: [
        // Below 1280 px the wide search box took the page title's room
        // ("Captains and crew" was cut off): a bright search button instead,
        // also on tablets and phones.
        if (MediaQuery.sizeOf(context).width < 1280)
          ShellTopSearchIcon(
            tooltip: 'Search pages and records (Ctrl+K)',
            onPressed: () => _openGlobalSearch(context),
          ),
        if (!isMobile) ...[
          if (MediaQuery.sizeOf(context).width >= 1280)
          // A light, outlined box with the "Ctrl K" hint, so it stands out
          // on the dark top bar.
          ShellTopSearchBox(
            width: 280,
            placeholder: 'Search pages, PNR, trip, bus...',
            onTap: () => _openGlobalSearch(context),
          ),
          const SizedBox(width: 12),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: AbraColors.skyContainer,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                ref.watch(accessProvider).user != null
                    ? portalRoleLabel(ref.watch(accessProvider).permissions.roleKeys)
                    : 'Partner',
                style: const TextStyle(
                  color: AbraColors.deepBlue,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
        IconButton(
          icon: const Icon(Icons.auto_awesome, size: 20, color: Colors.white),
          tooltip: l10n.text(AbraStrings.commonAssistant),
          onPressed: () => _openAiAssistant(context),
        ),
        // On phones the page title had about 90 px ("Bo..."): the light and
        // dark switch moves into the account menu there.
        // Hidden on purpose for now, at the owner's request (the dark theme is
        // not ready). To bring it back, remove the comment marks below and the
        // ones on `isDark` above and on the 'theme' item of the account menu.
        // if (MediaQuery.sizeOf(context).width >= 600)
        // IconButton(
        //   icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 20, color: Colors.white),
        //   tooltip: l10n.text(
        //     isDark
        //         ? AbraStrings.commonSwitchToLightMode
        //         : AbraStrings.commonSwitchToDarkMode,
        //   ),
        //   onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
        // ),
        NotificationBell(
          center: ref.watch(notificationCenterProvider),
          color: Colors.white,
          onOpen: (item) => ClientNotificationOpener.open(context, item),
          title: l10n.text(AbraStrings.commonNotifications),
          unreadLabel: (count) => l10n.text(
            AbraStrings.commonUnreadNotifications,
            <String, Object?>{'count': count},
          ),
        ),
        const SizedBox(width: 4),
        _buildAccountMenu(context),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _buildAccountMenu(BuildContext context) {
    final access = ref.watch(accessProvider);
    final user = access.user;
    final userName = user?.name ?? 'Partner Staff';
    final userEmail = user?.email ?? '';
    final userRole = portalRoleLabel(access.permissions.roleKeys);

    return PopupMenuButton<String>(
      tooltip: AbraLocalizations.of(context).text(AbraStrings.commonAccount),
      offset: const Offset(0, 48),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AbraRadius.lg),
        side: const BorderSide(color: AbraColors.border),
      ),
      icon: Container(
        width: 32,
        height: 32,
        decoration: const BoxDecoration(
          color: AbraColors.lightBlue,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Text(
            userName.isNotEmpty ? userName.substring(0, 1).toUpperCase() : 'O',
            style: const TextStyle(
              color: AbraColors.deepBlue,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
      onSelected: (value) async {
        if (value == 'profile') {
          context.go(PortalRoutes.companyProfile);
        } else if (value == 'staff') {
          context.go(PortalRoutes.staffRoles);
        } else if (value == 'kyc') {
          context.go(PortalRoutes.kycVerification);
        } else if (value == 'theme') {
          ref.read(themeModeProvider.notifier).toggle();
        } else if (value == 'logout') {
          // While the session is still valid, so this device leaves the push list
          await ref.read(notificationCenterProvider).stop();
          await ref.read(sessionManagerProvider).signOut();
          if (context.mounted) {
            context.go(PortalRoutes.signIn);
          }
        }
      },
      itemBuilder: (ctx) => [
        PopupMenuItem<String>(
          enabled: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                userName,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AbraColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                userEmail,
                style: const TextStyle(
                  fontSize: 12,
                  color: AbraColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: const BoxDecoration(
                  color: AbraColors.skyContainer,
                  borderRadius: BorderRadius.all(Radius.circular(99)),
                ),
                child: Text(
                  userRole,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AbraColors.deepBlue,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Divider(height: 1),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: 'profile',
          child: Row(
            children: [
              Icon(Icons.business_outlined, size: 18, color: AbraColors.textSecondary),
              SizedBox(width: 12),
              Text('Company profile'),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: 'staff',
          child: Row(
            children: [
              Icon(Icons.manage_accounts_outlined, size: 18, color: AbraColors.textSecondary),
              SizedBox(width: 12),
              Text('Staff and roles'),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: 'kyc',
          child: Row(
            children: [
              Icon(Icons.verified_user_outlined, size: 18, color: AbraColors.textSecondary),
              SizedBox(width: 12),
              Text('KYC verification'),
            ],
          ),
        ),
        // The phone's light/dark switch: hidden on purpose for now, like the
        // top-bar button (see _buildTopBar). Remove the comment marks to bring
        // it back.
        // if (MediaQuery.sizeOf(context).width < 600)
        //   PopupMenuItem<String>(
        //     value: 'theme',
        //     child: Row(
        //       children: [
        //         Icon(
        //           ref.read(themeModeProvider) == ThemeMode.dark
        //               ? Icons.light_mode_outlined
        //               : Icons.dark_mode_outlined,
        //           size: 18,
        //           color: AbraColors.textSecondary,
        //         ),
        //         const SizedBox(width: 12),
        //         Text(
        //           AbraLocalizations.of(context).text(
        //             ref.read(themeModeProvider) == ThemeMode.dark
        //                 ? AbraStrings.commonSwitchToLightMode
        //                 : AbraStrings.commonSwitchToDarkMode,
        //           ),
        //         ),
        //       ],
        //     ),
        //   ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'logout',
          child: Row(
            children: [
              Icon(Icons.logout, size: 18, color: AbraColors.danger),
              SizedBox(width: 12),
              Text(
                'Log out',
                style: TextStyle(
                  color: AbraColors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _openGlobalSearch(BuildContext context) {
    // The menu pages this person may open: the side menu's own list, after
    // its permission checks, so new pages show up here by themselves.
    final l10n = AbraLocalizations.of(context);
    final pages = <ShellPageEntry>[
      for (final group in _visibleGroups(ref.read(accessProvider)))
        for (final item in group.items)
          ShellPageEntry(
            title: item.localizedLabel(l10n),
            group: shellGroupLabel(group.localizedLabel(l10n)),
            path: item.route,
            icon: item.icon,
            keywords: item.keywords,
          ),
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => _GlobalSearchDialog(
        pages: pages,
        onSelect: (route) {
          Navigator.of(ctx).pop();
          context.go(route);
        },
      ),
    );
  }

  void _openAiAssistant(BuildContext context) {
    openClientAssistant(
      context,
      ref.read(appDependenciesProvider).apiClient,
      voice: ref.read(clientAssistantVoiceProvider),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The session ended (expired, or signed out elsewhere): the live channel stops too
    ref.listen<AuthState>(authStateProvider, (_, next) {
      if (next is AuthSignedOut) {
        unawaited(ref.read(notificationCenterProvider).stop());
      }
    });
    final width = MediaQuery.sizeOf(context).width;
    // Desktop and laptop (1024 and wider): the full 250px menu, which the
    // person may shrink to icons. Tablets and narrow laptops: an icons-only
    // rail, with the full menu in the drawer of the menu button. Phones: the
    // drawer only. Sizes and breakpoints are shared with the admin app.
    final mode = AbraSidebarMode.forWidth(width);
    final isMobile = mode != AbraSidebarMode.full;
    final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;
    final scaffoldBg = isDark ? const Color(0xFF0B1620) : AbraColors.lightGray;

    final topBar = _buildTopBar(context, isMobile);
    Widget drawer() => Drawer(
          width: AbraSidebar.drawerWidthFor(width),
          child: _buildSidebar(context, isDrawer: true),
        );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => _openGlobalSearch(context),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => _openGlobalSearch(context),
      },
      child: Focus(
        autofocus: true,
        child: mode == AbraSidebarMode.drawer
            ? Scaffold(
                key: _scaffoldKey,
                backgroundColor: scaffoldBg,
                appBar: topBar,
                drawer: drawer(),
                // On phones a small "back to top" button shows on long pages.
                body: ShellBackToTop(
                  enabled: width < 600,
                  pageKey: widget.currentPath,
                  child: widget.child,
                ),
              )
            : Scaffold(
                key: mode == AbraSidebarMode.full ? _scaffoldKey : null,
                backgroundColor: scaffoldBg,
                body: Row(
                  children: [
                    SizedBox(
                      key: const Key('portal-sidebar'),
                      width: mode == AbraSidebarMode.rail || _sidebarCollapsed
                          ? AbraSidebar.railWidth
                          : AbraSidebar.width,
                      child: _buildSidebar(
                        context,
                        isDrawer: false,
                        isRail: mode == AbraSidebarMode.rail,
                      ),
                    ),
                    Expanded(
                      child: Scaffold(
                        // Beside the rail, the drawer holds the full menu.
                        key: mode == AbraSidebarMode.rail ? _scaffoldKey : null,
                        backgroundColor: scaffoldBg,
                        appBar: topBar,
                        drawer: mode == AbraSidebarMode.rail ? drawer() : null,
                        body: widget.child,
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Global Search Dialog for Ctrl+K: the menu pages that match, then records.
class _GlobalSearchDialog extends StatefulWidget {
  const _GlobalSearchDialog({
    required this.onSelect,
    this.pages = const <ShellPageEntry>[],
  });

  /// Opens a page's address and closes the search.
  final ValueChanged<String> onSelect;

  /// The menu pages the signed-in person may open.
  final List<ShellPageEntry> pages;

  @override
  State<_GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<_GlobalSearchDialog> {
  final _controller = TextEditingController();
  String _query = '';

  /// The page the arrow keys are on; Enter opens it.
  int _highlight = 0;
  final Map<int, GlobalKey> _resultKeys = <int, GlobalKey>{};

  GlobalKey _keyFor(int index) => _resultKeys.putIfAbsent(index, GlobalKey.new);

  List<ShellPageEntry> get _pageMatches =>
      searchShellPages(widget.pages, _query.trim());

  void _setQuery(String value) => setState(() {
    _query = value;
    _highlight = 0;
  });

  void _move(int by) {
    final count = _pageMatches.length;
    if (count == 0) return;
    setState(() => _highlight = (_highlight + by).clamp(0, count - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final itemContext = _resultKeys[_highlight]?.currentContext;
      if (itemContext == null || !itemContext.mounted) return;
      Scrollable.ensureVisible(
        itemContext,
        duration: const Duration(milliseconds: 120),
        alignmentPolicy: by > 0
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  void _openHighlighted() {
    final pages = _pageMatches;
    if (pages.isEmpty) return;
    widget.onSelect(pages[_highlight.clamp(0, pages.length - 1)].path);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPhone = MediaQuery.sizeOf(context).width < 600;
    final pageMatches = _pageMatches;
    final highlight = pageMatches.isEmpty
        ? -1
        : _highlight.clamp(0, pageMatches.length - 1);
    // The record search, as before.
    final Widget records = _query.isEmpty
        ? const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.manage_search, size: 48, color: AbraColors.textSecondary),
                SizedBox(height: 8),
                Text('Type to search across bookings, trips, buses & crew',
                    style: TextStyle(color: AbraColors.textSecondary, fontSize: 13)),
              ],
            ),
          )
        : Center(
            child: Text('No results found for "$_query"',
                style: const TextStyle(color: AbraColors.textSecondary)),
          );

    return Dialog(
      // On phones the search takes nearly the whole width.
      insetPadding: isPhone
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 20)
          : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AbraRadius.lg)),
      child: Container(
        width: 580,
        constraints: const BoxConstraints(maxHeight: 520),
        padding: EdgeInsets.all(isPhone ? AbraSpacing.md : AbraSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.search, color: AbraColors.blue, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: ShellSearchKeys(
                    onMove: _move,
                    onClose: () => Navigator.of(context).pop(),
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        hintText: 'Search pages, PNR, trip, bus, crew member...',
                        border: InputBorder.none,
                      ),
                      onChanged: _setQuery,
                      onSubmitted: (_) => _openHighlighted(),
                    ),
                  ),
                ),
                if (_query.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () {
                      _controller.clear();
                      _setQuery('');
                    },
                  ),
                const SizedBox(width: 4),
                if (isPhone)
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AbraColors.lightGray,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text('ESC', style: TextStyle(fontSize: 10, color: AbraColors.textSecondary)),
                  ),
              ],
            ),
            const Divider(),
            Expanded(
              child: pageMatches.isEmpty
                  ? records
                  : ListView(
                      key: const Key('search-results'),
                      children: [
                        const ShellSearchHeading('Pages'),
                        for (var i = 0; i < pageMatches.length; i++)
                          KeyedSubtree(
                            key: _keyFor(i),
                            child: ShellPageResultTile(
                              page: pageMatches[i],
                              highlighted: i == highlight,
                              onTap: () => widget.onSelect(pageMatches[i].path),
                            ),
                          ),
                        const Divider(height: 16),
                        const ShellSearchHeading('Records'),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: records,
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

/// What the header calls the signed-in person: the owner, or the role their owner gave them.
String portalRoleLabel(Set<String> roleKeys) {
  if (roleKeys.contains('OPERATOR_ADMIN')) return 'Owner';
  if (roleKeys.contains('ADMIN')) return 'Manager';
  if (roleKeys.contains('ACCOUNTS')) return 'Accounts';
  if (roleKeys.contains('SUPPORT')) return 'Booking staff';
  return 'Staff';
}

/// The page name on its own line of the top bar, used on phones.
class _PhonePageTitle extends StatelessWidget implements PreferredSizeWidget {
  const _PhonePageTitle(this.title);

  final String title;

  @override
  Size get preferredSize => const Size.fromHeight(36);

  @override
  Widget build(BuildContext context) => SizedBox(
    height: preferredSize.height,
    width: double.infinity,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: AbraSpacing.lg),
      child: Semantics(
        header: true,
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}
