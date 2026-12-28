import 'package:flutter/material.dart';

/// The look of every list table (the approved list page design): square corners
/// and a thin frame, a dark-blue gradient header with white bold text, light
/// column lines, alternate row shading and a row highlight under the mouse.
///
/// Only looks live here. What a row shows, and what tapping it does, stays
/// with the page.
abstract final class PortalTableStyle {
  static const Color headerStart = Color(0xFF0A2A66);
  static const Color headerEnd = Color(0xFF1D63D8);
  static const Color frameLine = Color(0xFFCBD5E1);
  static const Color columnLine = Color(0xFFE8EDF3);
  static const Color headerColumnLine = Color(0x2EFFFFFF); // white at 18 %
  static const Color rowLine = Color(0xFFEEF2F7);
  static const Color stripe = Color(0xFFF8FAFC);
  static const Color hover = Color(0xFFEFF5FF);

  static const Color _darkFrame = Color(0xFF223447);
  static const Color _darkColumnLine = Color(0xFF1E2D3D);
  static const Color _darkStripe = Color(0xFF131F2B);
  static const Color _darkHover = Color(0xFF1B3352);

  static bool _dark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  /// The box a table sits in: square corners, a thin #CBD5E1 line.
  static BoxDecoration frame(BuildContext context) => BoxDecoration(
        color: _dark(context) ? const Color(0xFF16222F) : Colors.white,
        border: Border.all(color: _dark(context) ? _darkFrame : frameLine),
      );

  static const LinearGradient headerGradient = LinearGradient(
    colors: <Color>[headerStart, headerEnd],
  );

  /// White bold header text, keeping the page's own size if it set one.
  static TextStyle headingText(TextStyle? pageStyle) =>
      (pageStyle ?? const TextStyle(fontSize: 13)).copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w700,
      );

  static Color stripeColor(BuildContext context) =>
      _dark(context) ? _darkStripe : stripe;

  static Color hoverColor(BuildContext context) =>
      _dark(context) ? _darkHover : hover;

  static Color bodyColumnLine(BuildContext context) =>
      _dark(context) ? _darkColumnLine : columnLine;

  static Color bodyRowLine(BuildContext context) =>
      _dark(context) ? _darkColumnLine : rowLine;

  /// The header height a [DataTable] lays out with.
  static double headingHeight(BuildContext context, DataTable table) =>
      table.headingRowHeight ??
      DataTableTheme.of(context).headingRowHeight ??
      Theme.of(context).dataTableTheme.headingRowHeight ??
      56.0;
}

/// Which row is under the mouse, worked out from where the table last drew
/// its row lines, so it is right whatever height the rows have.
class PortalTableHover {
  final ValueNotifier<int?> row = ValueNotifier<int?>(null);
  List<double> _rowTops = const <double>[];
  double _bottom = 0;

  void _update(Rect rect, Iterable<double> rows) {
    _rowTops = rows.toList(growable: false);
    _bottom = rect.height;
  }

  /// The data row (0 = first under the header) at [y], or null.
  int? rowAt(double y) {
    if (_rowTops.isEmpty || y < _rowTops.first || y > _bottom) return null;
    for (var i = 0; i < _rowTops.length; i++) {
      final end = i + 1 < _rowTops.length ? _rowTops[i + 1] : _bottom;
      if (y >= _rowTops[i] && y < end) return i;
    }
    return null;
  }

  void dispose() => row.dispose();
}

/// Column lines: white at 18 % over the header, light grey in the body.
class _PortalTableBorder extends TableBorder {
  const _PortalTableBorder({
    required this.headerLine,
    required this.bodyLine,
    required this.hover,
    this.leftEdge = false,
  });

