import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_core/shared_core.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../core/async_value_view.dart';
import '../../core/browser_files.dart';
import '../../core/failure_text.dart';
import '../../core/widgets/pinned_actions_table.dart';
import '../../core/widgets/portal_kpi_card.dart';
import '../../core/widgets/portal_filter_bar.dart';
import '../../core/widgets/portal_table_style.dart';
import '../bookings/client_bookings_screen.dart' show money, readable;
import '../dashboard/portal_dashboard_scope.dart';
import 'dashboard_fare_panel.dart';

/*
 * Earnings and settlements (plan E.16): the operator's own settlements from the server. The
 * four number cards cover the last 30 days; the table lists each settlement with its gross,
 * Abra's commission, the refunds the operator bore and the net payable. Nothing is worked out
 * here: every amount is whole paise from the server (net = gross - commission - refunds +
 * adjustments + carried forward). The operator can view the lines, download the statement,
 * raise a query and save a note; it can never change an amount or a status.
 */

@immutable
class EarningRow {
  const EarningRow({
    required this.id,
    required this.settlementNo,
    required this.cycleKey,
    required this.status,
    required this.grossPaise,
    required this.commissionPaise,
    required this.refundsPaise,
    required this.adjustmentsPaise,
    required this.carriedForwardPaise,
    required this.netPaise,
    required this.paymentReference,
    required this.queryOpen,
  });

  factory EarningRow.fromJson(JsonMap json) => EarningRow(
    id: '${json['id']}',
    settlementNo: '${json['settlementNo'] ?? ''}',
    cycleKey: '${json['cycleKey'] ?? ''}',
    status: '${json['status'] ?? ''}',
    grossPaise: (json['grossPaise'] as num?)?.toInt() ?? 0,
    commissionPaise: (json['commissionPaise'] as num?)?.toInt() ?? 0,
    refundsPaise: (json['refundsPaise'] as num?)?.toInt() ?? 0,
    adjustmentsPaise: (json['adjustmentsPaise'] as num?)?.toInt() ?? 0,
    carriedForwardPaise: (json['carriedForwardPaise'] as num?)?.toInt() ?? 0,
    netPaise: (json['netPaise'] as num?)?.toInt() ?? 0,
    paymentReference: json['paymentReference'] as String?,
    queryOpen: json['queryOpen'] == true,
  );

  final String id;
  final String settlementNo;
  final String cycleKey;
  final String status;
  final int grossPaise;
  final int commissionPaise;
  final int refundsPaise;
  final int adjustmentsPaise;
  final int carriedForwardPaise;
  final int netPaise;
  final String? paymentReference;
  final bool queryOpen;
}

@immutable
class EarningSummary {
  const EarningSummary({required this.grossPaise, required this.commissionPaise, required this.refundsBorePaise, required this.netPaise});

  factory EarningSummary.fromJson(JsonMap json) => EarningSummary(
    grossPaise: (json['grossPaise'] as num?)?.toInt() ?? 0,
    commissionPaise: (json['commissionPaise'] as num?)?.toInt() ?? 0,
    refundsBorePaise: (json['refundsBorePaise'] as num?)?.toInt() ?? 0,
    netPaise: (json['netPaise'] as num?)?.toInt() ?? 0,
  );

  final int grossPaise;
  final int commissionPaise;
  final int refundsBorePaise;
  final int netPaise;
}

@immutable
class EarningsQuery {
  const EarningsQuery({this.search = '', this.page = 1});

  static const pageSize = 20;
  final String search;
  final int page;

  @override
  bool operator ==(Object other) => other is EarningsQuery && other.search == search && other.page == page;

  @override
  int get hashCode => Object.hash(search, page);
}

@immutable
class EarningsPage {
  const EarningsPage({required this.items, required this.page, required this.pageSize, required this.total});

  final List<EarningRow> items;
  final int page;
  final int pageSize;
  final int total;

  int get firstIndex => total == 0 ? 0 : (page - 1) * pageSize + 1;
  int get lastIndex => (page - 1) * pageSize + items.length;
}

