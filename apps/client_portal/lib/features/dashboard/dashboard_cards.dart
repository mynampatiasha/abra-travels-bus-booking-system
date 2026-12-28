import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../routing/portal_routes.dart';
import 'dashboard_charts.dart';
import 'dashboard_colors.dart';
import 'dashboard_data.dart';
import 'portal_dashboard_scope.dart';

class PieSpec {
  const PieSpec(this.title, this.slices, this.format, {this.solid = false});
  final String title;
  final List<Slice> slices;
  final ValueText format;
  final bool solid;
}

class BarSpec {
  const BarSpec(this.title, this.points, this.format, {this.maxY});
  final String title;
  final List<Point> points;
  final ValueText format;
  final double? maxY;
}

class Col {
  const Col(this.title, {this.numeric = false});
  final String title;
  final bool numeric;
}

/// One of the 8 cards: its number, label, and the pop-up behind it. Every part reads the same
/// [DashboardView], so the card, its charts and its table always agree.
class DashCardSpec {
  const DashCardSpec({
    required this.key,
    required this.icon,
    required this.tint,
    required this.title,
    required this.label,
    required this.value,
    required this.pie,
    required this.bar,
    required this.columns,
    required this.rows,
    required this.route,
    required this.linkText,
    required this.emptyText,
    this.now = false,
    this.highlighted = false,
    this.caption,
    this.foot,
  });

  final String key;
  final IconData icon;
  final Color tint;
  final String title;
  final String Function(DashboardView v) label;
  final String Function(DashboardView v) value;
  final String Function(DashboardView v)? caption;
  final PieSpec Function(DashboardView v) pie;
  final BarSpec Function(DashboardView v) bar;
  final List<Col> Function(DashboardView v) columns;
  final List<List<String>> Function(DashboardView v) rows;
  final List<String>? Function(DashboardView v)? foot;
  final String route;
  final String linkText;
  final String emptyText;
  final bool now;
  final bool highlighted;
}

String _p(DashboardView v) => periodName(v.filters, v.rows);
String _dt(String iso) {
  final t = DateTime.tryParse(iso);
  if (t == null) return '';
  final india = t.toUtc().add(const Duration(hours: 5, minutes: 30));
  final day = dayLabel(india.toIso8601String().substring(0, 10));
  return '$day ${india.hour.toString().padLeft(2, '0')}:${india.minute.toString().padLeft(2, '0')}';
}

const _tooMany = 'Too many bookings in this period to add up here. Pick a shorter period.';

