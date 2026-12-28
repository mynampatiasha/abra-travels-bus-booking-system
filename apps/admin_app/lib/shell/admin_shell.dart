import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'admin_refresh_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_authentication/shared_authentication.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_notifications/shared_notifications.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../app/providers.dart';
import '../features/assistant/assistant_admin.dart';
import '../features/common_modules/common_menu_tree.dart';
import '../features/common_modules/common_modules.dart';
import '../features/notifications/admin_notification_opener.dart';
import '../features/notifications/admin_notification_tile.dart';
import '../features/portal/portal_choice.dart';
import '../l10n/admin_strings.dart';
import '../routing/admin_route_guard.dart';
import '../routing/admin_routes.dart';
import 'shell_back_to_top.dart';
import 'shell_page_search.dart';

/// One navigation section with route, title, subtitle, icon, and optional badge.
class AdminSection {
  const AdminSection({
    required this.path,
    required this.title,
    required this.hint,
    required this.icon,
    this.titleKey,
    this.hintKey,
    this.badgeKey,
    this.isUrgentBadge = false,
    this.keywords = const <String>[],
    this.headings = const <String>[],
    this.iconColor,
  });

  /// The groups inside its menu that hold this page (common modules only).
  final List<String> headings;

  /// Its own icon colour in the menu; null takes the colour of the group.
  final Color? iconColor;

  /// Other words people search for this page with (top search, Ctrl K).
  final List<String> keywords;

  final String path;
  final String title;
  final String hint;
  final String? titleKey;
  final String? hintKey;
  final IconData icon;
  final String? badgeKey;
  final bool isUrgentBadge;

  String localizedTitle(AbraLocalizations l10n) =>
      titleKey != null ? l10n.text(titleKey!) : title;

  String localizedHint(AbraLocalizations l10n) =>
      hintKey != null ? l10n.text(hintKey!) : hint;
}

/// One group of navigation sections in the side navigation bar.
class AdminNavGroup {
  const AdminNavGroup({
    required this.id,
    required this.title,
    required this.sections,
    this.titleKey,
  });

  final String id;
  final String title;
  final String? titleKey;
  final List<AdminSection> sections;

  String localizedTitle(AbraLocalizations l10n) =>
      titleKey != null ? l10n.text(titleKey!) : title;
}

