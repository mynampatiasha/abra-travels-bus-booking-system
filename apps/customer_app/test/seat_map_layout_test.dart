import 'package:customer_app/core/ui/seat_tile.dart';
import 'package:customer_app/features/booking/models/seat_models.dart';
import 'package:customer_app/features/booking/repositories/seat_repository.dart';
import 'package:customer_app/features/booking/widgets/seat_grid.dart';
import 'package:customer_app/features/booking/widgets/seat_legend.dart';
import 'package:customer_app/features/booking/widgets/seat_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';

import 'support/test_app.dart';

/// Two-deck fixture matching the backend `GET /trips/:tripId/seats` shape:
/// walkway at column 2 on both decks, mixed seat types, prices, booked by
/// woman, ladies-only, reserved for ladies, and blocked.
Map<String, Object?> _twoDeckFixture() => <String, Object?>{
  'tripId': 'trip-1',
  'berthType': 'SLEEPER',
  'aisleAfterColumn': 1,
  'layout': <String, Object?>{
    'decks': 2,
    'columns': <String, Object?>{'LOWER': 4, 'UPPER': 4},
    'aisleColumns': <String, Object?>{
      'LOWER': <int>[2],
      'UPPER': <int>[2],
    },
  },
  'operatorRating': <String, Object?>{'average': 4.3, 'count': 3},
  'seats': <Map<String, Object?>>[
    <String, Object?>{
      'id': 'L1',
      'deck': 'LOWER',
      'row': 0,
      'column': 0,
      'status': 'AVAILABLE',
      'pricePaise': 80000,
      'layout': <String, Object?>{
        'deck': 'LOWER',
        'row': 0,
        'column': 0,
        'type': 'SEAT',
        'reservedForLadies': false,
      },
    },
    <String, Object?>{
      'id': 'L2',
      'deck': 'LOWER',
      'row': 0,
      'column': 1,
      'status': 'BOOKED',
      'bookedByWoman': true,
      'pricePaise': 80000,
      'layout': <String, Object?>{
        'deck': 'LOWER',
        'row': 0,
        'column': 1,
        'type': 'SEAT',
        'reservedForLadies': false,
      },
    },
    <String, Object?>{
      'id': 'L3',
      'deck': 'LOWER',
      'row': 0,
      'column': 2,
      'status': 'LADIES_ONLY',
      'pricePaise': 80000,
      'layout': <String, Object?>{
        'deck': 'LOWER',
        'row': 0,
        'column': 3,
        'type': 'SEMI_SLEEPER',
        'reservedForLadies': true,
      },
    },
    <String, Object?>{
      'id': 'L4',
      'deck': 'LOWER',
      'row': 1,
      'column': 0,
      'status': 'BLOCKED',
      'pricePaise': 80000,
      'layout': <String, Object?>{
        'deck': 'LOWER',
        'row': 1,
        'column': 0,
        'type': 'SLEEPER',
        'reservedForLadies': false,
      },
    },
    <String, Object?>{
      'id': 'L5',
      'deck': 'LOWER',
      'row': 1,
      'column': 1,
      'status': 'BOOKED',
      'pricePaise': 110000,
      'layout': <String, Object?>{
        'deck': 'LOWER',
        'row': 1,
        'column': 1,
        'type': 'SLEEPER',
        'reservedForLadies': false,
      },
    },
    <String, Object?>{
      'id': 'U1',
      'deck': 'UPPER',
      'row': 0,
      'column': 0,
      'status': 'AVAILABLE',
      'pricePaise': 110000,
      'layout': <String, Object?>{
        'deck': 'UPPER',
        'row': 0,
        'column': 0,
        'type': 'SLEEPER',
        'reservedForLadies': true,
      },
    },
    <String, Object?>{
      'id': 'U2',
      'deck': 'UPPER',
      'row': 0,
      'column': 1,
      'status': 'AVAILABLE',
      'pricePaise': 110000,
      'layout': <String, Object?>{
        'deck': 'UPPER',
        'row': 0,
        'column': 1,
        'type': 'SLEEPER',
        'reservedForLadies': false,
      },
    },
  ],
};

Widget _host(Widget child, {double width = 500}) {
  final config = AbraLocaleConfig();
  return MaterialApp(
    theme: AbraTheme.light(),
    localizationsDelegates: <LocalizationsDelegate<Object?>>[
      AbraLocalizationsDelegate(config: config, source: englishTranslations),
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: config.supportedLocales,
    home: Scaffold(
      body: SizedBox(
        width: width,
        child: SingleChildScrollView(child: child),
      ),
    ),
  );
}

class _InteractiveSeatHarness extends StatefulWidget {
  const _InteractiveSeatHarness({required this.map, this.tapped});

  final SeatMap map;
  final List<String>? tapped;

  @override
  State<_InteractiveSeatHarness> createState() =>
      _InteractiveSeatHarnessState();
}

class _InteractiveSeatHarnessState extends State<_InteractiveSeatHarness> {
  SeatDeck _deck = SeatDeck.lower;
  int? _highlightFare;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SeatPriceChips(
          bands: widget.map.priceBands,
          selected: _highlightFare,
          currencyCode: 'INR',
          onSelected: (fare) => setState(() => _highlightFare = fare),
        ),
        const SizedBox(height: AbraSpacing.sm),
        const SeatLegend(),
        const SizedBox(height: AbraSpacing.sm),
        SeatMapPanels(
          map: widget.map,
          chosenIds: const <String>[],
          currencyCode: 'INR',
          deck: _deck,
          highlightFarePaise: _highlightFare,
          onDeck: (d) => setState(() => _deck = d),
          onSeatTap: (seat) => widget.tapped?.add(seat.id),
        ),
      ],
    );
  }
}

