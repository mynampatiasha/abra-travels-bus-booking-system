import 'package:flutter/foundation.dart';

import '../../core/widgets/portal_filter_bar.dart';
import 'dashboard_data.dart';

/// The dashboard's filters, carried in the address of the page a card opens, so the page shows the
/// same records the card counted. Lists send [listFilters] to the server.
@immutable
class PortalDashboardScope {
  const PortalDashboardScope({
    required this.card,
    this.from = '',
    this.to = '',
    this.routeId = '',
    this.routeName = '',
    this.busId = '',
    this.busName = '',
    this.seatType = '',
  });

  /// The filters [view] shows, without the ones the card [card] does not use.
  factory PortalDashboardScope.ofView(String card, DashboardView view) {
    final f = view.filters;
    final dated = const <String>{'bookings', 'fare', 'occupancy', 'rating'}.contains(card);
    final byRoute = dated || card == 'upcoming';
    final byBus = card != 'captains';
    final bySeat = card == 'bookings' || card == 'fare';
    String name(List<Option> options, String? value) =>
        options.where((o) => o.value == value).firstOrNull?.label ?? '';
    return PortalDashboardScope(
      card: card,
      from: dated ? view.rows.fromDay ?? '' : '',
      to: dated ? view.rows.toDay : '',
      routeId: byRoute ? f.routeId ?? '' : '',
      routeName: byRoute ? name(view.routeOptions, f.routeId) : '',
      busId: byBus ? f.busId ?? '' : '',
      busName: byBus ? name(view.busOptions, f.busId) : '',
      seatType: bySeat ? f.seatType ?? '' : '',
    );
  }

  /// The scope in an address; null when the page was not opened from the dashboard.
  static PortalDashboardScope? of(Uri uri) {
    final q = uri.queryParameters;
    final card = q[_cardParam] ?? '';
    if (card.isEmpty) return null;
    return PortalDashboardScope(
      card: card,
      from: q['from'] ?? '',
      to: q['to'] ?? '',
      routeId: q['routeId'] ?? '',
      routeName: q['routeName'] ?? '',
      busId: q['busId'] ?? '',
      busName: q['busName'] ?? '',
      seatType: q['seatType'] ?? '',
    );
  }

  static const _cardParam = 'dashboardCard';

  final String card;

  /// First and last India day, `yyyy-mm-dd`, both included. No [from]: all time.
  final String from;
  final String to;
  final String routeId;
  final String routeName;
  final String busId;
  final String busName;
  final String seatType;

  /// What a list endpoint reads to count exactly like the card.
  Map<String, String> get listFilters => <String, String>{
    _cardParam: card,
    if (from.isNotEmpty) 'from': from,
    if (to.isNotEmpty) 'to': to,
    if (routeId.isNotEmpty) 'routeId': routeId,
    if (busId.isNotEmpty) 'busId': busId,
    if (seatType.isNotEmpty) 'seatType': seatType,
  };

  /// [listFilters] without [names]: for a page that has those as filters of its own.
  Map<String, String> listFiltersWithout(Set<String> names) =>
      Map<String, String>.of(listFilters)..removeWhere((key, _) => names.contains(key));

  String link(String path) => Uri(
    path: path,
    queryParameters: <String, String>{
      ...listFilters,
      if (routeName.isNotEmpty) 'routeName': routeName,
      if (busName.isNotEmpty) 'busName': busName,
    },
  ).toString();

  /// These filters as the dashboard's own, for a page that adds up the same rows.
  DashboardFilters get dashboardFilters => DashboardFilters(
    period: from.isEmpty ? 'all' : 'custom',
    from: from.isEmpty ? null : from,
    to: from.isEmpty ? null : to,
    routeId: routeId.isEmpty ? null : routeId,
    busId: busId.isEmpty ? null : busId,
    seatType: seatType.isEmpty ? null : seatType,
  );

  String get days {
    if (to.isEmpty) return '';
    if (from.isEmpty) return 'All time';
    return from == to ? dayLabel(from) : '${dayLabel(from)} to ${dayLabel(to)}';
  }

  /// The filters in words, for the chips under the page's filter bar.
  List<PortalFilterChipData> chips({bool showDays = true, bool showRoute = true, bool showBus = true}) =>
      <PortalFilterChipData>[
        PortalFilterChipData('From the dashboard', _cardNames[card] ?? 'Same filters'),
        if (showDays && days.isNotEmpty) PortalFilterChipData('Period', days),
        if (showRoute && routeId.isNotEmpty)
          PortalFilterChipData('Route', routeName.isEmpty ? routeId : routeName),
        if (showBus && busId.isNotEmpty) PortalFilterChipData('Bus', busName.isEmpty ? busId : busName),
        if (seatType.isNotEmpty) PortalFilterChipData('Seat type', seatType),
      ];

  static const _cardNames = <String, String>{
    'bookings': 'Paid bookings',
    'fare': 'Your fare',
    'occupancy': 'Trips that left, not cancelled',
    'upcoming': 'On sale, next 7 days',
    'forgotten': 'Never started or ended',
    'buses': 'Active buses',
    'live': 'Buses live now',
    'captains': 'Captains on duty now',
    'rating': 'Customer rating',
  };

  @override
  bool operator ==(Object other) =>
      other is PortalDashboardScope &&
      mapEquals(other.listFilters, listFilters) &&
      other.routeName == routeName &&
      other.busName == busName;

  @override
  int get hashCode => Object.hash(card, from, to, routeId, busId, seatType);
}