/// Registry of the 11 demo groups matching prototypes/admin_demo_model.html.
abstract final class AdminNavigationRegistry {
  static const List<AdminNavGroup> groups = <AdminNavGroup>[
    // 1. Overview
    AdminNavGroup(
      id: 'overview',
      title: 'Overview',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.dashboard,
          keywords: <String>['home', 'overview', 'attention'],
          title: 'Dashboard',
          hint: 'Everything that needs attention, and how sales are going',
          icon: Icons.dashboard_outlined,
        ),
      ],
    ),

    // 2. Operators
    AdminNavGroup(
      id: 'operators',
      title: 'Operators',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.invitations,
          keywords: <String>['invite', 'onboard', 'new operator'],
          title: 'Invitations',
          hint: 'Invite bus operators by email',
          icon: Icons.forward_to_inbox_outlined,
        ),
        AdminSection(
          path: AdminRoutes.reviews,
          keywords: <String>['kyc', 'documents', 'verify', 'approval'],
          title: 'KYC reviews',
          hint: 'Check every document before operators or buses go live',
          icon: Icons.verified_user_outlined,
          badgeKey: 'kyc',
        ),
        AdminSection(
          path: AdminRoutes.operators,
          keywords: <String>['bus operator', 'company', 'companies'],
          title: 'Operators',
          hint: 'Every bus operator on the platform',
          icon: Icons.business_center_outlined,
        ),
        AdminSection(
          path: AdminRoutes.driverReports,
          keywords: <String>['captain', 'driver', 'daily report'],
          title: 'Driver reports',
          hint:
              'Daily, weekly and event reports from every operator\'s drivers',
          hintKey: AdminStrings.navHintDriverReports,
          icon: Icons.assignment_outlined,
        ),
        AdminSection(
          path: AdminRoutes.driverRules,
          keywords: <String>['captain', 'driver', 'checklist'],
          title: 'Driver rules',
          hint: 'Abra default checklists and the locked minimum',
          hintKey: AdminStrings.navHintDriverRules,
          icon: Icons.rule_outlined,
        ),
      ],
    ),

    // 3. Commercial
    AdminNavGroup(
      id: 'commercial',
      title: 'Commercial',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.commission,
          keywords: <String>['fee', 'margin', 'earnings', 'rate'],
          title: 'Commission',
          hint:
              'Set what Abra earns on each booking. Operators can see it but not change it.',
          icon: Icons.percent_outlined,
        ),
        AdminSection(
          path: AdminRoutes.payout,
          keywords: <String>['payout', 'refund rules', 'cancellation fee', 'charges'],
          title: 'Payout and fees',
          hint: 'Payout cycles, platform fees and refund slabs',
          icon: Icons.account_balance_wallet_outlined,
        ),
      ],
    ),

    // 4. Catalogue
    AdminNavGroup(
      id: 'catalogue',
      title: 'Catalogue',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.places,
          keywords: <String>['city', 'location', 'stop', 'boarding point'],
          title: 'Cities and places',
          hint: 'Cities, boarding points and operator requested stops',
          icon: Icons.place_outlined,
          badgeKey: 'places',
        ),
        AdminSection(
          path: AdminRoutes.busTypes,
          keywords: <String>['seating', 'amenities', 'category', 'sleeper'],
          title: 'Bus types',
          hint: 'Bus categories, seating types and amenities',
          icon: Icons.directions_bus_filled_outlined,
        ),
        AdminSection(
          path: AdminRoutes.documentTypes,
          keywords: <String>['kyc documents', 'paperwork'],
          title: 'Required documents',
          hint: 'Documents required for company and bus KYC',
          icon: Icons.description_outlined,
        ),
        AdminSection(
          path: AdminRoutes.kycConfiguration,
          keywords: <String>['questions', 'onboarding'],
          title: 'KYC questionnaire',
          hint: 'Onboarding questions and rule triggers',
          icon: Icons.quiz_outlined,
        ),
      ],
    ),

    // 5. Operations
    AdminNavGroup(
      id: 'operations',
      title: 'Operations',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.buses,
          keywords: <String>['fleet', 'vehicle', 'coach', 'insurance'],
          title: 'Buses',
          hint: 'Every bus on the platform and insurance tracking',
          icon: Icons.directions_bus_outlined,
        ),
        AdminSection(
          path: AdminRoutes.trips,
          keywords: <String>['schedule', 'journey', 'departure'],
          title: 'Trips',
          hint: 'Trips, schedules and seat management',
          icon: Icons.event_note_outlined,
        ),
        AdminSection(
          path: AdminRoutes.inventory,
          keywords: <String>['seats', 'held', 'blocked', 'availability'],
          title: 'Seat inventory',
          hint: 'Real-time occupied, held and blocked seats monitor',
          icon: Icons.event_seat_outlined,
        ),
        AdminSection(
          path: AdminRoutes.tracking,
          keywords: <String>['gps', 'map', 'location', 'live bus'],
          title: 'Live tracking',
          hint: 'Live GPS locations and route tracking',
          icon: Icons.navigation_outlined,
        ),
      ],
    ),

    // 6. Sales
    AdminNavGroup(
      id: 'sales',
      title: 'Sales',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.bookings,
          keywords: <String>['pnr', 'ticket', 'reservation', 'passenger'],
          title: 'Bookings',
          hint: 'Search passenger reservations by PNR, name or phone',
          icon: Icons.confirmation_number_outlined,
        ),
        AdminSection(
          path: AdminRoutes.payments,
          keywords: <String>['transactions', 'gateway', 'reconciliation'],
          title: 'Payments',
          hint: 'Every payment through the gateway and reconciliation',
          icon: Icons.payment_outlined,
          badgeKey: 'payments',
        ),
        AdminSection(
          path: AdminRoutes.refunds,
          keywords: <String>['money back', 'cancellation'],
          title: 'Refunds',
          hint: 'Approve, track and retry passenger refunds',
          icon: Icons.currency_exchange_outlined,
          badgeKey: 'refunds',
        ),
        AdminSection(
          path: AdminRoutes.settlements,
          keywords: <String>['payout', 'operator payments'],
          title: 'Settlements',
          hint: 'Periodic operator payments, gross and net breakdown',
          icon: Icons.account_balance_outlined,
        ),
        AdminSection(
          path: AdminRoutes.partners,
          keywords: <String>['agents', 'api', 'b2b', 'webhooks'],
          title: 'Partners',
          hint:
              'Agents booking through the partner API: wallet, keys, webhooks',
          icon: Icons.handshake_outlined,
        ),
      ],
    ),

    // 7. Customers
    AdminNavGroup(
      id: 'customers',
      title: 'Customers',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.customers,
          keywords: <String>['passengers', 'travellers', 'users'],
          title: 'Customers',
          hint: 'Travellers who use the app',
          icon: Icons.people_outline,
        ),
        AdminSection(
          path: AdminRoutes.tickets,
          keywords: <String>['help desk', 'complaints', 'support'],
          title: 'Support tickets',
          hint: 'Questions and problems from customers',
          icon: Icons.support_agent_outlined,
          badgeKey: 'tickets',
        ),
        AdminSection(
          path: AdminRoutes.ratings,
          keywords: <String>['feedback', 'rating', 'review', 'stars'],
          title: 'Customer feedback',
          titleKey: AdminStrings.ratingsTitle,
          hint: 'Feedback from completed trips and follow-up status',
          hintKey: AdminStrings.ratingsSubtitle,
          icon: Icons.rate_review_outlined,
        ),
        AdminSection(
          path: AdminRoutes.messages,
          keywords: <String>['whatsapp', 'email', 'sms'],
          title: 'Messages sent',
          hint:
              'Every WhatsApp message and email Abra sends to customers: booking, payment, cancellation, refund and delay.',
          icon: Icons.send_outlined,
        ),
        AdminSection(
          path: AdminRoutes.content,
          keywords: <String>['faq', 'policy', 'help'],
          title: 'Help content',
          hint: 'FAQs, policy pages and support contacts',
          icon: Icons.menu_book_outlined,
        ),
      ],
    ),

    // 8. Marketing
    AdminNavGroup(
      id: 'marketing',
      title: 'Marketing',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.banners,
          keywords: <String>['promo', 'carousel', 'graphics'],
          title: 'Banners',
          hint: 'Promotional graphics at the top of customer app',
          icon: Icons.view_carousel_outlined,
        ),
        AdminSection(
          path: AdminRoutes.offers,
          keywords: <String>['discount', 'promo', 'coupon', 'campaign'],
          title: 'Offers & coupons',
          hint: 'Promotional discount coupons and campaign limits',
          icon: Icons.local_offer_outlined,
        ),
        AdminSection(
          path: AdminRoutes.announcements,
          keywords: <String>['broadcast', 'push', 'alert'],
          title: 'Announcements',
          hint: 'Broadcast alerts and push messages to passengers',
          icon: Icons.campaign_outlined,
        ),
        AdminSection(
          path: AdminRoutes.popularRoutes,
          keywords: <String>['featured', 'top routes'],
          title: 'Popular routes',
          hint: 'Featured high-demand routes shown on search home',
          icon: Icons.star_outline,
        ),
      ],
    ),

    // 9. Safety
    AdminNavGroup(
      id: 'safety',
      title: 'Safety',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.sos,
          keywords: <String>['emergency', 'panic', 'safety'],
          title: 'SOS alerts',
          hint: 'Live emergency alerts from traveling passengers',
          icon: Icons.warning_amber_rounded,
          badgeKey: 'sos',
          isUrgentBadge: true,
        ),
        AdminSection(
          path: AdminRoutes.incidents,
          keywords: <String>['accidents', 'complaints', 'investigation'],
          title: 'Incidents',
          hint: 'Passenger and crew incident investigation records',
          icon: Icons.report_problem_outlined,
        ),
        AdminSection(
          path: AdminRoutes.safetySettings,
          keywords: <String>['police', 'escalation'],
          title: 'Safety settings',
          hint: 'Escalation time limits, police contacts and SOS config',
          icon: Icons.security_outlined,
        ),
      ],
    ),

    // 10. Insights
    AdminNavGroup(
      id: 'insights',
      title: 'Insights',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.reports,
          keywords: <String>['revenue', 'analytics', 'charts', 'occupancy'],
          title: 'Reports & analytics',
          hint: 'Revenue, occupancy and cancellation analytics',
          icon: Icons.bar_chart_outlined,
        ),
        AdminSection(
          path: AdminRoutes.assistantInsights,
          keywords: <String>['ai', 'assistant'],
          title: 'Assistant insights',
          hint: 'Questions per app, failures, thumbs and top tools',
          icon: Icons.auto_awesome_outlined,
        ),
      ],
    ),

    // 11. System
    AdminNavGroup(
      id: 'system',
      title: 'System',
      sections: <AdminSection>[
        AdminSection(
          path: AdminRoutes.settings,
          keywords: <String>['configuration', 'company info', 'gateway', 'booking rules'],
          title: 'Settings',
          hint: 'Company info, booking rules and payment gateways',
          hintKey: AdminStrings.settingsPageSubtitle,
          icon: Icons.settings_outlined,
        ),
        AdminSection(
          path: AdminRoutes.approvers,
          keywords: <String>['notify', 'who is told'],
          title: 'Approvers',
          hint: 'Who is told about KYC, bank accounts and SOS',
          icon: Icons.how_to_reg_outlined,
        ),
        AdminSection(
          path: AdminRoutes.staff,
          keywords: <String>['users', 'team', 'permissions', 'roles', 'admins'],
          title: 'Staff & roles',
          hint: 'Platform staff accounts and permission levels',
          icon: Icons.admin_panel_settings_outlined,
        ),
        AdminSection(
          path: AdminRoutes.featureFlags,
          keywords: <String>['maintenance', 'toggle', 'switch'],
          title: 'Feature flags',
          hint: 'Runtime feature flags and maintenance mode',
          icon: Icons.flag_outlined,
        ),
        AdminSection(
          path: AdminRoutes.audit,
          keywords: <String>['history', 'activity', 'who did'],
          title: 'Audit log',
          hint: 'Sensitive actions, who did them and when',
          icon: Icons.history_outlined,
        ),
        AdminSection(
          path: AdminRoutes.translations,
          keywords: <String>['language', 'languages', 'hindi'],
          title: 'Translations',
          hint:
              'App texts in the 8 languages, missing report, CSV import and export',
          icon: Icons.translate_outlined,
        ),
      ],
    ),
  ];

  static final Map<String, AdminSection> byPath = <String, AdminSection>{
    for (final group in groups)
      for (final section in group.sections) section.path: section,
  };

  /// Visible groups for current user's access state.
  static List<AdminNavGroup> visibleGroups(AccessState access) {
    final result = <AdminNavGroup>[];
    for (final group in groups) {
      final permittedSections = group.sections.where((section) {
        return AdminRouteGuard.canOpen(access, section.path);
      }).toList();
      if (permittedSections.isNotEmpty) {
        result.add(
          AdminNavGroup(
            id: group.id,
            title: group.title,
            sections: permittedSections,
          ),
        );
      }
    }
    return result;
  }

  /// The menu pages this person may open, for the top search. Built from
  /// [visibleGroups], so it always matches the side menu.
  static List<ShellPageEntry> searchablePages(
    AccessState access,
    AbraLocalizations l10n, {
    List<AdminNavGroup> more = const <AdminNavGroup>[],
  }) => <ShellPageEntry>[
    for (final group in <AdminNavGroup>[...visibleGroups(access), ...more])
      for (final section in group.sections)
        ShellPageEntry(
          title: section.localizedTitle(l10n),
          group: group.id.startsWith(commonGroupPrefix)
              ? section.hint
              : shellGroupLabel(group.localizedTitle(l10n)),
          path: section.path,
          icon: section.icon,
          keywords: section.keywords,
        ),
  ];
}

