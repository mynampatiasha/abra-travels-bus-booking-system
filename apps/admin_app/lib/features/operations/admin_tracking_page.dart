import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../dashboard/dashboard_scope.dart';
import 'live_buses_map.dart';

/// Every running trip. A failed request is an error, not an empty list.
final adminTrackingTripsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, DashboardScope?>((ref, scope) async {
  final client = ref.watch(appDependenciesProvider).apiClient;
  final res = await client.get(
    'admin/tracking/trips',
    query: scope?.reportFilters ?? const <String, String>{},
  );
  final data = res.data;
  final list = data is List ? data : (data is Map ? data['trips'] as List? : null) ?? const [];
  return list.map((e) {
    final trip = Map<String, dynamic>.from(e as Map);
    trip['status'] ??= trip['state'] ?? 'SIGNAL_LOST';
    return trip;
  }).toList();
});

/// A position came lately (the dashboard's "Buses live now").
bool _hasSignal(Map<String, dynamic> trip) =>
    trip['hasPosition'] != false && trip['state'] != 'OFFLINE' && trip['status'] != 'SIGNAL_LOST';

const _statusLabels = <String, String>{
  'LIVE': 'Live',
  'DELAYED': 'Delayed',
  'SIGNAL_LOST': 'Signal lost',
};

Color _statusColor(Object? status) => switch (status) {
  'LIVE' => AbraColors.teal,
  'DELAYED' => AbraColors.orange,
  _ => AbraColors.danger,
};

String _route(Map<String, dynamic> trip) {
  final route = trip['route'];
  return route is Map ? '${route['from']} → ${route['to']}' : '${route ?? ''}';
}

String _lastSignal(Map<String, dynamic> trip) {
  final seconds = (trip['lastSeenSecondsAgo'] as num?)?.toInt();
  if (trip['hasPosition'] == false || seconds == null) return 'Never';
  return seconds < 60 ? '${seconds}s ago' : '${seconds ~/ 60} min ago';
}

/// Live Bus Tracking.
class AdminTrackingPage extends ConsumerStatefulWidget {
  const AdminTrackingPage({this.scope, super.key});

  /// The dashboard's filters, when "Buses live now" opened the page.
  final DashboardScope? scope;

  @override
  ConsumerState<AdminTrackingPage> createState() => _AdminTrackingPageState();
}

class _AdminTrackingPageState extends ConsumerState<AdminTrackingPage> {
  late DashboardScope? _scope = widget.scope;
  late String _status = widget.scope == null ? 'ALL' : 'SIGNAL';
  String? _selected;
  String _search = '';
  DateTime? _updatedAt;
  StreamSubscription<Map<String, dynamic>>? _liveSub;
  Timer? _refreshTimer;
  Timer? _soon;

