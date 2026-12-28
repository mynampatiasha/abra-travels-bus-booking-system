import 'package:flutter/material.dart';
import '../../shell/admin_refresh_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/async_value_view.dart';
import '../../core/browser_files.dart';
import '../../core/failure_text.dart';
import '../../l10n/admin_strings.dart';
import '../catalogue/catalogue_repository.dart';
import '../catalogue/widgets/catalogue_common.dart';
import '../catalogue/widgets/resource_form.dart';
import '../dashboard/dashboard_scope.dart';

String _busLabel(JsonMap bus) =>
    '${bus['name']} (${bus['registrationNumber']})';

const _points = <FieldSpec>[
  RefSpec(
    'locationId',
    AdminStrings.fieldLocation,
    'locations?active=true',
    nameOf,
    isRequired: true,
  ),
  NumberSpec(
    'offsetMinutes',
    AdminStrings.fieldOffsetMinutes,
    isRequired: true,
  ),
];

const _fields = <FieldSpec>[
  RefSpec(
    'busId',
    AdminStrings.fieldBus,
    'buses?status=ACTIVE',
    _busLabel,
    isRequired: true,
  ),
  RefSpec(
    'routeId',
    AdminStrings.fieldRoute,
    'routes?status=ACTIVE',
    nameOf,
    isRequired: true,
  ),
  DateSpec('travelDate', AdminStrings.fieldTravelDate, isRequired: true),
  TimeSpec(
    'departureTime',
    AdminStrings.fieldDepartureTime,
    isRequired: true,
  ),
  NumberSpec('durationMinutes', AdminStrings.fieldDuration),
  // Entered in rupees, sent in paise.
  NumberSpec(
    'startingFarePaise',
    AdminStrings.fieldFare,
    isRequired: true,
    allowDecimal: true,
    scale: 100,
  ),
  RowsSpec(
    'boardingPoints',
    AdminStrings.fieldBoardingPoints,
    _points,
    minRows: 1,
  ),
  RowsSpec(
    'droppingPoints',
    AdminStrings.fieldDroppingPoints,
    _points,
    minRows: 1,
  ),
];

JsonMap _withIntegerFare(JsonMap values) => <String, Object?>{
  ...values,
  if (values['startingFarePaise'] is num)
    'startingFarePaise': (values['startingFarePaise']! as num).round(),
};

String _formatAdminTripRs(int paise) {
  if (paise % 100 == 0) {
    return '₹${(paise / 100).toStringAsFixed(0)}';
  }
  return '₹${(paise / 100).toStringAsFixed(2)}';
}

typedef _AdminTripsQuery = ({
  String search,
  String operatorId,
  String routeId,
  String busId,
  String status,
  String when,
  String? travelDate,
  String occupancy,
  int page,
  int pageSize,
  int? sortDir,
  DashboardScope? scope,
});

class _AdminTripsPageResult {
  const _AdminTripsPageResult({
    required this.items,
    required this.page,
    required this.pageSize,
    required this.total,
    required this.onSale,
    required this.drafts,
    required this.running,
    required this.noDriver,
    required this.tripsOnSale,
    required this.seatsSold,
    required this.seatsHeld,
    required this.lowOccupancyCount,
  });

  final List<JsonMap> items;
  final int page;
  final int pageSize;
  final int total;
  final int onSale;
  final int drafts;
  final int running;
  final int noDriver;
  final int tripsOnSale;
  final int seatsSold;
  final int seatsHeld;
  final int lowOccupancyCount;

  bool get hasPrevious => page > 1;
  bool get hasNext => page * pageSize < total;
  int get firstIndex => total == 0 ? 0 : (page - 1) * pageSize + 1;
  int get lastIndex => (page * pageSize) > total ? total : page * pageSize;
}

/// What the dashboard's Trips card counted by. The operator and the route are the page's own filters.
Map<String, String> _scopeFilters(DashboardScope? scope) => scope == null
    ? const <String, String>{}
    : (Map<String, String>.of(scope.listFilters)
        ..remove('operatorId')
        ..remove('routeId'));

final _adminTripsProvider = FutureProvider.autoDispose
    .family<_AdminTripsPageResult, _AdminTripsQuery>((ref, q) async {
      final client = ref.read(appDependenciesProvider).apiClient;
      final query = <String, dynamic>{
        'page': q.page,
        'pageSize': q.pageSize,
        ..._scopeFilters(q.scope),
      };
      if (q.search.isNotEmpty) query['search'] = q.search;
      if (q.operatorId != 'ALL' && q.operatorId.isNotEmpty) {
        query['operatorId'] = q.operatorId;
      }
      if (q.routeId != 'ALL' && q.routeId.isNotEmpty) {
        query['routeId'] = q.routeId;
      }
      if (q.busId != 'ALL' && q.busId.isNotEmpty) {
        query['busId'] = q.busId;
      }
      if (q.status != 'ALL' && q.status.isNotEmpty) {
        query['status'] = q.status;
      }
      if (q.when != 'ALL' && q.when.isNotEmpty) {
        query['when'] = q.when;
      }
      if (q.travelDate != null && q.travelDate!.isNotEmpty) {
        query['travelDate'] = q.travelDate;
      }
      if (q.occupancy != 'ALL' && q.occupancy.isNotEmpty) {
        query['occupancy'] = q.occupancy;
      }
      if (q.sortDir != null) {
        query['sort'] = 'depart';
        query['dir'] = q.sortDir;
      }

      final response = await client.get('admin/trips', query: query);
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        return const _AdminTripsPageResult(
          items: <JsonMap>[],
          page: 1,
          pageSize: 20,
          total: 0,
          onSale: 0,
          drafts: 0,
          running: 0,
          noDriver: 0,
          tripsOnSale: 0,
          seatsSold: 0,
          seatsHeld: 0,
          lowOccupancyCount: 0,
        );
      }

      final rawItems = data['items'];
      final items = rawItems is List
          ? rawItems.whereType<Map<dynamic, dynamic>>().map((e) => Map<String, Object?>.from(e)).toList()
          : const <JsonMap>[];
      final kpis = data['kpis'] is Map
          ? Map<String, Object?>.from(data['kpis'] as Map)
          : const <String, Object?>{};
      return _AdminTripsPageResult(
        items: items,
        page: (data['page'] as num?)?.toInt() ?? q.page,
        pageSize: (data['pageSize'] as num?)?.toInt() ?? q.pageSize,
        total: (data['total'] as num?)?.toInt() ?? items.length,
        onSale: (kpis['onSale'] as num?)?.toInt() ?? 0,
        drafts: (kpis['drafts'] as num?)?.toInt() ?? 0,
        running: (kpis['running'] as num?)?.toInt() ?? 0,
        noDriver: (kpis['noDriver'] as num?)?.toInt() ?? 0,
        tripsOnSale: (kpis['tripsOnSale'] as num?)?.toInt() ?? 0,
        seatsSold: (kpis['seatsSold'] as num?)?.toInt() ?? 0,
        seatsHeld: (kpis['seatsHeld'] as num?)?.toInt() ?? 0,
        lowOccupancyCount: (kpis['lowOccupancyCount'] as num?)?.toInt() ?? 0,
      );
    });

