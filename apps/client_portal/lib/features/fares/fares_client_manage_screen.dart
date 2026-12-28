import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';
import '../../app/providers.dart';
import '../../core/browser_files.dart';
import '../../core/failure_text.dart';
import '../../core/widgets/pinned_actions_table.dart';
import '../../core/list_filter_options.dart';
import '../../core/widgets/portal_filter_bar.dart';
import '../../core/widgets/portal_table_style.dart';
import '../../core/widgets/portal_status_chip.dart';
import '../routes/routes_client_manage_screen.dart';

String formatRs(int paise) => paise % 100 == 0
    ? '₹${paise ~/ 100}'
    : '₹${(paise / 100).toStringAsFixed(2)}';

// ===== 1. MODELS =====

class CustomerPaysBreakdownData {
  CustomerPaysBreakdownData({
    required this.fare,
    required this.cm,
    required this.gst,
    required this.fee,
    required this.total,
  });

  final int fare;
  final int cm;
  final int gst;
  final int fee;
  final int total;

  factory CustomerPaysBreakdownData.fromJson(Map<String, dynamic> json) {
    return CustomerPaysBreakdownData(
      fare: (json['fare'] as num?)?.toInt() ?? 0,
      cm: (json['cm'] as num?)?.toInt() ?? 0,
      gst: (json['gst'] as num?)?.toInt() ?? 0,
      fee: (json['fee'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Real commission, GST and convenience fee rates from `GET client/fares/pricing`.
class FarePricingRates {
  const FarePricingRates({
    required this.commissionMode,
    required this.commissionValue,
    required this.commissionLabel,
    required this.gstPct,
    required this.convenienceFeePaise,
  });

  final String commissionMode;
  final int commissionValue;
  final String? commissionLabel;
  final num gstPct;
  final int convenienceFeePaise;

  factory FarePricingRates.fromJson(Map<String, dynamic> json) {
    final label = json['commissionLabel'];
    return FarePricingRates(
      commissionMode: (json['commissionMode'] as String?) ?? 'PERCENT',
      commissionValue: (json['commissionValue'] as num?)?.toInt() ?? 0,
      commissionLabel: label is String && label.trim().isNotEmpty ? label.trim() : null,
      gstPct: (json['gstPct'] as num?) ?? 0,
      convenienceFeePaise: (json['convenienceFeePaise'] as num?)?.toInt() ?? 0,
    );
  }

  String get gstDisplay {
    if (gstPct % 1 == 0) return gstPct.toInt().toString();
    return gstPct.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  }

  String get commissionHeading =>
      commissionLabel == null ? 'Abra commission:' : 'Abra commission ($commissionLabel):';

  /// Matches the backend `computePrice()` formula in integer paise.
  CustomerPaysBreakdownData compute(int fareInPaise) {
    final cm = commissionMode == 'PERCENT'
        ? ((fareInPaise * commissionValue) / 10000).round()
        : commissionValue;
    final fareShown = fareInPaise + cm;
    final gst = ((fareShown * gstPct) / 100).round();
    final fee = convenienceFeePaise;
    return CustomerPaysBreakdownData(
      fare: fareInPaise,
      cm: cm,
      gst: gst,
      fee: fee,
      total: fareShown + gst + fee,
    );
  }
}

class ClientFareItem {
  ClientFareItem({
    required this.id,
    required this.operatorId,
    required this.routeId,
    required this.route,
    required this.seatType,
    required this.weekday,
    required this.weekend,
    required this.festival,
    required this.from,
    this.till,
    required this.status,
    required this.customerPaysWeekday,
    required this.customerPaysWeekend,
    required this.customerPaysFestival,
  });

  final String id;
  final String operatorId;
  final String routeId;
  final String route;
  final String seatType;
  final int weekday;
  final int weekend;
  final int festival;
  final String from;
  final String? till;
  final String status;
  final CustomerPaysBreakdownData customerPaysWeekday;
  final CustomerPaysBreakdownData customerPaysWeekend;
  final CustomerPaysBreakdownData customerPaysFestival;

  factory ClientFareItem.fromJson(Map<String, dynamic> json) {
    // The server works out what the customer pays (live Admin rates); the fare alone if it did not
    CustomerPaysBreakdownData paysOf(String key, String fareKey) {
      final raw = json[key];
      if (raw is Map<String, dynamic>) return CustomerPaysBreakdownData.fromJson(raw);
      final fare = (json[fareKey] as num?)?.toInt() ?? 0;
      return CustomerPaysBreakdownData(fare: fare, cm: 0, gst: 0, fee: 0, total: fare);
    }

    return ClientFareItem(
      id: json['id'] as String? ?? '',
      operatorId: json['operatorId'] as String? ?? '',
      routeId: json['routeId'] as String? ?? '',
      route: json['route'] as String? ?? '',
      seatType: json['seatType'] as String? ?? '',
      weekday: (json['weekday'] as num?)?.toInt() ?? 0,
      weekend: (json['weekend'] as num?)?.toInt() ?? 0,
      festival: (json['festival'] as num?)?.toInt() ?? 0,
      from: json['from'] as String? ?? '',
      till: json['till'] as String?,
      status: json['status'] as String? ?? 'ACTIVE',
      customerPaysWeekday: paysOf('customerPaysWeekday', 'weekday'),
      customerPaysWeekend: paysOf('customerPaysWeekend', 'weekend'),
      customerPaysFestival: paysOf('customerPaysFestival', 'festival'),
    );
  }
}

// ===== 2. PROVIDERS =====

/// Status, search, and the route id (sent to the server, so it covers every
/// fare).
final clientFaresProvider = FutureProvider.autoDispose
    .family<List<ClientFareItem>, (String, String, {String? routeId})>((ref, args) async {
  final (statusFilter, search, :routeId) = args;
  try {
    final client = ref.watch(appDependenciesProvider).apiClient;
    final query = <String, dynamic>{'pageSize': 100};
    if (routeId != null) query['routeId'] = routeId;
    if (statusFilter != 'ALL') {
      query['status'] = statusFilter;
    }
    if (search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    final response = await client.get('client/fares', query: query);
    final List<ClientFareItem> items = [];
    if (response.data is List) {
      for (final raw in response.data as List) {
        if (raw is Map) {
          items.add(ClientFareItem.fromJson(Map<String, dynamic>.from(raw)));
        }
      }
    } else if (response.data is Map && (response.data as Map)['items'] is List) {
      for (final raw in (response.data as Map)['items'] as List) {
        if (raw is Map) {
          items.add(ClientFareItem.fromJson(Map<String, dynamic>.from(raw)));
        }
      }
    }
    return items;
  } catch (_) {
    return <ClientFareItem>[];
  }
});

// ===== 3. SCREEN =====

class ClientFaresScreen extends ConsumerStatefulWidget {
  const ClientFaresScreen({super.key});

  @override
  ConsumerState<ClientFaresScreen> createState() => _ClientFaresScreenState();
}

class _ClientFaresScreenState extends ConsumerState<ClientFaresScreen> {
  String _statusFilter = 'ALL';
  String? _routeId;
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(clientFaresProvider);
  }

  void _exportCsv(List<ClientFareItem> fares) {
    final bytes = AbraExcel.build(
      sheetName: 'Fares',
      header: const <String>[
        'Route',
        'Seat Type',
        'Weekday (Rs)',
        'Weekend (Rs)',
        'Festival (Rs)',
        'Customer Pays Weekday (Rs)',
        'Customer Pays Weekend (Rs)',
        'Customer Pays Festival (Rs)',
        'Status',
        'Valid From',
      ],
      types: const <int, AbraExcelType>{
        2: AbraExcelType.money,
        3: AbraExcelType.money,
        4: AbraExcelType.money,
        5: AbraExcelType.money,
        6: AbraExcelType.money,
        7: AbraExcelType.money,
        9: AbraExcelType.date,
      },
      rows: <List<Object?>>[
        for (final f in fares)
          <Object?>[
            f.route,
            f.seatType,
            f.weekday / 100.0,
            f.weekend / 100.0,
            f.festival / 100.0,
            f.customerPaysWeekday.total / 100.0,
            f.customerPaysWeekend.total / 100.0,
            f.customerPaysFestival.total / 100.0,
            f.status,
            f.from,
          ],
      ],
    );
    downloadBytesFile(AbraExcel.fileName('fares'), bytes, AbraExcel.mimeType);
    AbraToast.success(context, 'The file is ready.');
  }

  @override
  Widget build(BuildContext context) {
    final search = _searchCtrl.text.trim();
    final asyncFares = ref.watch(clientFaresProvider((_statusFilter, search, routeId: _routeId)));
    final routes = ref.watch(portalRouteOptionsProvider).value ?? const <FilterOption>[];
    const statusLabels = <String, String>{'ACTIVE': 'Active', 'INACTIVE': 'Inactive'};

    return SingleChildScrollView(
      padding: PortalListLayout.padding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Search, route and status (all asked of the server), ✕ Clear,
          // then Export CSV and New fare.
          PortalFilterBar(
            search: TextField(
              controller: _searchCtrl,
              decoration: portalSearchDecoration(hint: 'Search route or seat type'),
              onSubmitted: (_) => setState(() {}),
            ),
            filters: [
              PortalFilter(
                width: 220,
                child: DropdownButtonFormField<String?>(
                  key: ValueKey('fares-route-${routes.length}-$_routeId'),
                  isExpanded: true,
                  initialValue: _routeId,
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
                width: 150,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('fares-status-$_statusFilter'),
                  isExpanded: true,
                  initialValue: _statusFilter,
                  decoration: portalFilterDecoration(label: 'Status'),
                  items: const [
                    DropdownMenuItem(value: 'ALL', child: Text('All')),
                    DropdownMenuItem(value: 'ACTIVE', child: Text('Active')),
                    DropdownMenuItem(value: 'INACTIVE', child: Text('Inactive')),
                  ],
                  onChanged: (val) => setState(() => _statusFilter = val ?? 'ALL'),
                ),
              ),
            ],
            onClear: () {
              setState(() {
                _searchCtrl.clear();
                _statusFilter = 'ALL';
                _routeId = null;
              });
            },
            actions: [
              asyncFares.maybeWhen(
                data: (fares) => OutlinedButton.icon(
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text('Export Excel'),
                  onPressed: () => _exportCsv(fares),
                ),
                orElse: () => const SizedBox.shrink(),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.add, size: 16),
                label: const Text('New fare'),
                style: FilledButton.styleFrom(backgroundColor: AbraColors.blue),
                onPressed: () => unawaited(_showFareDialog(context)),
              ),
            ],
            chips: [
              if (search.isNotEmpty) PortalFilterChipData('Search', search),
              if (_routeId != null) PortalFilterChipData('Route', filterOptionLabel(routes, _routeId!)),
              if (_statusFilter != 'ALL') PortalFilterChipData('Status', statusLabels[_statusFilter] ?? _statusFilter),
            ],
          ),
          const SizedBox(height: PortalListLayout.gap),
          Container(
            decoration: PortalTableStyle.frame(context),
            child: asyncFares.when(
              loading: () => const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator())),
              error: (err, _) => Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Column(
                    children: [
                      const Icon(Icons.error_outline, size: 48, color: AbraColors.danger),
                      const SizedBox(height: 12),
                      Text('Failed to load fares: $err', style: const TextStyle(color: AbraColors.danger)),
                      const SizedBox(height: 16),
                      FilledButton(onPressed: _refresh, child: const Text('Retry')),
                    ],
                  ),
                ),
              ),
              data: (fares) => fares.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
                      child: Center(
                        child: Column(
                          children: [
                            const Icon(Icons.local_offer_outlined, size: 48, color: AbraColors.textDisabled),
                            const SizedBox(height: 12),
                            const Text('No fares yet', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AbraColors.textPrimary)),
                            const SizedBox(height: 4),
                            const Text('Set fares for your routes and bus types.', style: TextStyle(fontSize: 13, color: AbraColors.textSecondary)),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('New fare'),
                              style: FilledButton.styleFrom(backgroundColor: AbraColors.blue),
                              onPressed: () => unawaited(_showFareDialog(context)),
                            ),
                          ],
                        ),
                      ),
                    )
                  : SizedBox(
                      width: double.infinity,
                      child: PinnedActionsTable(
                        table: DataTable(
                          headingTextStyle: const TextStyle(fontWeight: FontWeight.w700, color: AbraColors.textPrimary, fontSize: 13),
                          dataTextStyle: const TextStyle(color: AbraColors.textPrimary, fontSize: 13),
                          columns: const [
                            DataColumn(label: Text('Route')),
                            DataColumn(label: Text('Seat type')),
                            DataColumn(label: Text('Weekday')),
                            DataColumn(label: Text('Weekend')),
                            DataColumn(label: Text('Festival')),
                            DataColumn(label: Text('Customer pays (weekday)')),
                            DataColumn(label: Text('Customer pays (weekend)')),
                            DataColumn(label: Text('Customer pays (festival)')),
                            DataColumn(label: Text('Status')),
                            DataColumn(label: Text('Actions')),
                          ],
                          rows: fares.map((f) {
                            return DataRow(cells: [
                              DataCell(Text(f.route, style: const TextStyle(fontWeight: FontWeight.w700))),
                              DataCell(Text(f.seatType)),
                              DataCell(Text(formatRs(f.weekday))),
                              DataCell(Text(formatRs(f.weekend))),
                              DataCell(Text(formatRs(f.festival))),
                              DataCell(Text(formatRs(f.customerPaysWeekday.total), style: const TextStyle(fontWeight: FontWeight.w800, color: AbraColors.tealDark))),
                              DataCell(Text(formatRs(f.customerPaysWeekend.total), style: const TextStyle(fontWeight: FontWeight.w800, color: AbraColors.tealDark))),
                              DataCell(Text(formatRs(f.customerPaysFestival.total), style: const TextStyle(fontWeight: FontWeight.w800, color: AbraColors.tealDark))),
                              DataCell(PortalStatusChip(status: f.status)),
                              DataCell(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.edit_outlined, size: 18),
                                      tooltip: 'Edit fare',
                                      onPressed: () => unawaited(_showFareDialog(context, existingFare: f)),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, size: 18, color: AbraColors.danger),
                                      tooltip: 'Delete fare',
                                      onPressed: () => _confirmDeleteFare(context, f),
                                    ),
                                  ],
                                ),
                              ),
                            ]);
                          }).toList(),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// The names of the bus types Abra has switched on, from the server. A fare is priced per
  /// bus type, so the seat type can only be one of these.
  Future<List<String>> _loadSeatTypes() async {
    final response = await ref.read(appDependenciesProvider).apiClient.get(
      'catalogue/bus-types',
      query: <String, dynamic>{'active': true, 'pageSize': 100},
    );
    final data = response.data;
    final raw = data is Map && data['items'] is List
        ? data['items'] as List
        : data is List
            ? data
            : const <Object?>[];
    return <String>[
      for (final item in raw)
        if (item is Map && item['isActive'] != false && (item['name'] as String? ?? '').isNotEmpty)
          item['name'] as String,
    ];
  }

  /// Real commission rule, GST and convenience fee rates for the preview box.
  Future<FarePricingRates> _loadPricingRates({String? routeId, String? seatType}) async {
    final query = <String, dynamic>{
      if (routeId != null && routeId.trim().isNotEmpty) 'routeId': routeId,
      if (seatType != null && seatType.trim().isNotEmpty) 'seatType': seatType,
    };
    final response = await ref
        .read(appDependenciesProvider)
        .apiClient
        .get('client/fares/pricing', query: query);
    final data = response.data;
    if (data is! Map) {
      throw const FormatException('Unexpected pricing response');
    }
    return FarePricingRates.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> _showFareDialog(BuildContext context, {ClientFareItem? existingFare}) async {
    final isEdit = existingFare != null;
    final messenger = AbraToast.of(context);
    final l10n = AbraLocalizations.of(context);
    final List<String> seatTypes;
    try {
      seatTypes = await _loadSeatTypes();
    } catch (e) {
      messenger.error('Could not load bus types: ${failureText(l10n, e)}');
      return;
    }
    if (!context.mounted) return;
    if (seatTypes.isEmpty) {
      messenger.error(
        'Abra has not added any bus types yet.',
        message: 'A fare needs a bus type, so please contact Abra support.',
      );
      return;
    }
    int weekday = isEdit ? existingFare.weekday : 80000;
    int weekend = isEdit ? existingFare.weekend : 90000;
    int festival = isEdit ? existingFare.festival : 110000;
    String seatType = isEdit ? existingFare.seatType : seatTypes.first;
    // An old fare may use a name that is no longer an active bus type; keep it visible.
    final seatChoices = seatTypes.contains(seatType) ? seatTypes : <String>[seatType, ...seatTypes];
    String status = isEdit ? existingFare.status : 'ACTIVE';
    String? selectedRouteId = isEdit ? existingFare.routeId : null;

    // Load available routes
    final routesAsync = await ref.read(clientRoutesProvider(('ALL', '')).future);
    final availableRoutes = routesAsync.isNotEmpty ? routesAsync : <ClientRouteItem>[];

    if (selectedRouteId == null && availableRoutes.isNotEmpty) {
      selectedRouteId = availableRoutes.first.id;
    }

    if (!context.mounted) return;

    final weekdayCtrl = TextEditingController(text: '${weekday ~/ 100}');
    final weekendCtrl = TextEditingController(text: '${weekend ~/ 100}');
    final festivalCtrl = TextEditingController(text: '${festival ~/ 100}');

    FarePricingRates? pricingRates;
    bool pricingLoading = true;
    bool pricingFailed = false;
    bool pricingStarted = false;
    int pricingSeq = 0;

    Future<void> refreshRates(
      StateSetter setDState, {
      required String? routeId,
      required String seatTypeName,
    }) async {
      final seq = ++pricingSeq;
      setDState(() {
        pricingLoading = true;
        pricingFailed = false;
      });
      try {
        final loaded = await _loadPricingRates(routeId: routeId, seatType: seatTypeName);
        if (seq != pricingSeq || !context.mounted) return;
        setDState(() {
          pricingRates = loaded;
          pricingLoading = false;
        });
      } catch (_) {
        if (seq != pricingSeq || !context.mounted) return;
        setDState(() {
          pricingRates = null;
          pricingLoading = false;
          pricingFailed = true;
        });
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDState) {
          if (!pricingStarted) {
            pricingStarted = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted) {
                unawaited(refreshRates(setDState, routeId: selectedRouteId, seatTypeName: seatType));
              }
            });
          }
          final rates = pricingRates;
          final calc = rates?.compute(weekday);
          // The same calculation for the other two days, shown under the weekday breakdown
          final calcWeekend = rates?.compute(weekend);
          final calcFestival = rates?.compute(festival);

          return AlertDialog(
            title: Text(isEdit ? 'Edit fare' : 'New fare'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (availableRoutes.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: selectedRouteId,
                        decoration: const InputDecoration(labelText: 'Route *'),
                        items: availableRoutes.map((r) {
                          return DropdownMenuItem(
                            value: r.id,
                            child: Text(r.name),
                          );
                        }).toList(),
                        onChanged: isEdit
                            ? null
                            : (v) {
                                setDState(() => selectedRouteId = v);
                                unawaited(refreshRates(setDState, routeId: v, seatTypeName: seatType));
                              },
                      )
                    else
                      TextFormField(
                        initialValue: isEdit ? existingFare.route : 'General Route',
                        readOnly: true,
                        decoration: const InputDecoration(labelText: 'Route'),
                      ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: seatType,
                      decoration: const InputDecoration(labelText: 'Seat type *'),
                      items: [
                        for (final name in seatChoices) DropdownMenuItem(value: name, child: Text(name)),
                      ],
                      onChanged: (v) {
                        final next = v ?? seatType;
                        setDState(() => seatType = next);
                        unawaited(refreshRates(setDState, routeId: selectedRouteId, seatTypeName: next));
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: weekdayCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Weekday fare (₹) *', prefixText: '₹ '),
                      onChanged: (v) {
                        setDState(() {
                          weekday = (int.tryParse(v) ?? 0) * 100;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: weekendCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Weekend fare (₹) *', prefixText: '₹ '),
                      onChanged: (v) {
                        setDState(() {
                          weekend = (int.tryParse(v) ?? 0) * 100;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: festivalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Festival fare (₹) *', prefixText: '₹ '),
                      onChanged: (v) {
                        setDState(() {
                          festival = (int.tryParse(v) ?? 0) * 100;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: status,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const [
                        DropdownMenuItem(value: 'ACTIVE', child: Text('Active')),
                        DropdownMenuItem(value: 'INACTIVE', child: Text('Inactive')),
                      ],
                      onChanged: (v) => setDState(() => status = v ?? status),
                    ),
                    const SizedBox(height: 16),
                    // Customer pays calculation breakdown (live rates from Admin settings)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: AbraColors.lightBlue, borderRadius: BorderRadius.circular(8)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('What the customer pays on a weekday', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: AbraColors.deepBlue)),
                          const SizedBox(height: 6),
                          if (pricingLoading && calc == null)
                            const Row(
                              children: [
                                SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Loading current commission and tax rates…',
                                    style: TextStyle(fontSize: 11, color: AbraColors.textSecondary),
                                  ),
                                ),
                              ],
                            )
                          else if (pricingFailed || rates == null || calc == null)
                            const Text(
                              'Could not load current commission and tax rates. Saving still uses Abra\'s live rates.',
                              style: TextStyle(fontSize: 11, color: AbraColors.textSecondary),
                            )
                          else ...[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Your fare:', style: TextStyle(fontSize: 11)),
                                Text(formatRs(calc.fare), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(rates.commissionHeading, style: const TextStyle(fontSize: 11)),
                                Text(formatRs(calc.cm), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('GST (${rates.gstDisplay}%):', style: const TextStyle(fontSize: 11)),
                                Text(formatRs(calc.gst), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Convenience fee:', style: TextStyle(fontSize: 11)),
                                Text(formatRs(calc.fee), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                              ],
                            ),
                            const Divider(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Customer pays:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                                Text(formatRs(calc.total), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AbraColors.tealDark)),
                              ],
                            ),
                            if (calcWeekend != null && calcFestival != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Weekend: ${formatRs(calcWeekend.total)} · Festival: ${formatRs(calcFestival.total)}',
                                key: const Key('fare-customer-pays-other-days'),
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: AbraColors.tealDark),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              FilledButton(
                onPressed: () async {
                  if (weekday < 10000) {
                    AbraToast.error(
                      context,
                      'Weekday fare must be at least Rs 100',
                    );
                    return;
                  }
                  if (weekend < (weekday * 0.5)) {
                    AbraToast.error(
                      context,
                      'Weekend fare cannot be less than 50% of weekday fare',
                    );
                    return;
                  }
                  if (festival < 10000) {
                    AbraToast.error(
                      context,
                      'Festival fare must be at least Rs 100',
                    );
                    return;
                  }

                  try {
                    final client = ref.read(appDependenciesProvider).apiClient;
                    if (isEdit) {
                      await client.put('client/fares/${existingFare.id}', body: {
                        'seatType': seatType,
                        'weekday': weekday,
                        'weekend': weekend,
                        'festival': festival,
                        'status': status,
                      });
                    } else {
                      await client.post('client/fares', body: {
                        'routeId': selectedRouteId,
                        'seatType': seatType,
                        'weekday': weekday,
                        'weekend': weekend,
                        'festival': festival,
                        'from': DateTime.now().toIso8601String().split('T').first,
                        'status': status,
                      });
                    }

                    if (context.mounted) {
                      Navigator.pop(ctx);
                      _refresh();
                      AbraToast.success(context, 'Fare saved successfully');
                    }
                  } catch (err) {
                    if (context.mounted) {
                      AbraToast.error(
                        context,
                        failureText(AbraLocalizations.of(context), err),
                      );
                    }
                  }
                },
                child: const Text('Save fare'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _confirmDeleteFare(BuildContext context, ClientFareItem fare) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete fare for ${fare.route}?'),
        content: Text('Are you sure you want to delete the ${fare.seatType} fare?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AbraColors.danger),
            onPressed: () async {
              try {
                final client = ref.read(appDependenciesProvider).apiClient;
                await client.delete('client/fares/${fare.id}');
                if (context.mounted) {
                  Navigator.pop(ctx);
                  _refresh();
                  AbraToast.success(
                    context,
                    'Deleted fare for ${fare.route}',
                    action: AbraToastAction(
                      label: 'Undo',
                      onPressed: () async {
                        await client.post('client/fares/${fare.id}/restore');
                        _refresh();
                      },
                    ),
                    duration: const Duration(seconds: 8),
                  );
                }
              } catch (err) {
                if (context.mounted) {
                  Navigator.pop(ctx);
                  AbraToast.error(context, 'Failed to delete fare: $err');
                }
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
