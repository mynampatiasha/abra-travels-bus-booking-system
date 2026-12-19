import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// The look of every management list table (the approved list page design):
/// square corners with a thin slate border, a navy-to-blue gradient header
/// with white bold text, light column lines, striped rows and a soft blue
/// hover.
///
/// Wrap a [DataTable] in [AbraGridTable] to give it this look; the table's
/// columns, rows, callbacks and sizes are kept as they are. [AbraTableFrame]
/// is the square, bordered box around a table.
abstract final class AbraTableStyle {
  /// The border around the table.
  static const Color border = Color(0xFFCBD5E1);

  /// The header gradient, left to right.
  static const Color headerStart = Color(0xFF0A2A66);
  static const Color headerEnd = Color(0xFF1D63D8);
  static const LinearGradient headerGradient = LinearGradient(
    colors: <Color>[headerStart, headerEnd],
  );

  /// The header text: white and bold.
  static const Color headerText = Color(0xFFFFFFFF);
  static const TextStyle headerTextStyle = TextStyle(
    color: headerText,
    fontWeight: FontWeight.w700,
    fontSize: 14,
    letterSpacing: 0.14,
  );

  /// The lines between columns: in the body, and white at 18% in the header.
  static const Color bodyColumnLine = Color(0xFFE8EDF3);
  static const Color headerColumnLine = Color(0x2EFFFFFF);

  /// The line between rows.
  static const Color rowLine = Color(0xFFEEF2F7);

  /// Every second row, and the row under the pointer.
  static const Color stripe = Color(0xFFF8FAFC);
  static const Color hover = Color(0xFFEFF5FF);
}

/// The square box around a table: white, with a thin [AbraTableStyle.border]
/// and no rounded corners.
class AbraTableFrame extends StatelessWidget {
  const AbraTableFrame({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border.fromBorderSide(BorderSide(color: AbraTableStyle.border)),
    ),
    child: Padding(padding: const EdgeInsets.all(1), child: child),
  );
}

/// [table] in the list page look: gradient header with white bold text,
/// column lines, striped rows and hover. Nothing else about the table
/// changes: its columns, rows, sort, selection, callbacks and sizes are the
/// table's own.
class AbraGridTable extends StatelessWidget {
  const AbraGridTable({required this.table, super.key});

  final DataTable table;

  @override
  Widget build(BuildContext context) {
    final t = table;
    final headingStyle = AbraTableStyle.headerTextStyle.merge(
      t.headingTextStyle?.copyWith(
        color: AbraTableStyle.headerText,
        fontWeight: FontWeight.w700,
      ),
    );
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: AbraTableStyle.rowLine),
      child: AbraTableLines(
        child: DataTable(
          key: t.key,
          columns: <DataColumn>[
            for (final column in t.columns)
              DataColumn(
                label: IconTheme.merge(
                  data: const IconThemeData(color: AbraTableStyle.headerText),
                  child: column.label,
                ),
                columnWidth: column.columnWidth,
                tooltip: column.tooltip,
                numeric: column.numeric,
                onSort: column.onSort,
                mouseCursor: column.mouseCursor,
                headingRowAlignment: column.headingRowAlignment,
              ),
          ],
          sortColumnIndex: t.sortColumnIndex,
          sortAscending: t.sortAscending,
          onSelectAll: t.onSelectAll,
          decoration: t.decoration,
          dataRowColor: t.dataRowColor,
          dataRowMinHeight: t.dataRowMinHeight,
          dataRowMaxHeight: t.dataRowMaxHeight,
          dataTextStyle: t.dataTextStyle,
          headingRowColor: const WidgetStatePropertyAll<Color>(
            Colors.transparent,
          ),
          headingRowHeight: t.headingRowHeight,
          headingTextStyle: headingStyle,
          horizontalMargin: t.horizontalMargin,
          columnSpacing: t.columnSpacing,
          showCheckboxColumn: t.showCheckboxColumn,
          showBottomBorder: t.showBottomBorder,
          dividerThickness: t.dividerThickness,
          rows: t.rows,
          checkboxHorizontalMargin: t.checkboxHorizontalMargin,
          border: t.border,
          clipBehavior: t.clipBehavior,
        ),
      ),
    );
  }
}

/// Paints the list page table look around the first [Table] (or
/// [DataTable]) inside [child]: the gradient behind its first row, stripes
/// on every second body row, the hover colour on the row under the pointer,
/// and the column lines. The table itself should leave its header and rows
/// without a background colour of their own.
///
/// [hasHeader] false treats every row as a body row (a table without a
/// header row of its own).
class AbraTableLines extends StatefulWidget {
  const AbraTableLines({required this.child, this.hasHeader = true, super.key});

  final Widget child;
  final bool hasHeader;

  @override
  State<AbraTableLines> createState() => _AbraTableLinesState();
}

class _AbraTableLinesState extends State<AbraTableLines> {
  Offset? _pointer;

