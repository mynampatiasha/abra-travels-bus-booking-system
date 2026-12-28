import 'package:flutter/material.dart';
import '../../core/widgets/pinned_actions_table.dart';
import '../../shell/portal_refresh_provider.dart';
import '../../shell/portal_sidebar_badges.dart' show portalSidebarBadgesProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';
import '../../l10n/portal_strings.dart';
import '../../app/providers.dart';
import '../../core/browser_files.dart';
import '../../core/failure_text.dart';
import '../../core/list_filter_options.dart';
import '../../core/widgets/portal_filter_bar.dart';
import '../../core/widgets/portal_kpi_card.dart';
import '../../core/widgets/portal_table_style.dart';
import '../../core/widgets/portal_status_chip.dart';
import '../dashboard/portal_dashboard_scope.dart';
import '../dashboard/dashboard_data.dart' show pct1;

String _formatRs(int paise) => '₹${(paise / 100).toStringAsFixed(0)}';

// ===== 1. MODELS =====

class ClientTripItem {
  ClientTripItem({
    required this.id,
    required this.code,
    required this.operatorId,
    required this.routeId,
    required this.route,
    required this.busId,
    required this.bus,
    this.busName,
    required this.busType,
    required this.travelDate,
    required this.departureAt,
    required this.arrivalAt,
    required this.departureTime,
    required this.startingFarePaise,
    this.seatLayoutVersionId,
    this.fareRuleSetVersionId,
    required this.status,
    required this.totalSeats,
    required this.availableSeats,
    required this.bookedSeats,
    required this.heldSeats,
    required this.blockedSeats,
    this.driver,
    this.conductor,
    this.delayMinutes,
    this.delayReason,
    this.cancellationReason,
  });

  /// Only for calling the server. Never shown: people see [code].
  final String id;

  /// The short code people read, e.g. TRP-1042.
  final String code;
  final String operatorId;
  final String routeId;
  final String route;
  final String busId;
  final String bus;
  final String? busName;
  final String busType;
  final String travelDate;
  final String departureAt;
  final String arrivalAt;
  final String departureTime;
  final int startingFarePaise;
  final String? seatLayoutVersionId;
  final String? fareRuleSetVersionId;
  final String status;
  final int totalSeats;
  final int availableSeats;
  final int bookedSeats;
  final int heldSeats;
  final int blockedSeats;
  final String? driver;
  final String? conductor;
  final int? delayMinutes;
  final String? delayReason;
  final String? cancellationReason;

  factory ClientTripItem.fromJson(Map<String, dynamic> json) {
    return ClientTripItem(
      id: json['id'] as String? ?? '',
      code: json['code'] as String? ?? '',
      operatorId: json['operatorId'] as String? ?? '',
      routeId: json['routeId'] as String? ?? '',
      route: json['route'] as String? ?? '',
      busId: json['busId'] as String? ?? '',
      bus: json['bus'] as String? ?? '',
      busName: json['busName'] as String?,
      busType: json['busType'] as String? ?? '',
      travelDate: json['travelDate'] as String? ?? '',
      departureAt: json['departureAt'] as String? ?? '',
      arrivalAt: json['arrivalAt'] as String? ?? '',
      departureTime: json['departureTime'] as String? ?? '',
      startingFarePaise: (json['startingFarePaise'] as num?)?.toInt() ?? 0,
      seatLayoutVersionId: json['seatLayoutVersionId'] as String?,
      fareRuleSetVersionId: json['fareRuleSetVersionId'] as String?,
      status: json['status'] as String? ?? 'DRAFT',
      totalSeats: (json['totalSeats'] as num?)?.toInt() ?? 0,
      availableSeats: (json['availableSeats'] as num?)?.toInt() ?? 0,
      bookedSeats: (json['bookedSeats'] as num?)?.toInt() ?? 0,
      heldSeats: (json['heldSeats'] as num?)?.toInt() ?? 0,
      blockedSeats: (json['blockedSeats'] as num?)?.toInt() ?? 0,
      driver: json['driver'] as String?,
      conductor: json['conductor'] as String?,
      delayMinutes: (json['delayMinutes'] as num?)?.toInt(),
      delayReason: json['delayReason'] as String?,
      cancellationReason: json['cancellationReason'] as String?,
    );
  }
}

class ClientTripKpisData {
  ClientTripKpisData({
    this.onSale = 0,
    this.drafts = 0,
    this.running = 0,
    this.noDriver = 0,
  });

  final int onSale;
  final int drafts;
  final int running;
  final int noDriver;

  factory ClientTripKpisData.fromJson(Map<String, dynamic>? json) {
    if (json == null) return ClientTripKpisData();
    return ClientTripKpisData(
      onSale: (json['onSale'] as num?)?.toInt() ?? 0,
      drafts: (json['drafts'] as num?)?.toInt() ?? 0,
      running: (json['running'] as num?)?.toInt() ?? 0,
      noDriver: (json['noDriver'] as num?)?.toInt() ?? 0,
    );
  }
}

class ClientSeatItem {
  ClientSeatItem({
    required this.seatNumber,
    required this.deck,
    required this.seatType,
    required this.status,
    required this.farePaise,
    this.blockReason,
    this.layoutRow,
    this.layoutColumn,
    this.layoutType,
    this.layoutColumns,
    this.aisleColumns = const <int>[],
    this.reservedForLadies = false,
  });

  final String seatNumber;
  final String deck;
  final String seatType;
  final String status;
  final int farePaise;
  final String? blockReason;
  final int? layoutRow;
  final int? layoutColumn;
  final String? layoutType;
  final int? layoutColumns;
  final List<int> aisleColumns;
  final bool reservedForLadies;

  bool get hasLayout => layoutRow != null && layoutColumn != null;
  String get _effectiveType => (layoutType ?? seatType).toUpperCase();
  bool get isSemiSleeper => _effectiveType.contains('SEMI');
  bool get isSleeper => _effectiveType.contains('SLEEP') && !isSemiSleeper;
  bool get isBooked => status == 'BOOKED' || status == 'LOCKED';
  bool get isBlocked => status == 'BLOCKED';
  bool get isAvailable => status == 'AVAILABLE';

  factory ClientSeatItem.fromJson(Map<String, dynamic> json) {
    final rawLayout = json['layout'];
    final layout = rawLayout is Map ? Map<String, dynamic>.from(rawLayout) : null;
    final rawAisles = layout?['aisleColumns'];
    return ClientSeatItem(
      seatNumber: json['seatNumber'] as String? ?? json['id'] as String? ?? '',
      deck: (layout?['deck'] as String? ?? json['deck'] as String? ?? 'LOWER').toUpperCase(),
      seatType: json['seatType'] as String? ?? json['type'] as String? ?? 'SEATER',
      status: json['status'] as String? ?? 'AVAILABLE',
      farePaise: (json['pricePaise'] as num? ?? json['farePaise'] as num?)?.toInt() ?? 0,
      blockReason: json['blockReason'] as String?,
      layoutRow: (layout?['row'] as num?)?.toInt(),
      layoutColumn: (layout?['column'] as num?)?.toInt(),
      layoutType: layout?['type'] as String?,
      layoutColumns: (layout?['columns'] as num?)?.toInt(),
      aisleColumns: rawAisles is List
          ? rawAisles.whereType<num>().map((n) => n.toInt()).toList(growable: false)
          : const <int>[],
      reservedForLadies: layout?['reservedForLadies'] == true,
    );
  }
}

/// Seat numbers in the order people count them: 1, 2, … 10 (not 1, 10, 2),
/// and L1, L2 … before U1 by their letters first.
int compareSeatNumbers(String a, String b) {
  final pattern = RegExp(r'^(\D*)(\d*)(.*)$');
  final ma = pattern.firstMatch(a.trim().toUpperCase())!;
  final mb = pattern.firstMatch(b.trim().toUpperCase())!;
  final prefix = ma.group(1)!.compareTo(mb.group(1)!);
  if (prefix != 0) return prefix;
  final na = int.tryParse(ma.group(2)!);
  final nb = int.tryParse(mb.group(2)!);
  if (na != null && nb != null && na != nb) return na.compareTo(nb);
  if (na == null && nb != null) return 1;
  if (na != null && nb == null) return -1;
  return ma.group(3)!.compareTo(mb.group(3)!);
}

