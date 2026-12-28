import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../shell/admin_refresh_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart' show formatIndiaDayTime;
import 'package:shared_models/shared_models.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../core/browser_files.dart';
import '../dashboard/dashboard_scope.dart';
import '../dashboard/insights_api.dart';

/// One report tab: its key on the server, its title and its columns (label, field, kind).
class _ReportTab {
  const _ReportTab(this.type, this.title, this.columns, this.rowKey);

  final String type;
  final String title;

  /// (label, field, kind): kind is text, paise, count or percent.
  final List<(String, String, String)> columns;

  /// Field that opens the detail panel of a row.
  final String rowKey;
}

const List<_ReportTab> _tabs = <_ReportTab>[
  _ReportTab('sales', 'Sales', <(String, String, String)>[
    ('PNR', 'pnr', 'text'),
    ('Passenger', 'passenger', 'text'),
    ('Route', 'route', 'text'),
    ('Operator', 'operator', 'text'),
    ('Paid', 'amountPaise', 'paise'),
    ('Refunded', 'refundedPaise', 'paise'),
    ('After refunds', 'netPaise', 'paise'),
    ('Commission', 'commissionPaise', 'paise'),
    ('Status', 'status', 'text'),
    ('Booked at', 'bookedAt', 'time'),
  ], 'pnr'),
  _ReportTab('operators', 'Operators', <(String, String, String)>[
    ('Operator', 'operator', 'text'),
    ('Bookings', 'bookings', 'count'),
    ('Sales after refunds', 'salesPaise', 'paise'),
    ('Cancelled', 'cancelled', 'count'),
  ], 'key'),
  _ReportTab('routes', 'Routes', <(String, String, String)>[
    ('Route', 'route', 'text'),
    ('Bookings', 'bookings', 'count'),
    ('Sales after refunds', 'salesPaise', 'paise'),
    ('Occupancy', 'occupancyPercent', 'percent'),
  ], 'key'),
  _ReportTab('cancellations', 'Cancellations', <(String, String, String)>[
    ('PNR', 'pnr', 'text'),
    ('Route', 'route', 'text'),
    ('Operator', 'operator', 'text'),
    ('Paid', 'amountPaise', 'paise'),
    ('Refunded', 'refundedPaise', 'paise'),
    ('Status', 'status', 'text'),
    ('Booked at', 'bookedAt', 'time'),
  ], 'pnr'),
  _ReportTab('refunds', 'Refunds', <(String, String, String)>[
    ('Refund', 'refundNo', 'text'),
    ('PNR', 'pnr', 'text'),
    ('Amount', 'amountPaise', 'paise'),
    ('Paid by', 'paidBy', 'text'),
    ('Status', 'status', 'text'),
    ('Created at', 'createdAt', 'time'),
  ], 'pnr'),
  _ReportTab('occupancy', 'Occupancy', <(String, String, String)>[
    ('Trip', 'trip', 'text'),
    ('Route', 'route', 'text'),
    ('Operator', 'operator', 'text'),
    ('Occupancy', 'occupancyPercent', 'percent'),
  ], 'key'),
  _ReportTab('commission', 'Commission', <(String, String, String)>[
    ('Operator', 'operator', 'text'),
    ('Bookings', 'bookings', 'count'),
    ('Commission earned', 'commissionPaise', 'paise'),
  ], 'key'),
];

String _cell(JsonMap row, String field, String kind) {
  final value = row[field];
  if (value == null) {
    return '-';
  }
  return switch (kind) {
    'paise' => rupeesText(value is num ? value : 0),
    'percent' => '$value%',
    // India time, "9 Dec 2026, 10:07 am" (never the raw UTC text)
    'time' => value is String && value.isNotEmpty ? formatIndiaDayTime(value) : '-',
    _ =>
      field.endsWith('At') && value is String && value.length > 10
          ? value.substring(0, 10)
          : '$value',
  };
}

/// Reports (master plan D.32): seven tabs, 7 / 30 / 90 days, search, table or list, a row opens
/// the bookings behind it inline, Export CSV / Excel (CSV), Export these rows, Print.
class AdminReportsPage extends ConsumerStatefulWidget {
  const AdminReportsPage({this.initialType, this.scope, super.key});

  /// The tab the page opens on (`?type=` in the address): sales, commission, occupancy...
  final String? initialType;

  /// The dashboard's days and filters, when a dashboard card opened the page.
  final DashboardScope? scope;

  @override
  ConsumerState<AdminReportsPage> createState() => _AdminReportsPageState();
}

class _AdminReportsPageState extends ConsumerState<AdminReportsPage> {
  late int _tab = switch (_tabs.indexWhere((t) => t.type == widget.initialType)) {
    -1 => 0,
    final index => index,
  };
  late DashboardScope? _scope = widget.scope;

