import 'package:customer_app/core/ui/seat_tile.dart';
import 'package:customer_app/features/booking/models/seat_models.dart';
import 'package:customer_app/features/booking/widgets/seat_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_localization/shared_localization.dart';

import 'support/test_app.dart' show englishTranslations;

void main() {
  Widget wrap(Widget child) {
    final config = AbraLocaleConfig();
    return MaterialApp(
      supportedLocales: config.supportedLocales,
      localizationsDelegates: <LocalizationsDelegate<Object?>>[
        AbraLocalizationsDelegate(config: config, source: englishTranslations),
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Scaffold(
        body: Center(child: SizedBox(width: 400, height: 600, child: child)),
      ),
    );
  }

  testWidgets('seater, semi-sleeper and sleeper seats drawn with distinct shapes and heights', (tester) async {
    final mixedSeats = <Seat>[
      const Seat(
        id: '1A',
        deck: SeatDeck.lower,
        row: 0,
        column: 0,
        status: SeatStatus.available,
        farePaise: 80000,
        placeType: SeatPlaceType.seat,
      ),
      const Seat(
        id: '2A',
        deck: SeatDeck.lower,
        row: 1,
        column: 0,
        status: SeatStatus.available,
        farePaise: 95000,
        placeType: SeatPlaceType.semiSleeper,
      ),
      const Seat(
        id: 'B1',
        deck: SeatDeck.lower,
        row: 2,
        column: 0,
        status: SeatStatus.available,
        farePaise: 120000,
        placeType: SeatPlaceType.sleeper,
      ),
    ];

    final seatMap = SeatMap(kind: SeatLayoutKind.sleeper, seats: mixedSeats);

    await tester.pumpWidget(
      wrap(
        SeatMapPanels(
          map: seatMap,
          deck: SeatDeck.lower,
          onDeck: (_) {},
          chosenIds: const <String>[],
          currencyCode: 'INR',
          onSeatTap: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tiles = tester.widgetList<SeatTile>(find.byType(SeatTile)).toList();
    expect(tiles, hasLength(3));

    final seaterTile = tiles.firstWhere((t) => t.id == '1A');
    final semiSleeperTile = tiles.firstWhere((t) => t.id == '2A');
    final sleeperTile = tiles.firstWhere((t) => t.id == 'B1');

    expect(seaterTile.shape, SeatTileShape.seat);
    expect(semiSleeperTile.shape, SeatTileShape.semiSleeper);
    expect(sleeperTile.shape, SeatTileShape.berth);

    // Each type has distinct length matching its real shape.
    expect(semiSleeperTile.height, greaterThan(seaterTile.height));
    expect(sleeperTile.height, greaterThan(semiSleeperTile.height));
    expect(sleeperTile.height, greaterThan(sleeperTile.width));
  });

  testWidgets('price filter dims non-matching fare seats', (tester) async {
    final mixedSeats = <Seat>[
      const Seat(
        id: '1A',
        deck: SeatDeck.lower,
        row: 0,
        column: 0,
        status: SeatStatus.available,
        farePaise: 80000,
        placeType: SeatPlaceType.seat,
      ),
      const Seat(
        id: 'B1',
        deck: SeatDeck.lower,
        row: 1,
        column: 0,
        status: SeatStatus.available,
        farePaise: 120000,
        placeType: SeatPlaceType.sleeper,
      ),
    ];

    final seatMap = SeatMap(kind: SeatLayoutKind.sleeper, seats: mixedSeats);

    await tester.pumpWidget(
      wrap(
        SeatMapPanels(
          map: seatMap,
          deck: SeatDeck.lower,
          onDeck: (_) {},
          chosenIds: const <String>[],
          currencyCode: 'INR',
          onSeatTap: (_) {},
          highlightFarePaise: 120000,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Non-matching seat (₹800) should be dimmed with Opacity.
    expect(find.byType(Opacity), findsOneWidget);
    final dimmed = tester.widget<Opacity>(find.byType(Opacity));
    expect(dimmed.opacity, lessThan(1.0));
  });
}
