import 'dart:ui' show Color;

import 'dashboard_colors.dart';

/*
 * The partner dashboard's data and maths. Everything on the dashboard (the 8 cards, the 6 charts
 * and the card pop-ups) is added up here from ONE set of filtered rows, so they always agree.
 *
 * The rows come from GET /client/dashboard/rows (backend reports/dashboard_client_manage.service.ts):
 * the backend splits each booking's money with the settlement rule of the Earnings page
 *   gross = your fare + Abra commission + refunds you bore
 * and puts every date in India days (Asia/Kolkata), like the rest of the app. Nothing here
 * estimates a number: where there is no data the value is null and the page shows "–".
 */

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.map((k, e) => MapEntry('$k', e)) : const <String, Object?>{};
List<Map<String, Object?>> _list(Object? v) =>
    v is List ? [for (final e in v) if (e is Map) _map(e)] : const [];
String _s(Object? v) => v == null ? '' : '$v';
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
bool _b(Object? v) => v == true;

class DashBooking {
  const DashBooking({
    required this.id,
    required this.pnr,
    required this.bookedAt,
    required this.day,
    required this.tripId,
    required this.tripCode,
    required this.routeId,
    required this.route,
    required this.busId,
    required this.busReg,
    required this.seatType,
    required this.seats,
    required this.cancelledSeats,
    required this.status,
    required this.statusLabel,
    required this.grossPaise,
    required this.commissionPaise,
    required this.refundBorePaise,
    required this.yourFarePaise,
    required this.refundedByAbraPaise,
  });

  factory DashBooking.fromJson(Map<String, Object?> j) => DashBooking(
    id: _s(j['id']),
    pnr: _s(j['pnr']),
    bookedAt: _s(j['bookedAt']),
    day: _s(j['day']),
    tripId: _s(j['tripId']),
    tripCode: _s(j['tripCode']),
    routeId: _s(j['routeId']),
    route: _s(j['route']),
    busId: _s(j['busId']),
    busReg: _s(j['busReg']),
    seatType: _s(j['seatType']).isEmpty ? 'Unknown' : _s(j['seatType']),
    seats: _i(j['seats']),
    cancelledSeats: _i(j['cancelledSeats']),
    status: _s(j['status']),
    statusLabel: _s(j['statusLabel']),
    grossPaise: _i(j['grossPaise']),
    commissionPaise: _i(j['commissionPaise']),
    refundBorePaise: _i(j['refundBorePaise']),
    yourFarePaise: _i(j['yourFarePaise']),
    refundedByAbraPaise: _i(j['refundedByAbraPaise']),
  );

  final String id, pnr, bookedAt, day, tripId, tripCode, routeId, route, busId, busReg, seatType;
  final int seats, cancelledSeats;
  final String status, statusLabel;
  final int grossPaise, commissionPaise, refundBorePaise, yourFarePaise, refundedByAbraPaise;
}

class DashTrip {
  const DashTrip({
    required this.id,
    required this.tripCode,
    required this.departureAt,
    required this.day,
    required this.routeId,
    required this.route,
    required this.busId,
    required this.busReg,
    required this.seatType,
    required this.status,
    required this.seatsTotal,
    required this.seatsBooked,
    required this.captainId,
    required this.captainName,
  });

  factory DashTrip.fromJson(Map<String, Object?> j) => DashTrip(
    id: _s(j['id']),
    tripCode: _s(j['tripCode']),
    departureAt: _s(j['departureAt']),
    day: _s(j['day']),
    routeId: _s(j['routeId']),
    route: _s(j['route']),
    busId: _s(j['busId']),
    busReg: _s(j['busReg']),
    seatType: _s(j['seatType']),
    status: _s(j['status']),
    seatsTotal: _i(j['seatsTotal']),
    seatsBooked: _i(j['seatsBooked']),
    captainId: j['captainId'] == null ? null : _s(j['captainId']),
    captainName: j['captainName'] == null ? null : _s(j['captainName']),
  );

  final String id, tripCode, departureAt, day, routeId, route, busId, busReg, seatType, status;
  final int seatsTotal, seatsBooked;
  final String? captainId, captainName;