/// Admin Shell containing left navy sidebar and pixel-matched top bar.
class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({required this.currentPath, required this.child, super.key});

  final String currentPath;
  final Widget child;

  /// Width of the full sidebar on desktop and laptop screens (as in Fleet).
  static const double sidebarWidth = AbraSidebar.width;

  /// Width of the icons-only rail on tablets and narrow laptops.
  static const double railWidth = AbraSidebar.railWidth;

  /// Widest the phone drawer gets; it never takes more than 85% of the screen.
  static const double drawerMaxWidth = AbraSidebar.drawerMaxWidth;

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  @override
  void didUpdateWidget(AdminShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentPath != widget.currentPath) {}
  }

  /// The menu drawer is open (over the page).
  bool _drawerOpen = false;

  void _onDrawerChanged(bool open) => setState(() => _drawerOpen = open);

  Future<void> _signOut() async {
    final l10n = AbraLocalizations.of(context);
    final confirmed = await showAbraConfirmDialog(
      context,
      title: l10n.text(AbraStrings.commonSignOut),
      message: l10n.text(AdminStrings.appName),
      confirmLabel: l10n.text(AbraStrings.commonSignOut),
    );
    if (confirmed) {
      await ref.read(notificationCenterProvider).stop();
      await ref.read(sessionManagerProvider).signOut();
    }
  }

  void _openNotification(NotificationItem item) {
    AdminNotificationOpener.open(context, item);
  }

  void _openGlobalSearch() {
    final pages = AdminNavigationRegistry.searchablePages(
      ref.read(accessProvider),
      AbraLocalizations.of(context),
      more: ref.read(commonModulesProvider).navGroups,
    );
    showDialog<void>(
      context: context,
      builder: (dialogContext) => _GlobalSearchDialog(
        pages: pages,
        onSelect: (route) {
          Navigator.of(dialogContext).pop();
          context.go(route);
        },
      ),
    );
  }

  void _showMfaDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Two-step verification'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Staff sign-in asks for a six digit code from an authenticator app.',
            ),
            SizedBox(height: AbraSpacing.md),
            Text(
              'Status: Enabled\nBackup codes remaining: 8',
              style: TextStyle(
                color: AbraColors.tealDark,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final access = ref.watch(accessProvider);
    final badgeCounts =
        ref.watch(navBadgeCountsProvider(widget.currentPath)).value ??
        const <String, int>{};
    // HRM, TMS and Sales & Marketing of Corporate Travels: right after the
    // dashboard, only for a person who has access there.
    final commonGroups = ref.watch(commonModulesProvider).navGroups;
    final ownGroups = AdminNavigationRegistry.visibleGroups(access);
    final navGroups = commonGroups.isEmpty
        ? ownGroups
        : <AdminNavGroup>[
            ...ownGroups.where((group) => group.id == 'overview'),
            ...commonGroups,
            ...ownGroups.where((group) => group.id != 'overview'),
          ];
    final breakpoint = AbraBreakpoint.of(context);
    final isWide = breakpoint == AbraBreakpoint.desktop;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isExtraWide = screenWidth >= 1200;
    // Desktop and laptop (1024px and wider): a fixed 250px sidebar, like the
    // Fleet admin. Tablets and narrow laptops (600-1023px): an icons-only
    // rail, with the full menu still in the drawer. Phones: the drawer only,
    // at most 85% of the width (and 300px) so the page is never fully covered.
    final isRail = breakpoint == AbraBreakpoint.tablet;
    final drawerWidth = AbraSidebar.drawerWidthFor(screenWidth);
    final current =
        AdminNavigationRegistry.byPath[AdminRoutes.sectionOf(
          widget.currentPath,
        )] ??
        commonGroups
            .expand((group) => group.sections)
            .where((section) => section.path == widget.currentPath)
            .firstOrNull;
    final userName = access.user?.name ?? 'Admin User';
    // The signed-in person's own email and role(s), shown in the top bar and the account menu.
    final userEmail = access.user?.email ?? '';
    final roleLabel = _roleLabel(access.permissions.roleKeys);
    // One admin sign-in: shown only when the same admin may open another system too.
    final canSwitchSystem = ref
        .watch(portalSystemsProvider)
        .maybeWhen(data: (systems) => systems.length > 1, orElse: () => false);

    Widget navigation({required bool inDrawer, bool compact = false}) =>
        _SideNavigation(
      compact: compact,
      groups: navGroups,
      currentPath: widget.currentPath,
      badgeCounts: badgeCounts,
      onSelect: (section) {
        if (inDrawer) Navigator.of(context).pop();
        context.go(section.path);
      },
    );

    final l10n = AbraLocalizations.of(context);
    final pageTitle =
        current?.localizedTitle(l10n) ??
        // Lists that live under "Places and cities" and have no menu item.
        switch (widget.currentPath) {
          AdminRoutes.cities => l10n.text(AdminStrings.placesTabCities),
          AdminRoutes.locations => l10n.text(AdminStrings.placesTabPlaces),
          _ => 'Abra Travels Admin',
        };
    // On phones the icons leave almost no room beside them, so the page name
    // gets its own line under them. Pages have no heading of their own.
    final isPhone = screenWidth < 600;
    final appBar = AbraTopBar(
      title: isPhone ? '' : pageTitle,
      bottom: isPhone ? _PhonePageTitle(pageTitle) : null,
      subtitle: (current != null && isExtraWide)
          ? current.localizedHint(l10n)
          : null,
      automaticallyImplyLeading: !isWide,
      onRefresh: () => refreshAdminPage(context),
      actions: <Widget>[
        // The search: a light, outlined box with the "Ctrl K" hint on wide
        // screens; a bright search button on phones, tablets and laptops.
        if (isExtraWide)
          ShellTopSearchBox(
            placeholder: 'Search pages, PNR, operator, bus...',
            maxTextWidth: 230,
            onTap: _openGlobalSearch,
          )
        else
          ShellTopSearchIcon(
            tooltip: 'Search pages and records (Ctrl+K)',
            onPressed: _openGlobalSearch,
          ),
        if (isExtraWide) const SizedBox(width: AbraSpacing.md),

        // Role Chip
        if (isExtraWide && roleLabel.isNotEmpty)
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: const BoxDecoration(
                color: AbraColors.skyContainer,
                borderRadius: BorderRadius.all(Radius.circular(99)),
              ),
              child: Text(
                roleLabel,
                style: const TextStyle(
                  color: AbraColors.deepBlue,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        const SizedBox(width: AbraSpacing.sm),

        // The assistant (backend tools with this staff member's permissions)
        IconButton(
          icon: const Icon(Icons.auto_awesome, size: 20, color: Colors.white),
          tooltip: l10n.text(AbraStrings.commonAssistant),
          onPressed: () => openAdminAssistant(
            context,
            ref.read(appDependenciesProvider).apiClient,
            voice: ref.read(adminAssistantVoiceProvider),
          ),
        ),

        // Theme Toggle (Dark / Light): hidden on purpose for now, at the
        // owner's request (the dark theme is not ready). To bring it back,
        // remove the comment marks below; nothing else needs to change.
        // IconButton(
        //   icon: Icon(
        //     isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        //     size: 20,
        //     color: Colors.white,
        //   ),
        //   tooltip: l10n.text(
        //     isDark
        //         ? AbraStrings.commonSwitchToLightMode
        //         : AbraStrings.commonSwitchToDarkMode,
        //   ),
        //   onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
        // ),

        // Real notifications from NotificationCenter
        NotificationBell(
          center: ref.watch(notificationCenterProvider),
          onOpen: _openNotification,
          itemBuilder: (_, item, open) => AdminNotificationTile(item: item, onTap: open, compact: true),
          color: Colors.white,
          title: l10n.text(AbraStrings.commonNotifications),
          unreadLabel: (count) => l10n.text(
            AbraStrings.commonUnreadNotifications,
            <String, Object?>{'count': count},
          ),
        ),

        // Account Dropdown Menu
        PopupMenuButton<String>(
          tooltip: l10n.text(AbraStrings.commonAccount),
          offset: const Offset(0, 52),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AbraSpacing.xs),
            child: _UserChip(name: userName, showName: isWide),
          ),
          itemBuilder: (context) => <PopupMenuEntry<String>>[
            PopupMenuItem<String>(
              enabled: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    roleLabel.isNotEmpty ? roleLabel : userName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                  Text(
                    userEmail,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark
                          ? const Color(0xFF9FB6C9)
                          : AbraColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const PopupMenuDivider(),
            const PopupMenuItem<String>(
              value: 'staff',
              child: Row(
                children: <Widget>[
                  Icon(Icons.admin_panel_settings_outlined, size: 18),
                  SizedBox(width: 8),
                  Expanded(child: Text('Staff and roles')),
                ],
              ),
            ),
            const PopupMenuItem<String>(
              value: 'mfa',
              child: Row(
                children: <Widget>[
                  Icon(Icons.security_outlined, size: 18),
                  SizedBox(width: 8),
                  Expanded(child: Text('Two-step verification')),
                ],
              ),
            ),
            if (canSwitchSystem)
              const PopupMenuItem<String>(
                value: 'switch-system',
                child: Row(
                  children: <Widget>[
                    Icon(Icons.swap_horiz, size: 18),
                    SizedBox(width: 8),
                    Expanded(child: Text('Switch system')),
                  ],
                ),
              ),
            const PopupMenuDivider(),
            const PopupMenuItem<String>(
              value: 'signout',
              child: Row(
                children: <Widget>[
                  Icon(Icons.logout, size: 18, color: AbraColors.danger),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sign out',
                      style: TextStyle(color: AbraColors.danger),
                    ),
                  ),
                ],
              ),
            ),
          ],
          onSelected: (value) {
            if (value == 'staff') {
              context.go(AdminRoutes.staff);
            } else if (value == 'mfa') {
              _showMfaDialog();
            } else if (value == 'switch-system') {
              context.go(AdminRoutes.chooseSystem);
            } else if (value == 'signout') {
              _signOut();
            }
          },
        ),
        const SizedBox(width: AbraSpacing.sm),
      ],
    );

    final pageBody = Column(
      children: <Widget>[
        // On phones the full banner took about a quarter of the screen: a
        // one-line version that can be closed is shown instead.
        if (MediaQuery.sizeOf(context).width < 600)
          _CompactPushBanner(center: ref.watch(notificationCenterProvider))
        else
          PushPermissionBanner(center: ref.watch(notificationCenterProvider)),
        Expanded(
          // On phones a small "back to top" button shows on long pages.
          child: ShellBackToTop(
            enabled: isPhone,
            pageKey: widget.currentPath,
            child: CommonFrameCover(
              covered:
                  commonGroups.isNotEmpty &&
                  (_drawerOpen || !(ModalRoute.isCurrentOf(context) ?? true)),
              child: widget.child,
            ),
          ),
        ),
      ],
    );

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openGlobalSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _openGlobalSearch,
      },
      child: Focus(
        autofocus: true,
        child: _NotificationLifecycle(
          onOpen: _openNotification,
          child: Scaffold(
            backgroundColor: isDark
                ? const Color(0xFF0B1620)
                : const Color(0xFFF3F5F7),
            appBar: !isWide && !isRail ? appBar : null,
            onDrawerChanged: _onDrawerChanged,
            drawer: !isWide && !isRail
                ? Drawer(
                    width: drawerWidth,
                    backgroundColor: AbraColors.navy,
                    child: SafeArea(child: navigation(inDrawer: true)),
                  )
                : null,
            body: SafeArea(
              child: isWide || isRail
                  ? Row(
                      children: <Widget>[
                        SizedBox(
                          key: const Key('admin-sidebar'),
                          width: isWide
                              ? AdminShell.sidebarWidth
                              : AdminShell.railWidth,
                          child: navigation(inDrawer: false, compact: isRail),
                        ),
                        Expanded(
                          child: Scaffold(
                            backgroundColor: isDark
                                ? const Color(0xFF0B1620)
                                : const Color(0xFFF3F5F7),
                            appBar: appBar,
                            onDrawerChanged: _onDrawerChanged,
                            // Beside the rail the full, labelled menu is
                            // still one tap away in the drawer.
                            drawer: isRail
                                ? Drawer(
                                    width: drawerWidth,
                                    backgroundColor: AbraColors.navy,
                                    child: SafeArea(
                                      child: navigation(inDrawer: true),
                                    ),
                                  )
                                : null,
                            // Its own part for screen readers: a page would
                            // otherwise hide the whole side menu from them.
                            body: Semantics(
                              container: true,
                              explicitChildNodes: true,
                              child: pageBody,
                            ),
                          ),
                        ),
                      ],
                    )
                  : pageBody,
            ),
          ),
        ),
      ),
    );
  }
}

