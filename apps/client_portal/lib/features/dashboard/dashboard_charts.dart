import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'dashboard_colors.dart';
import 'dashboard_data.dart';

/// Formats one value of a chart for its legend, axis and tooltip.
typedef ValueText = String Function(num value);

String countText(num v) => '${v.round()}';
String moneyText(num paise) => inr(paise);
String percentText(num p) => pctText(p.toDouble());

const _tipBg = DashboardColors.text;
const _tipStyle = TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600);
const _axisStyle = TextStyle(fontSize: 10, color: DashboardColors.textMuted);

/// "No bookings in this period." in a soft box, in place of a chart.
class EmptyChart extends StatelessWidget {
  const EmptyChart(this.text, {super.key, this.height = 170});
  final String text;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('empty-chart'),
    height: height,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: DashboardColors.surfaceMuted,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: DashboardColors.textMuted, fontSize: 13),
    ),
  );
}

/// The legend of a pie or donut: swatch, label, value and share. Colour is never the only cue.
class ChartLegend extends StatelessWidget {
  const ChartLegend({required this.slices, required this.format, super.key});
  final List<Slice> slices;
  final ValueText format;

  @override
  Widget build(BuildContext context) {
    final total = slices.fold<num>(0, (s, x) => s + x.value);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in slices)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: LayoutBuilder(
              builder: (context, c) {
                final swatch = Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(color: s.color, borderRadius: BorderRadius.circular(3)),
                );
                final valueText = Text(
                  '${format(s.value)} · ${sharePct(s.value, total)}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: DashboardColors.textMuted,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                );
                // Stack value under the label only on very narrow legends so values are never cut off or overflow.
                if (c.maxWidth < 210) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(padding: const EdgeInsets.only(top: 3), child: swatch),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              s.label,
                              style: const TextStyle(fontSize: 13, color: DashboardColors.text),
                              overflow: TextOverflow.ellipsis,
                            ),
                            valueText,
                          ],
                        ),
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    swatch,
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.label,
                        style: const TextStyle(fontSize: 13, color: DashboardColors.text),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    valueText,
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Whole-number share for legends and tooltips ("60%"); "0%" when the total is 0.
String sharePct(num value, num total) => total <= 0 ? '0%' : '${(value / total * 100).round()}%';

/// Pie ([solid]) or donut with a legend; tap or hover a slice to read its exact value.
class DonutChart extends StatefulWidget {
  const DonutChart({
    required this.slices,
    required this.format,
    required this.emptyText,
    this.solid = false,
    super.key,
  });

  final List<Slice> slices;
  final ValueText format;
  final String emptyText;
  final bool solid;

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart> {
  int? _touched;

  @override
  Widget build(BuildContext context) {
    final total = widget.slices.fold<num>(0, (s, x) => s + x.value);
    if (total <= 0) return EmptyChart(widget.emptyText);
    final drawn = [for (final s in widget.slices) if (s.value > 0) s];
    final touched = _touched != null && _touched! < drawn.length ? drawn[_touched!] : null;
    const size = 150.0;
    final chart = SizedBox(
      width: size,
      height: size,
      child: PieChart(
        PieChartData(
          centerSpaceRadius: widget.solid ? 0 : 38,
          sectionsSpace: drawn.length > 1 ? 2 : 0,
          startDegreeOffset: -90,
          pieTouchData: PieTouchData(
            touchCallback: (event, response) {
              final i = response?.touchedSection?.touchedSectionIndex;
              final next = (i != null && i >= 0) ? i : (event is FlPointerExitEvent ? null : _touched);
              if (next != _touched) setState(() => _touched = next);
            },
          ),
          sections: [
            for (final (i, s) in drawn.indexed)
              PieChartSectionData(
                value: s.value.toDouble(),
                color: s.color,
                title: '',
                radius: (widget.solid ? 72.0 : 34.0) + (i == _touched ? 4 : 0),
              ),
          ],
        ),
        duration: Duration.zero,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 26,
          child: touched == null
              ? null
              : Align(
                  alignment: Alignment.centerLeft,
                  child: _Tip('${touched.label}: ${widget.format(touched.value)} (${sharePct(touched.value, total)})'),
                ),
        ),
        LayoutBuilder(
          builder: (context, c) {
            final legend = ChartLegend(slices: widget.slices, format: widget.format);
            if (c.maxWidth < 400) {
              return Column(children: [chart, const SizedBox(height: 10), legend]);
            }
            return Row(
              children: [chart, const SizedBox(width: 16), Expanded(child: legend)],
            );
          },
        ),
      ],
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(color: _tipBg, borderRadius: BorderRadius.circular(8)),
    child: Text(text, style: _tipStyle),
  );
}

/// Which x labels to draw so at most about [most] show.
bool _labelAt(int i, int n, int most) => n <= most || i % (n / most).ceil() == 0;

double _niceMax(num max) {
  if (max <= 0) return 1;
  final mag = math.pow(10, (math.log(max) / math.ln10).floor()).toDouble();
  for (final m in [1, 2, 2.5, 5, 10]) {
    if (m * mag >= max) return m * mag;
  }
  return 10 * mag;
}

/// One value per day as a line; hover or tap a point to read it.
class DayLineChart extends StatelessWidget {
  const DayLineChart({
    required this.points,
    required this.format,
    required this.emptyText,
    this.color = DashboardColors.blue,
    super.key,
  });