  @override
  void initState() {
    super.initState();
    final nc = ref.read(appDependenciesProvider).notifications;
    _liveSub = nc.liveEvents.listen((event) {
      final type = event['type'] as String? ?? '';
      if (type == 'tracking.location' || type == 'trip.status-changed') {
        // Many buses send often: reload at most once every 5 seconds
        _soon ??= Timer(const Duration(seconds: 5), () {
          _soon = null;
          ref.invalidate(adminTrackingTripsProvider(_scope));
        });
      }
    });
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      ref.invalidate(adminTrackingTripsProvider(_scope));
    });
  }

  @override
  void dispose() {
    _liveSub?.cancel();
    _refreshTimer?.cancel();
    _soon?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trips = ref.watch(adminTrackingTripsProvider(_scope));
    final all = trips.value ?? const <Map<String, dynamic>>[];
    ref.listen(adminTrackingTripsProvider(_scope), (_, next) {
      if (next.hasValue && !next.isLoading && !next.hasError) {
        setState(() => _updatedAt = DateTime.now());
      }
    });
    final query = _search.trim().toLowerCase();
    final shown = all.where((t) {
      if (_status == 'SIGNAL') {
        if (!_hasSignal(t)) return false;
      } else if (_status != 'ALL' && t['status'] != _status) {
        return false;
      }
      if (query.isEmpty) return true;
      return ['${t['busRegistration']}', _route(t), '${t['driverName']}', '${t['operatorName']}']
          .any((v) => v.toLowerCase().contains(query));
    }).toList();
    final needsLook = all.where((t) => t['status'] != 'LIVE' || t['offRoute'] == true).toList();
    final matching = shown.where((t) => '${t['tripId']}' == _selected);
    final selected = matching.isNotEmpty ? matching.first : (shown.isNotEmpty ? shown.first : null);
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 12 : 24),
        children: [
          Row(
            children: [
              const Spacer(),
              DropdownButton<String>(
                value: _status,
                items: [
                  const DropdownMenuItem(value: 'ALL', child: Text('All statuses')),
                  const DropdownMenuItem(value: 'SIGNAL', child: Text('Live now')),
                  for (final entry in _statusLabels.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (v) => setState(() => _status = v ?? 'ALL'),
              ),
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh),
                onPressed: () => ref.invalidate(adminTrackingTripsProvider(_scope)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  onChanged: (v) => setState(() => _search = v),
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search, size: 20),
                    hintText: 'Search bus, route, driver, operator',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              if (trips.isLoading && trips.hasValue)
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              else if (_updatedAt != null)
                Text(
                  'Updated ${TimeOfDay.fromDateTime(_updatedAt!).format(context)}',
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
          if (_scope case final scope?)
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AbraFilterChips(chips: scope.chips()),
                if (trips.hasValue)
                  Text(
                    '${shown.map((t) => '${t['busRegistration']}').toSet().length} shown',
                    key: const Key('tracking-shown'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                TextButton(
                  onPressed: () => setState(() {
                    _scope = null;
                    _status = 'ALL';
                  }),
                  child: const Text('Show all'),
                ),
              ],
            ),
          const SizedBox(height: 12),
          if (trips.hasError)
            Card(
              child: ListTile(
                leading: const Icon(Icons.cloud_off, color: AbraColors.danger),
                title: const Text('Could not load live tracking.'),
                subtitle: Text('${trips.error}'),
              ),
            ),
          if (needsLook.isNotEmpty)
            Card(
              color: AbraColors.dangerContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '${needsLook.length} bus(es) need a look: '
                  '${needsLook.map((t) => '${t['busRegistration']} (${t['offRoute'] == true ? 'Off route' : _statusLabels[t['status']] ?? t['status']})').join(', ')}',
                  style: const TextStyle(color: AbraColors.danger, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          if (trips.isLoading && !trips.hasValue)
            const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))
          else if (shown.isEmpty && !trips.hasError)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: Text('No active tracked buses right now.')),
            )
          else if (shown.isNotEmpty) ...[
            LayoutBuilder(
              builder: (context, constraints) {
                // Phones: a shorter map, so there is always page around it
                // to swipe (the map itself moves with two fingers there).
                final phone = MediaQuery.sizeOf(context).width < 600;
                final map = SizedBox(
                  height: phone ? 360 : 480,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: LiveBusesMap(
                      buses: shown,
                      selectedTripId: _selected,
                      onSelect: (id) => setState(() => _selected = id),
                    ),
                  ),
                );
                final list = SizedBox(
                  height: 480,
                  child: ListView(
                    children: [for (final trip in shown) _tile(trip, trip == selected)],
                  ),
                );
                // Narrow screens: the buses go under the map as part of the
                // page. A 480 px list scrolling on its own inside the page
                // caught the finger, so the page could not go back up.
                return constraints.maxWidth > 800
                    ? Row(children: [Expanded(flex: 3, child: map), Expanded(flex: 2, child: list)])
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [map, for (final trip in shown) _tile(trip, trip == selected)],
                      );
              },
            ),
            if (selected != null) _detail(selected),
          ],
        ],
      ),
    );
  }

  Future<void> _launch(Uri uri) async {
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened && mounted) {
      AbraToast.show(
        context,
        uri.scheme == 'tel' ? AbraToastKind.info : AbraToastKind.error,
        uri.scheme == 'tel' ? 'Dial ${uri.path} from your phone.' : 'Could not open the link.',
      );
    }
  }

  Widget _tile(Map<String, dynamic> trip, bool selected) {
    final progress = trip['progressPercent'] as num?;
    return Card(
      child: ListTile(
        selected: selected,
        onTap: () => setState(() => _selected = '${trip['tripId']}'),
        leading: Icon(Icons.directions_bus, color: _statusColor(trip['status'])),
        title: Text('${trip['busRegistration']}'),
        subtitle: Text(
          '${_route(trip)}'
          '${progress == null ? '' : '\nabout ${progress.round()}% done'}',
        ),
        isThreeLine: progress != null,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _statusLabels[trip['status']] ?? '${trip['status']}',
              style: TextStyle(color: _statusColor(trip['status']), fontWeight: FontWeight.w700),
            ),
            Text('${trip['speed'] ?? 0} km/h'),
          ],
        ),
      ),
    );
  }

  Widget _detail(Map<String, dynamic> trip) {
    final eta = trip['etaMinutes'];
    final facts = <String, String>{
      'Operator': '${trip['operatorName'] ?? '-'}',
      'Driver': '${trip['driverName'] ?? '-'}',
      'Driver phone': '${trip['driverPhone'] ?? '-'}',
      'Speed': '${trip['speed'] ?? 0} km/h',
      'Next stop': '${trip['nextStopName'] ?? '-'}',
      trip['etaSource'] == 'TRAFFIC' ? 'Arrival (with traffic)' : 'Scheduled arrival':
          eta == null ? '-' : 'in about $eta min',
      'Delay reported': '${trip['delayMinutes'] ?? 0} min',
      'Checked in': '${trip['checkedInCount'] ?? 0} of ${trip['totalBooked'] ?? 0} booked',
      'Last signal': _lastSignal(trip),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${trip['busRegistration']} - ${_route(trip)}', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [for (final f in facts.entries) Text('${f.key}: ${f.value}')],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.history, size: 16),
                  label: const Text('Replay route'),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _ReplayDialog(tripId: '${trip['tripId']}', bus: '${trip['busRegistration']}'),
                  ),
                ),
                if ('${trip['driverPhone'] ?? ''}'.isNotEmpty)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.phone, size: 16),
                    label: const Text('Call driver'),
                    onPressed: () => _launch(Uri(scheme: 'tel', path: '${trip['driverPhone']}')),
                  ),
                if ('${trip['operatorPhone'] ?? ''}'.isNotEmpty)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.business, size: 16),
                    label: const Text('Call operator'),
                    onPressed: () => _launch(Uri(scheme: 'tel', path: '${trip['operatorPhone']}')),
                  ),
                if (trip['latitude'] is num && trip['longitude'] is num)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Google Maps'),
                    onPressed: () => _launch(
                      Uri.https('www.google.com', '/maps/search/', {
                        'api': '1',
                        'query': '${trip['latitude']},${trip['longitude']}',
                      }),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The points the bus really sent, from `/history`.
class _ReplayDialog extends ConsumerStatefulWidget {
  const _ReplayDialog({required this.tripId, required this.bus});

  final String tripId;
  final String bus;

  @override
  ConsumerState<_ReplayDialog> createState() => _ReplayDialogState();
}

class _ReplayDialogState extends ConsumerState<_ReplayDialog> {
  late final Future<List<Map<dynamic, dynamic>>> _points = _load();
  double _index = 0;

  Future<List<Map<dynamic, dynamic>>> _load() async {
    final res = await ref.read(appDependenciesProvider).apiClient.get(
      'admin/tracking/trips/${widget.tripId}/history',
    );
    return ((res.data as List?) ?? const []).cast<Map<dynamic, dynamic>>();
  }

  LatLng _at(Map<dynamic, dynamic> p) =>
      LatLng((p['latitude'] as num).toDouble(), (p['longitude'] as num).toDouble());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text('Route replay - ${widget.bus}'),
      content: SizedBox(
        width: 640,
        height: 460,
        child: FutureBuilder<List<Map<dynamic, dynamic>>>(
          future: _points,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Center(child: Text('Could not load the history.'));
            final points = snapshot.data;
            if (points == null) return const Center(child: CircularProgressIndicator());
            if (points.isEmpty) return const Center(child: Text('No positions recorded for this trip.'));
            final i = _index.round().clamp(0, points.length - 1);
            final time = DateTime.tryParse('${points[i]['recordedAt']}')?.toLocal();
            return Column(
              children: [
                Expanded(
                  child: GoogleMap(
                    initialCameraPosition: CameraPosition(target: _at(points.first), zoom: 11),
                    polylines: <Polyline>{
                      Polyline(
                        polylineId: const PolylineId('trail'),
                        points: [for (final p in points) _at(p)],
                        width: 4,
                        color: AbraColors.blue,
                      ),
                    },
                    markers: <Marker>{Marker(markerId: const MarkerId('bus'), position: _at(points[i]))},
                  ),
                ),
                if (points.length > 1)
                  Slider(
                    value: i.toDouble(),
                    max: (points.length - 1).toDouble(),
                    onChanged: (v) => setState(() => _index = v),
                  ),
                Text('${time ?? '-'} | ${points[i]['speed'] ?? 0} km/h'),
              ],
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
    );
  }
}