  final Color headerLine;
  final Color bodyLine;
  final PortalTableHover hover;
  final bool leftEdge;

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    required Iterable<double> rows,
    required Iterable<double> columns,
  }) {
    hover._update(rect, rows);
    final headerBottom = rows.isEmpty ? rect.bottom : rect.top + rows.first;
    final head = Paint()
      ..color = headerLine
      ..strokeWidth = 1;
    final body = Paint()
      ..color = bodyLine
      ..strokeWidth = 1;
    void line(double x) {
      canvas.drawLine(Offset(x, rect.top), Offset(x, headerBottom), head);
      if (headerBottom < rect.bottom) {
        canvas.drawLine(Offset(x, headerBottom), Offset(x, rect.bottom), body);
      }
    }

    if (leftEdge) line(rect.left + 0.5);
    for (final x in columns) {
      line(rect.left + x);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is _PortalTableBorder &&
      other.headerLine == headerLine &&
      other.bodyLine == bodyLine &&
      other.hover == hover &&
      other.leftEdge == leftEdge;

  @override
  int get hashCode => Object.hash(headerLine, bodyLine, hover, leftEdge);
}

/// [source] with the approved table look: same columns, rows, sizes and
/// callbacks, with the header made transparent (the gradient is drawn behind it
/// by [PortalTableDecor]), white header text, column lines, striped rows and
/// the hovered row lit.
///
/// [columns] and [rows] replace the source's when a table is drawn in parts
/// (see [PinnedActionsTable]). [leftEdge] draws a column line at the left edge
/// too, for the pinned part.
DataTable portalStyledDataTable(
  BuildContext context,
  DataTable source, {
  required PortalTableHover hover,
  required int? hoveredRow,
  List<DataColumn>? columns,
  List<DataRow>? rows,
  bool leftEdge = false,
  bool? showCheckboxColumn,
  bool keepSelectAll = false,
}) {
  final stripe = PortalTableStyle.stripeColor(context);
  final hoverColor = PortalTableStyle.hoverColor(context);
  final sourceRows = rows ?? source.rows;
  final shownColumns = columns ?? source.columns;
  // A part keeps the sort arrow only if the sorted column is in it.
  final sortIndex = source.sortColumnIndex;
  final keepsSort =
      sortIndex != null &&
      sortIndex < shownColumns.length &&
      identical(shownColumns[sortIndex], source.columns[sortIndex]);
  return DataTable(
    columns: shownColumns,
    rows: <DataRow>[
      for (var i = 0; i < sourceRows.length; i++)
        _styledRow(
          sourceRows[i],
          pageColor: source.dataRowColor,
          base: i == hoveredRow ? hoverColor : (i.isOdd ? stripe : null),
        ),
    ],
    sortColumnIndex: keepsSort ? sortIndex : null,
    sortAscending: source.sortAscending,
    onSelectAll: (columns == null || keepSelectAll) ? source.onSelectAll : null,
    decoration: source.decoration,
    showCheckboxColumn: showCheckboxColumn ?? source.showCheckboxColumn,
    headingRowColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
    headingRowHeight: source.headingRowHeight,
    headingTextStyle: PortalTableStyle.headingText(source.headingTextStyle),
    dataRowColor: source.dataRowColor,
    dataRowMinHeight: source.dataRowMinHeight,
    dataRowMaxHeight: source.dataRowMaxHeight,
    dataTextStyle: source.dataTextStyle,
    horizontalMargin: source.horizontalMargin,
    columnSpacing: source.columnSpacing,
    dividerThickness: source.dividerThickness ?? 1,
    showBottomBorder: source.showBottomBorder,
    checkboxHorizontalMargin: source.checkboxHorizontalMargin,
    clipBehavior: source.clipBehavior,
    border: _PortalTableBorder(
      headerLine: PortalTableStyle.headerColumnLine,
      bodyLine: PortalTableStyle.bodyColumnLine(context),
      hover: hover,
      leftEdge: leftEdge,
    ),
  );
}

DataRow _styledRow(
  DataRow row, {
  required WidgetStateProperty<Color?>? pageColor,
  required Color? base,
}) {
  final own = row.color ?? pageColor;
  return DataRow(
    key: row.key,
    selected: row.selected,
    onSelectChanged: row.onSelectChanged,
    onLongPress: row.onLongPress,
    onHover: row.onHover,
    mouseCursor: row.mouseCursor,
    cells: row.cells,
    color: WidgetStateProperty.resolveWith<Color?>((states) {
      final page = own?.resolve(states);
      if (page != null) return page;
      // Hover / press / focus ask for the ink overlay: keep the default.
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.pressed) ||
          states.contains(WidgetState.focused) ||
          states.contains(WidgetState.selected)) {
        return null;
      }
      return base;
    }),
  );
}

/// Draws the header gradient behind [child] (a table, or a row of table
/// parts), tracks which row the mouse is over, and sets the row lines'
/// colour.
class PortalTableDecor extends StatelessWidget {
  const PortalTableDecor({
    required this.headingHeight,
    required this.hover,
    required this.child,
    super.key,
  });

  final double headingHeight;
  final PortalTableHover hover;
  final Widget child;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onHover: (event) => hover.row.value = hover.rowAt(event.localPosition.dy),
        onExit: (_) => hover.row.value = null,
        child: DividerTheme(
          data: DividerTheme.of(
            context,
          ).copyWith(color: PortalTableStyle.bodyRowLine(context)),
          child: Stack(
            children: <Widget>[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: headingHeight,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: PortalTableStyle.headerGradient,
                  ),
                ),
              ),
              child,
            ],
          ),
        ),
      );
}

/// A [DataTable] drawn with the approved table look, at its own size.
class PortalTable extends StatefulWidget {
  const PortalTable({required this.table, super.key});

  final DataTable table;

  @override
  State<PortalTable> createState() => _PortalTableState();
}

class _PortalTableState extends State<PortalTable> {
  final _hover = PortalTableHover();

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PortalTableDecor(
        headingHeight: PortalTableStyle.headingHeight(context, widget.table),
        hover: _hover,
        child: ValueListenableBuilder<int?>(
          valueListenable: _hover.row,
          builder: (context, hovered, _) => portalStyledDataTable(
            context,
            widget.table,
            hover: _hover,
            hoveredRow: hovered,
          ),
        ),
      );
}

/// A table whose last column (the row actions) stays on screen while the other
/// columns scroll sideways. Only on a narrow screen (< 600 px) does everything
/// scroll together, because a fixed column would leave no room for the rest.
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
                              keepSelectAll: true,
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
                  showCheckboxColumn: false,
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

  Widget _scrollHint(double headingHeight, Widget child) => Stack(
        children: <Widget>[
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
