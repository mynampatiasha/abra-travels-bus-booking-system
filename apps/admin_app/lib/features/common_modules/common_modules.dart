import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_models/shared_models.dart';

import '../../app/providers.dart';
import '../../routing/admin_routes.dart';
import '../../shell/admin_shell.dart';
import 'common_menu_tree.dart';

/// HRM, TMS and Sales & Marketing of Corporate Travels, inside this app.
///
/// Corporate Travels keeps the pages, the data and the access ticks. This app
/// only gets the names of the pages the signed-in person may open, and shows
/// them in a frame ([CommonModulePage]). While the feature is off on the server,
/// or for a person without Corporate access, nothing here is visible.

class CommonPageEntry {
  const CommonPageEntry({
    required this.id,
    required this.title,
    this.groups = const <String>[],
  });

  final String id;
  final String title;

  /// The headings above it in the Corporate Travels menu.
  final List<String> groups;
}

class CommonModuleEntry {
  const CommonModuleEntry({
    required this.id,
    required this.title,
    required this.pages,
  });

  final String id;
  final String title;
  final List<CommonPageEntry> pages;
}

class CommonModulesMenu {
  const CommonModulesMenu({
    this.loaded = true,
    this.enabled = false,
    this.available = true,
    this.modules = const <CommonModuleEntry>[],
    this.frameUrl,
  });

  static const unknown = CommonModulesMenu(loaded: false);

  /// False until the server has answered once.
  final bool loaded;

  /// The switch on the server.
  final bool enabled;

  /// False while Corporate Travels does not answer.
  final bool available;
  final List<CommonModuleEntry> modules;
  final String? frameUrl;

  static CommonModulesMenu fromJson(Object? data) {
    if (data is! Map) return const CommonModulesMenu();
    final frameUrl = data['frameUrl'];
    return CommonModulesMenu(
      enabled: data['enabled'] == true,
      available: data['available'] != false,
      frameUrl: frameUrl is String && frameUrl.startsWith('http')
          ? frameUrl
          : null,
      modules: <CommonModuleEntry>[
        for (final module in _maps(data['modules']))
          CommonModuleEntry(
            id: '${module['id']}',
            title: '${module['title']}',
            pages: <CommonPageEntry>[
              for (final page in _maps(module['pages']))
                CommonPageEntry(
                  id: '${page['id']}',
                  title: '${page['title']}',
                  groups: <String>[
                    if (page['groups'] case final List<Object?> groups)
                      for (final group in groups) '$group',
                  ],
                ),
            ],
          ),
      ],
    );
  }

  static Iterable<Map<Object?, Object?>> _maps(Object? list) => list is List
      ? list.whereType<Map<Object?, Object?>>()
      : const <Map<Object?, Object?>>[];

  CommonPageEntry? page(String id) {
    for (final module in modules) {
      for (final page in module.pages) {
        if (page.id == id) return page;
      }
    }
    return null;
  }

  bool hasModule(String id) => modules.any((module) => module.id == id);

  /// The side menu groups. Their ids start with [commonGroupPrefix].
  List<AdminNavGroup> get navGroups => <AdminNavGroup>[
    for (final module in modules)
      AdminNavGroup(
        id: '$commonGroupPrefix${module.id}',
        title: module.title,
        sections: module.pages.isEmpty
            // Corporate Travels is down: one line that opens the message.
            ? <AdminSection>[
                AdminSection(
                  path: AdminRoutes.commonOf(module.id),
                  title: 'Not available now',
                  hint: module.title,
                  icon: Icons.cloud_off_outlined,
                ),
              ]
            : <AdminSection>[
                for (final page in module.pages)
                  AdminSection(
                    path: AdminRoutes.commonOf(page.id),
                    title: page.title,
                    hint: <String>[module.title, ...page.groups].join(' › '),
                    icon: _icons[page.id] ?? Icons.article_outlined,
                    iconColor: commonPageColor(page.id),
                    headings: page.groups,
                    keywords: <String>[module.title, ...page.groups],
                  ),
              ],
      ),
  ];
}

const String commonGroupPrefix = 'common-';

