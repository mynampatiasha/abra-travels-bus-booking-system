import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../../core/format/rupees.dart';
import '../../../core/ui/chips.dart';
import '../../../core/ui/seat_tile.dart';
import '../../../l10n/customer_strings.dart';
import '../models/seat_models.dart';

/// How a seat map is laid out for the width it has.
enum SeatMapMode {
  /// Every deck at once, side by side (lower on the left).
  sideBySide,

  /// One deck at a time, with a Lower / Upper switch above.
  oneDeck,
}

/// The sizes a seat map is drawn at: worked out from the width alone, so it
/// can be tested without widgets.
@immutable
class SeatMapSizing {
  const SeatMapSizing({
    required this.mode,
    required this.cell,
    required this.scrolls,
  });

  /// The width of a seat cell, also its smallest tap area.
  static const double idealCell = 44;

  /// Never smaller than this: the tap target of a seat.
  static const double minCell = 40;
  static const double panelBorder = 1;
  static const double panelPadding = 8;
  static const double panelGap = 10;
  static const double columnGap = 4;
  static const double rowGap = 6;
  static const double aisleRatio = 0.45;

  final SeatMapMode mode;
  final double cell;

  /// The single deck is still wider than the screen at [minCell]: it scrolls
  /// sideways instead of being cut off.
  final bool scrolls;

  double get aisle => cell * aisleRatio;

  /// The width of [grid]'s panel when seats are [cell] wide.
  static double panelWidth(DeckGrid grid, double cell) {
    final (fixed, perCell) = _widthTerms(grid);
    return fixed + perCell * cell;
  }

  /// A panel's width is `fixed + perCell * cell`.
  static (double, double) _widthTerms(DeckGrid grid) {
    final aisles = grid.aisles.where((c) => c < grid.columns).length;
    final seats = grid.columns - aisles;
    return (
      2 * (panelPadding + panelBorder) +
          columnGap * math.max(0, grid.columns - 1),
      seats + aisles * aisleRatio,
    );
  }

  /// Side by side when every deck fits with seats at least [minCell] wide
  /// (shrunk from [idealCell] as needed); otherwise one deck at a time.
  static SeatMapSizing forWidth(double width, List<DeckGrid> decks) {
    if (decks.isEmpty) {
      return const SeatMapSizing(mode: SeatMapMode.sideBySide, cell: idealCell, scrolls: false);
    }
    double cellFor(List<DeckGrid> grids) {
      var fixed = panelGap * (grids.length - 1);
      var perCell = 0.0;
      for (final grid in grids) {
        final (f, p) = _widthTerms(grid);
        fixed += f;
        perCell += p;
      }
      return perCell <= 0 ? idealCell : (width - fixed) / perCell;
    }

    final together = cellFor(decks);
    if (decks.length == 1 || together >= minCell) {
      final cell = math.min(idealCell, together);
      return SeatMapSizing(
        mode: SeatMapMode.sideBySide,
        cell: math.max(minCell, cell),
        scrolls: cell < minCell,
      );
    }
    final widest = decks
        .map((grid) => cellFor(<DeckGrid>[grid]))
        .reduce(math.min);
    final cell = math.min(idealCell, widest);
    return SeatMapSizing(
      mode: SeatMapMode.oneDeck,
      cell: math.max(minCell, cell),
      scrolls: cell < minCell,
    );
  }
}

/// The seat map of a trip: the decks as rounded panels (side by side when
/// they fit, else one at a time with a switch), each seat drawn by its type
/// and state with its price. Places come from the operator's layout when the
/// backend sends it.
class SeatMapPanels extends StatelessWidget {
  const SeatMapPanels({
    required this.map,
    required this.chosenIds,
    required this.currencyCode,
    required this.onSeatTap,
    required this.deck,
    required this.onDeck,
    this.highlightFarePaise,
    this.busTypeName,
    super.key,
  });

  final SeatMap map;
  final List<String> chosenIds;
  final String currencyCode;
  final ValueChanged<Seat> onSeatTap;

