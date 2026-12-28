import 'package:flutter/foundation.dart';
import 'package:shared_ui/shared_ui.dart';

/// The dashboard's filters, carried in the address of the page a card opens, so that page (in the
/// pop-up and as a full page) shows the same records the card counted.
///
/// Lists that count like a card send [listFilters] to the server; reports send [reportFilters].
@immutable
class DashboardScope {
  const DashboardScope({
    required this.card,
    this.from = '',
    this.to = '',
    this.operatorId = '',
    this.operatorName = '',
    this.routeId = '',
    this.routeName = '',
    this.busType = '',
    this.busTypeName = '',
  });

  /// The scope in an address; null when the page was not opened from the dashboard.
  static DashboardScope? of(Uri uri) {
    final q = uri.queryParameters;
    final card = q[_cardParam] ?? '';
    if (card.isEmpty) return null;
    return DashboardScope(
      card: card,
      from: q['from'] ?? '',
      to: q['to'] ?? '',
      operatorId: q['operatorId'] ?? '',
      operatorName: q['operatorName'] ?? '',
      routeId: q['routeId'] ?? '',
      routeName: q['routeName'] ?? '',
      busType: q['busType'] ?? '',
      busTypeName: q['busTypeName'] ?? '',
    );
  }

  static const _cardParam = 'dashboardCard';

  /// The key of the tapped card or attention row.
  final String card;

  /// First and last India day, `yyyy-mm-dd`, both included.
  final String from;
  final String to;
  final String operatorId;
  final String operatorName;
  final String routeId;
  final String routeName;
  final String busType;
  final String busTypeName;

  /// Numbers that are always "now": the dashboard's dates do not change them.
  static const _live = <String>{'live', 'settlements', 'papers', 'kyc', 'sos', 'places', 'forgotten'};

  /// Numbers for the whole platform or the whole operator: route and bus type do not change them.
  static const _noTripFilters = <String>{'settlements', 'papers', 'kyc', 'sos', 'places'};
  static const _noFilters = <String>{'kyc', 'sos', 'places'};

  /// These filters for [card], without the ones that card does not use.
  DashboardScope forCard(String card) {
    final dated = !_live.contains(card);
    final trips = !_noTripFilters.contains(card);
    final operator = !_noFilters.contains(card);
    return DashboardScope(
      card: card,
      from: dated ? from : '',
      to: dated ? to : '',
      operatorId: operator ? operatorId : '',
      operatorName: operator ? operatorName : '',
      routeId: trips ? routeId : '',
      routeName: trips ? routeName : '',
      busType: trips ? busType : '',
      busTypeName: trips ? busTypeName : '',
    );
  }

  /// [path] (which may have its own `?type=`) with these filters in it.
  String link(String path) {
    final uri = Uri.parse(path);
    return uri
        .replace(queryParameters: <String, String>{...uri.queryParameters, ..._address})
        .toString();
  }

  Map<String, String> get _address => <String, String>{
    _cardParam: card,
    ...reportFilters,
    if (operatorName.isNotEmpty) 'operatorName': operatorName,
    if (routeName.isNotEmpty) 'routeName': routeName,
    if (busTypeName.isNotEmpty) 'busTypeName': busTypeName,
  };

  /// What a report endpoint reads.
  Map<String, String> get reportFilters => <String, String>{
    if (from.isNotEmpty) 'from': from,
    if (to.isNotEmpty) 'to': to,
    if (operatorId.isNotEmpty) 'operatorId': operatorId,
    ...tripFilters,
  };

  Map<String, String> get tripFilters => <String, String>{
    if (routeId.isNotEmpty) 'routeId': routeId,
    if (busType.isNotEmpty) 'busType': busType,
  };

  /// What a list endpoint reads to count exactly like the card.
  Map<String, String> get listFilters => <String, String>{_cardParam: card, ...reportFilters};

  /// For pages whose own Date and Operator filters are filled in: only what those cannot say.
  Map<String, String> get extraFilters => <String, String>{_cardParam: card, ...tripFilters};

  DashboardScope copyWith({
    String? from,
    String? to,
    String? operatorId,
    String? operatorName,
    String? routeId,
    String? routeName,
    String? busType,
    String? busTypeName,
  }) => DashboardScope(
    card: card,
    from: from ?? this.from,
    to: to ?? this.to,
    operatorId: operatorId ?? this.operatorId,
    operatorName: operatorName ?? this.operatorName,
    routeId: routeId ?? this.routeId,
    routeName: routeName ?? this.routeName,
    busType: busType ?? this.busType,
    busTypeName: busTypeName ?? this.busTypeName,
  );

  /// "1 Dec 2026 – 26 Dec 2026", or one day; empty without dates.
  String get days => dashboardDays(from, to);

  /// The filters in words, for the chips every page shows under its filter bar. A page that has
  /// its own chip for the days or the operator leaves that one out here.
  List<AbraFilterChipData> chips({bool showDays = true, bool showOperator = true, bool showRoute = true}) =>
      <AbraFilterChipData>[
        AbraFilterChipData('From the dashboard', _cardNames[card] ?? 'Same filters'),
        if (showDays && days.isNotEmpty) AbraFilterChipData('Period', days),
        if (showOperator && operatorId.isNotEmpty)
          AbraFilterChipData('Operator', operatorName.isEmpty ? operatorId : operatorName),
        if (showRoute && routeId.isNotEmpty)
          AbraFilterChipData('Route', routeName.isEmpty ? routeId : routeName),
        if (busType.isNotEmpty)
          AbraFilterChipData('Bus type', busTypeName.isEmpty ? busType : busTypeName),
      ];

  static const _cardNames = <String, String>{
    'bookings': 'Paid bookings, not cancelled in full',
    'gross': 'Sales after refunds',
    'commission': 'Commission earned',
    'operators': 'Operators with bookings',
    'trips': 'Trips that left, not cancelled',
    'live': 'Buses live now',
    'refunds': 'Refunds pending',
    'occupancy': 'Average occupancy',
    'rating': 'Customer rating',
    'payments': 'Failed payments',
    'settlements': 'Settlements to approve',
    'papers': 'Documents expiring in 14 days',
    'kyc': 'KYC waiting for review',
    'sos': 'Open SOS alerts',
    'places': 'Place requests',
    'forgotten': 'Never started or ended',
    'routes': 'Top routes',
  };

  @override
  bool operator ==(Object other) =>
      other is DashboardScope && mapEquals(other._address, _address);

  @override
  int get hashCode => Object.hashAll(_address.entries.map((e) => '${e.key}=${e.value}'));
}

const _months = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', //
];

/// Two India days (`yyyy-mm-dd`) as people read them.
String dashboardDays(String from, String to) {
  String day(String ymd) {
    final d = DateTime.tryParse(ymd);
    return d == null ? ymd : '${d.day} ${_months[d.month - 1]} ${d.year}';
  }

  if (from.isEmpty) return to.isEmpty ? '' : 'Until ${day(to)}';
  if (to.isEmpty || to == from) return day(from);
  return '${day(from)} – ${day(to)}';
}
