import 'package:flutter/material.dart';
import 'package:shared_theme/shared_theme.dart';

import '../../shell/admin_shell.dart';

/// The pages of one common module (HRM, TMS, Sales & Marketing) in the side
/// menu, in groups that open and close. The groups come from
/// [AdminSection.headings], so a group without an allowed page does not exist.

/// The keys of the groups that hold a page, outermost first:
/// "common-hrm/Screening Hub", "common-hrm/Screening Hub/Exit Process".
List<String> commonGroupKeys(String moduleId, List<String> headings) =>
    <String>[
      for (var i = 1; i <= headings.length; i++)
        '$moduleId/${headings.take(i).join('/')}',
    ];

/// Padding of a row in a group inside a group.
const EdgeInsets commonDeepPadding = EdgeInsets.symmetric(
  horizontal: 7,
  vertical: 8,
);

class CommonMenuTree extends StatelessWidget {
  const CommonMenuTree({
    required this.moduleId,
    required this.sections,
    required this.activePath,
    required this.openGroups,
    required this.onToggle,
    required this.itemBuilder,
    required this.duration,
    super.key,
  });

  final String moduleId;
  final List<AdminSection> sections;
  final String activePath;

  /// The keys ([commonGroupKeys]) of the open groups.
  final Set<String> openGroups;
  final ValueChanged<String> onToggle;

  /// Builds a page; level 0 is directly under the module.
  final Widget Function(AdminSection section, int level) itemBuilder;
  final Duration duration;

  @override
  Widget build(BuildContext context) => _level(sections, 0);

