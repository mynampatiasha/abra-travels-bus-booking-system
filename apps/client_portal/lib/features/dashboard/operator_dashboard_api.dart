import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_models/shared_models.dart';

import '../../app/providers.dart';
import 'dashboard_data.dart';

/// GET /client/dashboard (master plan E.1): the operator's own numbers, counted by the backend.
final operatorDashboardProvider = FutureProvider.autoDispose<JsonMap>((
  ref,
) async {
  final response = await ref
      .watch(appDependenciesProvider)
      .apiClient
      .get('client/dashboard');
  final data = response.data;
  return data is Map ? asJsonMap(data) : const <String, Object?>{};
});

/// GET /client/dashboard/rows for one period (key from [DashboardFilters.periodKey]): the rows
/// every card, chart and pop-up of the dashboard is added up from.
final dashboardRowsProvider = FutureProvider.autoDispose.family<DashboardRows, String>((
  ref,
  key,
) async {
  final response = await ref
      .watch(appDependenciesProvider)
      .apiClient
      .get('client/dashboard/rows', query: periodQuery(key));
  return DashboardRows.fromJson(response.data);
});

List<JsonMap> listOf(JsonMap? json, String key) => <JsonMap>[
  for (final item
      in (json?[key] is List ? json![key]! as List : const <Object?>[]))
    if (item is Map) asJsonMap(item),
];

/// One number card by key, written for the page ("—" while loading or when there is no data).
String cardText(JsonMap? json, String key) {
  final card = listOf(json, 'cards').where((c) => c['key'] == key).firstOrNull;
  final value = card?['value'];
  if (card == null || value is! num) return '—';
  return switch (card['unit']) {
    'paise' => _rupees(value),
    'percent' => '$value%',
    'rating' => '${value.toStringAsFixed(1)} / 5',
    _ => '$value',
  };
}

String _rupees(num paise) {
  final whole = (paise ~/ 100).toString();
  final buffer = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    final left = whole.length - i;
    buffer.write(whole[i]);
    if (left > 1 && (left == 4 || (left > 4 && (left - 4) % 2 == 0))) {
      buffer.write(',');
    }
  }
  return '₹$buffer';
}