/// The 8 cards, in their order on the page. Card i gets series colour i as its icon tint.
final List<DashCardSpec> dashboardCards = <DashCardSpec>[
  DashCardSpec(
    key: 'bookings',
    icon: Icons.confirmation_number_outlined,
    tint: DashboardColors.series[0],
    title: 'Bookings',
    label: (v) => 'Bookings, ${_p(v)}',
    value: (v) => v.rows.tooMany ? '–' : '${v.bookingCount}',
    caption: (v) =>
        '${v.bookingCount} booking${v.bookingCount == 1 ? '' : 's'} · ${v.seatCount} seat${v.seatCount == 1 ? '' : 's'}',
    pie: (v) => PieSpec('Bookings by seat type', v.bookingsBySeatType, countText, solid: true),
    bar: (v) => BarSpec('Bookings per day', v.bookingsPerDay, countText),
    columns: (_) => const [
      Col('PNR'),
      Col('Booked on'),
      Col('Trip'),
      Col('Route'),
      Col('Seat type'),
      Col('Seats', numeric: true),
      Col('Status'),
    ],
    rows: (v) => [
      for (final b in v.bookings)
        [
          b.pnr,
          _dt(b.bookedAt),
          b.tripCode,
          b.route,
          b.seatType,
          b.cancelledSeats > 0 ? '${b.seats} (${b.cancelledSeats} cancelled)' : '${b.seats}',
          b.statusLabel,
        ],
    ],
    foot: (v) => v.bookings.isEmpty ? null : ['Total', '', '', '', '', '${v.seatCount}', '${v.bookingCount} bookings'],
    route: PortalRoutes.bookings,
    linkText: 'Open the Bookings page',
    emptyText: 'No bookings in this period.',
  ),
  DashCardSpec(
    key: 'fare',
    icon: Icons.credit_card_outlined,
    tint: DashboardColors.series[1],
    title: 'Your fare',
    highlighted: true,
    label: (v) => 'Your fare, ${_p(v)}',
    value: (v) => v.rows.tooMany ? '–' : inr(v.yourFarePaise),
    caption: (v) =>
        '${inr(v.grossPaise)} gross − ${inr(v.commissionPaise)} Abra commission − ${inr(v.refundBorePaise)} refunds you bore',
    pie: (v) => PieSpec('Where the gross sales went', v.grossSplit, moneyText),
    bar: (v) => BarSpec('Your fare per day', v.farePerDay, moneyText),
    columns: (v) => [
      const Col('PNR'),
      const Col('Booked on'),
      const Col('Trip'),
      const Col('Seats', numeric: true),
      const Col('Gross', numeric: true),
      const Col('Abra commission', numeric: true),
      const Col('Refunds you bore', numeric: true),
      const Col('Your fare', numeric: true),
      if (v.refundedByAbraPaise > 0) const Col('Refunded by Abra (not charged to you)', numeric: true),
    ],
    rows: (v) => [
      for (final b in v.bookings)
        [
          b.pnr,
          _dt(b.bookedAt),
          b.tripCode,
          '${b.seats}',
          inr(b.grossPaise),
          '− ${inr(b.commissionPaise)}',
          '− ${inr(b.refundBorePaise)}',
          inr(b.yourFarePaise),
          if (v.refundedByAbraPaise > 0) inr(b.refundedByAbraPaise),
        ],
    ],
    foot: (v) => v.bookings.isEmpty
        ? null
        : [
            'Total',
            '',
            '',
            '${v.seatCount}',
            inr(v.grossPaise),
            '− ${inr(v.commissionPaise)}',
            '− ${inr(v.refundBorePaise)}',
            inr(v.yourFarePaise),
            if (v.refundedByAbraPaise > 0) inr(v.refundedByAbraPaise),
          ],
    route: PortalRoutes.earnings,
    linkText: 'Open the Earnings page',
    emptyText: 'No sales in this period.',
  ),
  DashCardSpec(
    key: 'occupancy',
    icon: Icons.bar_chart_outlined,
    tint: DashboardColors.series[2],
    title: 'Occupancy',
    label: (v) => 'Average occupancy, ${_p(v)}',
    value: (v) => pctText(v.occupancy),
    caption: (v) => '${v.seatsSold} of ${v.seatsTotal} seats sold on ${v.trips.length} trip${v.trips.length == 1 ? '' : 's'}',
    pie: (v) => PieSpec('Seats sold and empty', v.seatsSoldSplit, (n) => '${n.round()} seats'),
    bar: (v) => BarSpec('Occupancy per trip', v.occupancyPerTrip, percentText, maxY: 100),
    columns: (_) => const [
      Col('Trip'),
      Col('Departed'),
      Col('Route'),
      Col('Bus'),
      Col('Sold', numeric: true),
      Col('Seats', numeric: true),
      Col('Occupancy', numeric: true),
    ],
    rows: (v) => [
      for (final t in v.trips)
        [t.tripCode, _dt(t.departureAt), t.route, t.busReg, '${t.seatsBooked}', '${t.seatsTotal}', pctText(t.occupancy)],
    ],
    foot: (v) => v.trips.isEmpty
        ? null
        : ['Total', '', '', '', '${v.seatsSold}', '${v.seatsTotal}', pctText(v.occupancy)],
    route: PortalRoutes.trips,
    linkText: 'Open the Trips page',
    emptyText: 'No trips ran in this period.',
  ),
  DashCardSpec(
    key: 'upcoming',
    icon: Icons.calendar_today_outlined,
    tint: DashboardColors.series[3],
    title: 'Upcoming trips',
    label: (_) => 'Upcoming trips, next 7 days',
    value: (v) => '${v.upcomingCount}',
    pie: (v) => PieSpec('Captain assigned?', v.upcomingCaptain, countText),
    bar: (v) => BarSpec('Trips per day', v.upcomingPerDay, countText),
    columns: (_) => const [Col('Trip'), Col('Departs'), Col('Route'), Col('Bus'), Col('Captain')],
    rows: (v) => [
      for (final t in v.upcoming)
        [t.tripCode, _dt(t.departureAt), t.route, t.busReg, t.hasCaptain ? (t.captainName ?? 'Assigned') : 'Not assigned'],
    ],
    route: PortalRoutes.trips,
    linkText: 'Open the Trips page',
    emptyText: 'No trips in the next 7 days.',
  ),
  DashCardSpec(
    key: 'buses',
    icon: Icons.airline_seat_recline_normal_outlined,
    tint: DashboardColors.series[4],
    title: 'Active buses',
    now: true,
    label: (_) => 'Active buses',
    value: (v) => '${v.activeBuses}',
    pie: (v) => PieSpec('Active and not active', [
      Slice('Active', v.activeBuses, DashboardColors.blue),
      Slice('Not active', v.buses.length - v.activeBuses, DashboardColors.neutral),
    ], countText),
    bar: (v) => BarSpec('Trips per bus in this period', v.tripsPerBus, countText),
    columns: (_) => const [Col('Bus'), Col('Name'), Col('Status'), Col('Live now'), Col('Trips in period', numeric: true)],
    rows: (v) => [
      for (final b in v.buses)
        [
          b.reg,
          b.name,
          b.active ? 'Active' : _words(b.status),
          b.liveNow ? 'Yes' : 'No',
          '${v.trips.where((t) => t.busId == b.id).length}',
        ],
    ],
    route: PortalRoutes.buses,
    linkText: 'Open the Buses page',
    emptyText: 'No buses yet.',
  ),
  DashCardSpec(
    key: 'live',
    icon: Icons.near_me_outlined,
    tint: DashboardColors.series[5],
    title: 'Buses live now',
    now: true,
    label: (_) => 'Buses live now',
    value: (v) => '${v.liveBuses}',
    pie: (v) => PieSpec('Live and not live', [
      Slice('Live', v.liveBuses, DashboardColors.blue),
      Slice('Not live', v.activeBuses - v.buses.where((b) => b.active && b.liveNow).length, DashboardColors.neutral),
    ], countText),
    bar: (v) => BarSpec('Trips per bus in this period', v.tripsPerBus, countText),
    columns: (_) => const [Col('Bus'), Col('Name'), Col('Live now')],
    rows: (v) => [
      for (final b in v.buses)
        if (b.active || b.liveNow) [b.reg, b.name, b.liveNow ? 'Yes' : 'No'],
    ],
    route: PortalRoutes.liveTracking,
    linkText: 'Open Live tracking',
    emptyText: 'No bus is sending its position now.',
  ),
  DashCardSpec(
    key: 'captains',
    icon: Icons.people_outline,
    tint: DashboardColors.series[6],
    title: 'Captains on duty',
    now: true,
    label: (_) => 'Captains on duty',
    value: (v) => '${v.captainsOnDuty}',
    caption: (v) => '${v.captainsOnDuty} of ${v.captains.length} captains driving a running trip',
    pie: (v) => PieSpec('On duty and off duty', [
      Slice('On duty', v.captainsOnDuty, DashboardColors.blue),
      Slice('Off duty', v.captains.length - v.captainsOnDuty, DashboardColors.neutral),
    ], countText),
    bar: (v) => BarSpec('Trips per captain in this period', v.tripsPerCaptain, countText),
    columns: (_) => const [Col('Captain'), Col('Status'), Col('Duty'), Col('Trips in period', numeric: true)],
    rows: (v) => [
      for (final c in v.captains)
        [
          c.name,
          _words(c.status),
          c.onDuty ? 'On duty' : 'Off duty',
          '${v.trips.where((t) => t.captainId == c.id).length}',
        ],
    ],
    route: PortalRoutes.crew,
    linkText: 'Open the Crew page',
    emptyText: 'No captains yet.',
  ),
  DashCardSpec(
    key: 'rating',
    icon: Icons.star_outline,
    tint: DashboardColors.series[7],
    title: 'Customer rating',
    label: (v) => 'Customer rating, ${_p(v)}',
    value: (v) => v.rating == null ? '–' : '${v.rating!.toStringAsFixed(1)} / 5',
    caption: (v) => '${v.ratings.length} rating${v.ratings.length == 1 ? '' : 's'}',
    pie: (v) => PieSpec('Ratings by stars', v.ratingsByStars, countText),
    bar: (v) => BarSpec('Ratings per day', v.ratingsPerDay, countText),
    columns: (_) => const [Col('Date'), Col('Trip'), Col('Stars', numeric: true)],
    rows: (v) => [for (final r in v.ratings) [dayLabel(r.day), r.tripCode, '${r.stars}']],
    route: PortalRoutes.ratings,
    linkText: 'Open Ratings',
    emptyText: 'No customer has rated a trip in this period.',
  ),
];

