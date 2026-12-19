import 'package:flutter/material.dart';
import 'package:shared_ui/shared_ui.dart';

/// The look of a field in a list page's filter bar (the approved list page
/// design): 44 px tall, a slate outline with 10 px corners, the label sitting
/// on the outline.
InputDecoration portalFilterDecoration({
  String? label,
  String? hint,
  Widget? prefixIcon,
  Widget? suffixIcon,
}) {
  const radius = BorderRadius.all(Radius.circular(10));
  const outline = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: Color(0xFF94A3B8)),
  );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    isDense: true,
    floatingLabelBehavior: label == null ? null : FloatingLabelBehavior.always,
    constraints: const BoxConstraints(minHeight: 44),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: outline,
    enabledBorder: outline,
    focusedBorder: const OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: Color(0xFF1976D2), width: 1.5),
    ),
  );
}

/// One field in the filter bar. [width] is its width on a wide screen; on a
/// phone every field takes the full width.
class PortalFilter {
  const PortalFilter({required this.child, this.width = 170});

  final Widget child;
  final double width;
}

/// What an active-filter chip under the bar says: "Status: Draft".
class PortalFilterChipData {
  const PortalFilterChipData(this.label, this.value);

  final String label;
  final String value;
}

/// The bar at the top of a list page: the search field, the page's own
/// filters, ✕ Clear, then the page's buttons (Export, Import, ＋ New …) at the
/// end of the same bar, and chips for the filters in use underneath.
///
/// On a phone the filters stack and the buttons go full width.
///
/// The bar only lays things out: every field and button is the page's own,
/// with the page's own callbacks.
class PortalFilterBar extends StatelessWidget {
  const PortalFilterBar({
    this.search,
    this.searchWidth = 280,
    this.filters = const <PortalFilter>[],
    this.onClear,
    this.actions = const <Widget>[],
    this.chips = const <PortalFilterChipData>[],
    this.trailing,
    this.bottom,
    super.key,
  });

  /// Usually a [TextField] decorated with [portalSearchDecoration].
  final Widget? search;
  final double searchWidth;
  final List<PortalFilter> filters;

  /// Shown as "✕ Clear" while any filter is in use; null hides it.
  final VoidCallback? onClear;

  /// The page's buttons, in order. The last is usually ＋ New … / Add.
  final List<Widget> actions;
  final List<PortalFilterChipData> chips;

  /// Something that sits right after the filters, before ✕ Clear, such as the
  /// page's Table/List switch.
  final Widget? trailing;

  /// Optional second row inside the filter bar card (for example status tabs).
  final Widget? bottom;

  /// Under this width the bar is laid out for a phone.
  static const double phoneBelow = 600;

  /// From this width the buttons sit on the right of the bar.
  static const double rowFrom = 1000;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final clear = onClear == null
        ? null
        : TextButton.icon(
            key: const Key('portal-filter-clear'),
            onPressed: onClear,
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Clear'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF1976D2),
              minimumSize: const Size(0, 44),
              textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          );
    final bar = LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width < phoneBelow) {
          return _phone(width, clear);
        }
        final fields = <Widget>[
          if (search != null) SizedBox(width: searchWidth, child: search),
          for (final f in filters) SizedBox(width: f.width, child: f.child),
          ?trailing,
          ?clear,
        ];
        final buttons = _gapped(actions, 10);
        if (width >= rowFrom) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: fields,
                ),
              ),
              if (buttons.isNotEmpty) ...<Widget>[
                const SizedBox(width: 10),
                ...buttons,
              ],
            ],
          );
        }
        return Wrap(
          spacing: 10,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            ...fields,
            if (buttons.isNotEmpty)
              Row(mainAxisSize: MainAxisSize.min, children: buttons),
          ],
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF16222F) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? const Color(0xFF223447) : const Color(0xFFE2E8F0),
            ),
          ),
          child: bottom == null
              ? bar
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    bar,
                    const SizedBox(height: 10),
                    bottom!,
                  ],
                ),
        ),
        if (chips.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 10, 2, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final c in chips)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE3EDFB),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${c.label}: ${c.value}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF0B4FA8),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// Phone: everything stacks full width; buttons share a row when two fit
  /// (at least 140 px each).
  Widget _phone(double width, Widget? clear) {
    const gap = 10.0;
    final perRow = actions.isEmpty
        ? 1
        : ((width + gap) ~/ (140 + gap)).clamp(1, actions.length);
    final buttonWidth = (width - gap * (perRow - 1)) / perRow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ..._gapped(<Widget>[
          ?search,
          for (final f in filters) f.child,
          if (trailing != null)
            Align(alignment: Alignment.centerLeft, child: trailing),
          if (clear != null)
            Align(alignment: Alignment.centerLeft, child: clear),
          if (actions.isNotEmpty)
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: <Widget>[
                for (final a in actions)
                  SizedBox(width: buttonWidth, child: a),
              ],
            ),
        ], gap, vertical: true),
      ],
    );
  }

  static List<Widget> _gapped(
    List<Widget> children,
    double gap, {
    bool vertical = false,
  }) => <Widget>[
    for (var i = 0; i < children.length; i++) ...<Widget>[
      if (i > 0) vertical ? SizedBox(height: gap) : SizedBox(width: gap),
      children[i],
    ],
  ];
}