  final List<Point> points;
  final ValueText format;
  final String emptyText;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty || points.every((p) => p.value == 0)) return EmptyChart(emptyText);
    final maxY = _niceMax(points.map((p) => p.value).reduce(math.max));
    return SizedBox(
      height: 190,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: math.max(1, points.length - 1).toDouble(),
          minY: 0,
          maxY: maxY,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: maxY / 2,
            getDrawingHorizontalLine: (_) => const FlLine(color: DashboardColors.line, strokeWidth: 1),
          ),
          borderData: FlBorderData(
            show: true,
            border: const Border(bottom: BorderSide(color: DashboardColors.axis)),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 44,
                interval: format == countText && maxY <= 1 ? 1 : maxY / 2,
                getTitlesWidget: (v, meta) {
                  if (format == countText && v != v.roundToDouble()) return const SizedBox.shrink();
                  return Text(format(v), style: _axisStyle);
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 1,
                reservedSize: 22,
                getTitlesWidget: (v, meta) {
                  final i = v.round();
                  if (v != i || i < 0 || i >= points.length || !_labelAt(i, points.length, 6)) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(points[i].label, style: _axisStyle),
                  );
                },
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => _tipBg,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem('${points[s.x.round()].label}: ${format(points[s.x.round()].value)}', _tipStyle),
              ],
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (final (i, p) in points.indexed) FlSpot(i.toDouble(), p.value.toDouble())],
              color: color,
              barWidth: 2,
              isCurved: false,
              dotData: FlDotData(
                checkToShowDot: (spot, _) => spot.y > 0,
                getDotPainter: (s, p, b, i) => FlDotCirclePainter(
                  radius: 4,
                  color: color,
                  strokeWidth: 2,
                  strokeColor: Colors.white,
                ),
              ),
              belowBarData: BarAreaData(show: true, color: color.withValues(alpha: 0.08)),
            ),
          ],
        ),
        duration: Duration.zero,
      ),
    );
  }
}

/// Vertical bars, one per point; hover or tap a bar to read it.
class VBarChart extends StatelessWidget {
  const VBarChart({
    required this.points,
    required this.format,
    required this.emptyText,
    this.maxY,
    this.color = DashboardColors.blue,
    super.key,
  });

  final List<Point> points;
  final ValueText format;
  final String emptyText;
  final double? maxY;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty || points.every((p) => p.value == 0)) return EmptyChart(emptyText);
    final top = maxY ?? _niceMax(points.map((p) => p.value).reduce(math.max));
    return SizedBox(
      height: 190,
      child: BarChart(
        BarChartData(
          maxY: top,
          minY: 0,
          alignment: BarChartAlignment.spaceAround,
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: top / 2,
            getDrawingHorizontalLine: (_) => const FlLine(color: DashboardColors.line, strokeWidth: 1),
          ),
          borderData: FlBorderData(
            show: true,
            border: const Border(bottom: BorderSide(color: DashboardColors.axis)),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 52,
                interval: format == countText && top <= 1 ? 1 : top / 2,
                getTitlesWidget: (v, meta) {
                  if (format == countText && v != v.roundToDouble()) return const SizedBox.shrink();
                  return Text(format(v), style: _axisStyle);
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                getTitlesWidget: (v, meta) {
                  final i = v.round();
                  if (i < 0 || i >= points.length || !_labelAt(i, points.length, 8)) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(points[i].label, style: _axisStyle, overflow: TextOverflow.ellipsis),
                  );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => _tipBg,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItem: (group, gi, rod, ri) =>
                  BarTooltipItem('${points[gi].label}: ${format(points[gi].value)}', _tipStyle),
            ),
          ),
          barGroups: [
            for (final (i, p) in points.indexed)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: p.value.toDouble(),
                    color: color,
                    width: math.min(34, math.max(3, 260 / points.length * 0.6)),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ],
              ),
          ],
        ),
        duration: Duration.zero,
      ),
    );
  }
}

/// Horizontal bars with the value written at the end; hover or tap a row for its tooltip.
class HBarList extends StatelessWidget {
  const HBarList({
    required this.points,
    required this.format,
    required this.emptyText,
    required this.max,
    this.color = DashboardColors.blue,
    super.key,
  });

  final List<Point> points;
  final ValueText format;
  final String emptyText;
  final double max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return EmptyChart(emptyText);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 260),
      child: SingleChildScrollView(
        child: Column(
          children: [
            for (final p in points)
              Tooltip(
                message: '${p.label}: ${format(p.value)}',
                triggerMode: TooltipTriggerMode.tap,
                waitDuration: Duration.zero,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 78,
                        child: Text(
                          p.label,
                          style: const TextStyle(fontSize: 12, color: DashboardColors.textMuted),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Expanded(
                        child: Container(
                          height: 14,
                          decoration: const BoxDecoration(
                            color: Color(0xFFEEF2F7),
                            borderRadius: BorderRadius.horizontal(right: Radius.circular(4)),
                          ),
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: max <= 0 ? 0 : (p.value / max).clamp(0, 1).toDouble(),
                            child: Container(
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 56,
                        child: Text(
                          format(p.value),
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: DashboardColors.text,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A white chart box with a title and a one-line summary under it.
class ChartBox extends StatelessWidget {
  const ChartBox({required this.title, required this.child, this.subtitle, super.key});
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: DashboardColors.line),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: DashboardColors.text),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(subtitle!, style: const TextStyle(fontSize: 12, color: DashboardColors.textMuted)),
        ],
        const SizedBox(height: 10),
        child,
      ],
    ),
  );
}