  bool get hasCaptain => captainId != null && captainId!.isNotEmpty;

  /// Sold share of this trip, 1 decimal (seats booked as the trip counts them).
  double get occupancy => pct1(seatsBooked, seatsTotal) ?? 0;
}

class DashBus {
  const DashBus(this.id, this.reg, this.name, this.status, this.active, this.liveNow);
  factory DashBus.fromJson(Map<String, Object?> j) => DashBus(
    _s(j['id']),
    _s(j['reg']),
    _s(j['name']),
    _s(j['status']),
    _b(j['active']),
    _b(j['liveNow']),
  );
  final String id, reg, name, status;
  final bool active, liveNow;
}

class DashCaptain {
  const DashCaptain(this.id, this.name, this.status, this.onDuty);
  factory DashCaptain.fromJson(Map<String, Object?> j) =>
      DashCaptain(_s(j['id']), _s(j['name']), _s(j['status']), _b(j['onDuty']));
  final String id, name, status;
  final bool onDuty;
}

class DashRating {
  const DashRating(this.id, this.day, this.tripId, this.tripCode, this.routeId, this.busId, this.stars);
  factory DashRating.fromJson(Map<String, Object?> j) => DashRating(
    _s(j['id']),
    _s(j['day']),
    _s(j['tripId']),
    _s(j['tripCode']),
    _s(j['routeId']),
    _s(j['busId']),
    _i(j['stars']),
  );
  final String id, day, tripId, tripCode, routeId, busId;
  final int stars;
}

/// What GET /client/dashboard/rows returns for one period.
class DashboardRows {
  const DashboardRows({
    required this.today,
    required this.periodKey,
    required this.fromDay,
    required this.toDay,
    required this.tooMany,
    required this.bookings,
    required this.trips,
    required this.upcoming,
    required this.buses,
    required this.captains,
    required this.ratings,
  });

  factory DashboardRows.fromJson(Object? json) {
    final j = _map(json);
    final period = _map(j['period']);
    return DashboardRows(
      today: _s(j['today']),
      periodKey: _s(period['key']),
      fromDay: period['fromDay'] == null ? null : _s(period['fromDay']),
      toDay: _s(period['toDay']).isEmpty ? _s(j['today']) : _s(period['toDay']),
      tooMany: _b(j['tooMany']),
      bookings: [for (final r in _list(j['bookings'])) DashBooking.fromJson(r)],
      trips: [for (final r in _list(j['trips'])) DashTrip.fromJson(r)],
      upcoming: [for (final r in _list(j['upcoming'])) DashTrip.fromJson(r)],
      buses: [for (final r in _list(j['buses'])) DashBus.fromJson(r)],
      captains: [for (final r in _list(j['captains'])) DashCaptain.fromJson(r)],
      ratings: [for (final r in _list(j['ratings'])) DashRating.fromJson(r)],
    );
  }

  final String today, periodKey, toDay;
  final String? fromDay;
  final bool tooMany;
  final List<DashBooking> bookings;
  final List<DashTrip> trips, upcoming;
  final List<DashBus> buses;
  final List<DashCaptain> captains;
  final List<DashRating> ratings;
}

/* ---------------------------------- filters ---------------------------------- */

const periodLabels = <String, String>{
  'today': 'Today',
  '7d': 'Last 7 days',
  '30d': 'Last 30 days',
  'all': 'All time',
  'custom': 'Custom range',
};

/// The filters at the top of the dashboard. Period is asked of the server; route, bus and seat
/// type are applied here to the rows of that period.
class DashboardFilters {
  const DashboardFilters({
    this.period = '30d',
    this.from,
    this.to,
    this.routeId,
    this.busId,
    this.seatType,
  });

  static const defaults = DashboardFilters();

  final String period;

  /// Custom range, India days YYYY-MM-DD.
  final String? from, to;
  final String? routeId, busId, seatType;

  bool get isDefault => this == defaults;

  DashboardFilters copyWith({
    String? period,
    String? from,
    String? to,
    String? Function()? routeId,
    String? Function()? busId,
    String? Function()? seatType,
  }) => DashboardFilters(
    period: period ?? this.period,
    from: from ?? this.from,
    to: to ?? this.to,
    routeId: routeId == null ? this.routeId : routeId(),
    busId: busId == null ? this.busId : busId(),
    seatType: seatType == null ? this.seatType : seatType(),
  );