  /// '7d', '30d', '90d', or 'custom' for the dashboard's own days.
  late String _range = (_scope?.from ?? '').isEmpty ? '30d' : 'custom';
  // The viewer's Table/List choice; null until they pick one (then the width decides)
  AbraView? _shown;
  final TextEditingController _search = TextEditingController();
  late Future<ReportData> _future = _load();
  JsonMap? _open;
  Future<List<JsonMap>>? _detail;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  _ReportTab get _current => _tabs[_tab];

  Future<ReportData> _load() =>
      ref.read(insightsApiProvider).report(
    _current.type,
    _range,
    _search.text,
    scope: _scope,
  );

  void _reload() => setState(() {
    _open = null;
    _detail = null;
    _future = _load();
  });

  void _openRow(JsonMap row) => setState(() {
    _open = row;
    _detail = ref
        .read(insightsApiProvider)
        .reportRows(_current.type, _range, '${row[_current.rowKey]}', scope: _scope);
  });

  Future<void> _downloadExcel(
    Future<Uint8List> Function() make,
    String slug,
  ) async {
    try {
      final bytes = await make();
      downloadBytesFile(
        AbraExcel.fileName(slug),
        AbraExcel.fromCsv(utf8.decode(bytes, allowMalformed: true)),
        mimeType: AbraExcel.mimeType,
      );
    } on Object catch (error) {
      if (mounted) {
        AbraToast.error(context, problemText(error));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.read(insightsApiProvider);
    return AdminPageRefreshHook(
      onRefresh: () {
        final open = _open;
        _reload();
        // The row that was open stays open, with its lines loaded again.
        if (open != null) _openRow(open);
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFF3F5F7),
      body: ListView(
        padding: const EdgeInsets.all(AbraSpacing.xl),
        children: <Widget>[
          AbraFilterBar(
            filters: <Widget>[
              AbraFilterSearch(
                fieldKey: const Key('report-search'),
                controller: _search,
                hint: 'Search…',
                onChanged: (_) {},
                onSubmitted: (_) => _reload(),
              ),
              AbraFilterDropdown<String>(
                label: 'Range',
                value: _range,
                width: _range == 'custom' ? 250 : 145,
                items: <String?, String>{
                  if (_range == 'custom') 'custom': _scope!.days,
                  '7d': '7 days',
                  '30d': '30 days',
                  '90d': '90 days',
                },
                onChanged: (v) {
                  if (v != null && v.isNotEmpty) {
                    _range = v;
                    // Another range replaces the dashboard's days; its other filters stay
                    if (v != 'custom') _scope = _scope?.copyWith(from: '', to: '');
                    _reload();
                  }
                },
              ),
            ],
            onClear: _search.text.trim().isNotEmpty || _scope != null
                ? () {
                    _search.clear();
                    _scope = null;
                    if (_range == 'custom') _range = '30d';
                    _reload();
                  }
                : null,
            actions: <Widget>[
              AbraBarButton.export(
                key: const Key('export-excel'),
                onPressed: () => _downloadExcel(
                  () => api.reportCsv(_current.type, _range, _search.text, scope: _scope),
                  'report-${_current.type}-${_range == 'custom' ? '${_scope!.from}-to-${_scope!.to}' : _range}',
                ),
              ),
              AbraBarButton(
                label: 'Print',
                icon: Icons.print,
                onPressed: printPage,
              ),
              AbraViewSwitch(
                key: const Key('reportsViewSwitch'),
                view: AbraViewSwitch.resolveFor(context, _shown),
                onChanged: (v) => setState(() => _shown = v),
              ),
            ],
            chips: AbraFilterChips(
              chips: <AbraFilterChipData>[
                ...?_scope?.chips(),
                if (_search.text.trim().isNotEmpty)
                  AbraFilterChipData('Search', _search.text.trim()),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final (i, tab) in _tabs.indexed)
                ChoiceChip(
                  key: Key('tab-${tab.type}'),
                  label: Text(tab.title),
                  selected: _tab == i,
                  onSelected: (_) {
                    _tab = i;
                    _reload();
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
          FutureBuilder<ReportData>(
            future: _future,
            builder: (context, snapshot) {
              // While a new answer is on its way, never the rows of the filters before
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return Column(
                  children: <Widget>[
                    Text(problemText(snapshot.error!)),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: _reload,
                      child: const Text('Try again'),
                    ),
                  ],
                );
              }
              final data = snapshot.data!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (data.fromDay.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '${_current.title}: ${dashboardDays(data.fromDay, data.toDay)} (India time)',
                        key: const Key('report-period'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  _Totals(totals: data.totals),
                  if (data.totalRows > data.rows.length)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Showing the first ${data.rows.length} of ${data.totalRows} rows. The totals and the Excel file have all of them.',
                      ),
                    ),
                  if (_current.type == 'sales' && data.byDay.isNotEmpty)
                    _SalesByDay(points: data.byDay),
                  const SizedBox(height: 12),
                  if (data.rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Nothing in this period with these filters.'),
                    )
                  else if (AbraViewSwitch.resolveFor(context, _shown) == AbraView.table)
                    AbraTableFrame(
                      child: LayoutBuilder(
                        builder: (context, box) => SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: box.maxWidth),
                            child: AbraGridTable(
                              table: DataTable(
                                showCheckboxColumn: false,
                                columns: <DataColumn>[
                                  for (final c in _current.columns)
                                    DataColumn(label: Text(c.$1)),
                                ],
                                rows: <DataRow>[
                                  for (final row in data.rows)
                                    DataRow(
                                      key: ValueKey<String>(
                                        'row-${row[_current.rowKey]}',
                                      ),
                                      onSelectChanged: (_) => _openRow(row),
                                      cells: <DataCell>[
                                        for (final c in _current.columns)
                                          DataCell(Text(_cell(row, c.$2, c.$3))),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Column(
                      children: <Widget>[
                        for (final row in data.rows)
                          Card(
                            child: ListTile(
                              title: Text(
                                _cell(
                                  row,
                                  _current.columns.first.$2,
                                  _current.columns.first.$3,
                                ),
                              ),
                              subtitle: Text(
                                [
                                  for (final c in _current.columns.skip(1))
                                    '${c.$1}: ${_cell(row, c.$2, c.$3)}',
                                ].join(' · '),
                              ),
                              onTap: () => _openRow(row),
                            ),
                          ),
                      ],
                    ),
                  if (_open != null) ...<Widget>[
                    const SizedBox(height: 16),
                    _Detail(
                      title: _cell(
                        _open!,
                        _current.columns.first.$2,
                        _current.columns.first.$3,
                      ),
                      rows: _detail!,
                      onClose: () => setState(() {
                        _open = null;
                        _detail = null;
                      }),
                      onExport: () => _downloadExcel(
                        () => api.reportRowsCsv(
                          _current.type,
                          _range,
                          '${_open![_current.rowKey]}',
                          scope: _scope,
                        ),
                        'report-${_current.type}-rows',
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    ));
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.totals});

  final JsonMap totals;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: <Widget>[
      for (final e in totals.entries)
        Chip(
          key: Key('total-${e.key}'),
          label: Text(
            '${_labels[e.key] ?? e.key}: ${e.key.endsWith('Paise') ? rupeesText(e.value as num? ?? 0) : '${e.value}'}',
          ),
        ),
      // The same whole percent as the dashboard's card
      if (totals['booked'] case final num booked)
        if (totals['total'] case final num seats when seats > 0)
          Chip(
            key: const Key('total-occupancy'),
            label: Text('Average occupancy: ${(booked / seats * 100).round()}%'),
          ),
    ],
  );

  static const Map<String, String> _labels = <String, String>{
    'bookings': 'Bookings',
    'grossPaise': 'Customers paid',
    'refundedPaise': 'Refunded',
    'netPaise': 'Sales after refunds',
    'cancelled': 'Cancelled in full',
    'commissionPaise': 'Commission',
    'salesPaise': 'Sales after refunds',
    'amountPaise': 'Amount',
    'refunds': 'Refunds',
    'trips': 'Trips',
    'booked': 'Booked seats',
    'total': 'Seats',
  };
}

class _SalesByDay extends StatelessWidget {
  const _SalesByDay({required this.points});

  final List<DayPoint> points;

  @override
  Widget build(BuildContext context) {
    final top = points
        .map((p) => p.netPaise)
        .fold<int>(0, (a, b) => a > b ? a : b);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'Sales after refunds, by day booked',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 100,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                for (final p in points)
                  Expanded(
                    child: Tooltip(
                      message: '${p.day}: ${rupeesText(p.netPaise)} (paid ${rupeesText(p.grossPaise)}, refunded ${rupeesText(p.refundedPaise)})',
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        height: top == 0 ? 1 : 90 * p.netPaise / top + 1,
                        color: AbraColors.blue,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({
    required this.title,
    required this.rows,
    required this.onClose,
    required this.onExport,
  });

  final String title;
  final Future<List<JsonMap>> rows;
  final VoidCallback onClose;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) => Material(
    key: const Key('detail-panel'),
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: Color(0xFFCBD5E1)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Bookings behind $title',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                key: const Key('export-rows'),
                onPressed: onExport,
                child: const Text('Export these rows'),
              ),
              TextButton(
                key: const Key('close-details'),
                onPressed: onClose,
                child: const Text('Close details'),
              ),
            ],
          ),
          FutureBuilder<List<JsonMap>>(
            future: rows,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(problemText(snapshot.error!));
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final list = snapshot.data!;
              if (list.isEmpty) {
                return const Text('No bookings.');
              }
              return Column(
                children: <Widget>[
                  for (final b in list)
                    ListTile(
                      dense: true,
                      title: Text('${b['pnr']} · ${b['route']}'),
                      subtitle: Text('${b['operator']} · ${b['status']}'),
                      trailing: Text(rupeesText(b['amountPaise'] as num? ?? 0)),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}