/// The same icons as the Corporate Travels menu.
const Map<String, IconData> _icons = <String, IconData>{
  'hrm_workforce_journey': Icons.timeline,
  'hrm_hiring_process': Icons.check_box_outlined,
  'hrm_screening_kpq': Icons.question_answer_outlined,
  'hrm_onboarding': Icons.person_add_outlined,
  'hrm_training_oje': Icons.school_outlined,
  'hrm_employee_checklist': Icons.checklist,
  'hrm_employee_evaluation': Icons.star_outline,
  'hrm_exit_initiation': Icons.send_outlined,
  'hrm_exit_handover': Icons.swap_horiz,
  'hrm_exit_interview': Icons.forum_outlined,
  'hrm_exit_settlement': Icons.assignment_turned_in_outlined,
  'hrm_employees': Icons.people_outline,
  'hrm_departments': Icons.business_outlined,
  'hrm_attendance': Icons.calendar_today_outlined,
  'hrm_leave_requests': Icons.event_busy_outlined,
  'hrm_payroll': Icons.payment_outlined,
  'hrm_kpq': Icons.quiz_outlined,
  'hrm_kpi_evaluation': Icons.assessment_outlined,
  'hrm_notice_board': Icons.announcement_outlined,
  'expense_tracker': Icons.money_outlined,
  'essential_purchases': Icons.shopping_cart_outlined,
  'hrm_team_chat': Icons.chat_outlined,
  'raise_ticket': Icons.add_circle_outline,
  'my_tickets': Icons.assignment_ind_outlined,
  'all_tickets': Icons.assignment_outlined,
  'closed_tickets': Icons.check_circle_outline,
  'wa_lead_qualifier': Icons.chat_outlined,
  'customer_analytics': Icons.trending_up,
  'meta_ads_analytics': Icons.campaign_outlined,
  'google_ads_analytics': Icons.ads_click,
  'search_console': Icons.search,
  'video_content_studio': Icons.auto_awesome_outlined,
  'video_insights': Icons.bar_chart_outlined,
  'social_content': Icons.calendar_month_outlined,
  'social_reports': Icons.pie_chart_outline,
  'budget_planning': Icons.account_balance_wallet_outlined,
  'at_sales_dashboard': Icons.dashboard_outlined,
  'at_sale_leads': Icons.gps_fixed,
  'at_customer_database': Icons.storage_outlined,
};

/// The common pages of the signed-in person. Read once after sign-in; asked
/// again every minute only while the feature is switched on, so a tick that is
/// added or taken away in Corporate Travels shows here by itself.
final commonModulesProvider =
    NotifierProvider<CommonModulesController, CommonModulesMenu>(
      CommonModulesController.new,
    );

class CommonModulesController extends Notifier<CommonModulesMenu> {
  static const _askAgainEvery = Duration(seconds: 60);

  Timer? _timer;
  int _turn = 0;

  @override
  CommonModulesMenu build() {
    final isStaff = ref.watch(
      accessProvider.select(
        (access) =>
            access.level == AccessLevel.granted &&
            access.user?.userType == UserType.staff,
      ),
    );
    // Another person must never see the first one's menu.
    ref.watch(accessProvider.select((access) => access.user?.id));
    _turn++;
    ref.onDispose(() => _timer?.cancel());
    if (!isStaff) return CommonModulesMenu.unknown;
    unawaited(Future<void>.microtask(reload));
    return CommonModulesMenu.unknown;
  }

  Future<void> reload() async {
    final turn = ++_turn;
    _timer?.cancel();
    CommonModulesMenu? next;
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      next = CommonModulesMenu.fromJson(
        (await client.get('portal/common-modules')).data,
      );
    } on Object {
      // The Abra server did not answer: keep the menu as it is.
    }
    if (!ref.mounted || turn != _turn) return;
    if (next != null) {
      state = next;
    } else if (!state.loaded) {
      state = const CommonModulesMenu();
    }
    if (state.enabled) _timer = Timer(_askAgainEvery, reload);
  }

  /// A one-minute, single-use code for the frame, or null.
  Future<String?> newCode() async {
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final data = (await client.post('portal/common-modules/code')).data;
      final code = data is Map ? data['code'] : null;
      return code is String ? code : null;
    } on Object {
      return null;
    }
  }
}

/// Tells the frame that something of this app (a dialog, a menu, the drawer) is
/// over it, so clicks there do not go to the page underneath.
class CommonFrameCover extends InheritedWidget {
  const CommonFrameCover({
    required this.covered,
    required super.child,
    super.key,
  });

  final bool covered;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CommonFrameCover>()?.covered ??
      false;

  @override
  bool updateShouldNotify(CommonFrameCover oldWidget) =>
      covered != oldWidget.covered;
}
