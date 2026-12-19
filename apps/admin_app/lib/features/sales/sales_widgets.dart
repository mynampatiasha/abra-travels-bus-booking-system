import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import 'sales_api.dart';

/// Title, breadcrumb and one line of help, as on the other admin pages.
class SalesHeader extends StatelessWidget {
  const SalesHeader({
    required this.section,
    required this.title,
    required this.help,
    this.actions = const <Widget>[],
    super.key,
  });

  final String section;
  final String title;
  final String help;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF8BA2B9)
        : const Color(0xFF64748B);
    final helpText = Text(help, style: TextStyle(fontSize: 14, color: muted));
    // A narrow (half screen) window puts the buttons under the help line instead of beside it
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 760 && actions.isNotEmpty
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                helpText,
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: helpText),
                ...actions,
              ],
            ),
    );
  }
}

/// The list page filter bar of the sales pages: search, the page's own
/// [filters], Status, ✕ Clear, then [actions] (Export Excel…) at the end of
/// the same bar, with [chips] for the active filters under it.
///
/// The search is sent when the person stops typing or presses Enter.
class SalesFilterBar extends StatefulWidget {
  const SalesFilterBar({
    required this.controller,
    required this.statuses,
    required this.status,
    required this.onSearch,
    required this.onStatus,
    required this.onClear,
    this.searchHint = 'Search PNR, name, phone',
    this.filters = const <Widget>[],
    this.actions = const <Widget>[],
    this.chips = const <AbraFilterChipData>[],
    super.key,
  });

  final TextEditingController controller;
  final List<String> statuses;
  final String status;
  final ValueChanged<String> onSearch;
  final ValueChanged<String> onStatus;
  final VoidCallback onClear;
  final String searchHint;

  /// The page's own filters, between the search and Status.
  final List<Widget> filters;
  final List<Widget> actions;
  final List<AbraFilterChipData> chips;

  @override
  State<SalesFilterBar> createState() => _SalesFilterBarState();
}

class _SalesFilterBarState extends State<SalesFilterBar> {
  Timer? _pause;

  @override
  void dispose() {
    _pause?.cancel();
    super.dispose();
  }

  void _send(String text) {
    _pause?.cancel();
    widget.onSearch(text);
  }

  @override
  Widget build(BuildContext context) => AbraFilterBar(
    filters: <Widget>[
      AbraFilterSearch(
        controller: widget.controller,
        hint: widget.searchHint,
        onSubmitted: _send,
        onChanged: (text) {
          _pause?.cancel();
          _pause = Timer(const Duration(milliseconds: 400), () {
            if (mounted) widget.onSearch(text);
          });
        },
      ),
      ...widget.filters,
      if (widget.statuses.isNotEmpty)
        AbraFilterDropdown<String>(
          label: 'Status',
          value: widget.status,
          width: 190,
          items: <String?, String>{
            '': 'All statuses',
            for (final s in widget.statuses) s: readable(s),
          },
          onChanged: (value) => widget.onStatus(value ?? ''),
        ),
    ],
    onClear: () {
      _pause?.cancel();
      widget.onClear();
    },
    actions: widget.actions,
    chips: AbraFilterChips(chips: widget.chips),
  );
}

/// A From or To day for a sales filter, kept as `yyyy-mm-dd` (the form the
/// API reads); '' when not set.
class SalesDateFilter extends StatelessWidget {
  const SalesDateFilter({
    required this.label,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => AbraFilterDate(
    label: label,
    value: DateTime.tryParse(value),
    onChanged: (day) =>
        onChanged(day == null ? '' : day.toIso8601String().substring(0, 10)),
  );
}

/// `08 Dec 2026` for a `yyyy-mm-dd` filter value, for a chip.
String salesDay(String value) => switch (DateTime.tryParse(value)) {
  final DateTime day => AbraListPageStyle.date(day),
  null => value,
};

/// "1-20 of 134" with Previous and Next.
class SalesPager extends StatelessWidget {
  const SalesPager({
    required this.firstIndex,
    required this.lastIndex,
    required this.total,
    required this.hasPrevious,
    required this.hasNext,
    required this.onPrevious,
    required this.onNext,
    super.key,
  });

  final int firstIndex;
  final int lastIndex;
  final int total;
  final bool hasPrevious;
  final bool hasNext;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: <Widget>[
      Text('$firstIndex-$lastIndex of $total'),
      IconButton(
        onPressed: hasPrevious ? onPrevious : null,
        icon: const Icon(Icons.chevron_left),
        tooltip: 'Previous',
      ),
      IconButton(
        onPressed: hasNext ? onNext : null,
        icon: const Icon(Icons.chevron_right),
        tooltip: 'Next',
      ),
    ],
  );
}

/// A coloured word for a status.
class StatusWord extends StatelessWidget {
  const StatusWord(this.code, {super.key});

  final String code;

  Color get _color => switch (code) {
    'CONFIRMED' || 'SUCCESS' || 'COMPLETED' => AbraColors.teal,
    'PAYMENT_PENDING' || 'CREATED' || 'REFUND_PENDING' => AbraColors.orange,
    'FAILED' || 'EXPIRED' || 'CANCELLED' => AbraColors.danger,
    _ => AbraColors.textSecondary,
  };

  @override
  Widget build(BuildContext context) => Text(
    readable(code),
    style: TextStyle(color: _color, fontWeight: FontWeight.w700),
  );
}

/// The full-width, square table of a sales page around a [DataTable]:
/// gradient header, column lines, striped rows. A table wider than the page
/// scrolls sideways.
class SalesTableCard extends StatelessWidget {
  const SalesTableCard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final child = this.child;
    return AbraTableFrame(
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: box.maxWidth.isFinite ? box.maxWidth : 0,
            ),
            child: child is DataTable ? AbraGridTable(table: child) : child,
          ),
        ),
      ),
    );
  }
}