  /// The query of GET /client/dashboard/rows, as one stable text (the provider key).
  String get periodKey => period == 'custom' && from != null && to != null
      ? 'custom|$from|$to'
      : (period == 'custom' ? '30d' : period);

  @override
  bool operator ==(Object other) =>
      other is DashboardFilters &&
      other.period == period &&
      other.from == from &&
      other.to == to &&
      other.routeId == routeId &&
      other.busId == busId &&
      other.seatType == seatType;

  @override
  int get hashCode => Object.hash(period, from, to, routeId, busId, seatType);
}

/// The server query for a provider key made by [DashboardFilters.periodKey].
Map<String, Object?> periodQuery(String key) {
  final parts = key.split('|');
  if (parts.first == 'custom' && parts.length == 3) {
    return <String, Object?>{'period': 'custom', 'from': parts[1], 'to': parts[2]};
  }
  return <String, Object?>{'period': parts.first};
}

/* ---------------------------------- chart data ---------------------------------- */

class Slice {
  const Slice(this.label, this.value, this.color);
  final String label;
  final num value;
  final Color color;
}

class Point {
  const Point(this.label, this.value);
  final String label;
  final num value;
}

class Option {
  const Option(this.value, this.label);
  final String value, label;
}

/* ---------------------------------- the view ---------------------------------- */

/// Everything the dashboard shows, added up from the rows the filters leave.
class DashboardView {
  DashboardView(this.rows, this.filters) {
    final f = filters;
    bool routeOk(String routeId) => f.routeId == null || routeId == f.routeId;
    bool busOk(String busId) => f.busId == null || busId == f.busId;

    bookings = [
      for (final b in rows.bookings)
        if (routeOk(b.routeId) && busOk(b.busId) && (f.seatType == null || b.seatType == f.seatType)) b,
    ];
    trips = [for (final t in rows.trips) if (routeOk(t.routeId) && busOk(t.busId)) t];
    upcoming = [for (final t in rows.upcoming) if (routeOk(t.routeId) && busOk(t.busId)) t];
    buses = [for (final b in rows.buses) if (busOk(b.id)) b];
    captains = rows.captains;
    ratings = [for (final r in rows.ratings) if (routeOk(r.routeId) && busOk(r.busId)) r];

    // colours by seat type over the whole period, so a seat type keeps its colour under any filter
    seatTypeColors = CategoryColors([
      ...rows.bookings.map((b) => b.seatType),
      ...rows.trips.map((t) => t.seatType),
      ...rows.upcoming.map((t) => t.seatType),
    ]);
  }

  final DashboardRows rows;
  final DashboardFilters filters;

  late final List<DashBooking> bookings;
  late final List<DashTrip> trips, upcoming;
  late final List<DashBus> buses;
  late final List<DashCaptain> captains;
  late final List<DashRating> ratings;
  late final CategoryColors seatTypeColors;

  // ---- totals ----
  int get bookingCount => bookings.length;
  int get seatCount => _sum(bookings, (b) => b.seats);
  int get grossPaise => _sum(bookings, (b) => b.grossPaise);
  int get commissionPaise => _sum(bookings, (b) => b.commissionPaise);
  int get refundBorePaise => _sum(bookings, (b) => b.refundBorePaise);
  int get yourFarePaise => _sum(bookings, (b) => b.yourFarePaise);
  int get refundedByAbraPaise => _sum(bookings, (b) => b.refundedByAbraPaise);

  int get seatsTotal => _sum(trips, (t) => t.seatsTotal);
  int get seatsSold => _sum(trips, (t) => t.seatsBooked);

  /// Average occupancy of the trips that ran (sold seats / seats), 1 decimal; null with no trips.
  double? get occupancy => pct1(seatsSold, seatsTotal);

  int get upcomingCount => upcoming.length;
  int get activeBuses => buses.where((b) => b.active).length;
  int get liveBuses => buses.where((b) => b.liveNow).length;
  int get captainsOnDuty => captains.where((c) => c.onDuty).length;
  int get tripsWithCaptain => trips.where((t) => t.hasCaptain).length;

