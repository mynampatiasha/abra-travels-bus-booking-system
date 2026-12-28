import 'package:meta/meta.dart';

/// The two bus layouts the app draws.
enum SeatLayoutKind {
  /// Berths in a 2+1 layout, on a lower and an upper deck.
  sleeper,

  /// Seats in a 2+2 layout, on one deck.
  seater;

  /// The layout for the backend's `berthType`. Anything that is not a
  /// sleeper is drawn as seats.
  static SeatLayoutKind fromBerthType(String berthType) =>
      berthType.toUpperCase().contains('SLEEPER') ? sleeper : seater;
}

enum SeatDeck { lower, upper }

/// What a place is: a chair, a reclining semi-sleeper chair, or a berth.
enum SeatPlaceType {
  seat,
  semiSleeper,
  sleeper;

  /// The place type for a layout or seat type ("SLEEPER", "SEAT", "SEATER",
  /// "SEMI_SLEEPER"). A chair in a semi-sleeper bus ([berthType]) is a
  /// semi-sleeper.
  static SeatPlaceType from(String type, {String berthType = ''}) {
    final upper = type.toUpperCase();
    if (upper.contains('SEMI')) return semiSleeper;
    if (upper.contains('SLEEP')) return sleeper;
    return berthType.toUpperCase().contains('SEMI') ? semiSleeper : seat;
  }
}

/// What can be done with a seat.
enum SeatStatus {
  available,

  /// Taken by another booking. Tapping it only explains that.
  booked,

  /// Only female passengers may travel in it.
  ladiesOnly,

  /// Not for sale (the operator keeps it). Cannot be tapped.
  blocked;

  bool get isSelectable => this == available || this == ladiesOnly;
}

/// One seat or berth of a bus.
@immutable
final class Seat {
  const Seat({
    required this.id,
    required this.deck,
    required this.row,
    required this.column,
    required this.status,
    required this.farePaise,
    this.placeType = SeatPlaceType.seat,
    this.bookedByWoman = false,
    this.reservedForLadies = false,
  });

  /// What the customer sees ("L6", "4B").
  final String id;
  final SeatDeck deck;

  /// Counted from the front of the bus.
  final int row;

  /// Counted from the left of the bus. With an operator layout the walkway
  /// has columns of its own ([SeatMap.aisleColumns]).
  final int column;
  final SeatStatus status;

  /// For display; the amount to pay is calculated by the backend.
  final int farePaise;

  final SeatPlaceType placeType;

  /// A booked seat whose passenger is a woman.
  final bool bookedByWoman;

  /// Marked for ladies in the operator's layout.
  final bool reservedForLadies;

  /// Only a woman can book it: it is beside a woman, or marked for ladies.
  bool get isForWomenOnly =>
      status == SeatStatus.ladiesOnly || reservedForLadies;

  bool get isSleeper => placeType == SeatPlaceType.sleeper;

  bool get isSelectable => status.isSelectable;
}

/// The seats of one deck as a grid, ready to draw: which seat is where and
/// which columns are the walkway.
@immutable
final class DeckGrid {
  const DeckGrid({
    required this.rows,
    required this.columns,
    required this.aisles,
    required this.cells,
  });

  final int rows;
  final int columns;

  /// Grid columns that are the walkway.
  final Set<int> aisles;

  /// `(row, column)` to the seat drawn there.
  final Map<(int, int), Seat> cells;

  Seat? at(int row, int column) => cells[(row, column)];

  /// Seats in [row], or none.
  Iterable<Seat> inRow(int row) => cells.entries
      .where((entry) => entry.key.$1 == row)
      .map((entry) => entry.value);
}

/// The seats of one trip and where they are.
@immutable
final class SeatMap {
  const SeatMap({
    required this.kind,
    required this.seats,
    this.aisleAfterColumn = 1,
    this.aisleColumns,
    this.deckColumns,
    this.berthType = '',
    this.operatorRating,
    this.operatorRatingCount = 0,
  });