/// Global Search Dialog modal searching PNR, operator, bus, customer, trip and ticket.
class _GlobalSearchDialog extends ConsumerStatefulWidget {
  const _GlobalSearchDialog({
    required this.onSelect,
    this.pages = const <ShellPageEntry>[],
  });

  final ValueChanged<String> onSelect;

  /// The menu pages the signed-in person may open; the matching ones are
  /// listed above the records.
  final List<ShellPageEntry> pages;

  @override
  ConsumerState<_GlobalSearchDialog> createState() =>
      _GlobalSearchDialogState();
}

class _GlobalSearchResultItem {
  const _GlobalSearchResultItem({
    required this.id,
    required this.type,
    required this.title,
    this.subtitle,
    required this.route,
    required this.icon,
  });

  final String id;
  final String type;
  final String title;
  final String? subtitle;
  final String route;
  final String icon;

  factory _GlobalSearchResultItem.fromJson(Map<String, dynamic> json) {
    return _GlobalSearchResultItem(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      subtitle: json['subtitle']?.toString(),
      route: (json['route'] ?? '').toString(),
      icon: (json['icon'] ?? 'info').toString(),
    );
  }
}

class _GlobalSearchGroup {
  const _GlobalSearchGroup({
    required this.group,
    required this.type,
    required this.total,
    required this.seeAllRoute,
    required this.items,
  });

  final String group;
  final String type;
  final int total;
  final String seeAllRoute;
  final List<_GlobalSearchResultItem> items;

  factory _GlobalSearchGroup.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? <dynamic>[];
    return _GlobalSearchGroup(
      group: (json['group'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      total: int.tryParse(json['total']?.toString() ?? '0') ?? 0,
      seeAllRoute: (json['seeAllRoute'] ?? '').toString(),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(_GlobalSearchResultItem.fromJson)
          .toList(),
    );
  }
}

class _GlobalSearchDialogState extends ConsumerState<_GlobalSearchDialog> {
  final _searchController = TextEditingController();
  String _query = '';
  Timer? _debounceTimer;
  bool _isLoading = false;
  String? _errorMessage;
  List<_GlobalSearchGroup> _groups = <_GlobalSearchGroup>[];

  /// The result the arrow keys are on; Enter opens it.
  int _highlight = 0;
  final Map<int, GlobalKey> _resultKeys = <int, GlobalKey>{};

  GlobalKey _keyFor(int index) => _resultKeys.putIfAbsent(index, GlobalKey.new);