// ==========================================
// 1. ADMIN TRIPS PAGE (TripsAdminManageScreen)
// ==========================================

class AdminTripsPage extends ConsumerStatefulWidget {
  const AdminTripsPage({this.initialSearch, this.scope, super.key});

  final String? initialSearch;

  /// The dashboard's filters, when its Trips card opened the page.
  final DashboardScope? scope;

  @override
  ConsumerState<AdminTripsPage> createState() => _AdminTripsPageState();
}

class _AdminTripsPageState extends ConsumerState<AdminTripsPage> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  late DashboardScope? _scope = widget.scope;
  late String _selectedOperator = _orAll(widget.scope?.operatorId);
  late String _selectedRoute = _orAll(widget.scope?.routeId);
  String _selectedBus = 'ALL';
  String _selectedStatus = 'ALL';
  late String _selectedWhen = widget.scope == null ? 'up' : 'ALL';
  DateTime? _departsOn;
  int? _sortDir;
  int _page = 1;
  static const int _pageSize = 20;

  static String _orAll(String? id) => id == null || id.isEmpty ? 'ALL' : id;

  @override
  void initState() {
    super.initState();
    final search = widget.initialSearch?.trim() ?? '';
    if (search.isNotEmpty) {
      _searchController.text = search;
      _searchQuery = search;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String? get _travelDateStr => _departsOn == null
      ? null
      : '${_departsOn!.year.toString().padLeft(4, '0')}-'
          '${_departsOn!.month.toString().padLeft(2, '0')}-'
          '${_departsOn!.day.toString().padLeft(2, '0')}';

  _AdminTripsQuery _buildQuery() => (
    search: _searchQuery,
    operatorId: _selectedOperator,
    routeId: _selectedRoute,
    busId: _selectedBus,
    status: _selectedStatus,
    when: _departsOn != null ? 'ALL' : _selectedWhen,
    travelDate: _travelDateStr,
    occupancy: 'ALL',
    page: _page,
    pageSize: _pageSize,
    sortDir: _sortDir,
    scope: _scope,
  );

  Future<void> _exportTrips() async {
    final messenger = AbraToast.of(context);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final q = _buildQuery();
      final rows = <List<Object?>>[];
      for (var page = 1; page <= 100; page++) {
        final query = <String, dynamic>{
          'page': page,
          'pageSize': 100,
          ..._scopeFilters(q.scope),
          if (q.search.isNotEmpty) 'search': q.search,
          if (q.operatorId != 'ALL') 'operatorId': q.operatorId,
          if (q.routeId != 'ALL') 'routeId': q.routeId,
          if (q.busId != 'ALL') 'busId': q.busId,
          if (q.status != 'ALL') 'status': q.status,
          if (q.when != 'ALL') 'when': q.when,
          if (q.travelDate != null) 'travelDate': q.travelDate,
          if (q.sortDir != null) ...{'sort': 'depart', 'dir': q.sortDir},
        };
        final resp = await client.get('admin/trips', query: query);
        final data = resp.data;
        if (data is! Map<String, dynamic>) break;
        final items = data['items'];
        if (items is! List || items.isEmpty) break;
        for (final raw in items) {
          if (raw is! Map) continue;
          final t = raw;
          final routeRemoved = t['routeRemoved'] == true;
          final routeLabel = routeRemoved ? 'Route removed' : '${t['route'] ?? ''}';
          final rawDepart = t['departureAt'] as String?;
          final departs = (rawDepart != null && rawDepart.isNotEmpty)
              ? formatIndiaYmdHm(rawDepart)
              : '${t['travelDate'] ?? ''} ${t['departureTime'] ?? ''}';
          rows.add(<Object?>[
            t['code'] ?? '',
            routeLabel,
            departs,
            t['bus'] ?? '',
            t['operatorName'] ?? '',
            t['driver'] ?? '',
            '${t['bookedSeats'] ?? 0}/${t['totalSeats'] ?? 0}',
            _formatAdminTripRs((t['startingFarePaise'] as num?)?.toInt() ?? 0),
            t['status'] ?? '',
          ]);
        }
        final total = (data['total'] as num?)?.toInt() ?? 0;
        if (page * 100 >= total) break;
      }
      if (!mounted) return;
      if (rows.isEmpty) {
        messenger.info('Nothing to export.');
        return;
      }
      downloadBytesFile(
        AbraExcel.fileName('trips'),
        AbraExcel.build(
          header: const <String>[
            'Trip',
            'Route',
            'Departs',
            'Bus',
            'Operator',
            'Captain',
            'Booked',
            'Fare',
            'Status',
          ],
          rows: rows,
        ),
        mimeType: AbraExcel.mimeType,
      );
    } on Object catch (error) {
      if (mounted) messenger.error(failureText(AbraLocalizations.of(context), error));
    }
  }

  static const _whenLabels = <String, String>{
    'up': 'Upcoming',
    'today': 'Today',
    'past': 'Past',
    'ALL': 'All time',
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final access = ref.watch(accessProvider);
    final isPlatform = access.hasPlatformScope;
    final repo = ref.read(catalogueRepositoryProvider);

    final query = _buildQuery();
    final tripsAsync = ref.watch(_adminTripsProvider(query));
    final operatorsAsync = isPlatform
        ? ref.watch(resourceListProvider(const ResourceQuery('operators', pageSize: 100)))
        : null;
    final routesAsync = ref.watch(resourceListProvider(const ResourceQuery('routes', pageSize: 100)));
    final busesAsync = ref.watch(resourceListProvider(const ResourceQuery('buses', pageSize: 100)));

    final isDark = Theme.of(context).brightness == Brightness.dark;

    final operators = isPlatform && operatorsAsync?.value != null
        ? operatorsAsync!.value!.items
        : const <JsonMap>[];
    final routes = routesAsync.value?.items ?? const <JsonMap>[];
    final buses = busesAsync.value?.items ?? const <JsonMap>[];

    final hasFilters = _searchQuery.isNotEmpty ||
        _selectedOperator != 'ALL' ||
        _selectedRoute != 'ALL' ||
        _selectedBus != 'ALL' ||
        _selectedStatus != 'ALL' ||
        _selectedWhen != 'up' ||
        _scope != null ||
        _departsOn != null;

    return AdminPageRefreshHook(
      onRefresh: () {
        ref
          ..invalidate(_adminTripsProvider(query))
          ..invalidate(_tripContextProvider);
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AbraFilterBar(
              filters: [
                AbraFilterSearch(
                  controller: _searchController,
                  hint: 'Search TRP, route, bus…',
                  onChanged: (_) {},
                  onSubmitted: (val) => setState(() {
                    _searchQuery = val.trim();
                    _page = 1;
                  }),
                ),
                if (isPlatform)
                  AbraFilterDropdown<String>(
                    label: 'Operator',
                    value: _selectedOperator == 'ALL' ? '' : _selectedOperator,
                    width: 170,
                    items: <String?, String>{
                      '': 'All Operators',
                      for (final op in operators)
                        op['id'] as String:
                            (op['name'] as String?) ?? (op['companyName'] as String?) ?? op['id'] as String,
                    },
                    onChanged: (val) => setState(() {
                      _selectedOperator = (val == null || val.isEmpty) ? 'ALL' : val;
                      _page = 1;
                    }),
                  ),
                AbraFilterDropdown<String>(
                  label: 'Route',
                  value: _selectedRoute == 'ALL' ? '' : _selectedRoute,
                  width: 170,
                  items: <String?, String>{
                    '': 'All Routes',
                    for (final r in routes)
                      r['id'] as String: nameOf(r),
                  },
                  onChanged: (val) => setState(() {
                    _selectedRoute = (val == null || val.isEmpty) ? 'ALL' : val;
                    _page = 1;
                  }),
                ),
                AbraFilterDropdown<String>(
                  label: 'Bus',
                  value: _selectedBus == 'ALL' ? '' : _selectedBus,
                  width: 165,
                  items: <String?, String>{
                    '': 'All Buses',
                    for (final b in buses)
                      b['id'] as String: (b['registrationNumber'] as String?) ?? nameOf(b),
                  },
                  onChanged: (val) => setState(() {
                    _selectedBus = (val == null || val.isEmpty) ? 'ALL' : val;
                    _page = 1;
                  }),
                ),
                AbraFilterDropdown<String>(
                  label: 'Status',
                  value: _selectedStatus == 'ALL' ? '' : _selectedStatus,
                  width: 150,
                  items: const <String?, String>{
                    '': 'All Statuses',
                    'DRAFT': 'Draft',
                    'SCHEDULED': 'Scheduled',
                    'BOARDING': 'Boarding',
                    'DEPARTED': 'Departed',
                    'IN_TRANSIT': 'In Transit',
                    'DELAYED': 'Delayed',
                    'CANCELLED': 'Cancelled',
                    'ARRIVED': 'Arrived',
                  },
                  onChanged: (val) => setState(() {
                    _selectedStatus = (val == null || val.isEmpty) ? 'ALL' : val;
                    _page = 1;
                  }),
                ),
                AbraFilterDropdown<String>(
                  label: 'When',
                  value: _departsOn != null ? 'date' : _selectedWhen,
                  width: 155,
                  items: <String?, String>{
                    ..._whenLabels,
                    'date': _departsOn != null ? _travelDateStr! : 'Pick a date…',
                  },
                  onChanged: (val) async {
                    if (val == 'date') {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _departsOn ?? DateTime.now(),
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2030),
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          _departsOn = picked;
                          _page = 1;
                        });
                      }
                      return;
                    }
                    setState(() {
                      _departsOn = null;
                      _selectedWhen = val ?? 'up';
                      _page = 1;
                    });
                  },
                ),
              ],
              onClear: hasFilters
                  ? () => setState(() {
                      _searchController.clear();
                      _searchQuery = '';
                      _scope = null;
                      _selectedOperator = 'ALL';
                      _selectedRoute = 'ALL';
                      _selectedBus = 'ALL';
                      _selectedStatus = 'ALL';
                      _selectedWhen = 'up';
                      _departsOn = null;
                      _page = 1;
                    })
                  : null,
              actions: [
                AbraBarButton.export(
                  key: const Key('tripsExportExcel'),
                  onPressed: _exportTrips,
                ),
                if (access.can(PermissionKeys.tripsCreate))
                  AbraBarButton.create(
                    label: 'Add',
                    onPressed: () async {
                      final created = await showResourceForm(
                        context,
                        title: l10n.text(AdminStrings.tripCreateTitle),
                        fields: _fields,
                        onSubmit: (values) => repo.post('trips', _withIntegerFare(values)),
                      );
                      if (created == true) {
                        ref.invalidate(_adminTripsProvider);
                      }
                    },
                  ),
              ],
              chips: AbraFilterChips(
                chips: [
                  ...?_scope?.chips(showOperator: false, showRoute: false),
                  if (_searchQuery.isNotEmpty) AbraFilterChipData('Search', _searchQuery),
                  if (_selectedOperator != 'ALL')
                    AbraFilterChipData(
                      'Operator',
                      operators
                              .where((op) => op['id'] == _selectedOperator)
                              .map((op) => (op['name'] as String?) ?? (op['companyName'] as String?) ?? _selectedOperator)
                              .firstOrNull ??
                          _selectedOperator,
                    ),
                  if (_selectedRoute != 'ALL')
                    AbraFilterChipData(
                      'Route',
                      routes
                              .where((r) => r['id'] == _selectedRoute)
                              .map(nameOf)
                              .firstOrNull ??
                          _selectedRoute,
                    ),
                  if (_selectedBus != 'ALL')
                    AbraFilterChipData(
                      'Bus',
                      buses
                              .where((b) => b['id'] == _selectedBus)
                              .map((b) => (b['registrationNumber'] as String?) ?? nameOf(b))
                              .firstOrNull ??
                          _selectedBus,
                    ),
                  if (_selectedStatus != 'ALL') AbraFilterChipData('Status', _selectedStatus),
                  if (_departsOn != null) AbraFilterChipData('Departs on', _travelDateStr!),
                  if (_selectedWhen != 'up' && _scope == null) AbraFilterChipData('When', _whenLabels[_selectedWhen] ?? _selectedWhen),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Summary cards + Full-width square table
            tripsAsync.when(
              data: (pageData) {
                final items = pageData.items;
                final now = DateTime.now();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AbraSummaryCards(
                      cards: [
                        AbraSummaryCard(
                          icon: Icons.calendar_today,
                          value: '${pageData.onSale}',
                          label: 'On sale',
                          tone: AbraCardTone.blue,
                        ),
                        AbraSummaryCard(
                          icon: Icons.edit_note,
                          value: '${pageData.drafts}',
                          label: 'Drafts',
                          tone: AbraCardTone.green,
                        ),
                        AbraSummaryCard(
                          icon: Icons.navigation_outlined,
                          value: '${pageData.running}',
                          label: 'Running now',
                          tone: AbraCardTone.amber,
                        ),
                        AbraSummaryCard(
                          icon: Icons.person_off_outlined,
                          value: '${pageData.noDriver}',
                          label: 'Without a captain',
                          tone: AbraCardTone.violet,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    AbraTableFrame(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LayoutBuilder(
                            builder: (context, box) => SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(minWidth: box.maxWidth),
                                child: AbraGridTable(
                                  table: DataTable(
                                    columnSpacing: 20,
                                    headingRowHeight: 44,
                                    dataRowMinHeight: 54,
                                    dataRowMaxHeight: 58,
                                    sortColumnIndex: _sortDir != null ? 3 : null,
                                    sortAscending: _sortDir != -1,
                                    columns: [
                                      const DataColumn(label: Text('Trip')),
                                      const DataColumn(label: Text('Status')),
                                      const DataColumn(label: Text('Route')),
                                      DataColumn(
                                        label: const Text('Departs'),
                                        onSort: (_, ascending) => setState(() {
                                          _sortDir = ascending ? 1 : -1;
                                          _page = 1;
                                        }),
                                      ),
                                      const DataColumn(label: Text('Bus')),
                                      const DataColumn(label: Text('Operator')),
                                      const DataColumn(label: Text('Captain')),
                                      const DataColumn(label: Text('Booked')),
                                      const DataColumn(label: Text('Fare')),
                                      const DataColumn(label: Text('Actions')),
                                    ],
                                    rows: [
                                      for (final t in items)
                                        _buildTripRow(context, ref, t, l10n, access, repo, now),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const Divider(height: 1, color: AbraTableStyle.rowLine),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  pageData.total == 0
                                      ? '0 of 0'
                                      : '${pageData.firstIndex}–${pageData.lastIndex} of ${pageData.total}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                  ),
                                ),
                                Row(
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.chevron_left),
                                      onPressed: pageData.hasPrevious
                                          ? () => setState(() => _page--)
                                          : null,
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.chevron_right),
                                      onPressed: pageData.hasNext
                                          ? () => setState(() => _page++)
                                          : null,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
              loading: () => const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (err, _) => Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Error loading trips: $err', style: const TextStyle(color: Colors.red)),
              ),
            ),
          ],
        ),
      ),
    ));
  }

  Widget _buildStatusCell(JsonMap t, DateTime now) => _buildTripStatusBadge(t, now);

  DataRow _buildTripRow(
    BuildContext context,
    WidgetRef ref,
    JsonMap t,
    AbraLocalizations l10n,
    AccessState access,
    CatalogueRepository repo,
    DateTime now,
  ) {
    final tripId = t['id'] as String;
    final status = (t['status'] as String?) ?? 'DRAFT';
    final routeRemoved = t['routeRemoved'] == true;
    final routeName = (t['route'] as String?) ?? '';
    final busReg = (t['bus'] as String?) ?? 'Bus';
    final busSub = (t['busName'] as String?)?.trim().isNotEmpty == true
        ? '${t['busName']}'
        : ((t['busType'] as String?) ?? '');
    final rawDepart = t['departureAt'] as String?;
    final departure = (rawDepart != null && rawDepart.isNotEmpty)
        ? formatIndiaYmdHm(rawDepart)
        : '${t['travelDate']} ${t['departureTime']}';
    final farePaise = (t['startingFarePaise'] as num?)?.toInt() ?? 0;
    final fareStr = _formatAdminTripRs(farePaise);
    final driver = (t['driver'] as String?) ?? '';

    final totalSeats = (t['totalSeats'] as num?)?.toInt() ?? 0;
    final bookedSeats = (t['bookedSeats'] as num?)?.toInt() ?? 0;
    final pct = totalSeats > 0 ? bookedSeats / totalSeats : 0.0;

    final seatsWidget = status == 'DRAFT'
        ? const Text('—', style: TextStyle(fontSize: 12))
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 56,
                child: LinearProgressIndicator(
                  value: pct,
                  color: pct > 0.75 ? AbraColors.teal : AbraColors.blue,
                  backgroundColor: AbraColors.lightGray,
                ),
              ),
              const SizedBox(width: 8),
              Text('$bookedSeats/$totalSeats', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          );

    return DataRow(
      cells: [
        DataCell(Text('${t['code'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800))),
        DataCell(_buildStatusCell(t, now)),
        DataCell(
          routeRemoved || routeName.isEmpty
              ? const Text(
                  'Route removed',
                  style: TextStyle(fontStyle: FontStyle.italic, color: Color(0xFF64748B)),
                )
              : Text(routeName),
        ),
        DataCell(Text(departure)),
        DataCell(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(busReg, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (busSub.isNotEmpty)
                Text(busSub, style: const TextStyle(fontSize: 11, color: AbraColors.textSecondary)),
            ],
          ),
        ),
        DataCell(Text('${t['operatorName'] ?? ''}')),
        DataCell(
          driver.isNotEmpty
              ? Text(driver, style: const TextStyle(fontWeight: FontWeight.w600))
              : const Text('Not assigned', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
        ),
        DataCell(seatsWidget),
        DataCell(Text(fareStr, style: const TextStyle(fontWeight: FontWeight.w600))),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'View',
                icon: const Icon(Icons.visibility_outlined, size: 18),
                onPressed: () async {
                  final changed = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => TripDetailDialog(tripId: tripId),
                  );
                  if (changed == true) {
                    ref.invalidate(_adminTripsProvider);
                  }
                },
              ),
              if (status == 'DRAFT' && access.can(PermissionKeys.tripsUpdate))
                IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: () async {
                    final updated = await showResourceForm(
                      context,
                      title: l10n.text(AdminStrings.tripEditTitle),
                      fields: _fields,
                      initial: t,
                      onSubmit: (values) => repo.put('trips/$tripId', _withIntegerFare(values)),
                    );
                    if (updated == true) {
                      ref.invalidate(_adminTripsProvider);
                    }
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ==========================================
// 2. TRIP DETAIL DIALOG (WITH PUBLISH CHECKLIST)
// ==========================================

class _TripContext {
  const _TripContext({
    required this.trip,
    this.operator,
    this.bus,
    this.route,
    this.locations = const <String, JsonMap>{},
  });

  final JsonMap trip;
  final JsonMap? operator;
  final JsonMap? bus;
  final JsonMap? route;
  final Map<String, JsonMap> locations;
}

final _tripContextProvider = FutureProvider.autoDispose
    .family<_TripContext, String>((ref, tripId) async {
  final repository = ref.watch(catalogueRepositoryProvider);
  final trip = await repository.get('trips/$tripId');

  Future<JsonMap?> optional(String path) async {
    try {
      return await repository.get(path);
    } on Object {
      return null;
    }
  }

  final locationIds = <String>{
    for (final list in <Object?>[
      trip['boardingPoints'],
      trip['droppingPoints'],
    ])
      if (list is List)
        for (final point in list)
          if (point is Map && point['locationId'] != null)
            point['locationId']! as String,
  };

  final results = await Future.wait<JsonMap?>([
    optional('operators/${trip['operatorId']}'),
    optional('buses/${trip['busId']}'),
    optional('routes/${trip['routeId']}'),
    for (final id in locationIds) optional('locations/$id'),
  ]);

  return _TripContext(
    trip: trip,
    operator: results[0],
    bus: results[1],
    route: results[2],
    locations: <String, JsonMap>{
      for (final location in results.skip(3).whereType<JsonMap>())
        location['id']! as String: location,
    },
  );
});

class TripDetailDialog extends ConsumerStatefulWidget {
  const TripDetailDialog({required this.tripId, super.key});

  final String tripId;

  @override
  ConsumerState<TripDetailDialog> createState() => _TripDetailDialogState();
}

class _TripDetailDialogState extends ConsumerState<TripDetailDialog> {
  bool _isBusy = false;
  bool _changed = false;
  String? _rejection;
  String? _notice;

  static const _noCaptainText =
      'This trip has no captain yet. The bus owner must choose one before the bus leaves.';

  /// False too when the server does not say who drives.
  bool get _hasNoCaptain {
    final trip = ref.read(_tripContextProvider(widget.tripId)).value?.trip;
    return trip != null &&
        trip.containsKey('driverName') &&
        '${trip['driverName'] ?? ''}'.isEmpty;
  }

  Future<void> _publish() async {
    final l10n = AbraLocalizations.of(context);
    final confirmed = await showAbraConfirmDialog(
      context,
      title: l10n.text(AdminStrings.tripPublishConfirmTitle),
      message: _hasNoCaptain
          ? '${l10n.text(AdminStrings.tripPublishConfirmMessage)}\n\n$_noCaptainText'
          : l10n.text(AdminStrings.tripPublishConfirmMessage),
      confirmLabel: l10n.text(AdminStrings.tripPublish),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _isBusy = true;
      _rejection = null;
      _notice = null;
    });
    try {
      await ref
          .read(catalogueRepositoryProvider)
          .post('trips/${widget.tripId}/publish');
      _changed = true;
      _notice = l10n.text(AdminStrings.tripPublishedNotice);
    } on Object catch (error) {
      _rejection = failureText(l10n, error);
    }
    if (!mounted) return;
    ref.invalidate(_tripContextProvider(widget.tripId));
    setState(() => _isBusy = false);
  }

  Future<void> _cancel() async {
    final l10n = AbraLocalizations.of(context);
    final cancelled = await showResourceForm(
      context,
      title: l10n.text(AdminStrings.tripCancelTitle),
      message: l10n.text(AdminStrings.tripCancelMessage),
      submitLabel: l10n.text(AdminStrings.tripCancel),
      fields: const <FieldSpec>[
        TextSpec(
          'reason',
          AdminStrings.formReason,
          isRequired: true,
          maxLines: 2,
          helpKey: AdminStrings.formReasonHelp,
        ),
      ],
      onSubmit: (values) => ref
          .read(catalogueRepositoryProvider)
          .post('trips/${widget.tripId}/cancel', values),
    );
    if (!cancelled || !mounted) return;
    ref.invalidate(_tripContextProvider(widget.tripId));
    setState(() {
      _changed = true;
      _rejection = null;
      _notice = l10n.text(AdminStrings.tripCancelledNotice);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final access = ref.watch(accessProvider);
    final loaded = ref.watch(_tripContextProvider(widget.tripId));
    final status = loaded.value?.trip['status'] as String?;
    final colors = AbraStatusColors.from(context);

    return AlertDialog(
      title: Row(
        children: <Widget>[
          Expanded(child: Text(l10n.text(AdminStrings.tripDetailTitle))),
          if (status != null) StatusBadge(status, CatalogueLabels.tripStatuses),
        ],
      ),
      content: SizedBox(
        width: 640,
        height: 520,
        child: AsyncValueView<_TripContext>(
          value: loaded,
          onRetry: () => ref.invalidate(_tripContextProvider(widget.tripId)),
          data: (context, data) => ListView(
            children: <Widget>[
              if (_rejection != null)
                _Banner(
                  title: l10n.text(AdminStrings.tripPublishRejectedTitle),
                  text: _rejection!,
                  tone: colors.danger,
                ),
              if (_notice != null)
                _Banner(text: _notice!, tone: colors.success),
              if (_hasNoCaptain &&
                  const <Object?>{'DRAFT', 'SCHEDULED'}.contains(status))
                _Banner(text: _noCaptainText, tone: colors.warning),
              _TripSummary(trip: data.trip),
              if (data.trip['status'] == 'DRAFT') ...<Widget>[
                const Divider(height: AbraSpacing.xl),
                _PublishChecklist(data: data),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _isBusy ? null : () => Navigator.of(context).pop(_changed),
          child: Text(l10n.text(AbraStrings.commonClose)),
        ),
        if ((status == 'DRAFT' || status == 'SCHEDULED') &&
            access.can(PermissionKeys.tripsCancel))
          AbraButton(
            label: l10n.text(AdminStrings.tripCancel),
            variant: AbraButtonVariant.secondary,
            onPressed: _isBusy ? null : _cancel,
          ),
        if (status == 'DRAFT' && access.can(PermissionKeys.tripsPublish))
          AbraButton(
            label: l10n.text(AdminStrings.tripPublish),
            variant: AbraButtonVariant.primary,
            isLoading: _isBusy,
            onPressed: _publish,
          ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.tone, this.title});

  final String? title;
  final String text;
  final AbraTonePair tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AbraSpacing.md),
    child: Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: AbraRadius.medium,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AbraSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (title != null)
                Text(
                  title!,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(color: tone.foreground),
                ),
              Text(text, style: TextStyle(color: tone.foreground)),
            ],
          ),
        ),
      ),
    ),
  );
}

class _TripSummary extends StatelessWidget {
  const _TripSummary({required this.trip});

  final JsonMap trip;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final seats = (trip['seatCounts'] as JsonMap?) ?? const <String, Object?>{'available': 0, 'total': 0};
    final bus = (trip['bus'] as JsonMap?) ?? const <String, Object?>{'name': 'Bus', 'busTypeName': 'AC Sleeper'};

    Widget row(String labelKey, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AbraSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 200,
            child: Text(
              l10n.text(labelKey),
              style: textTheme.bodyMedium?.copyWith(
                color: AbraColors.textSecondary,
              ),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
    String points(String key) {
      final list = trip[key];
      if (list is! List) return '';
      return <String>[
        for (final point in list)
          if (point is Map)
            '${point['name']} (+${point['offsetMinutes']})',
      ].join(', ');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        row(AdminStrings.fieldDate, '${trip['travelDate']}'),
        row(AdminStrings.fieldDeparture, '${trip['departureTime']}'),
        if (trip['durationMinutes'] != null)
          row(AdminStrings.fieldDuration, '${trip['durationMinutes']}'),
        row(AdminStrings.fieldBus, _busLabel(bus)),
        if (bus['busTypeName'] != null)
          row(AdminStrings.fieldBusType, '${bus['busTypeName']}'),
        if (trip['startingFarePaise'] != null)
          row(
            AdminStrings.fieldFare,
            l10n.formatters.currencyFromMinor(trip['startingFarePaise']! as int),
          ),
        row(
          AdminStrings.fieldSeats,
          switch (trip['status']) {
            'DRAFT' => l10n.text(AdminStrings.tripSeatsNotOnSale),
            'CANCELLED' when (seats['total'] as int? ?? 0) == 0 => l10n.text(
              AdminStrings.tripSeatsClosed,
            ),
            _ => l10n.text(AdminStrings.tripSeatsValue, <String, Object?>{
              'available': seats['available'] ?? 0,
              'total': seats['total'] ?? 0,
            }),
          },
        ),
        row(AdminStrings.fieldBoardingPoints, points('boardingPoints')),
        row(AdminStrings.fieldDroppingPoints, points('droppingPoints')),
        if (trip['cancellationReason'] != null)
          row(AdminStrings.formReason, '${trip['cancellationReason']}'),
      ],
    );
  }
}

class _PublishChecklist extends StatelessWidget {
  const _PublishChecklist({required this.data});

  final _TripContext data;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final trip = data.trip;

    bool? pointsActive(String key) {
      final list = trip[key];
      if (list is! List) return null;
      final ids = <String?>[
        for (final point in list)
          if (point is Map) point['locationId'] as String?,
      ];
      if (ids.any((id) => id == null || !data.locations.containsKey(id))) {
        return null;
      }
      return ids.every((id) => data.locations[id]!['isActive'] == true);
    }

    final departure = DateTime.tryParse(trip['departureAt'] as String? ?? '');
    final checks = <(String, bool?)>[
      (
        AdminStrings.checkOperator,
        data.operator == null ? null : data.operator!['status'] == 'ACTIVE',
      ),
      (
        AdminStrings.checkBus,
        data.bus == null ? null : data.bus!['status'] == 'ACTIVE',
      ),
      (
        AdminStrings.checkSeatCapacity,
        data.bus == null ? null : (data.bus!['seatCapacity'] as int? ?? 0) > 0,
      ),
      (
        AdminStrings.checkRoute,
        data.route == null ? null : data.route!['status'] == 'ACTIVE',
      ),
      (AdminStrings.checkBoarding, pointsActive('boardingPoints')),
      (AdminStrings.checkDropping, pointsActive('droppingPoints')),
      (AdminStrings.checkDeparture, departure?.isAfter(DateTime.now())),
      (AdminStrings.checkBusType, null),
      (AdminStrings.checkCities, null),
      (AdminStrings.checkBusFree, null),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(
            l10n.text(AdminStrings.tripChecklistTitle),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        Text(
          l10n.text(AdminStrings.tripChecklistNote),
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AbraColors.textSecondary),
        ),
        gapSmall,
        for (final (labelKey, isMet) in checks)
          MergeSemantics(
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                isMet == null
                    ? Icons.cloud_outlined
                    : isMet
                    ? Icons.check_circle_outline
                    : Icons.error_outline,
                color: isMet == null
                    ? AbraColors.textSecondary
                    : isMet
                    ? AbraColors.tealDark
                    : AbraColors.danger,
              ),
              title: Text(l10n.text(labelKey)),
              subtitle: Text(
                l10n.text(
                  isMet == null
                      ? AdminStrings.checkByServer
                      : isMet
                      ? AdminStrings.checkMet
                      : AdminStrings.checkNotMet,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Widget _buildTripStatusBadge(JsonMap t, DateTime now) {
  final status = (t['status'] as String?) ?? 'DRAFT';
  final booked = (t['bookedSeats'] as num?)?.toInt() ?? 0;
  final rawDep = t['departureAt'] as String?;
  final rawArr = t['arrivalAt'] as String?;
  final dep = rawDep != null ? DateTime.tryParse(rawDep)?.toLocal() : null;
  final arr = rawArr != null ? DateTime.tryParse(rawArr)?.toLocal() : null;

  if ((status == 'DRAFT' || status == 'SCHEDULED') &&
      booked == 0 &&
      dep != null &&
      dep.isBefore(now)) {
    return Tooltip(
      message: 'Real status: $status',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: const Text(
          'Expired',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
        ),
      ),
    );
  }

  if ((status == 'SCHEDULED' || status == 'BOARDING') &&
      dep != null &&
      now.difference(dep) > const Duration(hours: 6)) {
    return Tooltip(
      message: 'Real status: $status',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: const Color(0xFFF59E0B)),
        ),
        child: const Text(
          'Overdue',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
        ),
      ),
    );
  }

  final refEnd = arr ?? dep;
  if ((status == 'IN_TRANSIT' || status == 'DEPARTED') &&
      refEnd != null &&
      now.difference(refEnd) > const Duration(hours: 12)) {
    return Tooltip(
      message: 'The trip was never ended. Open it to mark it Arrived or Cancelled. (Status: $status)',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFFEE2E2),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: const Color(0xFFEF4444)),
        ),
        child: const Text(
          'Not closed',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFB91C1C)),
        ),
      ),
    );
  }

  return StatusBadge(status, CatalogueLabels.tripStatuses);
}