  @override
  Widget build(BuildContext context) => MouseRegion(
    opaque: false,
    hitTestBehavior: HitTestBehavior.translucent,
    onHover: (event) => setState(() => _pointer = event.localPosition),
    onExit: (_) => setState(() => _pointer = null),
    child: _TableLines(
      pointer: _pointer,
      hasHeader: widget.hasHeader,
      child: widget.child,
    ),
  );
}

class _TableLines extends SingleChildRenderObjectWidget {
  const _TableLines({
    required this.pointer,
    required this.hasHeader,
    required super.child,
  });

  final Offset? pointer;
  final bool hasHeader;

  @override
  _RenderTableLines createRenderObject(BuildContext context) =>
      _RenderTableLines(pointer: pointer, hasHeader: hasHeader);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTableLines renderObject,
  ) {
    renderObject
      ..pointer = pointer
      ..hasHeader = hasHeader;
  }
}

class _RenderTableLines extends RenderProxyBox {
  _RenderTableLines({Offset? pointer, required bool hasHeader})
    : _pointer = pointer,
      _hasHeader = hasHeader;

  Offset? _pointer;
  set pointer(Offset? value) {
    if (value == _pointer) return;
    final before = _rowAt(_pointer);
    _pointer = value;
    if (_rowAt(value) != before) markNeedsPaint();
  }

  bool _hasHeader;
  set hasHeader(bool value) {
    if (value == _hasHeader) return;
    _hasHeader = value;
    markNeedsPaint();
  }

  RenderTable? _findTable(RenderObject node) {
    if (node is RenderTable) return node;
    RenderTable? found;
    node.visitChildren((child) {
      found ??= _findTable(child);
    });
    return found;
  }

  RenderTable? get _table {
    final child = this.child;
    if (child == null) return null;
    return _findTable(child);
  }

  /// The rectangles of the table's rows, in this box's coordinates.
  List<Rect> _rows(RenderTable table) {
    final transform = table.getTransformTo(this);
    final origin = MatrixUtils.transformPoint(transform, Offset.zero);
    return <Rect>[
      for (var y = 0; y < table.rows; y++) table.getRowBox(y).shift(origin),
    ];
  }

  /// The left edge of each column after the first, in this box's coordinates.
  List<double> _columnEdges(RenderTable table) {
    if (table.rows == 0) return const <double>[];
    final transform = table.getTransformTo(this);
    final origin = MatrixUtils.transformPoint(transform, Offset.zero);
    final edges = <double>[];
    var first = true;
    for (final cell in table.row(0)) {
      final data = cell.parentData;
      if (first) {
        first = false;
        continue;
      }
      if (data is BoxParentData) edges.add(origin.dx + data.offset.dx);
    }
    return edges;
  }

  int? _rowAt(Offset? point) {
    if (point == null || !hasSize) return null;
    final table = _table;
    if (table == null || !table.hasSize) return null;
    final rows = _rows(table);
    for (var i = _hasHeader ? 1 : 0; i < rows.length; i++) {
      if (point.dy >= rows[i].top && point.dy < rows[i].bottom) return i;
    }
    return null;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final table = _table;
    if (table == null || !table.hasSize || table.rows == 0) {
      super.paint(context, offset);
      return;
    }
    final canvas = context.canvas;
    final rows = _rows(table);
    final hovered = _rowAt(_pointer);
    final left = rows.first.left;
    final right = rows.first.right;

    // Behind the table: the header gradient, the stripes, the hover row.
    if (_hasHeader) {
      final header = rows.first.shift(offset);
      canvas.drawRect(
        header,
        Paint()..shader = AbraTableStyle.headerGradient.createShader(header),
      );
    }
    final stripe = Paint()..color = AbraTableStyle.stripe;
    final hover = Paint()..color = AbraTableStyle.hover;
    final firstBody = _hasHeader ? 1 : 0;
    for (var i = firstBody; i < rows.length; i++) {
      final bodyIndex = i - firstBody;
      if (i == hovered) {
        canvas.drawRect(rows[i].shift(offset), hover);
      } else if (bodyIndex.isOdd) {
        canvas.drawRect(rows[i].shift(offset), stripe);
      }
    }

    super.paint(context, offset);

    // On top: the column lines, white at 18% in the header.
    // Re-read context.canvas because super.paint may have pushed a composited
    // layer and replaced the previous PictureRecorder / Canvas.
    final overlay = context.canvas;
    final edges = _columnEdges(table);
    if (edges.isEmpty) return;
    final top = rows.first.top;
    final bottom = rows.last.bottom;
    final headerBottom = _hasHeader ? rows.first.bottom : top;
    final body = Paint()
      ..color = AbraTableStyle.bodyColumnLine
      ..strokeWidth = 1;
    final head = Paint()
      ..color = AbraTableStyle.headerColumnLine
      ..strokeWidth = 1;
    for (final x in edges) {
      if (x <= left || x >= right) continue;
      final dx = offset.dx + x + 0.5;
      if (_hasHeader) {
        overlay.drawLine(
          Offset(dx, offset.dy + top),
          Offset(dx, offset.dy + headerBottom),
          head,
        );
      }
      overlay.drawLine(
        Offset(dx, offset.dy + headerBottom),
        Offset(dx, offset.dy + bottom),
        body,
      );
    }
  }
}