final earningsProvider = FutureProvider.autoDispose.family<EarningsPage, EarningsQuery>((ref, query) async {
  final client = ref.watch(appDependenciesProvider).apiClient;
  final response = await client.get(
    'client/settlements',
    query: <String, Object?>{if (query.search.trim().isNotEmpty) 'search': query.search.trim(), 'page': query.page, 'pageSize': EarningsQuery.pageSize},
  );
  final info = response.page;
  if (info == null) throw const AppException(ServerFailure());
  return EarningsPage(items: response.decodeList(EarningRow.fromJson), page: info.page, pageSize: info.pageSize, total: info.total);
});

final earningSummaryProvider = FutureProvider.autoDispose<EarningSummary>((ref) async {
  final client = ref.watch(appDependenciesProvider).apiClient;
  return (await client.get('client/settlements/summary')).decodeObject(EarningSummary.fromJson);
});

final earningDetailProvider = FutureProvider.autoDispose.family<JsonMap, String>((ref, id) async {
  final client = ref.watch(appDependenciesProvider).apiClient;
  return (await client.get('client/settlements/${Uri.encodeComponent(id)}')).decodeObject((json) => json);
});

/// A cycle key (`2026-12-09..2026-12-09`) for people: "9 Dec 2026", or "2 Dec 2026 to 8 Dec 2026".
String _cycleText(String key) {
  final parts = key.split('..');
  if (parts.length != 2) return key;
  final from = formatIndiaDate(parts[0]);
  final to = formatIndiaDate(parts[1]);
  return from == to ? from : '$from to $to';
}

/// A deduction: "- ₹160", but just "₹0" when there is nothing taken off.
String _minus(int paise) => paise == 0 ? money(0) : '- ${money(paise)}';

class ClientEarningsScreen extends ConsumerStatefulWidget {
  const ClientEarningsScreen({this.initialOpenId, this.scope, super.key});

  final String? initialOpenId;

  /// The dashboard's filters, when one of its cards opened the page.
  final PortalDashboardScope? scope;

  @override
  ConsumerState<ClientEarningsScreen> createState() => _ClientEarningsScreenState();
}

class _ClientEarningsScreenState extends ConsumerState<ClientEarningsScreen> {
  final _search = TextEditingController();
  EarningsQuery _query = const EarningsQuery();
  late PortalDashboardScope? _scope = widget.scope;

  @override
  void initState() {
    super.initState();
    final openId = widget.initialOpenId?.trim();
    if (openId != null && openId.isNotEmpty) {
      Future<void>.microtask(() => _openInitial(openId));
    }
  }

