import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';

/// A choice in a list page's filter: the id sent to the server, the words
/// people see.
typedef FilterOption = ({String id, String label});

List<Map<String, dynamic>> _rowsOf(Object? data) {
  final rows = data is List
      ? data
      : (data is Map && data['items'] is List ? data['items'] as List : const <Object?>[]);
  return <Map<String, dynamic>>[
    for (final row in rows)
      if (row is Map<String, dynamic>) row,
  ];
}

/// The operator's routes, for a Route filter. Read-only; empty when the list
/// cannot be read (the filter then offers only "All routes").
final portalRouteOptionsProvider = FutureProvider.autoDispose<List<FilterOption>>((ref) async {
  try {
    final client = ref.watch(appDependenciesProvider).apiClient;
    final res = await client.get('client/routes', query: {'pageSize': 100});
    return <FilterOption>[
      for (final r in _rowsOf(res.data))
        if (r['id'] is String) (id: r['id'] as String, label: r['name'] as String? ?? 'Route'),
    ];
  } catch (_) {
    return const <FilterOption>[];
  }
});

/// The operator's buses (any status), for a Bus filter.
final portalBusOptionsProvider = FutureProvider.autoDispose<List<FilterOption>>((ref) async {
  try {
    final client = ref.watch(appDependenciesProvider).apiClient;
    final res = await client.get('client/buses', query: {'pageSize': 100});
    return <FilterOption>[
      for (final b in _rowsOf(res.data))
        if (b['id'] is String)
          (id: b['id'] as String, label: '${b['registrationNumber'] ?? b['name'] ?? 'Bus'}'),
    ];
  } catch (_) {
    return const <FilterOption>[];
  }
});

/// The label of [id] among [options], or [id] itself if it is not there.
String filterOptionLabel(List<FilterOption> options, String id) {
  for (final o in options) {
    if (o.id == id) return o.label;
  }
  return id;
}
