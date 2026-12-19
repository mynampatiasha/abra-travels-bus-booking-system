import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_network/shared_network.dart';

import '../../../app/providers.dart';
import '../models/seat_models.dart';

/// Where the seats of a trip come from. Screens depend on this interface only.
abstract interface class SeatRepository {
  /// The layout, availability and fares of every seat of [tripId].
  Future<SeatMap> seatMap(String tripId, {SeatLayoutKind? layoutHint});
}

/// Backend: `GET /trips/:tripId/seats` (public, no token). A hold that has
/// run out shows its seat as free; a seat held or sold to someone else is
/// `BOOKED`.
class ApiSeatRepository implements SeatRepository {
  ApiSeatRepository(this._client);

  final ApiClient _client;

  @override
  Future<SeatMap> seatMap(String tripId, {SeatLayoutKind? layoutHint}) async {
    final response = await _client.get(
      'trips/${Uri.encodeComponent(tripId)}/seats',
      authenticated: false,
    );
    return response.decodeObject(seatMapFromJson);
  }
}

/// The seat map as the backend sends it. When the trip has an operator
/// layout that names every seat (`layout` on the map and on each seat), the
/// seats are placed where the operator drew them; otherwise on the derived
/// `row` / `column`.
SeatMap seatMapFromJson(JsonMap json) {
  final raw = json['seats'];
  final berthType = '${json['berthType'] ?? ''}';
  final items = <JsonMap>[
    if (raw is List)
      for (final item in raw)
        if (item is Map) asJsonMap(item),
  ];
  final shape = json['layout'];
  final useLayout =
      shape is Map && items.isNotEmpty && items.every((i) => i['layout'] is Map);
  final rating = json['operatorRating'];
  return SeatMap(
    kind: SeatLayoutKind.fromBerthType(berthType),
    berthType: berthType,
    aisleAfterColumn: (json['aisleAfterColumn'] as num?)?.toInt() ?? 1,
    aisleColumns: useLayout ? _perDeck(shape['aisleColumns'], _columnSet) : null,
    deckColumns: useLayout ? _perDeck(shape['columns'], _count) : null,
    operatorRating: rating is Map ? (rating['average'] as num?)?.toDouble() : null,
    operatorRatingCount:
        rating is Map ? (rating['count'] as num?)?.toInt() ?? 0 : 0,
    seats: <Seat>[
      for (final item in items)
        _seatFromJson(item, berthType: berthType, useLayout: useLayout),
    ],
  );
}

Map<SeatDeck, T> _perDeck<T>(Object? value, T Function(Object?) read) =>
    <SeatDeck, T>{
      if (value is Map) ...<SeatDeck, T>{
        SeatDeck.lower: read(value['LOWER']),
        SeatDeck.upper: read(value['UPPER']),
      },
    };

Set<int> _columnSet(Object? value) => <int>{
  if (value is List)
    for (final column in value)
      if (column is num) column.toInt(),
};

int _count(Object? value) => value is num ? value.toInt() : 0;

SeatDeck _deckOf(Object? value) =>
    '$value'.toUpperCase() == 'UPPER' ? SeatDeck.upper : SeatDeck.lower;

Seat _seatFromJson(
  JsonMap json, {
  required String berthType,
  required bool useLayout,
}) {
  final layout = useLayout ? asJsonMap(json['layout']! as Map) : null;
  return Seat(
    id: '${json['id'] ?? json['seatNumber'] ?? ''}',
    deck: _deckOf(layout?['deck'] ?? json['deck']),
    row: ((layout ?? json)['row'] as num?)?.toInt() ?? 0,
    column: ((layout ?? json)['column'] as num?)?.toInt() ?? 0,
    placeType: SeatPlaceType.from(
      '${layout?['type'] ?? json['type'] ?? json['seatType'] ?? ''}',
      berthType: berthType,
    ),
    status: switch ('${json['status']}'.toUpperCase()) {
      'AVAILABLE' => SeatStatus.available,
      'LADIES_ONLY' || 'LADIES' => SeatStatus.ladiesOnly,
      'BLOCKED' => SeatStatus.blocked,
      _ => SeatStatus.booked,
    },
    farePaise: ((json['pricePaise'] ?? json['farePaise']) as num?)?.toInt() ?? 0,
    bookedByWoman: json['bookedByWoman'] == true,
    reservedForLadies: layout?['reservedForLadies'] == true,
  );
}

final seatRepositoryProvider = Provider<SeatRepository>(
  (ref) => ApiSeatRepository(ref.watch(appDependenciesProvider).apiClient),
);