void main() {
  testWidgets(
    'renders both decks side by side with wheel only on lower deck and price chips',
    (tester) async {
      final map = seatMapFromJson(_twoDeckFixture());
      expect(map.fromOperatorLayout, isTrue);
      expect(map.operatorRating, 4.3);
      expect(map.operatorRatingCount, 3);
      expect(map.priceBands, <({int farePaise, int freeSeats})>[
        (farePaise: 80000, freeSeats: 2), // L1 (available) + L3 (ladiesOnly)
        (farePaise: 110000, freeSeats: 2), // U1 + U2
      ]);

      await tester.pumpWidget(
        _host(
          width: 480,
          _InteractiveSeatHarness(map: map),
        ),
      );
      await tester.pumpAndSettle();

      // Side-by-side panels and titles
      expect(find.byKey(const ValueKey<String>('seat-decks-side-by-side')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('seat-deck-lower')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('seat-deck-upper')), findsOneWidget);
      expect(find.text('Lower deck'), findsOneWidget);
      expect(find.text('Upper deck'), findsOneWidget);

      // Steering wheel only on the lower deck
      expect(find.byKey(const ValueKey<String>('steering-wheel')), findsOneWidget);

      // Price chips with exact free counts
      expect(find.text('All'), findsOneWidget);
      expect(find.text('₹800 · 2 seats'), findsOneWidget);
      expect(find.text('₹1,100 · 2 seats'), findsOneWidget);

      // Tapping ₹800 chip highlights ₹800 seats and dims ₹1,100 seats
      await tester.tap(find.byKey(const ValueKey<String>('price-chip-80000')));
      await tester.pumpAndSettle();
      final dimmedU1 = tester.widget<Opacity>(
        find.ancestor(
          of: find.byKey(const ValueKey<String>('seat-U1')),
          matching: find.byType(Opacity),
        ).first,
      );
      expect(dimmedU1.opacity, 0.3);

      // Free seats show their price
      expect(find.text('₹800'), findsWidgets);
      expect(find.text('₹1,100'), findsWidgets);

      // Legend includes all states
      for (final state in SeatTileState.values) {
        expect(find.byKey(ValueKey<String>('legend-${state.name}')), findsOneWidget);
      }

      // Women-only, booked-by-woman, and reserved-for-ladies are marked
      for (final id in <String>['L2', 'L3', 'U1']) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey<String>('seat-$id')),
            matching: find.byKey(const ValueKey<String>('seat-woman-mark')),
          ),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('booked seats cannot be tapped and do not trigger onSeatTap', (
    tester,
  ) async {
    final map = seatMapFromJson(_twoDeckFixture());
    final tapped = <String>[];
    await tester.pumpWidget(
      _host(
        width: 480,
        _InteractiveSeatHarness(map: map, tapped: tapped),
      ),
    );
    await tester.pumpAndSettle();

    // Regular booked seat L5 and booked-by-woman seat L2 ignore selection taps.
    await tester.tap(find.byKey(const ValueKey<String>('seat-L2')));
    await tester.tap(find.byKey(const ValueKey<String>('seat-L5')));
    await tester.tap(find.byKey(const ValueKey<String>('seat-L4'))); // blocked
    await tester.pumpAndSettle();
    expect(tapped, isEmpty);

    // Free seat L1 is tappable.
    await tester.tap(find.byKey(const ValueKey<String>('seat-L1')));
    await tester.pumpAndSettle();
    expect(tapped, <String>['L1']);
  });

  testWidgets(
    'narrow screen (320 px) falls back to Lower/Upper switch with 40 px tap targets',
    (tester) async {
      final map = seatMapFromJson(_twoDeckFixture());
      await tester.pumpWidget(
        _host(
          width: 320,
          _InteractiveSeatHarness(map: map),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('seat-decks-switch')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('seat-deck-lower')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('seat-deck-upper')), findsNothing);

      // Every visible seat keeps at least a 40 px hit area.
      final l1Size = tester.getSize(find.byKey(const ValueKey<String>('seat-L1')));
      expect(l1Size.width, greaterThanOrEqualTo(40));
      expect(l1Size.height, greaterThanOrEqualTo(40));

      // Switch to Upper deck.
      await tester.tap(find.text('Upper deck'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('seat-deck-upper')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('seat-deck-lower')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('bottom sheet shows operator, rating, reviews, bus type, seats and total', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        width: 400,
        SeatBookingSummary(
          operatorName: 'Asha',
          busType: 'AC Semi-sleeper',
          rating: 4.3,
          ratingCount: 3,
          summary: '2 seats · L1, U1',
          total: '₹1,900',
          onContinue: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('4.3 · 3 reviews'), findsOneWidget);
    expect(find.text('AC Semi-sleeper'), findsOneWidget);
    expect(find.text('2 seats · L1, U1'), findsOneWidget);
    expect(find.text('₹1,900'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