/// The search field's look: a search icon, the hint, and an ✕ to empty it
/// when [onClear] is given.
InputDecoration portalSearchDecoration({
  required String hint,
  VoidCallback? onClear,
}) => portalFilterDecoration(
  hint: hint,
  prefixIcon: const Icon(Icons.search, size: 20, color: Color(0xFF64748B)),
  suffixIcon: onClear == null
      ? null
      : IconButton(
          icon: const Icon(Icons.clear, size: 16),
          tooltip: 'Clear search',
          onPressed: onClear,
        ),
);

/// A From or To date field that opens the calendar. Shows "Any" when empty.
/// It is not a text field, so it never takes typing.
class PortalDateField extends StatelessWidget {
  const PortalDateField({
    required this.label,
    required this.value,
    required this.onTap,
    super.key,
  });

  final String label;
  final DateTime? value;
  final VoidCallback onTap;

  static String show(DateTime d) {
    const months = <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(10),
    onTap: onTap,
    child: InputDecorator(
      decoration: portalFilterDecoration(
        label: label,
        suffixIcon: const Icon(Icons.calendar_month_outlined, size: 18),
      ),
      child: Text(
        value == null ? 'Any' : show(value!),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: value == null ? const Color(0xFF64748B) : null,
        ),
      ),
    ),
  );
}

/// From and To fields that both open one calendar range picker, and call
/// [onChanged] with the picked range (both ends as whole days).
List<PortalFilter> portalDateRangeFilters({
  required BuildContext context,
  required DateTime? from,
  required DateTime? to,
  required ValueChanged<DateTimeRange> onChanged,
  DateTime? firstDate,
  DateTime? lastDate,
  String fromLabel = 'From',
  String toLabel = 'To',
}) {
  Future<void> pick() async {
    final now = DateTime.now();
    final first = firstDate ?? DateTime(now.year - 5);
    final last = lastDate ?? DateTime(now.year + 2, 12, 31);
    DateTime clampDay(DateTime d) =>
        d.isBefore(first) ? first : (d.isAfter(last) ? last : d);
    final picked = await showAbraDateRangePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDateRange: from == null && to == null
          ? null
          : DateTimeRange(
              start: clampDay(from ?? to!),
              end: clampDay(to ?? from!),
            ),
    );
    if (picked != null) onChanged(picked);
  }

  return <PortalFilter>[
    PortalFilter(
      width: 150,
      child: PortalDateField(
        key: const Key('portal-filter-from'),
        label: fromLabel,
        value: from,
        onTap: pick,
      ),
    ),
    PortalFilter(
      width: 150,
      child: PortalDateField(
        key: const Key('portal-filter-to'),
        label: toLabel,
        value: to,
        onTap: pick,
      ),
    ),
  ];
}

/// Page padding and spacing shared by list pages.
abstract final class PortalListLayout {
  /// Space between the filter bar, the cards and the table.
  static const double gap = 16;

  /// The page's padding: 20/24 px on a wide screen, 14/12 px on a phone.
  static EdgeInsets padding(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 760
      ? const EdgeInsets.fromLTRB(12, 14, 12, 32)
      : const EdgeInsets.fromLTRB(24, 20, 24, 40);
}