String _words(String status) {
  final t = status.replaceAll('_', ' ').toLowerCase();
  return t.isEmpty ? '' : '${t[0].toUpperCase()}${t.substring(1)}';
}

/* --------------------------------- the card --------------------------------- */

/// A dashboard card: soft tinted icon, the number and its label. [iconAbove] stacks the icon over
/// the number (600–900 px), otherwise they sit side by side.
class DashboardKpiCard extends StatelessWidget {
  const DashboardKpiCard({
    required this.spec,
    required this.view,
    required this.iconAbove,
    required this.onTap,
    super.key,
  });

  final DashCardSpec spec;
  final DashboardView view;
  final bool iconAbove;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final icon = Container(
      width: iconAbove ? 38 : 44,
      height: iconAbove ? 38 : 44,
      decoration: BoxDecoration(
        color: DashboardColors.tintOf(spec.tint),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(spec.icon, color: DashboardColors.iconOn(spec.tint), size: 22),
    );
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            spec.value(view),
            key: ValueKey('card-value-${spec.key}'),
            style: TextStyle(
              fontSize: iconAbove ? 22 : 24,
              fontWeight: FontWeight.w800,
              color: DashboardColors.title,
              height: 1.1,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              spec.label(view),
              style: const TextStyle(fontSize: 13, color: DashboardColors.textMuted),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (spec.now) const NowTag(),
          ],
        ),
      ],
    );
    return Semantics(
      button: true,
      label: '${spec.label(view)}: ${spec.value(view)}',
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey('card-${spec.key}'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.all(iconAbove ? 14 : 16),
            constraints: BoxConstraints(minHeight: iconAbove ? 0 : 92),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: spec.highlighted ? DashboardColors.blue : DashboardColors.line,
                width: spec.highlighted ? 2 : 1,
              ),
            ),
            child: iconAbove
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [icon, const SizedBox(height: 10), text],
                  )
                : Row(children: [icon, const SizedBox(width: 14), Expanded(child: text)]),
          ),
        ),
      ),
    );
  }
}

