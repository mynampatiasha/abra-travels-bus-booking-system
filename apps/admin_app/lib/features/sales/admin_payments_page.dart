import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../core/async_value_view.dart';
import '../../core/browser_files.dart';
import '../dashboard/dashboard_scope.dart';
import 'sales_api.dart';
import 'sales_widgets.dart';

const _paymentStatuses = <String>['CREATED', 'SUCCESS', 'FAILED'];

/// Admin Payments: what was paid for which booking, and what was sent back. Read only; the list
/// and the file come from the server.
class AdminPaymentsPage extends ConsumerStatefulWidget {
  const AdminPaymentsPage({this.scope, super.key});

  /// The dashboard's filters, when "Failed payments" opened the page.
  final DashboardScope? scope;

  @override
  ConsumerState<AdminPaymentsPage> createState() => _AdminPaymentsPageState();
}

class _AdminPaymentsPageState extends ConsumerState<AdminPaymentsPage> {
  final _search = TextEditingController();
  late SalesQuery _query = switch (widget.scope) {
    null => const SalesQuery(),
    final scope => SalesQuery(
      status: 'FAILED',
      from: scope.from,
      to: scope.to,
      operatorId: scope.operatorId,
      extra: scope.extraFilters,
    ),
  };

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _set(SalesQuery query) => setState(() => _query = query);

  Future<void> _export() async {
    final messenger = AbraToast.of(context);
    try {
      final bytes = await ref.read(salesApiProvider).export('admin/payments', _query);
      downloadBytesFile(
        AbraExcel.fileName('payments'),
        AbraExcel.fromCsv(utf8.decode(bytes, allowMalformed: true)),
        mimeType: AbraExcel.mimeType,
      );
    } on Object {
      messenger.error(
        'The file could not be made.',
        message: 'Please try again.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(adminPaymentsProvider(_query));
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AbraSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SalesFilterBar(
              controller: _search,
              statuses: _paymentStatuses,
              status: _query.status,
              searchHint: 'Search PNR, passenger, order or payment id',
              filters: <Widget>[
                SalesDateFilter(
                  label: 'From',
                  value: _query.from,
                  onChanged: (day) => _set(_query.copyWith(from: day, page: 1)),
                ),
                SalesDateFilter(
                  label: 'To',
                  value: _query.to,
                  onChanged: (day) => _set(_query.copyWith(to: day, page: 1)),
                ),
                AbraFilterDropdown<String>(
                  label: 'Refund due',
                  value: _query.refundDue,
                  width: 170,
                  items: const <String?, String>{
                    '': 'All payments',
                    'true': 'Refund due only',
                  },
                  onChanged: (v) => _set(_query.copyWith(refundDue: v ?? '', page: 1)),
                ),
              ],
              onSearch: (text) => _set(_query.copyWith(search: text, page: 1)),
              onStatus: (status) => _set(_query.copyWith(status: status, page: 1)),
              onClear: () {
                _search.clear();
                _set(const SalesQuery());
              },
              actions: <Widget>[
                AbraBarButton.export(
                  key: const Key('paymentsExportExcel'),
                  onPressed: _export,
                ),
              ],
              chips: <AbraFilterChipData>[
                if (_query.extra.isNotEmpty) ...?widget.scope?.chips(showDays: false),
                if (_query.search.trim().isNotEmpty)
                  AbraFilterChipData('Search', _query.search.trim()),
                if (_query.from.isNotEmpty)
                  AbraFilterChipData('From', salesDay(_query.from)),
                if (_query.to.isNotEmpty)
                  AbraFilterChipData('To', salesDay(_query.to)),
                if (_query.status.isNotEmpty)
                  AbraFilterChipData('Status', readable(_query.status)),
                if (_query.refundDue == 'true')
                  const AbraFilterChipData('Refund due', 'Yes'),
              ],
            ),
            const SizedBox(height: AbraSpacing.lg),
            AsyncValueView<SalesPage<PaymentRow>>(
              value: page,
              onRetry: () => ref.invalidate(adminPaymentsProvider(_query)),
              data: (context, data) => data.items.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(AbraSpacing.xxl),
                      child: Center(child: Text('No payments match these filters.', style: TextStyle(fontWeight: FontWeight.w700))),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        SalesTableCard(
                          child: DataTable(
                            columns: const <DataColumn>[
                              DataColumn(label: Text('Started')),
                              DataColumn(label: Text('PNR')),
                              DataColumn(label: Text('Passenger')),
                              DataColumn(label: Text('Gateway')),
                              DataColumn(label: Text('Payment id')),
                              DataColumn(label: Text('Amount')),
                              DataColumn(label: Text('Sent back')),
                              DataColumn(label: Text('Status')),
                              DataColumn(label: Text('Note')),
                            ],
                            rows: <DataRow>[
                              for (final row in data.items)
                                DataRow(cells: <DataCell>[
                                  DataCell(Text(dayTime(row.createdAt))),
                                  DataCell(Text(row.pnr, style: const TextStyle(fontWeight: FontWeight.w700))),
                                  DataCell(Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: <Widget>[Text(row.customerName), Text(row.customerPhone, style: const TextStyle(fontSize: 12))],
                                  )),
                                  DataCell(Text(readable(row.gateway))),
                                  DataCell(Text(row.gatewayPaymentId.isEmpty ? '-' : row.gatewayPaymentId)),
                                  DataCell(Text(money(row.amountPaise))),
                                  DataCell(Text(row.refundedPaise == 0 ? '-' : money(row.refundedPaise))),
                                  DataCell(StatusWord(row.status)),
                                  DataCell(Text(
                                    row.refundDue ? 'Refund due' : readable(row.failureReason),
                                    style: TextStyle(color: row.refundDue ? AbraColors.orange : null, fontWeight: row.refundDue ? FontWeight.w700 : null),
                                  )),
                                ]),
                            ],
                          ),
                        ),
                        SalesPager(
                          firstIndex: data.firstIndex,
                          lastIndex: data.lastIndex,
                          total: data.total,
                          hasPrevious: data.hasPrevious,
                          hasNext: data.hasNext,
                          onPrevious: () => _set(_query.copyWith(page: _query.page - 1)),
                          onNext: () => _set(_query.copyWith(page: _query.page + 1)),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