  /// Average stars, 1 decimal; null when nobody rated.
  double? get rating => ratings.isEmpty
      ? null
      : (_sum(ratings, (r) => r.stars) / ratings.length * 10).round() / 10;

  // ---- days of the period ----
  List<String> get days {
    var first = rows.fromDay;
    if (first == null) {
      final all = <String>[
        ...rows.bookings.map((b) => b.day),
        ...rows.trips.map((t) => t.day),
        ...rows.ratings.map((r) => r.day),
      ].where((d) => d.isNotEmpty).toList()
        ..sort();
      first = all.isEmpty ? rows.toDay : all.first;
    }
    return daysBetween(first, rows.toDay);
  }

  // ---- chart series ----
  List<Point> get bookingsPerDay => [
    for (final d in days) Point(dayLabel(d), bookings.where((b) => b.day == d).length),
  ];

  List<Point> get farePerDay => [
    for (final d in days)
      Point(dayLabel(d), _sum(bookings.where((b) => b.day == d), (b) => b.yourFarePaise)),
  ];

  /// Where the gross sales went: the 3 parts add up to [grossPaise].
  List<Slice> get grossSplit => [
    Slice('Your fare', yourFarePaise, DashboardColors.blue),
    Slice('Abra commission', commissionPaise, DashboardColors.orange),
    Slice('Refunds you bore', refundBorePaise, DashboardColors.aqua),
  ];

  /// Bookings by seat type (each booking counted once); slices add up to [bookingCount].
  List<Slice> get bookingsBySeatType {
    final counts = <String, int>{};
    for (final b in bookings) {
      final k = seatTypeColors.bucketOf(b.seatType);
      counts[k] = (counts[k] ?? 0) + 1;
    }
    final keys = counts.keys.toList()
      ..sort((a, b) => a == CategoryColors.other ? 1 : (b == CategoryColors.other ? -1 : a.compareTo(b)));
    return [for (final k in keys) Slice(k, counts[k]!, seatTypeColors.colorOf(k))];
  }

  List<Point> get occupancyPerTrip => [for (final t in trips) Point(t.tripCode, t.occupancy)];

  List<Slice> get seatsSoldSplit => [
    Slice('Sold', seatsSold, DashboardColors.blue),
    Slice('Empty seats', seatsTotal - seatsSold, DashboardColors.neutral),
  ];

  List<Slice> get captainAssigned => [
    Slice('Captain assigned', tripsWithCaptain, DashboardColors.blue),
    Slice('No captain', trips.length - tripsWithCaptain, DashboardColors.orange),
  ];

  List<Slice> get upcomingCaptain {
    final yes = upcoming.where((t) => t.hasCaptain).length;
    return [
      Slice('Captain assigned', yes, DashboardColors.blue),
      Slice('No captain', upcoming.length - yes, DashboardColors.orange),
    ];
  }

  List<Point> get upcomingPerDay {
    final ds = daysBetween(rows.today, addDays(rows.today, 7));
    return [for (final d in ds) Point(dayLabel(d), upcoming.where((t) => t.day == d).length)];
  }

  List<Point> get tripsPerBus => [
    for (final b in buses) Point(b.reg, trips.where((t) => t.busId == b.id).length),
  ];

  List<Point> get tripsPerCaptain => [
    for (final c in captains) Point(c.name, trips.where((t) => t.captainId == c.id).length),
  ];

  List<Slice> get ratingsByStars => [
    for (var s = 5; s >= 1; s--)
      Slice('$s star${s == 1 ? '' : 's'}', ratings.where((r) => r.stars == s).length, DashboardColors.seriesAt(5 - s)),
  ];

  List<Point> get ratingsPerDay => [
    for (final d in days) Point(dayLabel(d), ratings.where((r) => r.day == d).length),
  ];

  // ---- filter options (from the period's rows, before filtering) ----
  List<Option> get routeOptions {
    final m = <String, String>{};
    for (final b in rows.bookings) {
      if (b.routeId.isNotEmpty) m[b.routeId] = b.route;
    }
    for (final t in [...rows.trips, ...rows.upcoming]) {
      if (t.routeId.isNotEmpty) m[t.routeId] = t.route;
    }
    final list = [for (final e in m.entries) Option(e.key, e.value)]
      ..sort((a, b) => a.label.compareTo(b.label));
    return list;
  }