  /// The deck shown when only one fits.
  final SeatDeck deck;
  final ValueChanged<SeatDeck> onDeck;

  /// Seats at another price are dimmed.
  final int? highlightFarePaise;

  /// The bus type as the operator set it up ("AC Semi-sleeper"): the title
  /// of a single-deck bus.
  final String? busTypeName;

  @override
  Widget build(BuildContext context) {
    final decks = map.decks;
    final grids = <SeatDeck, DeckGrid>{for (final d in decks) d: map.grid(d)};
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 600.0;
        final sizing = SeatMapSizing.forWidth(width, grids.values.toList());
        Widget panel(SeatDeck d) => SeatDeckPanel(
          key: ValueKey<String>('seat-deck-${d.name}'),
          deck: d,
          grid: grids[d]!,
          sizing: sizing,
          title: _title(context, d, decks.length),
          showsWheel: d == SeatDeck.lower,
          chosenIds: chosenIds,
          currencyCode: currencyCode,
          onSeatTap: onSeatTap,
          highlightFarePaise: highlightFarePaise,
        );

        Widget scrollable(Widget child) => sizing.scrolls
            ? SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: child,
              )
            : Center(child: child);

        if (sizing.mode == SeatMapMode.sideBySide) {
          return scrollable(
            Row(
              key: const ValueKey<String>('seat-decks-side-by-side'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < decks.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: SeatMapSizing.panelGap),
                  panel(decks[i]),
                ],
              ],
            ),
          );
        }
        final shown = decks.contains(deck) ? deck : decks.first;
        final l10n = AbraLocalizations.of(context);
        return Column(
          key: const ValueKey<String>('seat-decks-switch'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SegmentTabs<SeatDeck>(
              segments: <(SeatDeck, String)>[
                for (final d in decks) (d, _deckName(l10n, d)),
              ],
              selected: shown,
              onChanged: onDeck,
            ),
            const SizedBox(height: AbraSpacing.md),
            scrollable(panel(shown)),
          ],
        );
      },
    );
  }

  String _title(BuildContext context, SeatDeck d, int deckCount) {
    final l10n = AbraLocalizations.of(context);
    if (deckCount > 1) return _deckName(l10n, d);
    final type = busTypeName?.trim() ?? '';
    return type.isNotEmpty ? type : _deckName(l10n, d);
  }
}

String _deckName(AbraLocalizations l10n, SeatDeck deck) => l10n.text(
  deck == SeatDeck.lower
      ? CustomerStrings.seatDeckLower
      : CustomerStrings.seatDeckUpper,
);

/// One deck in its rounded panel: the title, the steering wheel on the lower
/// deck, then the seats row by row from the front with the walkway between
/// the columns.
class SeatDeckPanel extends StatelessWidget {
  const SeatDeckPanel({
    required this.deck,
    required this.grid,
    required this.sizing,
    required this.title,
    required this.showsWheel,
    required this.chosenIds,
    required this.currencyCode,
    required this.onSeatTap,
    this.highlightFarePaise,
    super.key,
  });

  final SeatDeck deck;
  final DeckGrid grid;
  final SeatMapSizing sizing;
  final String title;
  final bool showsWheel;
  final List<String> chosenIds;
  final String currencyCode;
  final ValueChanged<Seat> onSeatTap;
  final int? highlightFarePaise;

  static SeatTileState stateOf(Seat seat, List<String> chosenIds) {
    if (chosenIds.contains(seat.id)) return SeatTileState.selected;
    return switch (seat.status) {
      SeatStatus.available =>
        seat.reservedForLadies
            ? SeatTileState.reservedForLadies
            : SeatTileState.available,
      SeatStatus.booked =>
        seat.bookedByWoman ? SeatTileState.bookedByWoman : SeatTileState.booked,
      SeatStatus.ladiesOnly => SeatTileState.ladiesOnly,
      SeatStatus.blocked => SeatTileState.blocked,
    };
  }