  /// Pages and groups in the order of the pages. A group stands where its first
  /// page stands, and holds all its pages.
  Widget _level(List<AdminSection> pages, int level) {
    final done = <String>{};
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final page in pages)
          if (page.headings.length <= level)
            itemBuilder(page, level)
          else if (done.add(page.headings[level]))
            _group(
              page.headings.take(level + 1).toList(),
              <AdminSection>[
                for (final other in pages)
                  if (other.headings.length > level &&
                      other.headings[level] == page.headings[level])
                    other,
              ],
              level,
            ),
      ],
    );
  }

  Widget _group(List<String> headings, List<AdminSection> pages, int level) {
    final name = headings.join('/');
    final key = '$moduleId/$name';
    final open = openGroups.contains(key);
    final holdsActive = pages.any((page) => page.path == activePath);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Semantics(
            container: true,
            button: true,
            expanded: open,
            child: Material(
              color: !open && holdsActive
                  ? const Color(0x24FFFFFF)
                  : Colors.transparent,
              borderRadius: const BorderRadius.all(Radius.circular(10)),
              child: InkWell(
                key: Key('nav-group-$key'),
                borderRadius: const BorderRadius.all(Radius.circular(10)),
                hoverColor: const Color(0x14FFFFFF),
                splashColor: const Color(0x14FFFFFF),
                focusColor: const Color(0x3DFFFFFF),
                onTap: () => onToggle(key),
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: AbraSidebar.childMinHeight,
                  ),
                  padding: level > 0
                      ? commonDeepPadding
                      : AbraSidebar.childPadding.copyWith(right: 6),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        _groupIcons[name] ?? Icons.folder_outlined,
                        size: level > 0 ? 18 : 20,
                        color: _groupColors[name] ?? _otherColor,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          headings.last,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: !open && holdsActive
                                ? Colors.white
                                : AbraSidebar.childTextColor,
                            fontSize: AbraSidebar.childFontSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: duration,
                        child: const Icon(
                          Icons.expand_more,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: duration,
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: open
              ? Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(left: 12, bottom: 4),
                  padding: const EdgeInsets.only(left: 4),
                  decoration: const BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: AbraSidebar.guideLineColor,
                        width: AbraSidebar.guideLineWidth,
                      ),
                    ),
                  ),
                  child: _level(pages, level + 1),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

const Map<String, IconData> _groupIcons = <String, IconData>{
  'Screening Hub': Icons.folder_outlined,
  'Screening Hub/Exit Process': Icons.logout,
  'KPI': Icons.insights_outlined,
  'Digital Marketing': Icons.campaign_outlined,
  'Digital Marketing/AI Video Studio': Icons.smart_display_outlined,
  'Digital Marketing/Social Media': Icons.share_outlined,
  'Sales': Icons.work_outline,
  'Sales/AT Leads': Icons.groups_outlined,
};

/// A page or group that is not in the lists below, for example a new one.
const Color _otherColor = Color(0xFFE2E8F0);

/// The icon colour of a page. Fixed per page, so it stays the same whatever
/// else the person may open.
///
/// Picked by `tools/menu_colours.py` of the common modules project: at least
/// 4.5:1 on the open menu block, all different inside a module, and clearly
/// different for rows that can stand next to each other.
Color commonPageColor(String pageId) => _pageColors[pageId] ?? _otherColor;

const Map<String, Color> _groupColors = <String, Color>{
  'Screening Hub': Color(0xFFEFBC4B),
  'Screening Hub/Exit Process': Color(0xFFF58393),
  'KPI': Color(0xFF27C97C),
  'Digital Marketing': Color(0xFF5ED9E5),
  'Digital Marketing/AI Video Studio': Color(0xFFFADD68),
  'Digital Marketing/Social Media': Color(0xFFF9CDFC),
  'Sales': Color(0xFFFCB452),
  'Sales/AT Leads': Color(0xFF4EE494),
};

const Map<String, Color> _pageColors = <String, Color>{
  'hrm_workforce_journey': Color(0xFF3EBFCB),
  'hrm_hiring_process': Color(0xFFB3F578),
  'hrm_screening_kpq': Color(0xFFCCB9F1),
  'hrm_onboarding': Color(0xFF81C042),
  'hrm_training_oje': Color(0xFFFFAE85),
  'hrm_employee_checklist': Color(0xFF98A5F0),
  'hrm_employee_evaluation': Color(0xFF78E079),
  'hrm_exit_initiation': Color(0xFF26DAFE),
  'hrm_exit_handover': Color(0xFFE9E64A),
  'hrm_exit_interview': Color(0xFFF0AFC2),
  'hrm_exit_settlement': Color(0xFF6DFFAE),
  'hrm_employees': Color(0xFF47B5FA),
  'hrm_departments': Color(0xFFF9CDFC),
  'hrm_attendance': Color(0xFFB7D341),
  'hrm_leave_requests': Color(0xFFB995F6),
  'hrm_payroll': Color(0xFFF7DAA1),
  'hrm_kpq': Color(0xFF9DEEF6),
  'hrm_kpi_evaluation': Color(0xFFB4B136),
  'hrm_notice_board': Color(0xFFFDA0E7),
  'expense_tracker': Color(0xFF51E1B3),
  'essential_purchases': Color(0xFFF68C11),
  'hrm_team_chat': Color(0xFF48FBF6),
  'raise_ticket': Color(0xFF27C97C),
  'my_tickets': Color(0xFF47B5FA),
  'all_tickets': Color(0xFFFADD68),
  'closed_tickets': Color(0xFF48FBF6),
  'wa_lead_qualifier': Color(0xFFC5AA2B),
  'customer_analytics': Color(0xFF93FB93),
  'meta_ads_analytics': Color(0xFFF3B2A0),
  'google_ads_analytics': Color(0xFF5EC660),
  'search_console': Color(0xFFA79BFE),
  'video_content_studio': Color(0xFF1BBBF0),
  'video_insights': Color(0xFFB7D341),
  'social_content': Color(0xFF59FCE1),
  'social_reports': Color(0xFFFE843D),
  'budget_planning': Color(0xFF4BC1AD),
  'at_sales_dashboard': Color(0xFFAAC4F9),
  'at_sale_leads': Color(0xFFF58393),
  'at_customer_database': Color(0xFF9DEEF6),
};