/// The small green "now" tag of a card that shows the current state, not the period.
class NowTag extends StatelessWidget {
  const NowTag({super.key});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: DashboardColors.successSoft,
      borderRadius: BorderRadius.circular(99),
    ),
    child: const Text(
      'now',
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: DashboardColors.success),
    ),
  );
}

/* --------------------------------- the pop-up --------------------------------- */

/// Opens the rows behind one card over the dashboard: a dialog on wide screens, a bottom sheet on
/// phones. Closes with ✕, Esc or a tap outside.
Future<void> showDashboardCardSheet(BuildContext context, DashCardSpec spec, DashboardView view) {
  final router = GoRouter.maybeOf(context);
  void openFull(BuildContext sheetContext) {
    Navigator.of(sheetContext).pop();
    router?.go(PortalDashboardScope.ofView(spec.key, view).link(spec.route));
  }

  final wide = MediaQuery.sizeOf(context).width >= 760;
  if (wide) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: const Color(0x730F172A),
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 920, maxHeight: MediaQuery.sizeOf(ctx).height - 48),
          child: _CardSheet(spec: spec, view: view, onOpenFull: () => openFull(ctx), wide: true),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    barrierColor: const Color(0x730F172A),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.92),
    builder: (ctx) => _CardSheet(spec: spec, view: view, onOpenFull: () => openFull(ctx), wide: false),
  );
}