  Future<void> _openInitial(String id) async {
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final res = await client.get('client/settlements/${Uri.encodeComponent(id)}');
      final data = res.data;
      if (!mounted) return;
      final title = data is Map ? '${data['settlementNo'] ?? id}' : id;
      showDialog<void>(
        context: context,
        // Belongs to this page: it closes when the operator goes to another page
        useRootNavigator: false,
        builder: (_) => _EarningDialog(id: id, title: title, onChanged: () {
          ref
            ..invalidate(earningsProvider(_query))
            ..invalidate(earningSummaryProvider);
        }),
      );
    } catch (_) {
      if (mounted) {
        AbraToast.info(
          context,
          AbraLocalizations.of(context).text(AbraStrings.stateNoLongerAvailable),
        );
      }
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _set(EarningsQuery query) => setState(() => _query = query);

  Future<void> _export() async {
    final messenger = AbraToast.of(context);
    try {
      final client = ref.read(appDependenciesProvider).apiClient;
      final bytes = await client.getBytes(
        'client/settlements/export?${Uri(queryParameters: <String, String>{if (_query.search.trim().isNotEmpty) 'search': _query.search.trim(), 'format': 'csv'}).query}',
      );
      final excelBytes = AbraExcel.fromCsv(utf8.decode(bytes), sheetName: 'Settlements');
      downloadBytesFile(AbraExcel.fileName('settlements'), excelBytes, AbraExcel.mimeType);
    } on Object {
      messenger.error(
        'The file could not be made.',
        message: 'Please try again.',
      );
    }
  }

  Future<void> _open(EarningRow row) => showDialog<void>(
    context: context,
    useRootNavigator: false,
    builder: (_) => _EarningDialog(id: row.id, title: row.settlementNo, onChanged: () {
      ref
        ..invalidate(earningsProvider(_query))
        ..invalidate(earningSummaryProvider);
    }),
  );

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(accessProvider);
    final canExport = access.can(PermissionKeys.settlementsExport);
    final canQuery = access.can(PermissionKeys.settlementsQuery);
    final summary = ref.watch(earningSummaryProvider);
    final page = ref.watch(earningsProvider(_query));
    return SingleChildScrollView(
      padding: PortalListLayout.padding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (_scope case final scope?)
            DashboardFarePanel(scope: scope, onClose: () => setState(() => _scope = null)),
          // Search (asked of the server), ✕ Clear, then Export CSV.
          PortalFilterBar(
            search: TextField(
              controller: _search,
              onSubmitted: (text) => _set(EarningsQuery(search: text)),
              decoration: portalSearchDecoration(hint: 'Search settlement or reference'),
            ),
            searchWidth: 300,
            trailing: FilledButton.tonal(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => _set(EarningsQuery(search: _search.text)),
              child: const Text('Search'),
            ),
            onClear: () {
              _search.clear();
              _set(const EarningsQuery());
            },
            actions: <Widget>[
              if (canExport) OutlinedButton.icon(onPressed: _export, icon: const Icon(Icons.download, size: 16), label: const Text('Export Excel')),
            ],
            chips: <PortalFilterChipData>[
              if (_query.search.trim().isNotEmpty) PortalFilterChipData('Search', _query.search.trim()),
            ],
          ),
          const SizedBox(height: PortalListLayout.gap),
          // The four numbers, worked out by the server (last 30 days).
          summary.when(
            loading: () => const SizedBox(height: 90, child: Center(child: CircularProgressIndicator())),
            error: (_, _) => const SizedBox.shrink(),
            data: (s) => PortalKpiRow(
              cards: <Widget>[
                PortalKpiCard(icon: Icons.confirmation_number_outlined, value: money(s.grossPaise), label: 'Gross sales, 30 days', tone: PortalKpiTone.blue),
                PortalKpiCard(icon: Icons.percent, value: money(s.commissionPaise), label: 'Abra commission', tone: PortalKpiTone.amber),
                PortalKpiCard(icon: Icons.replay, value: money(s.refundsBorePaise), label: 'Refunds you bore', tone: PortalKpiTone.violet),
                PortalKpiCard(icon: Icons.account_balance_wallet, value: money(s.netPaise), label: 'Approved net, 30 days', tone: PortalKpiTone.green),
              ],
            ),
          ),
          const SizedBox(height: PortalListLayout.gap),
          AsyncValueView<EarningsPage>(
            value: page,
            onRetry: () => ref.invalidate(earningsProvider(_query)),
            data: (context, data) => data.items.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(AbraSpacing.xxl),
                    child: Center(child: Text('No settlements yet. They appear here after your trips have ended.', style: TextStyle(fontWeight: FontWeight.w700))),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Container(
                        decoration: PortalTableStyle.frame(context),
                        child: PinnedActionsTable(
                          table: DataTable(
                            columns: const <DataColumn>[
                              DataColumn(label: Text('Settlement')),
                              DataColumn(label: Text('Gross')),
                              DataColumn(label: Text('Commission')),
                              DataColumn(label: Text('Refunds')),
                              DataColumn(label: Text('Net payable')),
                              DataColumn(label: Text('Status')),
                              DataColumn(label: Text('Actions')),
                            ],
                            rows: <DataRow>[
                              for (final row in data.items)
                                DataRow(cells: <DataCell>[
                                  DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[Text(row.settlementNo, style: const TextStyle(fontWeight: FontWeight.w800)), Text(_cycleText(row.cycleKey), style: const TextStyle(fontSize: 12))])),
                                  DataCell(Text(money(row.grossPaise))),
                                  DataCell(Text(_minus(row.commissionPaise))),
                                  DataCell(Text(_minus(row.refundsPaise))),
                                  DataCell(Text(money(row.netPaise), style: const TextStyle(fontWeight: FontWeight.w800, color: AbraColors.tealDark))),
                                  DataCell(Text(readable(row.status), style: const TextStyle(fontWeight: FontWeight.w700))),
                                  DataCell(Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                                    TextButton(onPressed: () => _open(row), child: const Text('View')),
                                    if (canQuery) TextButton(onPressed: () => _open(row), child: const Text('Ask or add a note')),
                                  ])),
                                ]),
                            ],
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          Text('${data.firstIndex}-${data.lastIndex} of ${data.total}'),
                          IconButton(onPressed: _query.page > 1 ? () => _set(EarningsQuery(search: _query.search, page: _query.page - 1)) : null, icon: const Icon(Icons.chevron_left), tooltip: 'Previous'),
                          IconButton(onPressed: _query.page * EarningsQuery.pageSize < data.total ? () => _set(EarningsQuery(search: _query.search, page: _query.page + 1)) : null, icon: const Icon(Icons.chevron_right), tooltip: 'Next'),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _EarningDialog extends ConsumerStatefulWidget {
  const _EarningDialog({required this.id, required this.title, required this.onChanged});

  final String id;
  final String title;
  final VoidCallback onChanged;

  @override
  ConsumerState<_EarningDialog> createState() => _EarningDialogState();
}

class _EarningDialogState extends ConsumerState<_EarningDialog> {
  final _query = TextEditingController();
  final _note = TextEditingController();
  bool _noteLoaded = false;
  String? _message;

  @override
  void dispose() {
    _query.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _send(Future<void> Function() action, String done) async {
    final l10n = AbraLocalizations.of(context);
    try {
      await action();
      widget.onChanged();
      ref.invalidate(earningDetailProvider(widget.id));
      if (mounted) setState(() => _message = done);
    } on Object catch (error) {
      if (mounted) setState(() => _message = failureText(l10n, error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(accessProvider);
    final canExport = access.can(PermissionKeys.settlementsExport);
    final canQuery = access.can(PermissionKeys.settlementsQuery);
    final detail = ref.watch(earningDetailProvider(widget.id));
    final client = ref.read(appDependenciesProvider).apiClient;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 720,
        child: detail.when(
          loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          error: (_, _) => const Text('This settlement could not be loaded.'),
          data: (s) {
            if (!_noteLoaded) {
              _note.text = '${s['operatorNote'] ?? ''}';
              _noteLoaded = true;
            }
            int paise(String key) => (s[key] as num?)?.toInt() ?? 0;
            final lines = (s['lines'] as List<Object?>? ?? const <Object?>[]).whereType<Map<String, Object?>>().toList();
            final queries = (s['queries'] as List<Object?>? ?? const <Object?>[]).whereType<Map<String, Object?>>().toList();
            final hold = s['hold'] as Map<String, Object?>?;
            int linePaise(Map<String, Object?> l, String key) => (l[key] as num?)?.toInt() ?? 0;
            final couponShare = lines.fold(0, (sum, l) => sum + linePaise(l, 'couponSharePaise'));
            final abraRefunds = (s['platformRefunds'] as List<Object?>? ?? const <Object?>[]).whereType<Map<String, Object?>>().toList();
            final rows = <(String, String)>[
              ('Cycle', _cycleText('${s['cycleKey']}')),
              ('Status', readable('${s['status']}')),
              // Why the gross is less than the seats were sold for.
              if (couponShare > 0) ...<(String, String)>[
                ('Seat fare', money(paise('grossPaise') + couponShare)),
                ('Coupon (your share)', _minus(couponShare)),
              ],
              ('Gross (fare of these bookings, before refunds)', money(paise('grossPaise'))),
              ('Abra commission', _minus(paise('commissionPaise'))),
              ('Refunds you bore', _minus(paise('refundsPaise'))),
              ('Adjustments', money(paise('adjustmentsPaise'))),
              ('Carried forward', money(paise('carriedForwardPaise'))),
              ('Net payable', money(paise('netPaise'))),
              if (s['paidAt'] != null) ('Paid on', formatIndiaDayTime('${s['paidAt']}')),
              if (s['paymentReference'] != null) ('Paid, reference', '${s['paymentReference']}'),
              if (hold != null) ('On hold because', '${hold['reason']}'),
            ];
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final (k, v) in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: <Widget>[SizedBox(width: 170, child: Text(k, style: const TextStyle(fontSize: 13))), Expanded(child: SelectableText(v, style: const TextStyle(fontWeight: FontWeight.w600)))]),
                    ),
                  const SizedBox(height: 4),
                  const Text('GST and the convenience fee are collected by Abra and are not part of your payout.', style: TextStyle(fontSize: 11)),
                  // Refunds Abra paid itself: not taken from you, shown so the cancelled seats are visible
                  for (final r in abraRefunds)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Icon(Icons.info_outline, size: 16, color: AbraColors.blue),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Refunded by Abra ${money((r['amountPaise'] as num?)?.toInt() ?? 0)}'
                              '${r['status'] == 'COMPLETED' ? '' : ' (not paid out yet)'} – not charged to you. '
                              '${r['pnr']}, seat no. ${(r['seatIds'] as List<Object?>? ?? const <Object?>[]).join(', ')}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: AbraSpacing.md),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const <DataColumn>[
                        DataColumn(label: Text('PNR')),
                        DataColumn(label: Text('Route')),
                        DataColumn(label: Text('Fare')),
                        DataColumn(label: Text('Coupon share')),
                        DataColumn(label: Text('Commission')),
                        DataColumn(label: Text('Refund')),
                        DataColumn(label: Text('You get')),
                      ],
                      rows: <DataRow>[
                        for (final l in lines)
                          DataRow(cells: <DataCell>[
                            DataCell(Text('${l['kind'] == 'REFUND' ? 'Refund paid by you · ' : ''}${l['pnr']}')),
                            DataCell(Text('${l['route'] ?? ''}')),
                            DataCell(Text(money(linePaise(l, 'farePaise') + linePaise(l, 'couponSharePaise')))),
                            DataCell(Text(linePaise(l, 'couponSharePaise') == 0 ? '-' : _minus(linePaise(l, 'couponSharePaise')))),
                            DataCell(Text(money((l['commissionPaise'] as num?)?.toInt() ?? 0))),
                            DataCell(Text(money((l['refundPaise'] as num?)?.toInt() ?? 0))),
                            DataCell(Text(money((l['operatorGetsPaise'] as num?)?.toInt() ?? 0))),
                          ]),
                      ],
                    ),
                  ),
                  if (queries.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AbraSpacing.md),
                    const Text('Your questions', style: TextStyle(fontWeight: FontWeight.w700)),
                    for (final q in queries) ListTile(dense: true, title: Text('${q['text']}'), subtitle: Text(q['reply'] == null ? 'Waiting for Abra' : 'Abra: ${q['reply']}')),
                  ],
                  if (canQuery) ...<Widget>[
                    const SizedBox(height: AbraSpacing.md),
                    TextField(controller: _query, decoration: const InputDecoration(labelText: 'Raise a query', hintText: 'What looks wrong?')),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () {
                          final text = _query.text.trim();
                          if (text.length < 3) return setState(() => _message = 'Write your question first.');
                          _send(() async {
                            await client.post('client/settlements/${Uri.encodeComponent(widget.id)}/queries', body: <String, Object?>{'text': text});
                            _query.clear();
                          }, 'Your query was sent to Abra.');
                        },
                        child: const Text('Send query'),
                      ),
                    ),
                    TextField(controller: _note, decoration: const InputDecoration(labelText: 'Your note on this settlement')),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => _send(
                          () => client.patch('client/settlements/${Uri.encodeComponent(widget.id)}', body: <String, Object?>{'operatorNote': _note.text.trim()}),
                          'Saved.',
                        ),
                        child: const Text('Save changes'),
                      ),
                    ),
                  ],
                  if (_message != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_message!, style: const TextStyle(fontWeight: FontWeight.w600))),
                ],
              ),
            );
          },
        ),
      ),
      actions: <Widget>[
        if (canExport)
          TextButton.icon(
            onPressed: () async {
              final file = await client.getBytesWithHeaders('client/settlements/${Uri.encodeComponent(widget.id)}/statement.pdf');
              final headerName = RegExp(r'''filename="?([^";]+)"?''', caseSensitive: false)
                  .firstMatch(file.headers['content-disposition'] ?? '')
                  ?.group(1)
                  ?.trim();
              final title = widget.title.trim();
              final safeTitle = title.isNotEmpty && !RegExp(r'^[0-9a-fA-F]{24}$').hasMatch(title) ? title : 'settlement';
              final fileName = headerName != null && headerName.isNotEmpty ? headerName : '$safeTitle-statement.pdf';
              downloadBytesFile(fileName, file.bytes, 'application/pdf');
            },
            icon: const Icon(Icons.picture_as_pdf, size: 16),
            label: const Text('Download statement'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
    );
  }
}
