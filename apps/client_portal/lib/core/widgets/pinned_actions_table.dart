import 'package:flutter/material.dart';

import 'portal_table_style.dart';

/// A table whose last column (the row actions) stays on screen while the other
/// columns scroll sideways. Only on a very narrow box does everything scroll
/// together, because a fixed column would leave no room for the rest. Either
/// way a scroll bar and a fade at the right edge show that more columns are
/// there to scroll to.
///
/// It is drawn with the portal table look (see [PortalTableStyle]).
///
/// Rows must keep a fixed height (no `dataRowMaxHeight: double.infinity`), so
/// both halves line up.
class PinnedActionsTable extends StatefulWidget {
  const PinnedActionsTable({required this.table, super.key});

  final DataTable table;

  /// Phones (< 600 px) scroll the whole table together so a wide Actions
  /// column never cuts off text on the left; tablets and desktops keep Actions
  /// pinned on the right.
  static const double pinFrom = 600;

  @override
  State<PinnedActionsTable> createState() => _PinnedActionsTableState();
}

class _PinnedActionsTableState extends State<PinnedActionsTable> {
  final _scroll = ScrollController();
  final _moreOnRight = ValueNotifier<bool>(false);
  final _hover = PortalTableHover();

  @override
  void dispose() {
    _hover.dispose();
    _moreOnRight.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final table = widget.table;
    final headingHeight = PortalTableStyle.headingHeight(context, table);
    return LayoutBuilder(
      builder: (context, constraints) => PortalTableDecor(
        headingHeight: headingHeight,
        hover: _hover,
        child: ValueListenableBuilder<int?>(
          valueListenable: _hover.row,
          builder: (context, hovered, _) {
            if (constraints.maxWidth < PinnedActionsTable.pinFrom) {
              return _scrollHint(
                headingHeight,
                Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    child: portalStyledDataTable(
                      context,
                      table,
                      hover: _hover,
                      hoveredRow: hovered,
                    ),
                  ),
                ),
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, left) => _scrollHint(
                      headingHeight,
                      Scrollbar(
                        controller: _scroll,
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          controller: _scroll,
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: left.maxWidth),
                            child: portalStyledDataTable(
                              context,
                              table,
                              hover: _hover,
                              hoveredRow: hovered,
                              columns: table.columns.sublist(
                                0,
                                table.columns.length - 1,
                              ),
                              rows: <DataRow>[
                                for (final row in table.rows)
                                  DataRow(
                                    key: row.key,
                                    selected: row.selected,
                                    color: row.color,
                                    onSelectChanged: row.onSelectChanged,
                                    cells: row.cells.sublist(
                                      0,
                                      row.cells.length - 1,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // The pinned Actions column, with a column line on its left.
                portalStyledDataTable(
                  context,
                  table,
                  hover: _hover,
                  hoveredRow: hovered,
                  leftEdge: true,
                  columns: <DataColumn>[table.columns.last],
                  rows: <DataRow>[
                    for (final row in table.rows)
                      DataRow(color: row.color, cells: <DataCell>[row.cells.last]),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// A soft fade over the right edge of the rows while there are columns
  /// further right, so a cut-off column reads as "scroll for more".
  Widget _scrollHint(double headingHeight, Widget child) => Stack(
    children: <Widget>[
      // Size changes (first layout, a wider window) and scrolling both say
      // whether columns are hidden on the right.
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (notification) {
          if (notification.metrics.axis == Axis.horizontal) {
            _moreOnRight.value = notification.metrics.extentAfter > 1;
          }
          return false;
        },
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (notification) {
            if (notification.metrics.axis == Axis.horizontal) {
              _moreOnRight.value = notification.metrics.extentAfter > 1;
            }
            return false;
          },
          child: child,
        ),
      ),
      Positioned(
        top: headingHeight,
        bottom: 0,
        right: 0,
        width: 28,
        child: IgnorePointer(
          child: ValueListenableBuilder<bool>(
            valueListenable: _moreOnRight,
            builder: (context, more, _) {
              if (!more) return const SizedBox.shrink();
              final surface = Theme.of(context).colorScheme.surface;
              return DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: <Color>[surface.withValues(alpha: 0), surface],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ],
  );
}
