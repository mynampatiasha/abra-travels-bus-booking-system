import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../core/async_value_view.dart';
import '../../core/browser_files.dart';
import '../../core/widgets/portal_filter_bar.dart';
import '../../core/widgets/portal_kpi_card.dart';
import '../../core/widgets/portal_table_style.dart';
import '../dashboard/dashboard_data.dart';
import '../dashboard/operator_dashboard_api.dart';
import '../dashboard/portal_dashboard_scope.dart';

/// "Your fare" with the dashboard's filters, on the Earnings page: the same rows added up the same
/// way as the card, and the bookings behind them. Settlements are made when a trip has ended, so
/// they cannot be cut by booking day; they stay in their own list under this.
class DashboardFarePanel extends ConsumerWidget {
  const DashboardFarePanel({required this.scope, required this.onClose, super.key});

  final PortalDashboardScope scope;
  final VoidCallback onClose;

  static const _shown = 100;

  void _export(BuildContext context, DashboardView view) {
    double rupees(int paise) => paise / 100;
    final bytes = AbraExcel.build(
      sheetName: 'Your fare',
      header: const <String>[
        'PNR',
        'Booked on',
        'Trip',
        'Route',
        'Bus',
        'Seats',
        'Gross (Rs)',
        'Abra commission (Rs)',
        'Refunds you bore (Rs)',
        'Your fare (Rs)',
      ],
      types: const <int, AbraExcelType>{
        0: AbraExcelType.text,
        5: AbraExcelType.number,
        6: AbraExcelType.number,
        7: AbraExcelType.number,
        8: AbraExcelType.number,
        9: AbraExcelType.number,
      },
      rows: <List<Object?>>[
        for (final b in view.bookings)
          <Object?>[
            b.pnr,
            b.day,
            b.tripCode,
            b.route,
            b.busReg,
            b.seats,
            rupees(b.grossPaise),
            rupees(b.commissionPaise),
            rupees(b.refundBorePaise),
            rupees(b.yourFarePaise),
          ],
      ],
    );
    downloadBytesFile(AbraExcel.fileName('your-fare'), bytes, AbraExcel.mimeType);
    AbraToast.success(context, 'The file is ready.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = scope.dashboardFilters;
    final rows = ref.watch(dashboardRowsProvider(filters.periodKey));
    return AsyncValueView<DashboardRows>(
      value: rows,
      onRetry: () => ref.invalidate(dashboardRowsProvider(filters.periodKey)),
      data: (context, data) {
        final view = DashboardView(data, filters);
        final bookings = view.bookings;
        return Column(
          key: const Key('dashboard-fare'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            PortalFilterBar(
              search: const Text(
                'Your fare, from the dashboard',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              onClear: onClose,
              actions: <Widget>[
                OutlinedButton.icon(
                  key: const Key('dashboard-fare-export'),
                  onPressed: bookings.isEmpty ? null : () => _export(context, view),
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text('Export these bookings'),
                ),
              ],
              chips: scope.chips(),
            ),
            const SizedBox(height: PortalListLayout.gap),
            if (data.tooMany)
              const Text('Too many bookings in this period to add up here. Pick a shorter period.')
            else ...<Widget>[
              PortalKpiRow(
                cards: <Widget>[
                  PortalKpiCard(
                    icon: Icons.confirmation_number_outlined,
                    value: inr(view.grossPaise),
                    label: 'Gross, ${view.bookingCount} booking${view.bookingCount == 1 ? '' : 's'}',
                    tone: PortalKpiTone.blue,
                  ),
                  PortalKpiCard(
                    icon: Icons.percent,
                    value: inr(view.commissionPaise),
                    label: 'Abra commission',
                    tone: PortalKpiTone.amber,
                  ),
                  PortalKpiCard(
                    icon: Icons.replay,
                    value: inr(view.refundBorePaise),
                    label: 'Refunds you bore',
                    tone: PortalKpiTone.violet,
                  ),
                  PortalKpiCard(
                    key: const Key('dashboard-fare-total'),
                    icon: Icons.credit_card_outlined,
                    value: inr(view.yourFarePaise),
                    label: 'Your fare',
                    tone: PortalKpiTone.green,
                  ),
                ],
              ),
              const SizedBox(height: PortalListLayout.gap),
              if (bookings.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(AbraSpacing.xl),
                  child: Center(
                    child: Text(
                      'No bookings match these filters.',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                )
              else
                DecoratedBox(
                  decoration: PortalTableStyle.frame(context),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const <DataColumn>[
                        DataColumn(label: Text('PNR')),
                        DataColumn(label: Text('Booked on')),
                        DataColumn(label: Text('Trip')),
                        DataColumn(label: Text('Route')),
                        DataColumn(label: Text('Gross'), numeric: true),
                        DataColumn(label: Text('Commission'), numeric: true),
                        DataColumn(label: Text('Refunds'), numeric: true),
                        DataColumn(label: Text('Your fare'), numeric: true),
                      ],
                      rows: <DataRow>[
                        for (final b in bookings.take(_shown))
                          DataRow(
                            cells: <DataCell>[
                              DataCell(Text(b.pnr, style: const TextStyle(fontWeight: FontWeight.w700))),
                              DataCell(Text(dayLabel(b.day))),
                              DataCell(Text(b.tripCode)),
                              DataCell(Text(b.route)),
                              DataCell(Text(inr(b.grossPaise))),
                              DataCell(Text(inr(b.commissionPaise))),
                              DataCell(Text(inr(b.refundBorePaise))),
                              DataCell(Text(inr(b.yourFarePaise))),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              if (bookings.length > _shown)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Showing the first $_shown of ${bookings.length} bookings. The numbers above and the Excel file have all of them.',
                  ),
                ),
            ],
            const SizedBox(height: PortalListLayout.gap),
            const Text(
              'Your settlements are below. They are made after a trip has ended, so they do not follow the booking dates above.',
              style: TextStyle(fontSize: 12, color: AbraColors.textSecondary),
            ),
            const SizedBox(height: PortalListLayout.gap),
          ],
        );
      },
    );
  }
}