class _CardSheet extends StatelessWidget {
  const _CardSheet({required this.spec, required this.view, required this.onOpenFull, required this.wide});
  final DashCardSpec spec;
  final DashboardView view;
  final VoidCallback onOpenFull;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final pie = spec.pie(view);
    final bar = spec.bar(view);
    final cols = spec.columns(view);
    final rows = spec.rows(view);
    final foot = spec.foot?.call(view);
    final emptyText = view.rows.tooMany && (spec.key == 'bookings' || spec.key == 'fare') ? _tooMany : spec.emptyText;
    final big = Column(
      crossAxisAlignment: wide ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          spec.value(view),
          key: const ValueKey('sheet-total'),
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: DashboardColors.title, height: 1.1),
        ),
        Text(
          spec.caption?.call(view) ?? spec.label(view),
          textAlign: wide ? TextAlign.right : TextAlign.left,
          style: const TextStyle(fontSize: 12, color: DashboardColors.textMuted),
        ),
      ],
    );
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 8,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: DashboardColors.tintOf(spec.tint),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(spec.icon, color: DashboardColors.iconOn(spec.tint)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  spec.title,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: DashboardColors.title),
                ),
              ),
              if (wide) ...[const SizedBox(width: 12), Flexible(child: big)],
              IconButton(
                key: const ValueKey('sheet-close'),
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Text('✕', style: TextStyle(fontSize: 20, color: DashboardColors.textMuted)),
              ),
            ],
          ),
          if (!wide) Padding(padding: const EdgeInsets.only(left: 58), child: big),
        ],
      ),
    );
    final pieBox = ChartBox(
      title: pie.title,
      child: DonutChart(slices: pie.slices, format: pie.format, emptyText: emptyText, solid: pie.solid),
    );
    final barBox = ChartBox(
      title: bar.title,
      child: VBarChart(points: bar.points, format: bar.format, emptyText: emptyText, maxY: bar.maxY),
    );
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop()},
      child: Focus(
        autofocus: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const Divider(height: 1, color: DashboardColors.line),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Using the dashboard filters: ${view.filterText()}${spec.now ? ' (this card shows the state now)' : ''}',
                      key: const ValueKey('sheet-filters'),
                      style: const TextStyle(fontSize: 12, color: DashboardColors.textMuted),
                    ),
                    const SizedBox(height: 14),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 10, child: pieBox),
                          const SizedBox(width: 14),
                          Expanded(flex: 14, child: barBox),
                        ],
                      )
                    else ...[pieBox, const SizedBox(height: 14), barBox],
                    const SizedBox(height: 16),
                    _RowsTable(columns: cols, rows: rows, foot: foot, emptyText: emptyText),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 6,
                      children: [
                        Text(
                          '${rows.length} row${rows.length == 1 ? '' : 's'} · the number above is added up from these rows',
                          style: const TextStyle(fontSize: 12, color: DashboardColors.textMuted),
                        ),
                        TextButton(
                          key: const ValueKey('sheet-open-full'),
                          onPressed: onOpenFull,
                          child: Text(
                            '${spec.linkText} →',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                        ),
                      ],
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

class _RowsTable extends StatelessWidget {
  const _RowsTable({required this.columns, required this.rows, required this.foot, required this.emptyText});
  final List<Col> columns;
  final List<List<String>> rows;
  final List<String>? foot;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    TextStyle cell({bool bold = false, bool head = false}) => TextStyle(
      fontSize: 13,
      fontWeight: head || bold ? FontWeight.w700 : FontWeight.w400,
      color: head ? DashboardColors.textMuted : DashboardColors.text,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget c(String text, Col col, TextStyle style) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Text(text, textAlign: col.numeric ? TextAlign.right : TextAlign.left, style: style, softWrap: false),
    );
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: DashboardColors.line),
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: rows.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(22),
              child: Text(emptyText, textAlign: TextAlign.center, style: const TextStyle(color: DashboardColors.textMuted)),
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: DashboardColors.surfaceMuted),
                    children: [for (final col in columns) c(col.title, col, cell(head: true))],
                  ),
                  for (final r in rows)
                    TableRow(
                      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFEEF2F7)))),
                      children: [for (final (i, v) in r.indexed) c(v, columns[i], cell())],
                    ),
                  if (foot != null)
                    TableRow(
                      decoration: const BoxDecoration(border: Border(top: BorderSide(color: DashboardColors.line))),
                      children: [for (final (i, v) in foot!.indexed) c(v, columns[i], cell(bold: true))],
                    ),
                ],
              ),
            ),
    );
  }
}