// ===== 2. PROVIDERS =====

/// What the trips list is filtered by: status, when, search, and (all sent
/// to the server, so they cover every trip) route id, bus id and the
/// departure day (YYYY-MM-DD).
typedef ClientTripsQuery = (String, String, String, {String? routeId, String? busId, String? travelDate, PortalDashboardScope? scope});

final clientTripsProvider = FutureProvider.autoDispose
    .family<(List<ClientTripItem>, ClientTripKpisData), ClientTripsQuery>((ref, args) async {
  final (statusFilter, whenFilter, search, :routeId, :busId, :travelDate, :scope) = args;
  try {
    final client = ref.watch(appDependenciesProvider).apiClient;
    // The route and the bus of the dashboard are this page's own filters
    final query = <String, dynamic>{
      'pageSize': 100,
      ...?scope?.listFiltersWithout(const <String>{'routeId', 'busId'}),
    };
    if (statusFilter != 'ALL') {
      query['status'] = statusFilter;
    }
    if (whenFilter != 'ALL' && whenFilter != 'DATE') {
      query['when'] = whenFilter;
    }
    if (search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    if (routeId != null) query['routeId'] = routeId;
    if (busId != null) query['busId'] = busId;
    if (travelDate != null) query['travelDate'] = travelDate;

    final response = await client.get('client/trips', query: query);
    final List<ClientTripItem> items = [];
    var kpis = ClientTripKpisData();

    if (response.data is Map<String, dynamic>) {
      final map = response.data as Map<String, dynamic>;
      if (map['items'] is List) {
        for (final raw in map['items'] as List) {
          if (raw is Map<String, dynamic>) {
            items.add(ClientTripItem.fromJson(raw));
          }
        }
      }
      if (map['kpis'] is Map<String, dynamic>) {
        kpis = ClientTripKpisData.fromJson(map['kpis'] as Map<String, dynamic>);
      }
      // Opened from a card: every trip the card counted, not only the first 100
      final total = (map['total'] as num?)?.toInt() ?? 0;
      for (var page = 2; scope != null && items.length < total && page <= 50; page++) {
        final next = (await client.get('client/trips', query: {...query, 'page': page})).data;
        final more = next is Map<String, dynamic> ? next['items'] : null;
        if (more is! List || more.isEmpty) break;
        items.addAll(more.whereType<Map<String, dynamic>>().map(ClientTripItem.fromJson));
      }
    } else if (response.data is List) {
      for (final raw in response.data as List) {
        if (raw is Map<String, dynamic>) {
          items.add(ClientTripItem.fromJson(raw));
        }
      }
    }

    return (items, kpis);
  } catch (_) {
    return (<ClientTripItem>[], ClientTripKpisData());
  }
});

// ===== 3. SCREEN =====

class ClientTripsScreen extends ConsumerStatefulWidget {
  const ClientTripsScreen({this.scope, super.key});

  /// The dashboard's filters, when one of its cards opened the page.
  final PortalDashboardScope? scope;

  @override
  ConsumerState<ClientTripsScreen> createState() => _ClientTripsScreenState();
}

class _ClientTripsScreenState extends ConsumerState<ClientTripsScreen> {
  String _statusFilter = 'ALL';
  late PortalDashboardScope? _scope = widget.scope;
  late String _whenFilter = widget.scope == null ? 'up' : 'ALL';
  late String? _routeId = _orNull(widget.scope?.routeId);
  late String? _busId = _orNull(widget.scope?.busId);
  DateTime? _travelDay;
  final _searchCtrl = TextEditingController();

  static String? _orNull(String? id) => id == null || id.isEmpty ? null : id;

  String? get _travelDate => _travelDay == null
      ? null
      : '${_travelDay!.year.toString().padLeft(4, '0')}-'
          '${_travelDay!.month.toString().padLeft(2, '0')}-'
          '${_travelDay!.day.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(clientTripsProvider);
  }

  void _exportCsv(List<ClientTripItem> trips) {
    final bytes = AbraExcel.build(
      sheetName: 'Trips',
      header: const <String>[
        'Trip',
        'Route',
        'Bus',
        'Departure',
        'Booked',
        'Total Seats',
        'Your fare',
        'Captain',
        'Status',
      ],
      types: const <int, AbraExcelType>{
        0: AbraExcelType.text,
        3: AbraExcelType.dateTime,
        4: AbraExcelType.number,
        5: AbraExcelType.number,
        6: AbraExcelType.number,
      },
      rows: <List<Object?>>[
        for (final t in trips)
          <Object?>[
            t.code,
            t.route,
            t.bus,
            t.departureAt.isNotEmpty
                ? formatIndiaYmdHm(t.departureAt)
                : '${t.travelDate} ${t.departureTime}',
            t.bookedSeats,
            t.totalSeats,
            t.startingFarePaise,
            t.driver ?? '',
            t.status,
          ],
      ],
    );
    downloadBytesFile(AbraExcel.fileName('trips'), bytes, AbraExcel.mimeType);
    AbraToast.success(context, 'The file is ready.');
  }

  /// The name of a chosen route or bus; the dashboard's own words for it while the list loads.
  static String _nameOf(List<FilterOption> options, String id, String? scopeId, String? scopeName) =>
      id == scopeId && (scopeName ?? '').isNotEmpty && !options.any((o) => o.id == id)
      ? scopeName!
      : filterOptionLabel(options, id);

  /// The trips on the page added up like the dashboard's card.
  static String _tripsText(List<ClientTripItem> trips) {
    final sold = trips.fold<int>(0, (sum, t) => sum + t.bookedSeats);
    final seats = trips.fold<int>(0, (sum, t) => sum + t.totalSeats);
    final share = pct1(sold, seats);
    return '${trips.length} trip${trips.length == 1 ? '' : 's'}, $sold of $seats seats sold${share == null ? '' : ' ($share%)'}';
  }

  @override
  Widget build(BuildContext context) {
    final search = _searchCtrl.text.trim();
    final asyncTrips = ref.watch(clientTripsProvider(
      (_statusFilter, _whenFilter, search, routeId: _routeId, busId: _busId, travelDate: _travelDate, scope: _scope),
    ));

    return PortalPageRefreshHook(
      onRefresh: _refresh,
      child: asyncTrips.when(
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: AbraColors.danger),
              const SizedBox(height: 16),
              Text('Failed to load trips: $err', style: const TextStyle(color: AbraColors.danger)),
              const SizedBox(height: 16),
              FilledButton(onPressed: _refresh, child: const Text('Retry')),
            ],
          ),
        ),
      ),
      data: (data) {
        final (trips, kpis) = data;
        return _buildContentView(context, trips, kpis);
      },
    ));
  }

  static bool _isExpiredTrip(ClientTripItem t, DateTime now) {
    if (t.bookedSeats > 0) return false;
    if (t.status != 'DRAFT' && t.status != 'SCHEDULED') return false;
    final dep = DateTime.tryParse(t.departureAt)?.toLocal();
    return dep != null && dep.isBefore(now);
  }

  static int _compareTripsDefault(ClientTripItem a, ClientTripItem b, DateTime now) {
    final da = DateTime.tryParse(a.departureAt)?.toLocal();
    final db = DateTime.tryParse(b.departureAt)?.toLocal();
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    final aPast = da.isBefore(now);
    final bPast = db.isBefore(now);
    if (aPast != bPast) return aPast ? 1 : -1;
    return aPast ? db.compareTo(da) : da.compareTo(db);
  }

  Widget _buildStatusBadge(ClientTripItem t, DateTime now) {
    final dep = DateTime.tryParse(t.departureAt)?.toLocal();
    final arr = DateTime.tryParse(t.arrivalAt)?.toLocal();
    if (_isExpiredTrip(t, now)) {
      return Tooltip(
        message: 'Real status: ${t.status}',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          child: const Text(
            'Expired',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF475569),
            ),
          ),
        ),
      );
    }
    if ((t.status == 'SCHEDULED' || t.status == 'BOARDING') &&
        dep != null &&
        now.difference(dep) > const Duration(hours: 6)) {
      return Tooltip(
        message: 'Real status: ${t.status}',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF3C7),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: const Color(0xFFF59E0B)),
          ),
          child: const Text(
            'Overdue',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFFB45309),
            ),
          ),
        ),
      );
    }
    final refEnd = arr ?? dep;
    if ((t.status == 'IN_TRANSIT' || t.status == 'DEPARTED') &&
        refEnd != null &&
        now.difference(refEnd) > const Duration(hours: 12)) {
      return Tooltip(
        message: 'The trip was never ended. Open it to mark it Arrived or Cancelled. (Status: ${t.status})',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFFEE2E2),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: const Color(0xFFEF4444)),
          ),
          child: const Text(
            'Not closed',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFFB91C1C),
            ),
          ),
        ),
      );
    }
    return PortalStatusChip(status: t.status);
  }

  /// The same four numbers the server counts, over [trips] only.
  static ClientTripKpisData _countBoxes(List<ClientTripItem> trips, DateTime now) {
    int count(bool Function(ClientTripItem) test) => trips.where(test).length;
    bool ahead(ClientTripItem t) => DateTime.tryParse(t.departureAt)?.isAfter(now) ?? false;
    return ClientTripKpisData(
      onSale: count((t) => t.status == 'SCHEDULED' && ahead(t)),
      drafts: count((t) => t.status == 'DRAFT'),
      running: count((t) => const {'BOARDING', 'IN_TRANSIT', 'DEPARTED', 'DELAYED'}.contains(t.status)),
      noDriver: count((t) => t.status != 'CANCELLED' && ahead(t) && (t.driver ?? '').isEmpty),
    );
  }

  Widget _buildContentView(BuildContext context, List<ClientTripItem> rawTrips, ClientTripKpisData fleetKpis) {
    final now = DateTime.now();
    // Opened from a dashboard card: every trip of its filters is loaded, so the boxes count those
    final fromCard = _scope != null;
    final kpis = fromCard ? _countBoxes(rawTrips, now) : fleetKpis;
    final trips = List<ClientTripItem>.of(rawTrips)
      ..sort((a, b) => _compareTripsDefault(a, b, now));
    final expiredDrafts = trips.where((t) => t.status == 'DRAFT' && _isExpiredTrip(t, now)).length;
    final expiredScheduled = trips.where((t) => t.status == 'SCHEDULED' && _isExpiredTrip(t, now)).length;
    final onSaleCount = fromCard ? kpis.onSale : (kpis.onSale - expiredScheduled).clamp(0, kpis.onSale);
    final draftsCount = (kpis.drafts - expiredDrafts).clamp(0, kpis.drafts);

    return SingleChildScrollView(
      padding: PortalListLayout.padding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _filterBar(context, trips),
          const SizedBox(height: PortalListLayout.gap),
          // The four numbers: over all trips (from the server), or over a dashboard card's trips.
          PortalKpiRow(
            cards: [
              PortalKpiCard(
                icon: Icons.calendar_today,
                value: '$onSaleCount',
                label: 'On sale',
                tone: PortalKpiTone.blue,
              ),
              PortalKpiCard(
                icon: Icons.edit_note,
                value: '$draftsCount',
                label: 'Drafts',
                tone: PortalKpiTone.green,
              ),
              PortalKpiCard(
                icon: Icons.navigation_outlined,
                value: '${kpis.running}',
                label: 'Running now',
                tone: PortalKpiTone.amber,
              ),
              PortalKpiCard(
                icon: Icons.person_off_outlined,
                value: '${kpis.noDriver}',
                label: 'Without a captain',
                tone: PortalKpiTone.violet,
              ),
            ],
          ),
          const SizedBox(height: PortalListLayout.gap),
          // Table / Empty State Container
          Container(
            decoration: PortalTableStyle.frame(context),
            child: trips.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
                    child: Center(
                      child: Column(
                        children: [
                          const Icon(Icons.directions_bus_outlined, size: 48, color: AbraColors.textDisabled),
                          const SizedBox(height: 12),
                          Text(
                            fromCard
                                ? 'No trips match these filters'
                                : kpis.drafts > 0
                                ? 'No upcoming trips on this list'
                                : 'No trips yet',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AbraColors.textPrimary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            fromCard
                                ? 'Press Clear above to see your upcoming trips.'
                                : kpis.drafts > 0
                                ? 'You have ${kpis.drafts} draft ${kpis.drafts == 1 ? 'trip' : 'trips'}. Change the filters above to see ${kpis.drafts == 1 ? 'it' : 'them'}.'
                                : 'Create a trip or generate them from a schedule.',
                            style: const TextStyle(fontSize: 13, color: AbraColors.textSecondary),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('New trip'),
                            style: FilledButton.styleFrom(backgroundColor: AbraColors.blue),
                            onPressed: () => _showAddTripDialog(context),
                          ),
                        ],
                      ),
                    ),
                  )
                : SizedBox(
                    width: double.infinity,
                    child: PinnedActionsTable(
                      table: DataTable(
                        columnSpacing: 20,
                        horizontalMargin: 16,
                        headingTextStyle: const TextStyle(fontWeight: FontWeight.w700, color: AbraColors.textPrimary, fontSize: 13),
                        dataTextStyle: const TextStyle(color: AbraColors.textPrimary, fontSize: 13),
                        columns: const [
                          DataColumn(label: Text('Trip')),
                          DataColumn(label: Text('Status')),
                          DataColumn(label: Text('Departs')),
                          DataColumn(label: Text('Bus')),
                          DataColumn(label: Text('Captain')),
                          DataColumn(label: Text('Booked')),
                          DataColumn(label: Text('Your fare')),
                          DataColumn(label: Text('Actions')),
                        ],
                        rows: trips.map((t) {
                          final booked = t.bookedSeats;
                          final total = t.totalSeats > 0 ? t.totalSeats : 1;
                          final pct = (booked / total * 100).round();
                          final dep = t.departureAt.isNotEmpty
                              ? formatIndiaYmdHm(t.departureAt)
                              : '${t.travelDate} ${t.departureTime}';
                          final driver = t.driver ?? '';

                          return DataRow(
                            cells: [
                              DataCell(
                                InkWell(
                                  onTap: () => _showTripDetail(context, t),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(t.code, style: const TextStyle(fontWeight: FontWeight.w800, color: AbraColors.deepBlue)),
                                      Text(t.route, style: const TextStyle(fontSize: 11, color: AbraColors.textSecondary)),
                                    ],
                                  ),
                                ),
                              ),
                              DataCell(_buildStatusBadge(t, now)),
                              DataCell(Text(dep)),
                              DataCell(Text(t.bus.isNotEmpty ? t.bus : (t.busName ?? 'Bus'))),
                              DataCell(
                                driver.isNotEmpty
                                    ? Text(driver, style: const TextStyle(fontWeight: FontWeight.w600))
                                    : const PortalStatusChip(status: 'DRAFT', label: 'Not assigned'),
                              ),
                              DataCell(Row(
                                children: [
                                  SizedBox(
                                    width: 60,
                                    child: LinearProgressIndicator(
                                      value: booked / total,
                                      color: pct > 75 ? AbraColors.teal : AbraColors.blue,
                                      backgroundColor: AbraColors.lightGray,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text('$booked/${t.totalSeats}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                                ],
                              )),
                              DataCell(Text(_formatRs(t.startingFarePaise), style: const TextStyle(fontWeight: FontWeight.w600))),
                              DataCell(
                                Row(
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.visibility_outlined, size: 18),
                                      tooltip: 'View details & manifest',
                                      onPressed: () => _showTripDetail(context, t),
                                    ),
                                    PopupMenuButton<String>(
                                      onSelected: (val) {
                                        if (val == 'edit') _editTrip(context, t);
                                        if (val == 'driver') _assignDriver(context, t);
                                        if (val == 'bus') _changeBus(context, t);
                                        if (val == 'publish') _publishTrip(context, t);
                                        if (val == 'delay') _delayTrip(context, t);
                                        if (val == 'cancel') _cancelTrip(context, t);
                                      },
                                      itemBuilder: (_) => [
                                        // The server only allows a draft to be edited.
                                        if (t.status == 'DRAFT')
                                          const PopupMenuItem(value: 'edit', child: Text('Edit Trip')),
                                        const PopupMenuItem(value: 'driver', child: Text('Assign Captain')),
                                        if (_busCanChange(t))
                                          const PopupMenuItem(value: 'bus', child: Text('Change Bus')),
                                        if (t.status == 'DRAFT')
                                          const PopupMenuItem(value: 'publish', child: Text('Publish')),
                                        if (t.status != 'CANCELLED' && t.status != 'ARRIVED') ...[
                                          const PopupMenuItem(value: 'delay', child: Text('Delay Trip')),
                                          const PopupMenuItem(
                                            value: 'cancel',
                                            child: Text('Cancel Trip', style: TextStyle(color: AbraColors.danger)),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  static const _statusLabels = <String, String>{
    'DRAFT': 'Draft',
    'SCHEDULED': 'Scheduled',
    'BOARDING': 'Boarding',
    'IN_TRANSIT': 'In Transit',
    'DELAYED': 'Delayed',
    'ARRIVED': 'Arrived',
    'CANCELLED': 'Cancelled',
  };

  static const _whenLabels = <String, String>{
    'up': 'Upcoming',
    'today': 'Today',
    'past': 'Past',
    'ALL': 'All time',
    'DATE': 'Pick a date…',
  };

  /// Search, status, when (including Pick a date…), route and bus (all sent to
  /// the server), ✕ Clear, then Export Excel and New trip.
  Widget _filterBar(BuildContext context, List<ClientTripItem> trips) {
    final routes = ref.watch(portalRouteOptionsProvider).value ?? const <FilterOption>[];
    final buses = ref.watch(portalBusOptionsProvider).value ?? const <FilterOption>[];
    return PortalFilterBar(
      search: TextField(
        controller: _searchCtrl,
        decoration: portalSearchDecoration(
          hint: 'Search trips...',
          onClear: _searchCtrl.text.isNotEmpty
              ? () {
                  _searchCtrl.clear();
                  setState(() {});
                }
              : null,
        ),
        onSubmitted: (_) => setState(() {}),
      ),
      filters: [
        PortalFilter(
          child: DropdownButtonFormField<String>(
            key: ValueKey('trips-status-$_statusFilter'),
            isExpanded: true,
            initialValue: _statusFilter,
            decoration: portalFilterDecoration(label: 'Status'),
            items: [
              const DropdownMenuItem(value: 'ALL', child: Text('All Statuses')),
              for (final e in _statusLabels.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (val) {
              if (val != null) setState(() => _statusFilter = val);
            },
          ),
        ),
        PortalFilter(
          width: 170,
          child: DropdownButtonFormField<String>(
            key: ValueKey('trips-when-$_whenFilter-${_travelDay?.toIso8601String()}'),
            isExpanded: true,
            initialValue: _whenFilter,
            decoration: portalFilterDecoration(label: 'When'),
            items: [
              for (final e in _whenLabels.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(
                    e.key == 'DATE' && _travelDay != null
                        ? PortalDateField.show(_travelDay!)
                        : e.value,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (val) async {
              if (val == null) return;
              if (val == 'DATE') {
                final now = DateTime.now();
                final picked = await showAbraDatePicker(
                  context: context,
                  initialDate: _travelDay ?? now,
                  firstDate: DateTime(now.year - 5),
                  lastDate: DateTime(now.year + 2, 12, 31),
                );
                if (picked != null && mounted) {
                  setState(() {
                    _travelDay = picked;
                    _whenFilter = 'DATE';
                  });
                }
                return;
              }
              setState(() {
                _whenFilter = val;
                _travelDay = null;
              });
            },
          ),
        ),
        PortalFilter(
          width: 200,
          child: DropdownButtonFormField<String?>(
            key: ValueKey('trips-route-${routes.length}-$_routeId'),
            isExpanded: true,
            // From the dashboard the route can be chosen before the list of routes is here
            initialValue: routes.any((r) => r.id == _routeId) ? _routeId : null,
            decoration: portalFilterDecoration(label: 'Route'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('All routes')),
              for (final r in routes)
                DropdownMenuItem<String?>(value: r.id, child: Text(r.label, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (val) => setState(() => _routeId = val),
          ),
        ),
        PortalFilter(
          width: 170,
          child: DropdownButtonFormField<String?>(
            key: ValueKey('trips-bus-${buses.length}-$_busId'),
            isExpanded: true,
            initialValue: buses.any((b) => b.id == _busId) ? _busId : null,
            decoration: portalFilterDecoration(label: 'Bus'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('All buses')),
              for (final b in buses)
                DropdownMenuItem<String?>(value: b.id, child: Text(b.label, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (val) => setState(() => _busId = val),
          ),
        ),
      ],
      onClear: () {
        _searchCtrl.clear();
        setState(() {
          _scope = null;
          _statusFilter = 'ALL';
          _whenFilter = 'up';
          _routeId = null;
          _busId = null;
          _travelDay = null;
        });
      },
      actions: [
        OutlinedButton.icon(
          icon: const Icon(Icons.download, size: 16),
          label: const Text('Export Excel'),
          onPressed: trips.isEmpty ? null : () => _exportCsv(trips),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.add, size: 16),
          label: const Text('New trip'),
          style: FilledButton.styleFrom(backgroundColor: AbraColors.blue),
          onPressed: () => _showAddTripDialog(context),
        ),
      ],
      chips: [
        ...?_scope?.chips(showRoute: false, showBus: false),
        if (_scope != null) PortalFilterChipData('Shown', _tripsText(trips)),
        if (_searchCtrl.text.isNotEmpty) PortalFilterChipData('Search', _searchCtrl.text.trim()),
        if (_statusFilter != 'ALL') PortalFilterChipData('Status', _statusLabels[_statusFilter] ?? _statusFilter),
        if (_whenFilter == 'DATE' && _travelDay != null)
          PortalFilterChipData('Date', PortalDateField.show(_travelDay!))
        else if (_whenFilter != 'up' && _scope == null)
          PortalFilterChipData('When', _whenLabels[_whenFilter] ?? _whenFilter),
        if (_routeId != null) PortalFilterChipData('Route', _nameOf(routes, _routeId!, _scope?.routeId, _scope?.routeName)),
        if (_busId != null) PortalFilterChipData('Bus', _nameOf(buses, _busId!, _scope?.busId, _scope?.busName)),
      ],
    );
  }

  Future<void> _publishTrip(BuildContext context, ClientTripItem trip) async {
    final messenger = AbraToast.of(context);
    final l10n = AbraLocalizations.of(context);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      await client.post('client/trips/${trip.id}/publish');
      _refresh();
      messenger.success('Published.', message: 'Customers can book it now.');
    } catch (e) {
      messenger.error(failureText(l10n, e));
    }
  }

  void _editTrip(BuildContext context, ClientTripItem trip) {
    final dateCtrl = TextEditingController(text: trip.travelDate);
    final timeCtrl = TextEditingController(text: trip.departureTime);
    final fareCtrl = TextEditingController(
      text: (trip.startingFarePaise / 100).toStringAsFixed(
        trip.startingFarePaise % 100 == 0 ? 0 : 2,
      ),
    );
    final messenger = AbraToast.of(context);
    final l10n = AbraLocalizations.of(context);

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit ${trip.code}'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AbraDatePickerField(
                fieldKey: const Key('edit-trip-date'),
                labelText: 'Travel Date (YYYY-MM-DD)',
                controller: dateCtrl,
              ),
              const SizedBox(height: 12),
              AbraTimePickerField(
                fieldKey: const Key('edit-trip-time'),
                labelText: 'Departure Time (HH:MM)',
                controller: timeCtrl,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('edit-trip-fare'),
                controller: fareCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Starting Fare (₹)', suffixText: 'per seat'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            key: const Key('edit-trip-save'),
            onPressed: () async {
              final nav = Navigator.of(ctx);
              final fare = (double.tryParse(fareCtrl.text.trim()) ?? 0) * 100;
              try {
                await ref.read(appDependenciesProvider).apiClient.put('client/trips/${trip.id}', body: {
                  'travelDate': dateCtrl.text.trim(),
                  'departureTime': timeCtrl.text.trim(),
                  'startingFarePaise': fare.round(),
                });
                nav.pop();
                _refresh();
                messenger.success('Trip updated.');
              } catch (e) {
                messenger.error(failureText(l10n, e));
              }
            },
            child: const Text('Save trip'),
          ),
        ],
      ),
    );
  }

  void _showTripDetail(BuildContext context, ClientTripItem trip) {
    showDialog<void>(
      context: context,
      builder: (ctx) => _TripDetailDialog(
        trip: trip,
        onRefresh: _refresh,
        onAssignDriver: () => _assignDriver(context, trip),
        onChangeBus: () => _changeBus(context, trip),
        onDelay: () => _delayTrip(context, trip),
        onCancel: () => _cancelTrip(context, trip),
        onPublish: () => _publishTrip(context, trip),
      ),
    );
  }

  void _delayTrip(BuildContext context, ClientTripItem trip) {
    final minCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final messenger = AbraToast.of(context);

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delay ${trip.code}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: minCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Delay (minutes)', hintText: 'Enter 5 to 720'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(labelText: 'Reason (customers see it)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final mins = int.tryParse(minCtrl.text.trim()) ?? 0;
              final reason = reasonCtrl.text.trim();
              if (mins < 5 || mins > 720 || reason.isEmpty) {
                messenger.warning(
                  'Enter minutes between 5 and 720, and a reason.',
                );
                return;
              }
              final nav = Navigator.of(ctx);
              try {
                final client = ref.read(appDependenciesProvider).apiClient;
                await client.post('client/trips/${trip.id}/delay', body: {
                  'delayMinutes': mins,
                  'reason': reason,
                });
                nav.pop();
                _refresh();
                messenger.success(
                  'Delayed.',
                  message: 'Passengers and Abra were notified.',
                );
              } catch (e) {
                messenger.error('Failed to delay: $e');
              }
            },
            child: const Text('Delay and notify'),
          ),
        ],
      ),
    );
  }

  void _cancelTrip(BuildContext context, ClientTripItem trip) {
    final reasonCtrl = TextEditingController();
    final messenger = AbraToast.of(context);

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel ${trip.code}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AbraColors.dangerContainer,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AbraColors.danger.withAlpha(50)),
              ),
              child: const Text(
                'Bookings get a full refund. You bear the refund because you cancelled.',
                style: TextStyle(color: AbraColors.danger, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(labelText: 'Reason for cancellation', hintText: 'Enter reason'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Keep trip')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AbraColors.danger),
            onPressed: () async {
              final reason = reasonCtrl.text.trim();
              if (reason.isEmpty) {
                messenger.warning('Cancellation reason is required.');
                return;
              }
              final nav = Navigator.of(ctx);
              try {
                final client = ref.read(appDependenciesProvider).apiClient;
                await client.post('client/trips/${trip.id}/cancel', body: {'reason': reason});
                nav.pop();
                _refresh();
                messenger.success(
                  'Cancelled.',
                  message: 'Refunds started, passengers notified.',
                );
              } catch (e) {
                messenger.error('Failed to cancel: $e');
              }
            },
            child: const Text('Cancel trip and refund'),
          ),
        ],
      ),
    );
  }

  void _assignDriver(BuildContext context, ClientTripItem trip) async {
    final messenger = AbraToast.of(context);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final res = await client.get('client/crew', query: {'role': 'DRIVER', 'status': 'ACTIVE', 'pageSize': 100});
      final List<Map<String, dynamic>> drivers = [];
      if (res.data is List) {
        for (final raw in res.data as List) {
          if (raw is Map<String, dynamic>) drivers.add(raw);
        }
      } else if (res.data is Map && (res.data as Map)['items'] is List) {
        for (final raw in (res.data as Map)['items'] as List) {
          if (raw is Map<String, dynamic>) drivers.add(raw);
        }
      }

      if (!context.mounted) return;

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Captain for ${trip.code}'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Select a captain for this departure:', style: TextStyle(fontSize: 13, color: AbraColors.textSecondary)),
                const SizedBox(height: 12),
                if (drivers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('No active captains found. Add captains in Crew management first.'),
                  )
                else
                  for (final d in drivers)
                    ListTile(
                      leading: const Icon(Icons.person, color: AbraColors.blue),
                      title: Text(d['name'] as String? ?? 'Captain'),
                      subtitle: Text('${d['phone'] ?? ''} • DL: ${d['licenseNumber'] ?? d['licence'] ?? 'N/A'}'),
                      trailing: (trip.driver == d['name'])
                          ? const Icon(Icons.check, color: AbraColors.teal)
                          : null,
                      onTap: () async {
                        final nav = Navigator.of(ctx);
                        try {
                          await client.post('client/trips/${trip.id}/crew', body: {
                            'driverId': d['id'],
                          });
                          nav.pop();
                          ref.invalidate(portalSidebarBadgesProvider);
                          _refresh();
                          messenger.success('${d['name']} assigned');
                        } catch (err) {
                          messenger.error('Failed: $err');
                        }
                      },
                    ),
              ],
            ),
          ),
          actions: [
            if (trip.driver != null && trip.driver!.isNotEmpty)
              TextButton(
                onPressed: () async {
                  final nav = Navigator.of(ctx);
                  try {
                    // No driverId in the body removes the driver.
                    await client.post('client/trips/${trip.id}/crew', body: <String, Object?>{});
                    nav.pop();
                    _refresh();
                    messenger.success('Captain removed');
                  } catch (err) {
                    messenger.error('Failed: $err');
                  }
                },
                child: const Text('Remove captain', style: TextStyle(color: AbraColors.danger)),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ],
        ),
      );
    } catch (e) {
      messenger.error('Could not load captains: $e');
    }
  }

  /// Another bus for a trip that is on sale and has not left yet. The server
  /// checks that every sold or blocked seat exists on it and tells passengers.
  Future<void> _changeBus(BuildContext context, ClientTripItem trip) async {
    final messenger = AbraToast.of(context);
    final l10n = AbraLocalizations.of(context);
    void fail(Object error) => messenger.error(failureText(l10n, error));

    final client = ref.read(appDependenciesProvider).apiClient;
    final List<Map<String, dynamic>> buses = [];
    try {
      final res = await client.get('client/buses', query: {'pageSize': 100, 'status': 'ACTIVE'});
      final data = res.data;
      final rows = data is List
          ? data
          : (data is Map && data['items'] is List ? data['items'] as List : const <Object?>[]);
      for (final row in rows) {
        if (row is Map<String, dynamic> && row['id'] != trip.busId) buses.add(row);
      }
    } catch (error) {
      fail(error);
      return;
    }
    if (!context.mounted) return;

    final reasonCtrl = TextEditingController();
    String? busId;
    bool saving = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Change bus for ${trip.code}'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (buses.isEmpty)
                  const Text('No other active bus found.')
                else ...[
                  const Text(
                    'The new bus must have the same sold and blocked seat numbers. Passengers get a message.',
                    style: TextStyle(fontSize: 13, color: AbraColors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: const Key('change-bus-bus'),
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'New bus'),
                    items: [
                      for (final bus in buses)
                        DropdownMenuItem(
                          value: bus['id'] as String,
                          child: Text(
                            '${bus['registrationNumber'] ?? ''} ${bus['name'] ?? ''}'.trim(),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => busId = value,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('change-bus-reason'),
                    controller: reasonCtrl,
                    maxLength: 300,
                    decoration: const InputDecoration(labelText: 'Reason'),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            if (buses.isNotEmpty)
              FilledButton(
                key: const Key('change-bus-save'),
                onPressed: saving
                    ? null
                    : () async {
                        final reason = reasonCtrl.text.trim();
                        if (busId == null || reason.isEmpty) {
                          messenger.warning('Pick a bus and enter a reason.');
                          return;
                        }
                        final nav = Navigator.of(ctx);
                        setDialogState(() => saving = true);
                        try {
                          await client.post('client/trips/${trip.id}/bus', body: {
                            'busId': busId,
                            'reason': reason,
                          });
                          nav.pop();
                          _refresh();
                          messenger.success(
                            'Bus changed.',
                            message: 'Passengers are being told.',
                          );
                        } catch (error) {
                          if (ctx.mounted) setDialogState(() => saving = false);
                          fail(error);
                        }
                      },
                child: const Text('Change bus'),
              ),
          ],
        ),
      ),
    );
  }

  void _showAddTripDialog(BuildContext context) async {
    final messenger = AbraToast.of(context);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final routesRes = await client.get('client/routes', query: {'pageSize': 100});
      final busesRes = await client.get('client/buses', query: {'pageSize': 100, 'status': 'ACTIVE'});

      // The prices saved on the Fares page fill in the fare below. Without
      // them (or without the permission) the owner types it as before.
      final fares = <Map<Object?, Object?>>[];
      try {
        final faresRes = await client.get('client/fares', query: {'pageSize': 100, 'status': 'ACTIVE'});
        final data = faresRes.data;
        final rows = data is List ? data : (data is Map && data['items'] is List ? data['items'] as List : const <Object?>[]);
        fares.addAll(rows.whereType<Map<Object?, Object?>>());
      } on Object {
        // Not needed to make a trip.
      }

      final List<Map<String, dynamic>> routes = [];
      if (routesRes.data is List) {
        for (final r in routesRes.data as List) {
          if (r is Map<String, dynamic>) routes.add(r);
        }
      } else if (routesRes.data is Map && (routesRes.data as Map)['items'] is List) {
        for (final r in (routesRes.data as Map)['items'] as List) {
          if (r is Map<String, dynamic>) routes.add(r);
        }
      }

      final List<Map<String, dynamic>> buses = [];
      if (busesRes.data is List) {
        for (final b in busesRes.data as List) {
          if (b is Map<String, dynamic>) buses.add(b);
        }
      } else if (busesRes.data is Map && (busesRes.data as Map)['items'] is List) {
        for (final b in (busesRes.data as Map)['items'] as List) {
          if (b is Map<String, dynamic>) buses.add(b);
        }
      }

      if (!context.mounted) return;

      if (routes.isEmpty || buses.isEmpty) {
        messenger.warning(
          'Please ensure you have at least one route and one active bus before adding a trip.',
        );
        return;
      }

      String selectedRouteId = routes.first['id'] as String;
      String selectedBusId = buses.first['id'] as String;
      final now = DateTime.now().add(const Duration(days: 1));
      final dateCtrl = TextEditingController(text: now.toIso8601String().substring(0, 10));
      final timeCtrl = TextEditingController();
      final fareCtrl = TextEditingController();
      bool publishImmediately = false;

      // A fare the owner typed is never replaced.
      String filled = '';
      void fillFare() {
        final typed = fareCtrl.text.trim();
        if (typed.isNotEmpty && typed != filled) return;
        final busType = buses.where((b) => b['id'] == selectedBusId).firstOrNull?['busTypeName'];
        final fare = fares
            .where((f) => f['routeId'] == selectedRouteId && f['seatType'] == busType && f['status'] != 'INACTIVE')
            .firstOrNull;
        final day = DateTime.tryParse(dateCtrl.text.trim())?.weekday;
        final paise = fare?[day == DateTime.saturday || day == DateTime.sunday ? 'weekend' : 'weekday'];
        filled = paise is num && paise > 0
            ? (paise % 100 == 0 ? '${paise ~/ 100}' : (paise / 100).toStringAsFixed(2))
            : '';
        fareCtrl.text = filled;
      }

      fillFare();
      dateCtrl.addListener(fillFare);

      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlgState) => AlertDialog(
            title: const Text('New trip'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedRouteId,
                      decoration: const InputDecoration(labelText: 'Route'),
                      items: routes.map((r) => DropdownMenuItem<String>(
                        value: r['id'] as String,
                        child: Text(r['name'] as String? ?? 'Route'),
                      )).toList(),
                      onChanged: (v) {
                        if (v != null) setDlgState(() => selectedRouteId = v);
                        fillFare();
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedBusId,
                      decoration: const InputDecoration(labelText: 'Bus'),
                      items: buses.map((b) => DropdownMenuItem<String>(
                        value: b['id'] as String,
                        child: Text('${b['registrationNumber'] ?? b['name']} (${b['seatCapacity'] ?? 36} seats)'),
                      )).toList(),
                      onChanged: (v) {
                        if (v != null) setDlgState(() => selectedBusId = v);
                        fillFare();
                      },
                    ),
                    const SizedBox(height: 12),
                    AbraDatePickerField(
                      labelText: 'Travel Date (YYYY-MM-DD)',
                      controller: dateCtrl,
                    ),
                    const SizedBox(height: 12),
                    AbraTimePickerField(
                      labelText: 'Departure Time (HH:MM)',
                      controller: timeCtrl,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: fareCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Starting Fare (₹)', suffixText: 'per seat'),
                    ),
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Publish immediately (put on sale)', style: TextStyle(fontSize: 13)),
                      value: publishImmediately,
                      onChanged: (val) => setDlgState(() => publishImmediately = val ?? false),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  final fareVal = (double.tryParse(fareCtrl.text.trim()) ?? 0) * 100;
                  final problem = timeCtrl.text.trim().isEmpty
                      ? 'Choose the departure time.'
                      : fareVal < 10000
                      ? 'Enter the starting fare, at least ₹100.'
                      : null;
                  if (problem != null) {
                    messenger.warning(problem);
                    return;
                  }
                  final nav = Navigator.of(ctx);
                  final l10n = AbraLocalizations.of(ctx);
                  try {
                    await client.post('client/trips', body: {
                      'routeId': selectedRouteId,
                      'busId': selectedBusId,
                      'travelDate': dateCtrl.text.trim(),
                      'departureTime': timeCtrl.text.trim(),
                      'startingFarePaise': fareVal.round(),
                      'publish': publishImmediately,
                    });
                    nav.pop();
                    _refresh();
                    messenger.success(
                      publishImmediately ? 'Published. Customers can book it now.' : 'Trip created as draft.',
                    );
                  } catch (err) {
                    messenger.error(failureText(l10n, err));
                  }
                },
                child: const Text('Create trip'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      messenger.error('Failed to prepare trip form: $e');
    }
  }
}

// ===== 4. TRIP DETAILS & SEATS DIALOG =====

/// A bus can be swapped only while the trip is on sale and has not left.
bool _busCanChange(ClientTripItem trip) =>
    const {'SCHEDULED', 'BOARDING', 'DELAYED'}.contains(trip.status);

class _TripDetailDialog extends ConsumerStatefulWidget {
  const _TripDetailDialog({
    required this.trip,
    required this.onRefresh,
    required this.onAssignDriver,
    required this.onChangeBus,
    required this.onDelay,
    required this.onCancel,
    required this.onPublish,
  });

  final ClientTripItem trip;
  final VoidCallback onRefresh;
  final VoidCallback onAssignDriver;
  final VoidCallback onChangeBus;
  final VoidCallback onDelay;
  final VoidCallback onCancel;
  final VoidCallback onPublish;

  @override
  ConsumerState<_TripDetailDialog> createState() => _TripDetailDialogState();
}

class _TripDetailDialogState extends ConsumerState<_TripDetailDialog> {
  List<ClientSeatItem>? _seats;
  bool _loadingSeats = false;
  String? _seatsError;
  /// No seat inventory yet (a draft): the seats shown are the bus's layout, read-only.
  bool _seatsArePreview = false;

  @override
  void initState() {
    super.initState();
    _loadSeats();
  }

  Future<void> _loadSeats() async {
    setState(() {
      _loadingSeats = true;
      _seatsError = null;
    });
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      List<ClientSeatItem> parse(Object? data) => [
            if (data is List)
              for (final raw in data)
                if (raw is Map<String, dynamic>) ClientSeatItem.fromJson(raw),
          ];
      final res = await client.get('client/trips/${widget.trip.id}/seats');
      var seats = parse(res.data);
      var preview = false;
      if (seats.isEmpty) {
        // Seats go on sale when the trip is published; until then show the bus's layout
        try {
          final layout = await client.get('client/trips/${widget.trip.id}/seats/preview');
          seats = parse(layout.data);
          preview = seats.isNotEmpty;
        } on Object {
          // No layout to preview: the "no seat layout" message stays
        }
      }
      // The server lists seats in stored order, which can be jumbled (17, 18, 28, 27, 8…)
      seats.sort((a, b) => compareSeatNumbers(a.seatNumber, b.seatNumber));
      setState(() {
        _seats = seats;
        _seatsArePreview = preview;
        _loadingSeats = false;
      });
    } catch (err) {
      setState(() {
        _seatsError = err.toString();
        _loadingSeats = false;
      });
    }
  }

  Future<void> _blockSeat(ClientSeatItem seat) async {
    final reasonCtrl = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Block seat ${seat.seatNumber}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Blocking a seat holds it from public customer search and bookings.'),
            const SizedBox(height: 12),
            TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Reason for blocking')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Block seat')),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    final messenger = AbraToast.of(context);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      await client.post('client/trips/${widget.trip.id}/seats/block', body: {
        'seatNumbers': [seat.seatNumber],
        'reason': reasonCtrl.text.trim(),
      });
      await _loadSeats();
      widget.onRefresh();
      messenger.success('Seat(s) blocked.');
    } catch (e) {
      messenger.error('Failed: $e');
    }
  }

  Future<void> _unblockSeat(ClientSeatItem seat) async {
    final messenger = AbraToast.of(context);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      await client.post('client/trips/${widget.trip.id}/seats/unblock', body: {
        'seatNumbers': [seat.seatNumber],
      });
      await _loadSeats();
      widget.onRefresh();
      messenger.success('Seat(s) unblocked.');
    } catch (e) {
      messenger.error('Failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final t = widget.trip;
    final dep = t.departureAt.isNotEmpty
        ? formatIndiaYmdHm(t.departureAt)
        : '${t.travelDate} ${t.departureTime}';

    final bookedCount = _seats != null
        ? _seats!.where((s) => s.isBooked).length
        : t.bookedSeats;
    final blockedCount = _seats != null
        ? _seats!.where((s) => s.isBlocked).length
        : t.blockedSeats;
    final totalSeats = _seats != null && _seats!.isNotEmpty
        ? _seats!.length
        : t.totalSeats;

    final hasUpper = _seats != null && _seats!.any((s) => s.deck == 'UPPER');
    final lowerSeats = _seats != null ? _seats!.where((s) => s.deck != 'UPPER').toList() : <ClientSeatItem>[];
    final upperSeats = _seats != null ? _seats!.where((s) => s.deck == 'UPPER').toList() : <ClientSeatItem>[];

    return AlertDialog(
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text('${t.code} · ${t.route}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          ),
          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        ],
      ),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PortalStatusChip(status: t.status),
                  Text(dep, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('• ${t.bus} • ${t.busType}', style: const TextStyle(color: AbraColors.textSecondary)),
                ],
              ),
              if (t.status == 'DELAYED') ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AbraColors.orangeContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.schedule, size: 18, color: AbraColors.orangeDark),
                      const SizedBox(width: 8),
                      Text(
                        'Delayed by ${t.delayMinutes ?? 0} min${t.delayReason != null ? ': ${t.delayReason}' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w600, color: AbraColors.orangeDark),
                      ),
                    ],
                  ),
                ),
              ],
              if (t.status == 'CANCELLED') ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AbraColors.dangerContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.cancel_outlined, size: 18, color: AbraColors.danger),
                      const SizedBox(width: 8),
                      Text(
                        'Cancelled${t.cancellationReason != null ? ': ${t.cancellationReason}' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w600, color: AbraColors.danger),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AbraColors.lightGray,
                  borderRadius: BorderRadius.circular(AbraRadius.md),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Column(
                      children: [
                        Text(l10n.text(PortalStrings.driverLabel), style: const TextStyle(fontSize: 11, color: AbraColors.textSecondary)),
                        const SizedBox(height: 2),
                        Text(t.driver ?? 'Unassigned', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    Column(
                      children: [
                        Text(l10n.text(PortalStrings.bookedSeatsLabel), style: const TextStyle(fontSize: 11, color: AbraColors.textSecondary)),
                        const SizedBox(height: 2),
                        Text('$bookedCount / $totalSeats', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    Column(
                      children: [
                        Text(l10n.text(PortalStrings.blockedSeatsLabel), style: const TextStyle(fontSize: 11, color: AbraColors.textSecondary)),
                        const SizedBox(height: 2),
                        Text('$blockedCount', style: const TextStyle(fontWeight: FontWeight.bold, color: AbraColors.orangeDark)),
                      ],
                    ),
                    Column(
                      children: [
                        Text(l10n.text(PortalStrings.baseFareLabel), style: const TextStyle(fontSize: 11, color: AbraColors.textSecondary)),
                        const SizedBox(height: 2),
                        Text(_formatRs(t.startingFarePaise), style: const TextStyle(fontWeight: FontWeight.bold, color: AbraColors.tealDark)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(l10n.text(PortalStrings.seatInventoryTitle), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  Row(
                    children: [
                      _seatLegend(Colors.white, AbraColors.border, l10n.text(PortalStrings.legendAvailable)),
                      const SizedBox(width: 8),
                      _seatLegend(AbraColors.blue, AbraColors.blue, l10n.text(PortalStrings.legendBooked)),
                      const SizedBox(width: 8),
                      _seatLegend(AbraColors.orangeDark, AbraColors.orangeDark, l10n.text(PortalStrings.legendBlocked)),
                      const SizedBox(width: 8),
                      _seatLegend(const Color(0xFFFCE4EC), const Color(0xFFE91E63), l10n.text(PortalStrings.legendLadies)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_loadingSeats)
                const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
              else if (_seatsError != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(l10n.text(PortalStrings.seatsDraftUnavailable), style: const TextStyle(color: AbraColors.textSecondary)),
                )
              else if (_seats == null || _seats!.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(l10n.text(PortalStrings.noSeatLayoutGenerated), style: const TextStyle(color: AbraColors.textSecondary)),
                )
              else ...[
              if (_seatsArePreview)
                Container(
                  key: const Key('trip-seats-preview-note'),
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AbraColors.lightGray,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.visibility_outlined, size: 16, color: AbraColors.textSecondary),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Preview: seats go on sale when you publish this trip.',
                          style: TextStyle(fontSize: 12, color: AbraColors.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ),
              if (hasUpper && upperSeats.isNotEmpty) ...[
                Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  crossAxisAlignment: WrapCrossAlignment.start,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(l10n.text(PortalStrings.deckLower), style: const TextStyle(fontWeight: FontWeight.bold, color: AbraColors.textSecondary, fontSize: 12)),
                        ),
                        _buildDeckGrid(lowerSeats, l10n, isUpper: false),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(l10n.text(PortalStrings.deckUpper), style: const TextStyle(fontWeight: FontWeight.bold, color: AbraColors.textSecondary, fontSize: 12)),
                        ),
                        _buildDeckGrid(upperSeats, l10n, isUpper: true),
                      ],
                    ),
                  ],
                ),
              ] else
                _buildDeckGrid(lowerSeats, l10n, isUpper: false),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          key: const Key('download-manifest'),
          icon: const Icon(Icons.download, size: 16),
          label: Text(l10n.text(PortalStrings.downloadManifest)),
          onPressed: () async {
            final messenger = AbraToast.of(context);
            try {
              // The passenger list counted by the server (GET client/trips/:id/manifest.pdf)
              final file = await ref.read(appDependenciesProvider).apiClient.getBytesWithHeaders('client/trips/${t.id}/manifest.pdf');
              final headerName = RegExp(r'''filename="?([^";]+)"?''', caseSensitive: false)
                  .firstMatch(file.headers['content-disposition'] ?? '')
                  ?.group(1)
                  ?.trim();
              final code = t.code.replaceAll(RegExp(r'[^A-Za-z0-9-]'), '');
              final safeCode = code.isNotEmpty && !RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(code) ? code : '';
              final day = t.travelDate.replaceAll(RegExp(r'[^0-9-]'), '');
              final parts = <String>['manifest', if (safeCode.isNotEmpty) safeCode, if (day.isNotEmpty) day];
              final fallback = '${parts.length > 1 ? parts.join('-') : 'manifest-trip'}.pdf';
              final fileName = headerName != null && headerName.isNotEmpty ? headerName : fallback;
              downloadBytesFile(fileName, file.bytes, 'application/pdf');
            } on Object {
              messenger.error(l10n.text(PortalStrings.manifestDownloadError));
            }
          },
        ),
        if (_busCanChange(t))
          TextButton.icon(
            icon: const Icon(Icons.swap_horiz, size: 16),
            label: const Text('Change bus'),
            onPressed: () {
              Navigator.pop(context);
              widget.onChangeBus();
            },
          ),
        if (t.status == 'DRAFT')
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              widget.onPublish();
            },
            child: const Text('Publish Trip'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      ],
    );
  }

  Widget _buildDeckGrid(
    List<ClientSeatItem> seats,
    AbraLocalizations l10n, {
    required bool isUpper,
  }) {
    final useRealLayout = seats.isNotEmpty && seats.every((s) => s.hasLayout);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AbraColors.lightGray.withValues(alpha: 0.5),
        border: Border.all(color: AbraColors.border),
        borderRadius: BorderRadius.circular(AbraRadius.md),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUpper) ...[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AbraColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.drive_eta, size: 16, color: AbraColors.navy),
                      const SizedBox(width: 4),
                      Text(
                        l10n.text(PortalStrings.busFront),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AbraColors.navy,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          if (useRealLayout)
            _buildStructuredLayout(seats, l10n)
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: seats.map((s) => _buildSeatTile(s, l10n)).toList(),
            ),
        ],
      ),
    );
  }

  /// Renders the operator's exact row/column layout with walkway aisles and
  /// distinct SLEEPER / SEMI_SLEEPER / SEAT shapes.
  Widget _buildStructuredLayout(List<ClientSeatItem> seats, AbraLocalizations l10n) {
    final maxRow = seats.map((s) => s.layoutRow!).reduce((a, b) => a > b ? a : b);
    final maxCol = seats.map((s) => s.layoutColumn!).reduce((a, b) => a > b ? a : b);
    final declaredCols = seats.map((s) => s.layoutColumns ?? 0).reduce((a, b) => a > b ? a : b);
    final colCount = (maxCol + 1) > declaredCols ? (maxCol + 1) : declaredCols;
    final aisleSet = <int>{for (final s in seats) ...s.aisleColumns};
    final cells = <(int, int), ClientSeatItem>{
      for (final s in seats) (s.layoutRow!, s.layoutColumn!): s,
    };

    const seatCellWidth = 48.0;
    const aisleWidth = 24.0;
    const colGap = 6.0;
    const rowGap = 8.0;

    double heightOf(ClientSeatItem s) => s.isSleeper ? 72.0 : (s.isSemiSleeper ? 56.0 : 44.0);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var row = 0; row <= maxRow; row++) ...[
            if (row > 0) const SizedBox(height: rowGap),
            Builder(
              builder: (_) {
                final rowSeats = [
                  for (var col = 0; col < colCount; col++)
                    if (cells[(row, col)] != null) cells[(row, col)]!,
                ];
                final rowHeight = rowSeats.isEmpty
                    ? 24.0
                    : rowSeats.map(heightOf).reduce((a, b) => a > b ? a : b);
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var col = 0; col < colCount; col++) ...[
                      if (col > 0) const SizedBox(width: colGap),
                      if (aisleSet.contains(col))
                        SizedBox(width: aisleWidth, height: rowHeight)
                      else if (cells[(row, col)] != null)
                        SizedBox(
                          width: seatCellWidth,
                          height: rowHeight,
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: _buildSeatTile(cells[(row, col)]!, l10n),
                          ),
                        )
                      else
                        SizedBox(width: seatCellWidth, height: rowHeight),
                    ],
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSeatTile(ClientSeatItem s, AbraLocalizations l10n) {
    Color bg = Colors.white;
    Color textCol = AbraColors.textPrimary;
    Color borderCol = AbraColors.border;

    if (s.status == 'BOOKED' || s.status == 'LOCKED') {
      bg = AbraColors.blue;
      textCol = Colors.white;
      borderCol = AbraColors.blue;
    } else if (s.status == 'BLOCKED') {
      bg = AbraColors.orangeDark;
      textCol = Colors.white;
      borderCol = AbraColors.orangeDark;
    } else if (s.status == 'LADIES_ONLY' || s.status == 'LADIES' || s.reservedForLadies) {
      bg = const Color(0xFFFCE4EC);
      textCol = const Color(0xFFE91E63);
      borderCol = const Color(0xFFE91E63);
    }

    final isSleeper = s.isSleeper;
    final isSemi = s.isSemiSleeper;
    final width = isSleeper ? 48.0 : 44.0;
    final height = isSleeper ? 72.0 : (isSemi ? 56.0 : 44.0);
    final typeHint = isSleeper ? 'Sleeper' : (isSemi ? 'Semi-sleeper' : 'Seat');

    return Tooltip(
      message: 'Seat ${s.seatNumber} · $typeHint · ${s.status}',
      child: InkWell(
        key: Key('trip-seat-${s.seatNumber}'),
        onTap: () {
          // A preview has no seats on sale yet: nothing to block
          if (_seatsArePreview) return;
          if (s.status == 'AVAILABLE') {
            _blockSeat(s);
          } else if (s.status == 'BLOCKED') {
            _unblockSeat(s);
          }
        },
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: bg,
            border: Border.all(color: borderCol, width: 1.5),
            borderRadius: BorderRadius.circular(isSleeper ? 6 : 8),
          ),
          child: Stack(
            children: [
              if (isSleeper)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 14,
                    decoration: BoxDecoration(
                      color: borderCol.withValues(alpha: 0.15),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(4),
                        topRight: Radius.circular(4),
                      ),
                      border: Border(bottom: BorderSide(color: borderCol.withValues(alpha: 0.5))),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      l10n.text(PortalStrings.berthLabel),
                      style: const TextStyle(fontSize: 7, fontWeight: FontWeight.w700, letterSpacing: 0.5),
                    ),
                  ),
                ),
              if (isSemi)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: borderCol.withValues(alpha: 0.15),
                      borderRadius: const BorderRadius.only(
                        bottomLeft: Radius.circular(6),
                        bottomRight: Radius.circular(6),
                      ),
                    ),
                  ),
                ),
              Center(
                child: Padding(
                  padding: EdgeInsets.only(top: isSleeper ? 10 : 0, bottom: isSemi ? 4 : 0),
                  child: Text(
                    s.seatNumber,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: textCol),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _seatLegend(Color bg, Color border, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: bg,
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11, color: AbraColors.textSecondary)),
      ],
    );
  }
}