  List<Option> get busOptions {
    final m = <String, String>{for (final b in rows.buses) b.id: b.reg};
    for (final b in rows.bookings) {
      if (b.busId.isNotEmpty) m.putIfAbsent(b.busId, () => b.busReg);
    }
    for (final t in [...rows.trips, ...rows.upcoming]) {
      if (t.busId.isNotEmpty) m.putIfAbsent(t.busId, () => t.busReg);
    }
    final list = [for (final e in m.entries) Option(e.key, e.value)]
      ..sort((a, b) => a.label.compareTo(b.label));
    return list;
  }

  List<Option> get seatTypeOptions {
    final set = <String>{
      ...rows.bookings.map((b) => b.seatType),
      ...rows.trips.map((t) => t.seatType),
      ...rows.upcoming.map((t) => t.seatType),
    }..removeWhere((s) => s.isEmpty);
    final list = set.toList()..sort();
    return [for (final s in list) Option(s, s)];
  }

  /// "Last 30 days · All routes · All buses · All seat types".
  String filterText() {
    String nameOf(List<Option> o, String? v, String all) =>
        v == null ? all : (o.where((x) => x.value == v).firstOrNull?.label ?? v);
    return [
      periodName(filters, rows, capital: true),
      nameOf(routeOptions, filters.routeId, 'All routes'),
      nameOf(busOptions, filters.busId, 'All buses'),
      nameOf(seatTypeOptions, filters.seatType, 'All seat types'),
    ].join(' · ');
  }
}

/* ---------------------------------- helpers ---------------------------------- */

int _sum<T>(Iterable<T> items, int Function(T) f) => items.fold(0, (s, x) => s + f(x));

/// a / b as a percentage with one decimal (2 of 168 = 1.2); null when b is 0.
double? pct1(int a, int b) => b <= 0 ? null : (a / b * 1000).round() / 10;

/// "1.2%", "100%", or "–".
String pctText(double? p) {
  if (p == null) return '–';
  return p == p.roundToDouble() ? '${p.toInt()}%' : '${p.toStringAsFixed(1)}%';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "2026-12-07" → "7 Dec".
String dayLabel(String day) {
  final d = DateTime.tryParse(day);
  return d == null ? day : '${d.day} ${_months[d.month - 1]}';
}

String addDays(String day, int n) {
  final d = DateTime.parse('${day}T00:00:00Z').add(Duration(days: n));
  return d.toIso8601String().substring(0, 10);
}

List<String> daysBetween(String first, String last) {
  if (first.isEmpty || last.isEmpty || first.compareTo(last) > 0) return [if (last.isNotEmpty) last];
  final out = <String>[];
  for (var d = first; d.compareTo(last) <= 0; d = addDays(d, 1)) {
    out.add(d);
  }
  return out;
}

/// The period in words: "last 30 days", "today", "7 Dec to 9 Dec".
String periodName(DashboardFilters f, DashboardRows? rows, {bool capital = false}) {
  final String text;
  if (f.period == 'custom' && f.from != null && f.to != null) {
    text = '${dayLabel(f.from!)} to ${dayLabel(f.to!)}';
  } else {
    final base = periodLabels[f.period] ?? 'Last 30 days';
    text = capital ? base : base.toLowerCase();
  }
  return text;
}

/// Rupees from paise with Indian grouping: ₹1,760 (paise shown only when there are any).
String inr(num paise) {
  final negative = paise < 0;
  final abs = paise.abs().round();
  final whole = (abs ~/ 100).toString();
  final rest = abs % 100;
  final buf = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    final left = whole.length - i;
    buf.write(whole[i]);
    if (left > 1 && (left == 4 || (left > 4 && (left - 4) % 2 == 0))) buf.write(',');
  }
  final paiseText = rest == 0 ? '' : '.${rest.toString().padLeft(2, '0')}';
  return '${negative ? '-' : ''}₹$buf$paiseText';
}