  final SeatLayoutKind kind;
  final List<Seat> seats;

  /// Without an operator layout: the aisle runs between this column and the
  /// next.
  final int aisleAfterColumn;

  /// With the operator's layout: the walkway columns of each deck. Null when
  /// the places were derived (then [aisleAfterColumn] applies).
  final Map<SeatDeck, Set<int>>? aisleColumns;

  /// With the operator's layout: the number of columns of each deck.
  final Map<SeatDeck, int>? deckColumns;

  /// The bus's berth type as the backend says it ("SEMI_SLEEPER").
  final String berthType;

  /// Average of the operator's customer ratings (null when none yet).
  final double? operatorRating;
  final int operatorRatingCount;

  /// The places come from the operator's Seat layouts.
  bool get fromOperatorLayout => aisleColumns != null;

  bool get hasDecks => seats.any((s) => s.deck == SeatDeck.upper);

  List<Seat> onDeck(SeatDeck deck) =>
      seats.where((seat) => seat.deck == deck).toList(growable: false);

  /// Decks that have seats, lower first.
  List<SeatDeck> get decks => <SeatDeck>[
    for (final deck in SeatDeck.values)
      if (seats.any((s) => s.deck == deck)) deck,
  ];

  Seat? byId(String id) {
    for (final seat in seats) {
      if (seat.id == id) return seat;
    }
    return null;
  }

  int get rowCount => seats.isEmpty
      ? 0
      : seats.map((s) => s.row).reduce((a, b) => a > b ? a : b) + 1;

  int get columnCount => seats.isEmpty
      ? 0
      : seats.map((s) => s.column).reduce((a, b) => a > b ? a : b) + 1;

  /// The grid of [deck]. Derived places get a walkway column after
  /// [aisleAfterColumn]; layout places keep the operator's columns.
  DeckGrid grid(SeatDeck deck) {
    final onThisDeck = onDeck(deck);
    if (onThisDeck.isEmpty) {
      return const DeckGrid(rows: 0, columns: 0, aisles: {}, cells: {});
    }
    final rows = onThisDeck.map((s) => s.row).reduce((a, b) => a > b ? a : b) + 1;
    final widest =
        onThisDeck.map((s) => s.column).reduce((a, b) => a > b ? a : b) + 1;
    final layoutAisles = aisleColumns;
    if (layoutAisles != null) {
      final aisles = layoutAisles[deck] ?? const <int>{};
      var columns = deckColumns?[deck] ?? widest;
      if (columns < widest) columns = widest;
      return DeckGrid(
        rows: rows,
        columns: columns,
        aisles: aisles,
        cells: <(int, int), Seat>{
          for (final seat in onThisDeck) (seat.row, seat.column): seat,
        },
      );
    }
    // Derived: the same column count on both decks, the walkway after
    // [aisleAfterColumn].
    final columns = columnCount;
    final walkway = aisleAfterColumn + 1;
    final hasWalkway = walkway > 0 && walkway < columns;
    int gridColumn(int column) =>
        hasWalkway && column >= walkway ? column + 1 : column;
    return DeckGrid(
      rows: rows,
      columns: hasWalkway ? columns + 1 : columns,
      aisles: hasWalkway ? <int>{walkway} : const <int>{},
      cells: <(int, int), Seat>{
        for (final seat in onThisDeck) (seat.row, gridColumn(seat.column)): seat,
      },
    );
  }

  /// The distinct prices of seats that can still be chosen, cheapest first,
  /// with how many are free at each.
  List<({int farePaise, int freeSeats})> get priceBands {
    final counts = <int, int>{};
    for (final seat in seats) {
      if (!seat.isSelectable || seat.farePaise <= 0) continue;
      counts[seat.farePaise] = (counts[seat.farePaise] ?? 0) + 1;
    }
    final prices = counts.keys.toList()..sort();
    return <({int farePaise, int freeSeats})>[
      for (final price in prices) (farePaise: price, freeSeats: counts[price]!),
    ];
  }
}