  List<ShellPageEntry> get _pageMatches =>
      searchShellPages(widget.pages, _query);

  /// Every result Enter can open, in the order shown: pages, then records.
  List<String> _targets(List<ShellPageEntry> pages) => <String>[
    for (final page in pages) page.path,
    if (_query.length >= 2 && !_isLoading && _errorMessage == null)
      for (final group in _groups)
        for (final item in group.items) item.route,
  ];

  void _move(int by) {
    final count = _targets(_pageMatches).length;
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
    final targets = _targets(_pageMatches);
    if (targets.isEmpty) return;
    widget.onSelect(targets[_highlight.clamp(0, targets.length - 1)]);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String val) {
    _debounceTimer?.cancel();
    final trimmed = val.trim();
    setState(() {
      _query = trimmed;
      _highlight = 0;
    });

    if (trimmed.length < 2) {
      setState(() {
        _groups = <_GlobalSearchGroup>[];
        _isLoading = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    _debounceTimer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final client = ref.read(appDependenciesProvider).apiClient;
        final res = await client.get(
          'admin/search',
          query: <String, Object?>{'q': trimmed},
        );
        if (!mounted) return;
        final data = res.data;
        if (data is Map && data['groups'] is List) {
          final list = (data['groups'] as List)
              .whereType<Map<String, dynamic>>()
              .map(_GlobalSearchGroup.fromJson)
              .toList();
          setState(() {
            _groups = list;
            _isLoading = false;
          });
        } else {
          setState(() {
            _groups = <_GlobalSearchGroup>[];
            _isLoading = false;
          });
        }
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _errorMessage = e.toString();
          _isLoading = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isPhone = MediaQuery.sizeOf(context).width < 600;
    final pageMatches = _pageMatches;
    final targetCount = _targets(pageMatches).length;
    final highlight = targetCount == 0
        ? -1
        : _highlight.clamp(0, targetCount - 1);
    // Records are numbered after the pages, for the arrow keys.
    var nextIndex = pageMatches.length;

    Widget groupBlock(_GlobalSearchGroup group) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${group.group} (${group.total})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFF8BA2B9)
                        : const Color(0xFF64748B),
                    letterSpacing: 0.5,
                  ),
                ),
                InkWell(
                  onTap: () => widget.onSelect(group.seeAllRoute),
                  child: const Text(
                    'See all',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AbraColors.blue,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ...group.items.map((item) {
            final index = nextIndex++;
            return KeyedSubtree(
              key: _keyFor(index),
              child: ListTile(
                dense: true,
                selected: index == highlight,
                leading: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: const BoxDecoration(
                    color: AbraColors.skyContainer,
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
                  child: Icon(
                    _iconFor(item.icon),
                    size: 16,
                    color: AbraColors.deepBlue,
                  ),
                ),
                title: Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1B2E3E)
                            : const Color(0xFFE5EAEE),
                        borderRadius: const BorderRadius.all(
                          Radius.circular(4),
                        ),
                      ),
                      child: Text(
                        item.type,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? const Color(0xFF9FB6C9)
                              : AbraColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AbraSpacing.sm),
                    Expanded(
                      child: Text(
                        item.title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                subtitle: item.subtitle != null
                    ? Text(
                        item.subtitle!,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF8BA2B9)
                              : const Color(0xFF64748B),
                        ),
                      )
                    : null,
                trailing: const Icon(Icons.arrow_forward_ios, size: 12),
                onTap: () => widget.onSelect(item.route),
              ),
            );
          }),
          const Divider(height: 12),
        ],
      );
    }

    // The record search (bookings, buses, operators...), as before.
    Widget records({required bool inList}) {
      if (_query.length < 2) {
        return Center(
          child: Text(
            'Type at least 2 characters to search across bookings, buses and operators.',
            style: TextStyle(
              color: isDark ? const Color(0xFF9FB6C9) : AbraColors.textSecondary,
              fontSize: 13,
            ),
          ),
        );
      }
      if (_isLoading) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(AbraSpacing.sm),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      }
      if (_errorMessage != null) {
        return Center(
          child: Text(
            'Error: $_errorMessage',
            style: const TextStyle(color: AbraColors.danger, fontSize: 13),
          ),
        );
      }
      if (_groups.isEmpty) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'No match',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 4),
              Text(
                'Check the spelling or search by phone or PNR.',
                style: TextStyle(
                  color: isDark
                      ? const Color(0xFF9FB6C9)
                      : AbraColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        );
      }
      final blocks = <Widget>[for (final group in _groups) groupBlock(group)];
      return inList
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: blocks,
            )
          : ListView(children: blocks);
    }

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF13222F) : AbraColors.white,
      // On phones the search takes nearly the whole width.
      insetPadding: isPhone
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 20)
          : null,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      child: Container(
        width: 640,
        constraints: const BoxConstraints(maxHeight: 560),
        padding: EdgeInsets.all(isPhone ? AbraSpacing.md : AbraSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Text(
                  'Search everything',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  tooltip: 'Close (Esc)',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: AbraSpacing.sm),
            ShellSearchKeys(
              onMove: _move,
              onClose: () => Navigator.of(context).pop(),
              child: TextField(
                controller: _searchController,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search pages, PNR, phone, operator, bus...',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: isDark
                      ? const Color(0xFF0F1C27)
                      : const Color(0xFFF3F5F7),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: isDark
                          ? const Color(0xFF2A3E50)
                          : AbraColors.border,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
                onChanged: _onQueryChanged,
                onSubmitted: (_) => _openHighlighted(),
              ),
            ),
            const SizedBox(height: AbraSpacing.md),
            Expanded(
              child: pageMatches.isEmpty
                  ? records(inList: false)
                  : ListView(
                      key: const Key('search-results'),
                      children: <Widget>[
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
                        records(inList: true),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(String? type) => switch (type) {
    'ticket' => Icons.confirmation_number_outlined,
    'brief' || 'business' => Icons.business_center_outlined,
    'bus' => Icons.directions_bus_outlined,
    'cal' || 'trip' => Icons.event_note_outlined,
    'user' || 'customer' => Icons.people_outline,
    'help' => Icons.help_outline,
    'place' => Icons.place_outlined,
    _ => Icons.info_outline,
  };
}

/// The navy left side navigation: collapsible groups with badge counters.
///
/// Only one group is open at a time (accordion). The group that holds the
/// current page opens by itself, so the user always sees where they are. A
/// group with a single page (for example Overview > Dashboard) is shown as a
/// plain item, because there is nothing to collapse.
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

class _SideNavigation extends StatefulWidget {
  const _SideNavigation({
    required this.groups,
    required this.currentPath,
    required this.badgeCounts,
    required this.onSelect,
    this.compact = false,
  });

  final List<AdminNavGroup> groups;
  final String currentPath;
  final Map<String, int> badgeCounts;
  final ValueChanged<AdminSection> onSelect;

  /// Icons only (the tablet rail): each icon has a tooltip, and a group
  /// opens its sections in a flyout menu.
  final bool compact;

  @override
  State<_SideNavigation> createState() => _SideNavigationState();
}

class _SideNavigationState extends State<_SideNavigation> {
  /// The id of the open group, or null when every group is closed.
  String? _openGroupId;

  /// The open groups inside the common modules, see [commonGroupKeys].
  final Set<String> _openInside = <String>{};

  /// The row of the open common page, so it can be scrolled into view.
  final GlobalKey _activeRow = GlobalKey();

  /// Opens without the animation, so the row is in its place at once.
  bool _jump = false;

  /// Opens the groups inside a common module that hold the current page.
  void _showCommonPage() {
    if (!AdminRoutes.isCommon(widget.currentPath)) return;
    for (final group in widget.groups) {
      for (final section in group.sections) {
        if (section.path == widget.currentPath) {
          _openInside.addAll(commonGroupKeys(group.id, section.headings));
        }
      }
    }
    if (widget.compact) return;
    _jump = true;
    // The second frame has the final sizes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          _jump = false;
          final row = _activeRow.currentContext;
          if (!mounted || row == null) return;
          for (final policy in <ScrollPositionAlignmentPolicy>[
            ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          ]) {
            unawaited(Scrollable.ensureVisible(row, alignmentPolicy: policy));
          }
        })
        ..scheduleFrame();
    });
  }

  /// One icon per group, shown on the group header.
  /// The colour family of each group, shared with the operator portal.
  static AbraNavKind _groupKind(String id) => switch (id) {
    'overview' => AbraNavKind.overview,
    'operators' => AbraNavKind.partners,
    'commercial' => AbraNavKind.money,
    'catalogue' => AbraNavKind.catalogue,
    'operations' => AbraNavKind.operations,
    'sales' => AbraNavKind.sales,
    'customers' => AbraNavKind.customers,
    'marketing' => AbraNavKind.marketing,
    'safety' => AbraNavKind.safety,
    'insights' => AbraNavKind.insights,
    'common-hrm' => AbraNavKind.partners,
    'common-tms' => AbraNavKind.customers,
    'common-sales_marketing' => AbraNavKind.marketing,
    _ => AbraNavKind.system,
  };

  static IconData _groupIcon(String id) => switch (id) {
    'overview' => Icons.dashboard_outlined,
    'operators' => Icons.business_outlined,
    'commercial' => Icons.payments_outlined,
    'catalogue' => Icons.category_outlined,
    'operations' => Icons.route_outlined,
    'sales' => Icons.receipt_long_outlined,
    'customers' => Icons.people_alt_outlined,
    'marketing' => Icons.campaign_outlined,
    'safety' => Icons.shield_outlined,
    'insights' => Icons.insights_outlined,
    'system' => Icons.settings_outlined,
    'common-hrm' => Icons.people_alt_outlined,
    'common-tms' => Icons.confirmation_number_outlined,
    'common-sales_marketing' => Icons.trending_up,
    _ => Icons.folder_outlined,
  };

  String? _groupIdOf(String section) {
    for (final group in widget.groups) {
      for (final item in group.sections) {
        if (item.path == section) return group.id;
      }
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _openGroupId = _groupIdOf(AdminRoutes.sectionOf(widget.currentPath));
    _showCommonPage();
  }

  @override
  void didUpdateWidget(_SideNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The user went to another page (menu, search, a link): open its group.
    // A page that is in no group (for example Notifications) keeps the
    // current state.
    if (oldWidget.currentPath != widget.currentPath) {
      final id = _groupIdOf(AdminRoutes.sectionOf(widget.currentPath));
      if (id != null) _openGroupId = id;
      _showCommonPage();
    } else if (AdminRoutes.isCommon(widget.currentPath) &&
        !oldWidget.groups.any(
          (group) => group.sections.any((s) => s.path == widget.currentPath),
        )) {
      // The common modules come from the server a moment after the app opens:
      // show the page the person is already on.
      final id = _groupIdOf(widget.currentPath);
      if (id != null) {
        _openGroupId = id;
        _showCommonPage();
      }
    }
  }

  void _toggle(String groupId) {
    setState(() => _openGroupId = _openGroupId == groupId ? null : groupId);
  }

  Widget _item(
    AdminNavGroup group,
    AdminSection section,
    String activeSection, {
    bool nested = false,
    bool deep = false,
  }) => _NavItem(
    section: section,
    nested: nested,
    deep: deep,
    iconColor: section.iconColor ?? _groupKind(group.id).iconColor,
    isSelected: section.path == activeSection,
    badgeCount: section.badgeKey != null
        ? (widget.badgeCounts[section.badgeKey] ?? 0)
        : 0,
    onTap: () => widget.onSelect(section),
  );

  Widget _group(
    AdminNavGroup group,
    String activeSection,
    AbraLocalizations l10n,
    Duration duration,
  ) {
    final isOpen = _openGroupId == group.id;
    final hasActive = group.sections.any((s) => s.path == activeSection);

    // Total of the badges inside the group, shown on the header while the
    // group is closed so an urgent count (for example SOS) is never hidden.
    var total = 0;
    var urgent = false;
    for (final section in group.sections) {
      final key = section.badgeKey;
      if (key == null) continue;
      final count = widget.badgeCounts[key] ?? 0;
      total += count;
      if (count > 0 && section.isUrgentBadge) urgent = true;
    }

    // Group titles and arrows are always white. An open group is a lighter
    // block with its pages on a guide line (shared with the operator
    // portal); a closed group that holds the current page gets a soft
    // highlight on its header.
    const headerColor = Colors.white;

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: AbraSidebarGroupBlock(
        open: isOpen,
        duration: duration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Semantics(
                button: true,
                expanded: isOpen,
                child: InkWell(
                  key: Key('nav-group-${group.id}'),
                  borderRadius: const BorderRadius.all(Radius.circular(10)),
                  hoverColor: const Color(0x14FFFFFF),
                  splashColor: const Color(0x14FFFFFF),
                  onTap: () => _toggle(group.id),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                    decoration: BoxDecoration(
                      color: !isOpen && hasActive
                          ? const Color(0x1AFFFFFF)
                          : Colors.transparent,
                      borderRadius: const BorderRadius.all(Radius.circular(10)),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          _groupIcon(group.id),
                          size: 22,
                          color: _groupKind(group.id).iconColor,
                        ),
                        const SizedBox(width: 12),
                        // Expanded, so every arrow sits at the same right edge.
                        Expanded(
                          child: Text(
                            group.localizedTitle(l10n).toUpperCase(),
                            // "Sales & Marketing" must stay readable next to
                            // this app's own Sales and Marketing groups.
                            maxLines: _isCommon(group) ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: headerColor,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        // Closed group that holds the current page: a small dot.
                        if (!isOpen && hasActive)
                          Container(
                            key: Key('nav-group-active-${group.id}'),
                            margin: const EdgeInsets.only(left: 8),
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFF60A5FA),
                              shape: BoxShape.circle,
                            ),
                          ),
                        if (!isOpen && total > 0)
                          Container(
                            key: Key('nav-group-badge-${group.id}'),
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: urgent
                                  ? const Color(0xFFEF4444)
                                  : const Color(0xFFF59E0B),
                              borderRadius: const BorderRadius.all(
                                Radius.circular(99),
                              ),
                            ),
                            child: Text(
                              '$total',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        const SizedBox(width: 6),
                        AnimatedRotation(
                          turns: isOpen ? 0.5 : 0,
                          duration: duration,
                          child: const Icon(
                            Icons.expand_more,
                            size: 24,
                            color: headerColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: duration,
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: isOpen
                  ? SizedBox(
                      width: double.infinity,
                      child: AbraSidebarChildList(
                        children: <Widget>[
                          if (_isCommon(group))
                            _commonTree(group, activeSection, duration)
                          else
                            for (final section in group.sections)
                              _item(
                                group,
                                section,
                                activeSection,
                                nested: true,
                              ),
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

  static bool _isCommon(AdminNavGroup group) =>
      group.id.startsWith(commonGroupPrefix);

  /// The pages of a common module, in groups that open and close.
  Widget _commonTree(
    AdminNavGroup group,
    String activeSection,
    Duration duration,
  ) => CommonMenuTree(
    moduleId: group.id,
    sections: group.sections,
    activePath: activeSection,
    openGroups: _openInside,
    duration: duration,
    onToggle: (key) => setState(() {
      if (!_openInside.remove(key)) _openInside.add(key);
    }),
    itemBuilder: (section, level) => KeyedSubtree(
      key: section.path == activeSection ? _activeRow : null,
      child: _item(
        group,
        section,
        activeSection,
        nested: true,
        deep: level > 0,
      ),
    ),
  );

  /// Tells the common modules apart from this app's own menu.
  static Widget _menuLabel(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 16, 10, 2),
    child: Text(
      text,
      style: const TextStyle(
        color: Color(0xFFD3E2EE),
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  /// Whether the menu changes between this app's own groups and the common ones
  /// at [index].
  bool _startsPart(int index) =>
      index > 0 &&
      _isCommon(widget.groups[index]) != _isCommon(widget.groups[index - 1]);

  /// Sum of the badges of [group], and whether any of them is urgent.
  (int, bool) _groupBadge(AdminNavGroup group) {
    var total = 0;
    var urgent = false;
    for (final section in group.sections) {
      final key = section.badgeKey;
      if (key == null) continue;
      final count = widget.badgeCounts[key] ?? 0;
      total += count;
      if (count > 0 && section.isUrgentBadge) urgent = true;
    }
    return (total, urgent);
  }

  static Widget _countBadge(int count, {required bool urgent, Key? key}) =>
      Container(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        constraints: const BoxConstraints(minWidth: 18),
        decoration: BoxDecoration(
          color: urgent ? const Color(0xFFEF4444) : const Color(0xFFF59E0B),
          borderRadius: const BorderRadius.all(Radius.circular(99)),
        ),
        child: Text(
          '$count',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      );

  /// One square rail button: the icon, highlighted when it holds the current
  /// page, with its badge count in the top-right corner.
  Widget _railIcon({
    required IconData icon,
    required Color color,
    required bool selected,
    required bool holdsCurrent,
    required int badge,
    required bool urgent,
  }) => Container(
    width: 52,
    height: 48,
    decoration: BoxDecoration(
      color: selected
          ? AbraColors.blue
          : holdsCurrent
          ? const Color(0x1AFFFFFF)
          : Colors.transparent,
      borderRadius: const BorderRadius.all(Radius.circular(10)),
    ),
    child: Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: <Widget>[
        Icon(icon, size: 22, color: selected ? Colors.white : color),
        if (badge > 0)
          Positioned(
            top: 3,
            right: 2,
            child: _countBadge(badge, urgent: urgent),
          ),
      ],
    ),
  );

  /// A single-section group in the rail: the section's own icon.
  Widget _railItem(
    AdminNavGroup group,
    AdminSection section,
    String activeSection,
  ) {
    final title = section.localizedTitle(AbraLocalizations.of(context));
    final count = section.badgeKey != null
        ? (widget.badgeCounts[section.badgeKey] ?? 0)
        : 0;
    final selected = section.path == activeSection;
    return Tooltip(
      message: title,
      preferBelow: false,
      waitDuration: const Duration(milliseconds: 300),
      child: Semantics(
        button: true,
        selected: selected,
        label: title,
        excludeSemantics: true,
        child: InkWell(
          key: Key('nav-rail-item-${section.path}'),
          borderRadius: const BorderRadius.all(Radius.circular(10)),
          hoverColor: const Color(0x14FFFFFF),
          splashColor: const Color(0x14FFFFFF),
          onTap: () => widget.onSelect(section),
          child: _railIcon(
            icon: section.icon,
            color: _groupKind(group.id).iconColor,
            selected: selected,
            holdsCurrent: false,
            badge: count,
            urgent: section.isUrgentBadge,
          ),
        ),
      ),
    );
  }

  /// A group in the rail: its icon opens a flyout with the group's sections.
  Widget _railGroup(AdminNavGroup group, String activeSection) {
    final l10n = AbraLocalizations.of(context);
    final title = group.localizedTitle(l10n);
    final hasActive = group.sections.any((s) => s.path == activeSection);
    final (total, urgent) = _groupBadge(group);
    return PopupMenuButton<AdminSection>(
      key: Key('nav-rail-group-${group.id}'),
      tooltip: title,
      position: PopupMenuPosition.over,
      offset: const Offset(AdminShell.railWidth - 8, 0),
      color: AbraColors.navy,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
      onSelected: widget.onSelect,
      itemBuilder: (context) => <PopupMenuEntry<AdminSection>>[
        PopupMenuItem<AdminSection>(
          enabled: false,
          height: 36,
          child: Text(
            title.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFD3E2EE),
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
        ),
        if (_isCommon(group))
          _RailTree(
            group: group,
            activeSection: activeSection,
            item: (section, level, onTap) => _NavItem(
              section: section,
              nested: true,
              deep: level > 0,
              iconColor: section.iconColor ?? _groupKind(group.id).iconColor,
              isSelected: section.path == activeSection,
              badgeCount: 0,
              onTap: onTap,
            ),
          )
        else
          for (final section in group.sections)
          PopupMenuItem<AdminSection>(
            key: Key('nav-rail-flyout-${section.path}'),
            value: section,
            child: _railFlyoutRow(
              section,
              section.path == activeSection,
              _groupKind(group.id).iconColor,
            ),
          ),
      ],
      child: _railIcon(
        icon: _groupIcon(group.id),
        color: _groupKind(group.id).iconColor,
        selected: false,
        holdsCurrent: hasActive,
        badge: total,
        urgent: urgent,
      ),
    );
  }

  Widget _railFlyoutRow(AdminSection section, bool selected, Color color) {
    final count = section.badgeKey != null
        ? (widget.badgeCounts[section.badgeKey] ?? 0)
        : 0;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 240),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AbraColors.blue : Colors.transparent,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              section.icon,
              size: 20,
              color: selected ? Colors.white : color,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                section.localizedTitle(AbraLocalizations.of(context)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            if (count > 0) ...<Widget>[
              const SizedBox(width: 8),
              _countBadge(count, urgent: section.isUrgentBadge),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRail(String activeSection) => Material(
    color: AbraColors.navy,
    child: Column(
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Tooltip(
            message: 'Abra Travels · Admin portal',
            child: AbraLogo(size: 40),
          ),
        ),
        const Divider(color: Color(0x1FFFFFFF), height: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              children: <Widget>[
                for (final (index, group) in widget.groups.indexed) ...<Widget>[
                  if (_startsPart(index))
                    const Divider(color: Color(0x33FFFFFF), height: 13),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: group.sections.length == 1 && !_isCommon(group)
                        ? _railItem(group, group.sections.first, activeSection)
                        : _railGroup(group, activeSection),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final activeSection = AdminRoutes.sectionOf(widget.currentPath);
    if (widget.compact) return _buildRail(activeSection);
    final l10n = AbraLocalizations.of(context);
    // Not zero: AnimatedSize may not finish inside its own layout.
    final duration = _jump || MediaQuery.of(context).disableAnimations
        ? const Duration(milliseconds: 1)
        : const Duration(milliseconds: 220);

    return Material(
      color: AbraColors.navy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Brand Logo Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
            child: Row(
              children: <Widget>[
                const AbraLogo(size: 44),
                const SizedBox(width: 12),
                // Expanded so the name shortens instead of overflowing a narrow menu
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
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
                        'Admin portal',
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
              ],
            ),
          ),
          const Divider(color: Color(0x1FFFFFFF), height: 1),

          // Collapsible groups
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final (index, group) in widget.groups.indexed) ...<Widget>[
                    if (_startsPart(index))
                      _menuLabel(
                        _isCommon(group)
                            ? 'Common modules'
                            : 'Abra Travels',
                      ),
                    if (group.sections.length == 1 && !_isCommon(group))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: _item(group, group.sections.first, activeSection),
                      )
                    else
                      _group(group, activeSection, l10n, duration),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The pages of a common module beside the icons-only rail. Its groups open
/// and close without closing the flyout.
class _RailTree extends PopupMenuEntry<AdminSection> {
  const _RailTree({
    required this.group,
    required this.activeSection,
    required this.item,
  });

  final AdminNavGroup group;
  final String activeSection;
  final Widget Function(AdminSection section, int level, VoidCallback onTap)
  item;

  @override
  double get height => kMinInteractiveDimension;

  @override
  bool represents(AdminSection? value) => false;

  @override
  State<_RailTree> createState() => _RailTreeState();
}

class _RailTreeState extends State<_RailTree> {
  late final Set<String> _open = <String>{
    for (final section in widget.group.sections)
      if (section.path == widget.activeSection)
        ...commonGroupKeys(widget.group.id, section.headings),
  };

  @override
  Widget build(BuildContext context) => Container(
    width: 264,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: CommonMenuTree(
      moduleId: widget.group.id,
      sections: widget.group.sections,
      activePath: widget.activeSection,
      openGroups: _open,
      duration: const Duration(milliseconds: 1),
      onToggle: (key) => setState(() {
        if (!_open.remove(key)) _open.add(key);
      }),
      itemBuilder: (section, level) => KeyedSubtree(
        key: Key('nav-rail-flyout-${section.path}'),
        child: widget.item(
          section,
          level,
          () => Navigator.of(context).pop(section),
        ),
      ),
    ),
  );
}

/// A navigation item matching the demo .ni class.
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.section,
    required this.iconColor,
    this.nested = false,
    this.deep = false,
    required this.isSelected,
    required this.badgeCount,
    required this.onTap,
  });

  final AdminSection section;

  /// The group's colour; white on the blue highlight of the selected page.
  final Color iconColor;

  /// A page inside an open group: smaller, in the softer page colour.
  final bool nested;

  /// In a group inside a group: narrower, so a long name keeps its room.
  final bool deep;
  final bool isSelected;
  final int badgeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Pure white on the navy sidebar; the selected page is told apart by its
    // blue background and heavier weight.
    const foreground = Colors.white;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: isSelected ? AbraColors.blue : Colors.transparent,
        borderRadius: const BorderRadius.all(Radius.circular(10)),
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(10)),
          hoverColor: const Color(0x14FFFFFF),
          splashColor: const Color(0x14FFFFFF),
          child: Container(
            constraints: BoxConstraints(
              minHeight: nested ? AbraSidebar.childMinHeight : 48,
            ),
            padding: deep
                ? commonDeepPadding
                : nested
                ? AbraSidebar.childPadding
                : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: <Widget>[
                Icon(
                  section.icon,
                  size: deep ? 18 : (nested ? 20 : 22),
                  color: isSelected ? foreground : iconColor,
                ),
                SizedBox(width: nested ? 10 : 12),
                Expanded(
                  child: Text(
                    section.localizedTitle(AbraLocalizations.of(context)),
                    style: TextStyle(
                      color: nested && !isSelected
                          ? AbraSidebar.childTextColor
                          : foreground,
                      fontWeight: isSelected
                          ? FontWeight.w800
                          : FontWeight.w600,
                      fontSize: nested ? AbraSidebar.childFontSize : 15,
                    ),
                    // One line at 250px; a long (translated) name shortens.
                    // The longer names of the common modules may take more.
                    maxLines: AdminRoutes.isCommon(section.path) ? 3 : 1,
                    softWrap: AdminRoutes.isCommon(section.path),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (badgeCount > 0)
                  Container(
                    margin: const EdgeInsets.only(left: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: section.isUrgentBadge
                          ? const Color(0xFFEF4444)
                          : const Color(0xFFF59E0B),
                      borderRadius: const BorderRadius.all(Radius.circular(99)),
                    ),
                    child: Text(
                      '$badgeCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UserChip extends StatelessWidget {
  const _UserChip({required this.name, required this.showName});

  final String name;
  final bool showName;

  String get _initials {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return words.take(2).map((w) => w.characters.first.toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        CircleAvatar(
          radius: 16,
          backgroundColor: AbraColors.navySecondary,
          child: Text(
            _initials.isEmpty ? 'A' : _initials,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (showName) ...<Widget>[
          const SizedBox(width: AbraSpacing.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: Text(
              name,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: Colors.white,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }
}

class _NotificationLifecycle extends ConsumerStatefulWidget {
  const _NotificationLifecycle({required this.child, required this.onOpen});

  final Widget child;
  final void Function(NotificationItem item) onOpen;

  @override
  ConsumerState<_NotificationLifecycle> createState() =>
      _NotificationLifecycleState();
}

class _NotificationLifecycleState
    extends ConsumerState<_NotificationLifecycle> {
  StreamSubscription<NotificationItem>? _toasts;
  StreamSubscription<String>? _pushSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final center = ref.read(notificationCenterProvider);
      unawaited(center.start(ref.read(sessionManagerProvider).accessToken));
      _toasts = center.arrivals.listen((item) {
        // The numbers in the menu may have changed with it.
        if (mounted) ref.invalidate(navBadgeCountsProvider);
        _toast(item);
      });
      _pushSub = center.routeOpens.listen((route) {
        if (mounted) AdminNotificationOpener.openRoute(context, route);
      });
    });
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
      onOpen: hasTarget ? () => widget.onOpen(item) : null,
      onMarkRead: () => unawaited(center.markRead(item)),
      onOpenNotificationsPanel: () {
        if (!mounted) return;
        unawaited(
          NotificationBell.showPanel(
            context,
            center: center,
            onOpen: widget.onOpen,
            itemBuilder: (_, item, open) => AdminNotificationTile(item: item, onTap: open, compact: true),
            title: AbraLocalizations.of(context).text(
              AbraStrings.commonNotifications,
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    unawaited(_toasts?.cancel());
    unawaited(_pushSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authStateProvider, (previous, next) {
      if (next is AuthSignedOut) {
        unawaited(ref.read(notificationCenterProvider).stop());
      }
    });
    return widget.child;
  }
}

/// [PushPermissionBanner] in one short line for phones, with a close button
/// (hidden until the next start of the app).
class _CompactPushBanner extends StatefulWidget {
  const _CompactPushBanner({required this.center});

  final NotificationCenter center;

  @override
  State<_CompactPushBanner> createState() => _CompactPushBannerState();
}

class _CompactPushBannerState extends State<_CompactPushBanner> {
  bool _closed = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.center,
    builder: (context, _) {
      final center = widget.center;
      if (_closed || !center.pushAvailable) return const SizedBox.shrink();
      final denied = center.pushPermission == PushPermission.denied;
      if (center.pushPermission != PushPermission.notAsked && !denied) {
        return const SizedBox.shrink();
      }
      final colour = denied ? AbraColors.orangeDark : AbraColors.deepBlue;
      return Semantics(
        container: true,
        liveRegion: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsetsDirectional.only(start: AbraSpacing.md),
          color: denied ? AbraColors.orangeContainer : AbraColors.lightBlue,
          child: Row(
            children: <Widget>[
              Icon(
                denied
                    ? Icons.notifications_off_outlined
                    : Icons.notifications_active_outlined,
                size: 20,
                color: colour,
              ),
              const SizedBox(width: AbraSpacing.sm),
              Expanded(
                child: Text(
                  denied
                      ? 'Notifications blocked. Allow them in browser settings.'
                      : 'Get notified when the app is closed.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colour),
                ),
              ),
              if (!denied)
                TextButton(
                  onPressed: () => unawaited(center.enablePush()),
                  child: const Text('Turn on'),
                ),
              IconButton(
                tooltip: 'Close',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close, size: 18, color: colour),
                onPressed: () => setState(() => _closed = true),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// A readable name for the signed-in person's role keys: `SUPER_ADMIN` (or
/// `super_admin`) becomes "Super Admin"; several roles are joined with commas.
/// Empty when the roles are not known yet.
String _roleLabel(Iterable<String> roleKeys) => roleKeys
    .map(
      (key) => key
          .split(RegExp(r'[_\-\s]+'))
          .where((word) => word.isNotEmpty)
          .map(
            (word) => word[0].toUpperCase() + word.substring(1).toLowerCase(),
          )
          .join(' '),
    )
    .where((label) => label.isNotEmpty)
    .join(', ');