// ==========================================
// 3. ADMIN SEAT INVENTORY MONITOR PAGE
// ==========================================

class AdminInventoryPage extends ConsumerStatefulWidget {
  const AdminInventoryPage({super.key});

  @override
  ConsumerState<AdminInventoryPage> createState() => _AdminInventoryPageState();
}

class _AdminInventoryPageState extends ConsumerState<AdminInventoryPage> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedOperator = 'ALL';
  String _selectedRoute = 'ALL';
  String _selectedBus = 'ALL';
  String _selectedOccupancy = 'ALL';
  String _selectedWhen = 'up';
  DateTime? _departsOn;
  int _page = 1;
  static const int _pageSize = 20;
  bool _releasing = false;

  static const _whenLabels = <String, String>{
    'up': 'Upcoming',
    'today': 'Today',
    'past': 'Past',
    'ALL': 'All time',
  };

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String? get _travelDateStr => _departsOn == null
      ? null
      : '${_departsOn!.year.toString().padLeft(4, '0')}-'
          '${_departsOn!.month.toString().padLeft(2, '0')}-'
          '${_departsOn!.day.toString().padLeft(2, '0')}';

  _AdminTripsQuery _buildQuery() => (
        search: _searchQuery,
        operatorId: _selectedOperator,
        routeId: _selectedRoute,
        busId: _selectedBus,
        status: 'SCHEDULED,BOARDING',
        when: _departsOn != null ? 'ALL' : _selectedWhen,
        travelDate: _travelDateStr,
        occupancy: _selectedOccupancy,
        page: _page,
        pageSize: _pageSize,
        sortDir: null,
    scope: null,
      );

  Future<void> _exportInventory() async {
    final messenger = AbraToast.of(context);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final q = _buildQuery();
      final rows = <List<Object?>>[];
      for (var page = 1; page <= 100; page++) {
        final query = <String, dynamic>{
          'page': page,
          'pageSize': 100,
          'status': q.status,
          if (q.search.isNotEmpty) 'search': q.search,
          if (q.operatorId != 'ALL') 'operatorId': q.operatorId,
          if (q.routeId != 'ALL') 'routeId': q.routeId,
          if (q.busId != 'ALL') 'busId': q.busId,
          if (q.when != 'ALL') 'when': q.when,
          if (q.travelDate != null) 'travelDate': q.travelDate,
          if (q.occupancy != 'ALL') 'occupancy': q.occupancy,
        };
        final resp = await client.get('admin/trips', query: query);
        final data = resp.data;
        if (data is! Map<String, dynamic>) break;
        final items = data['items'];
        if (items is! List || items.isEmpty) break;
        for (final raw in items) {
          if (raw is! Map) continue;
          final t = raw;
          final routeRemoved = t['routeRemoved'] == true;
          final routeLabel = routeRemoved ? 'Route removed' : '${t['route'] ?? ''}';
          final rawDepart = t['departureAt'] as String?;
          final departs = (rawDepart != null && rawDepart.isNotEmpty)
              ? formatIndiaYmdHm(rawDepart)
              : '${t['travelDate'] ?? ''} ${t['departureTime'] ?? ''}';
          rows.add(<Object?>[
            t['code'] ?? '',
            t['status'] ?? '',
            routeLabel,
            departs,
            t['bus'] ?? '',
            t['totalSeats'] ?? 0,
            t['bookedSeats'] ?? 0,
            t['heldSeats'] ?? 0,
            t['blockedSeats'] ?? 0,
            t['availableSeats'] ?? 0,
          ]);
        }
        final total = (data['total'] as num?)?.toInt() ?? 0;
        if (page * 100 >= total) break;
      }
      if (!mounted) return;
      if (rows.isEmpty) {
        messenger.info('Nothing to export.');
        return;
      }
      downloadBytesFile(
        AbraExcel.fileName('seat-inventory'),
        AbraExcel.build(
          header: const <String>[
            'Trip',
            'Status',
            'Route',
            'Departs',
            'Bus',
            'Total',
            'Booked',
            'Held',
            'Blocked',
            'Available',
          ],
          rows: rows,
        ),
        mimeType: AbraExcel.mimeType,
      );
    } on Object catch (error) {
      if (mounted) messenger.error(failureText(AbraLocalizations.of(context), error));
    }
  }

  Future<void> _releaseExpiredHolds() async {
    if (_releasing) return;
    setState(() => _releasing = true);
    final messenger = AbraToast.of(context);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final resp = await client.post('admin/trips/release-holds');
      final raw = resp.data;
      final released = raw is Map ? (raw['releasedCount'] as num?)?.toInt() ?? 0 : 0;
      ref.invalidate(_adminTripsProvider);
      if (mounted) {
        messenger.success('Released $released expired seat hold${released == 1 ? '' : 's'}.');
      }
    } on Object catch (error) {
      if (mounted) messenger.error(failureText(AbraLocalizations.of(context), error));
    } finally {
      if (mounted) setState(() => _releasing = false);
    }
  }

  void _showSeatBlockDialog(BuildContext context, JsonMap trip) {
    final tripId = trip['id'] as String;
    final seatController = TextEditingController();
    final reasonController = TextEditingController(text: 'VIP reservation');
    bool isBlocking = true;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          scrollable: true,
          title: Text('Seat inventory for ${trip['code'] ?? ''}'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('Block seats'),
                        selected: isBlocking,
                        onSelected: (val) => setDialogState(() => isBlocking = true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('Unblock seats'),
                        selected: !isBlocking,
                        onSelected: (val) => setDialogState(() => isBlocking = false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: seatController,
                  decoration: const InputDecoration(
                    labelText: 'Seat numbers (comma separated, e.g. 1, 2, 5)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                if (isBlocking)
                  TextField(
                    controller: reasonController,
                    decoration: const InputDecoration(
                      labelText: 'Reason for blocking',
                      border: OutlineInputBorder(),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final raw = seatController.text.trim();
                final seatNumbers = raw
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toList();
                if (seatNumbers.isEmpty) return;

                final client = ref.read(appDependenciesProvider).apiClient;
                try {
                  if (isBlocking) {
                    await client.post('admin/trips/$tripId/seats/block', body: {
                      'seatNumbers': seatNumbers,
                      'reason': reasonController.text.trim(),
                    });
                  } else {
                    await client.post('admin/trips/$tripId/seats/unblock', body: {
                      'seatNumbers': seatNumbers,
                    });
                  }
                  if (ctx.mounted) {
                    Navigator.of(dialogCtx).pop();
                    ref.invalidate(_adminTripsProvider);
                    AbraToast.success(
                      context,
                      isBlocking ? 'Seats blocked.' : 'Seats unblocked.',
                    );
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    AbraToast.error(context, 'Error: $e');
                  }
                }
              },
              child: Text(isBlocking ? 'Block' : 'Unblock'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(accessProvider);
    final isPlatform = access.hasPlatformScope;
    final query = _buildQuery();
    final tripsAsync = ref.watch(_adminTripsProvider(query));
    final operatorsAsync = isPlatform
        ? ref.watch(resourceListProvider(const ResourceQuery('operators', pageSize: 100)))
        : null;
    final routesAsync = ref.watch(resourceListProvider(const ResourceQuery('routes', pageSize: 100)));
    final busesAsync = ref.watch(resourceListProvider(const ResourceQuery('buses', pageSize: 100)));

    final operators = isPlatform && operatorsAsync?.value != null
        ? operatorsAsync!.value!.items
        : const <JsonMap>[];
    final routes = routesAsync.value?.items ?? const <JsonMap>[];
    final buses = busesAsync.value?.items ?? const <JsonMap>[];

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasFilters = _searchQuery.isNotEmpty ||
        _selectedOperator != 'ALL' ||
        _selectedRoute != 'ALL' ||
        _selectedBus != 'ALL' ||
        _selectedOccupancy != 'ALL' ||
        _selectedWhen != 'up' ||
        _departsOn != null;

    return AdminPageRefreshHook(
      onRefresh: () {
        ref
          ..invalidate(_adminTripsProvider(query))
          ..invalidate(_tripContextProvider);
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AbraFilterBar(
                filters: [
                  AbraFilterSearch(
                    controller: _searchController,
                    hint: 'Search TRP, route, bus…',
                    onChanged: (_) {},
                    onSubmitted: (val) => setState(() {
                      _searchQuery = val.trim();
                      _page = 1;
                    }),
                  ),
                  if (isPlatform)
                    AbraFilterDropdown<String>(
                      label: 'Operator',
                      value: _selectedOperator == 'ALL' ? '' : _selectedOperator,
                      width: 170,
                      items: <String?, String>{
                        '': 'All Operators',
                        for (final op in operators)
                          op['id'] as String:
                              (op['name'] as String?) ?? (op['companyName'] as String?) ?? op['id'] as String,
                      },
                      onChanged: (val) => setState(() {
                        _selectedOperator = (val == null || val.isEmpty) ? 'ALL' : val;
                        _page = 1;
                      }),
                    ),
                  AbraFilterDropdown<String>(
                    label: 'Route',
                    value: _selectedRoute == 'ALL' ? '' : _selectedRoute,
                    width: 170,
                    items: <String?, String>{
                      '': 'All Routes',
                      for (final r in routes) r['id'] as String: nameOf(r),
                    },
                    onChanged: (val) => setState(() {
                      _selectedRoute = (val == null || val.isEmpty) ? 'ALL' : val;
                      _page = 1;
                    }),
                  ),
                  AbraFilterDropdown<String>(
                    label: 'Bus',
                    value: _selectedBus == 'ALL' ? '' : _selectedBus,
                    width: 165,
                    items: <String?, String>{
                      '': 'All Buses',
                      for (final b in buses)
                        b['id'] as String: (b['registrationNumber'] as String?) ?? nameOf(b),
                    },
                    onChanged: (val) => setState(() {
                      _selectedBus = (val == null || val.isEmpty) ? 'ALL' : val;
                      _page = 1;
                    }),
                  ),
                  AbraFilterDropdown<String>(
                    label: 'Occupancy',
                    value: _selectedOccupancy == 'ALL' ? '' : _selectedOccupancy,
                    width: 155,
                    items: const <String?, String>{
                      '': 'All',
                      'low': 'Under 25%',
                      'high': 'Over 80%',
                    },
                    onChanged: (val) => setState(() {
                      _selectedOccupancy = (val == null || val.isEmpty) ? 'ALL' : val;
                      _page = 1;
                    }),
                  ),
                  AbraFilterDropdown<String>(
                    label: 'When',
                    value: _departsOn != null ? 'date' : _selectedWhen,
                    width: 155,
                    items: <String?, String>{
                      ..._whenLabels,
                      'date': _departsOn != null ? _travelDateStr! : 'Pick a date…',
                    },
                    onChanged: (val) async {
                      if (val == 'date') {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _departsOn ?? DateTime.now(),
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2030),
                        );
                        if (picked != null && mounted) {
                          setState(() {
                            _departsOn = picked;
                            _page = 1;
                          });
                        }
                        return;
                      }
                      setState(() {
                        _departsOn = null;
                        _selectedWhen = val ?? 'up';
                        _page = 1;
                      });
                    },
                  ),
                ],
                onClear: hasFilters
                    ? () => setState(() {
                          _searchController.clear();
                          _searchQuery = '';
                          _selectedOperator = 'ALL';
                          _selectedRoute = 'ALL';
                          _selectedBus = 'ALL';
                          _selectedOccupancy = 'ALL';
                          _selectedWhen = 'up';
                          _departsOn = null;
                          _page = 1;
                        })
                    : null,
                actions: [
                  AbraBarButton.export(
                    key: const Key('inventoryExportExcel'),
                    onPressed: _exportInventory,
                  ),
                  AbraBarButton(
                    label: _releasing ? 'Releasing…' : 'Release expired holds',
                    icon: Icons.lock_open_outlined,
                    onPressed: _releasing ? () {} : _releaseExpiredHolds,
                  ),
                ],
                chips: AbraFilterChips(
                  chips: [
                    if (_searchQuery.isNotEmpty) AbraFilterChipData('Search', _searchQuery),
                    if (_selectedOperator != 'ALL')
                      AbraFilterChipData(
                        'Operator',
                        operators
                                .where((op) => op['id'] == _selectedOperator)
                                .map((op) => (op['name'] as String?) ?? (op['companyName'] as String?) ?? _selectedOperator)
                                .firstOrNull ??
                            _selectedOperator,
                      ),
                    if (_selectedRoute != 'ALL')
                      AbraFilterChipData(
                        'Route',
                        routes
                                .where((r) => r['id'] == _selectedRoute)
                                .map(nameOf)
                                .firstOrNull ??
                            _selectedRoute,
                      ),
                    if (_selectedBus != 'ALL')
                      AbraFilterChipData(
                        'Bus',
                        buses
                                .where((b) => b['id'] == _selectedBus)
                                .map((b) => (b['registrationNumber'] as String?) ?? nameOf(b))
                                .firstOrNull ??
                            _selectedBus,
                      ),
                    if (_selectedOccupancy != 'ALL')
                      AbraFilterChipData(
                        'Occupancy',
                        _selectedOccupancy == 'low' ? 'Under 25%' : 'Over 80%',
                      ),
                    if (_departsOn != null) AbraFilterChipData('Departs on', _travelDateStr!),
                    if (_selectedWhen != 'up' && _departsOn == null)
                      AbraFilterChipData('When', _whenLabels[_selectedWhen] ?? _selectedWhen),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              tripsAsync.when(
                data: (pageData) {
                  final items = pageData.items;
                  final now = DateTime.now();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AbraSummaryCards(
                        cards: [
                          AbraSummaryCard(
                            icon: Icons.directions_bus_outlined,
                            value: '${pageData.tripsOnSale}',
                            label: 'Trips on sale',
                            tone: AbraCardTone.blue,
                          ),
                          AbraSummaryCard(
                            icon: Icons.confirmation_number_outlined,
                            value: '${pageData.seatsSold}',
                            label: 'Seats sold',
                            tone: AbraCardTone.green,
                          ),
                          AbraSummaryCard(
                            icon: Icons.timer_outlined,
                            value: '${pageData.seatsHeld}',
                            label: 'Seats held right now',
                            tone: AbraCardTone.amber,
                          ),
                          AbraSummaryCard(
                            icon: Icons.warning_amber_outlined,
                            value: '${pageData.lowOccupancyCount}',
                            label: 'Low occupancy trips',
                            tone: AbraCardTone.violet,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      AbraTableFrame(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            LayoutBuilder(
                              builder: (context, box) => SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(minWidth: box.maxWidth),
                                  child: AbraGridTable(
                                    table: DataTable(
                                      columnSpacing: 20,
                                      headingRowHeight: 44,
                                      dataRowMinHeight: 54,
                                      dataRowMaxHeight: 58,
                                      columns: const [
                                        DataColumn(label: Text('Trip')),
                                        DataColumn(label: Text('Status')),
                                        DataColumn(label: Text('Route')),
                                        DataColumn(label: Text('Departs')),
                                        DataColumn(label: Text('Bus')),
                                        DataColumn(label: Text('Total'), numeric: true),
                                        DataColumn(label: Text('Booked'), numeric: true),
                                        DataColumn(label: Text('Held'), numeric: true),
                                        DataColumn(label: Text('Blocked'), numeric: true),
                                        DataColumn(label: Text('Available'), numeric: true),
                                        DataColumn(label: Text('Actions')),
                                      ],
                                      rows: [
                                        for (final t in items)
                                          _buildInventoryRow(context, t, now),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const Divider(height: 1, color: AbraTableStyle.rowLine),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    pageData.total == 0
                                        ? '0 of 0'
                                        : '${pageData.firstIndex}–${pageData.lastIndex} of ${pageData.total}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.chevron_left),
                                        onPressed: pageData.hasPrevious
                                            ? () => setState(() => _page--)
                                            : null,
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.chevron_right),
                                        onPressed: pageData.hasNext
                                            ? () => setState(() => _page++)
                                            : null,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
                loading: () => const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (err, _) => Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Error: $err', style: const TextStyle(color: Colors.red)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  DataRow _buildInventoryRow(BuildContext context, JsonMap t, DateTime now) {
    final routeRemoved = t['routeRemoved'] == true;
    final routeName = (t['route'] as String?) ?? '';
    final busReg = (t['bus'] as String?) ?? 'Bus';
    final busSub = (t['busName'] as String?)?.trim().isNotEmpty == true
        ? '${t['busName']}'
        : ((t['busType'] as String?) ?? '');
    final rawDepart = t['departureAt'] as String?;
    final departure = (rawDepart != null && rawDepart.isNotEmpty)
        ? formatIndiaYmdHm(rawDepart)
        : '${t['travelDate'] ?? ''} ${t['departureTime'] ?? ''}';

    final total = (t['totalSeats'] as num?)?.toInt() ?? 0;
    final booked = (t['bookedSeats'] as num?)?.toInt() ?? 0;
    final held = (t['heldSeats'] as num?)?.toInt() ?? 0;
    final blocked = (t['blockedSeats'] as num?)?.toInt() ?? 0;
    final avail = (t['availableSeats'] as num?)?.toInt() ?? 0;

    return DataRow(
      cells: [
        DataCell(Text('${t['code'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800))),
        DataCell(_buildTripStatusBadge(t, now)),
        DataCell(
          routeRemoved || routeName.isEmpty
              ? const Text(
                  'Route removed',
                  style: TextStyle(fontStyle: FontStyle.italic, color: Color(0xFF64748B)),
                )
              : Text(routeName),
        ),
        DataCell(Text(departure)),
        DataCell(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(busReg, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (busSub.isNotEmpty)
                Text(busSub, style: const TextStyle(fontSize: 11, color: AbraColors.textSecondary)),
            ],
          ),
        ),
        DataCell(Text('$total')),
        DataCell(Text('$booked')),
        DataCell(Text('$held')),
        DataCell(Text('$blocked')),
        DataCell(Text('$avail')),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Manage seats',
                icon: const Icon(Icons.event_seat_outlined, size: 18),
                onPressed: () => _showSeatBlockDialog(context, t),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