  static SeatTileShape shapeOf(Seat seat) => switch (seat.placeType) {
    SeatPlaceType.seat => SeatTileShape.seat,
    SeatPlaceType.semiSleeper => SeatTileShape.semiSleeper,
    SeatPlaceType.sleeper => SeatTileShape.berth,
  };

  /// The height of a seat [cell] wide: a berth is long, a semi-sleeper a
  /// little longer than a chair.
  static double heightOf(SeatPlaceType type, double cell) => switch (type) {
    SeatPlaceType.seat => cell,
    SeatPlaceType.semiSleeper => cell * 1.3,
    SeatPlaceType.sleeper => cell * 1.9,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final cell = sizing.cell;
    final width = SeatMapSizing.panelWidth(grid, cell);

    double rowHeight(int row) {
      final seats = grid.inRow(row);
      if (seats.isEmpty) return cell * 0.5;
      return seats.map((s) => heightOf(s.placeType, cell)).reduce(math.max);
    }

    Widget seatAt(int row, int column, double height) {
      final seat = grid.at(row, column);
      final slotWidth = grid.aisles.contains(column) ? sizing.aisle : cell;
      if (seat == null) return SizedBox(width: slotWidth, height: height);
      final state = stateOf(seat, chosenIds);
      final price = formatRupees(l10n, seat.farePaise, currencyCode: currencyCode);
      final status = SeatGrid.statusLabel(l10n, state);
      final showsPrice = !state.isBooked && state != SeatTileState.blocked;
      final dimmed =
          highlightFarePaise != null && seat.farePaise != highlightFarePaise;
      Widget tile = SeatTile(
        key: ValueKey<String>('seat-${seat.id}'),
        id: seat.id,
        state: state,
        width: cell,
        height: heightOf(seat.placeType, cell),
        shape: shapeOf(seat),
        price: showsPrice ? price : null,
        minHitSize: SeatMapSizing.minCell,
        semanticsLabel: showsPrice
            ? l10n.text(CustomerStrings.seatSemantics, <String, Object?>{
                'seat': seat.id,
                'status': status,
                'price': price,
              })
            : l10n.text(CustomerStrings.seatSemanticsNoPrice, <String, Object?>{
                'seat': seat.id,
                'status': status,
              }),
        bookedMessage: l10n.text(CustomerStrings.seatBookedTip, <String, Object?>{
          'seat': seat.id,
        }),
        onTap: () => onSeatTap(seat),
      );
      if (dimmed) tile = Opacity(opacity: 0.3, child: tile);
      return SizedBox(
        width: cell,
        height: height,
        child: Align(alignment: Alignment.topCenter, child: tile),
      );
    }

    return Semantics(
      container: true,
      label: l10n.text(CustomerStrings.seatMapLabel, <String, Object?>{
        'deck': title,
      }),
      child: Container(
        width: width,
        padding: const EdgeInsets.fromLTRB(
          SeatMapSizing.panelPadding,
          AbraSpacing.sm,
          SeatMapSizing.panelPadding,
          SeatMapSizing.panelPadding,
        ),
        decoration: BoxDecoration(
          color: AbraColors.white,
          borderRadius: BorderRadius.circular(AbraRadius.lg),
          border: Border.all(
            color: AbraColors.border,
            width: SeatMapSizing.panelBorder,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(
              height: 28,
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: AbraColors.navy,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (showsWheel)
                    Semantics(
                      label: l10n.text(CustomerStrings.seatDriver),
                      child: const SteeringWheel(
                        key: ValueKey<String>('steering-wheel'),
                        size: 22,
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: AbraSpacing.md),
            for (var row = 0; row < grid.rows; row++)
              Padding(
                padding: EdgeInsets.only(
                  top: row == 0 ? 0 : SeatMapSizing.rowGap,
                ),
                child: Builder(
                  builder: (context) {
                    final height = rowHeight(row);
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        for (var column = 0; column < grid.columns; column++) ...<Widget>[
                          if (column > 0)
                            const SizedBox(width: SeatMapSizing.columnGap),
                          if (grid.aisles.contains(column))
                            SizedBox(width: sizing.aisle, height: height)
                          else
                            seatAt(row, column, height),
                        ],
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A steering wheel, drawn (no brand art): the rim, the hub and three
/// spokes.
class SteeringWheel extends StatelessWidget {
  const SteeringWheel({this.size = 22, super.key});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const CustomPaint(painter: _WheelPainter()),
  );
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final stroke = Paint()
      ..color = AbraColors.navy
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.18;
    canvas
      ..drawCircle(center, radius * 0.88, stroke)
      ..drawCircle(center, radius * 0.22, Paint()..color = AbraColors.navy);
    for (final angle in <double>[math.pi / 2, math.pi * 7 / 6, -math.pi / 6]) {
      canvas.drawLine(
        center,
        center + Offset(math.cos(angle), math.sin(angle)) * radius * 0.85,
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_WheelPainter oldDelegate) => false;
}

/// "All", then one chip for each price of the seats still free, with how
/// many are free at it. Choosing one dims the seats at other prices.
class SeatPriceChips extends StatelessWidget {
  const SeatPriceChips({
    required this.bands,
    required this.selected,
    required this.onSelected,
    required this.currencyCode,
    super.key,
  });

  final List<({int farePaise, int freeSeats})> bands;
  final int? selected;
  final ValueChanged<int?> onSelected;
  final String currencyCode;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    return Semantics(
      container: true,
      label: l10n.text(CustomerStrings.seatPriceFilterLabel),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            SelectChip(
              key: const ValueKey<String>('price-chip-all'),
              label: l10n.text(CustomerStrings.seatFilterAll),
              selected: selected == null,
              onSelected: (_) => onSelected(null),
            ),
            for (final band in bands) ...<Widget>[
              const SizedBox(width: AbraSpacing.sm),
              SelectChip(
                key: ValueKey<String>('price-chip-${band.farePaise}'),
                label: l10n.text(CustomerStrings.seatPriceChip, <String, Object?>{
                  'fare': formatRupees(l10n, band.farePaise, currencyCode: currencyCode),
                  'count': band.freeSeats,
                }),
                selected: selected == band.farePaise,
                onSelected: (_) =>
                    onSelected(selected == band.farePaise ? null : band.farePaise),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Names of the seat states, shared by the map and its legend.
abstract final class SeatGrid {
  static String statusLabel(AbraLocalizations l10n, SeatTileState state) =>
      l10n.text(switch (state) {
        SeatTileState.available => CustomerStrings.seatLegendAvailable,
        SeatTileState.selected => CustomerStrings.seatLegendSelected,
        SeatTileState.booked => CustomerStrings.seatLegendBooked,
        SeatTileState.bookedByWoman => CustomerStrings.seatLegendBookedWoman,
        SeatTileState.ladiesOnly => CustomerStrings.seatLegendLadies,
        SeatTileState.reservedForLadies =>
          CustomerStrings.seatLegendReservedLadies,
        SeatTileState.blocked => CustomerStrings.seatLegendBlocked,
      });
}

/// The skeleton of a seat map while it loads: the same grid of blocks, so
/// nothing jumps when the seats arrive.
class SeatGridSkeleton extends StatelessWidget {
  const SeatGridSkeleton({this.berths = true, super.key});

  final bool berths;

  @override
  Widget build(BuildContext context) {
    final columns = berths ? 3 : 4;
    return AbraSkeletonGroup(
      child: Column(
        children: <Widget>[
          for (var row = 0; row < (berths ? 6 : 8); row++)
            Padding(
              padding: const EdgeInsets.only(bottom: AbraSpacing.sm),
              child: Row(
                children: <Widget>[
                  for (var column = 0; column < columns; column++) ...<Widget>[
                    if (column > 0) const SizedBox(width: AbraSpacing.sm),
                    if (column == 2) const SizedBox(width: AbraSpacing.xl),
                    const Expanded(
                      child: AbraSkeleton(height: 48, radius: AbraRadius.md),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
