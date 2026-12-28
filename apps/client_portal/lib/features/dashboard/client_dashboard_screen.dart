import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';

import '../../app/providers.dart';
import '../../routing/portal_routes.dart';
import '../../shell/portal_refresh_provider.dart' show portalRefreshSignalProvider;
import '../onboarding/onboarding_repository.dart';
import 'dashboard_cards.dart';
import 'dashboard_charts.dart';
import 'dashboard_colors.dart';
import 'dashboard_data.dart';
import 'dashboard_filter_bar.dart';
import 'operator_dashboard_api.dart';

/// The partner dashboard: filters, the 8 cards (each opens the rows behind it) and 6 charts, all
/// added up from the same rows (GET /client/dashboard/rows, see dashboard_data.dart).
class ClientDashboardScreen extends ConsumerStatefulWidget {
  const ClientDashboardScreen({super.key});

  @override
  ConsumerState<ClientDashboardScreen> createState() => _ClientDashboardScreenState();
}

class _ClientDashboardScreenState extends ConsumerState<ClientDashboardScreen> {
  DashboardFilters _filters = DashboardFilters.defaults;

  @override
  Widget build(BuildContext context) {
    // the top bar's refresh button also reloads the dashboard rows
    ref.listen(portalRefreshSignalProvider, (_, _) => ref.invalidate(dashboardRowsProvider));
    final access = ref.watch(accessProvider);
    final user = access.user;
    final dashboardAsync = ref.watch(dashboardProvider);
    final op = ref.watch(operatorDashboardProvider).asData?.value;

    return dashboardAsync.when(
      loading: () => const Center(
        child: Padding(
          padding: EdgeInsets.all(48.0),
          child: CircularProgressIndicator(color: AbraColors.blue),
        ),
      ),
      error: (err, _) => _ErrorBox(
        title: 'Could not load dashboard information',
        detail: '$err',
        onRetry: () => ref.invalidate(dashboardProvider),
      ),
      data: (data) {
        final company = data.company;
        // The one name rule, as the server sends it (display name, else company name); no made-up name
        final companyName =
            company?['companyName']?.toString() ?? company?['name']?.toString() ?? '';
        final owner = user?.name ?? 'Partner';
        final firstName = owner.split(' ').first;
        final isVerified = access.kycApproved || company?['status'] == 'APPROVED';

        // Attention alerts
        final alerts = <Map<String, dynamic>>[];
        if (!isVerified) {
          alerts.add({
            'msg': 'KYC verification is required before your trips can be published for booking.',
            'route': PortalRoutes.kycVerification,
          });
        }
        final insuranceDocBusIds = ((op?['insuranceDocBusIds'] as List?) ?? const <Object?>[])
            .map((e) => '$e')
            .toSet();
        final expiredInsuranceDocBusIds =
            ((op?['expiredInsuranceDocBusIds'] as List?) ?? const <Object?>[])
                .map((e) => '$e')
                .toSet();
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        for (final b in data.buses) {
          if (b['status'] == 'PENDING_APPROVAL') {
            alerts.add({
              'msg': 'Bus ${b['name'] ?? b['registrationNumber']} waiting for Abra approval',
              'route': PortalRoutes.buses,
            });
          }
          final busId = '${b['id'] ?? b['_id'] ?? ''}';
          final ins = DateTime.tryParse(
            b['insuranceExpiry']?.toString() ??
                b['insExp']?.toString() ??
                b['insuranceExpiryDate']?.toString() ??
                '',
          );
          if (ins != null) {
            final insLocal = ins.toLocal();
            final insDay = DateTime(insLocal.year, insLocal.month, insLocal.day);
            final daysLeft = insDay.difference(today).inDays;
            final reg = b['registrationNumber'] ?? b['reg'];
            if (daysLeft < 0) {
              // Never hide an expired insurance unless the exact same bus already
              // has an expired INSURANCE document counted in expiredPapers (#1).
              if (!expiredInsuranceDocBusIds.contains(busId)) {
                alerts.add({
                  'msg': 'Bus $reg insurance expired on ${_shortDate(insLocal)}',
                  'route': PortalRoutes.buses,
                });
              }
            } else if (!insuranceDocBusIds.contains(busId)) {
              if (daysLeft == 0) {
                alerts.add({
                  'msg': 'Bus $reg insurance expires today',
                  'route': PortalRoutes.buses,
                });
              } else if (daysLeft < 30) {
                alerts.add({
                  'msg': 'Bus $reg insurance expires in $daysLeft ${daysLeft == 1 ? 'day' : 'days'}',
                  'route': PortalRoutes.buses,
                });
              }
            }
          }
        }
        final canReadRatings = access.can(PermissionKeys.ratingsRead);
        for (final item in listOf(op, 'attention')) {
          final count = item['count'];
          if (count is num && count > 0) {
            final key = '${item['key'] ?? ''}';
            if (key == 'lowRatings' && !canReadRatings) continue;
            alerts.add({
              'msg': '${item['title']}: $count',
              'route': '${item['goTo']}',
              'info': item['info'] == true || key == 'refunds',
            });
          }
        }
        if (data.buses.isEmpty) {
          alerts.add({
            'msg': 'No buses yet. Add your first bus to start selling seats.',
            'route': PortalRoutes.buses,
          });
        }

        final rowsAsync = ref.watch(dashboardRowsProvider(_filters.periodKey));
        final rows = rowsAsync.asData?.value;
        final view = rows == null ? null : DashboardView(rows, _filters);

        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > 760;
            final pad = isWide ? AbraSpacing.xxl : AbraSpacing.lg;
            final contentWidth = constraints.maxWidth - pad * 2;
            return ListView(
              padding: EdgeInsets.all(pad),
              children: [
                _header(context, firstName, companyName, isVerified),
                const SizedBox(height: AbraSpacing.xl),
                DashboardFilterBar(
                  filters: _filters,
                  view: view,
                  narrow: contentWidth < 600,
                  onChanged: (f) => setState(() => _filters = f),
                ),
                const SizedBox(height: 18),
                if (rowsAsync.hasError && view == null)
                  _ErrorBox(
                    title: 'Could not load the dashboard numbers',
                    detail: '${rowsAsync.error}',
                    onRetry: () => ref.invalidate(dashboardRowsProvider(_filters.periodKey)),
                  )
                else if (view == null)
                  const Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator(color: AbraColors.blue)),
                  )
                else ...[
                  if (view.rows.tooMany) ...[
                    const _Notice(
                      'There are too many bookings in this period to add up here, so bookings and fare show "–". '
                      'Pick a shorter period.',
                    ),
                    const SizedBox(height: 12),
                  ],
                  _cardsGrid(context, view, contentWidth),
                ],
                if (alerts.isNotEmpty) ...[
                  const SizedBox(height: AbraSpacing.xl),
                  _attention(context, alerts),
                ],
                if (view != null) ...[
                  const SizedBox(height: 26),
                  const Text(
                    'Charts',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: DashboardColors.title),
                  ),
                  const SizedBox(height: 12),
                  _chartsGrid(view, contentWidth),
                ],
                const SizedBox(height: AbraSpacing.xxl),
              ],
            );
          },
        );
      },
    );
  }

  /// 4 a row from 600 px of content (icon beside the number from 900 px, above it below that),
  /// 2 a row under 600 px.
  Widget _cardsGrid(BuildContext context, DashboardView view, double width) {
    final perRow = width >= 600 ? 4 : 2;
    final iconAbove = width < 900;
    final gap = width < 900 ? 12.0 : 16.0;
    final cards = dashboardCards;
    return Column(
      children: [
        for (var i = 0; i < cards.length; i += perRow) ...[
          if (i > 0) SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = i; j < i + perRow && j < cards.length; j++) ...[
                  if (j > i) SizedBox(width: gap),
                  Expanded(
                    child: DashboardKpiCard(
                      spec: cards[j],
                      view: view,
                      iconAbove: iconAbove,
                      onTap: () => showDashboardCardSheet(context, cards[j], view),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// 3 a row on desktop, 2 on tablet, 1 on phone.
  Widget _chartsGrid(DashboardView v, double width) {
    final perRow = width > 1000 ? 3 : (width >= 600 ? 2 : 1);
    final noBookings = v.rows.tooMany
        ? 'Too many bookings in this period to add up here.'
        : 'No bookings in this period.';
    final charts = <Widget>[
      ChartBox(
        key: const ValueKey('chart-bookings-per-day'),
        title: 'Bookings per day',
        subtitle: '${v.bookingCount} booking${v.bookingCount == 1 ? '' : 's'} · ${v.seatCount} seats, ${periodName(v.filters, v.rows)}',
        child: DayLineChart(points: v.bookingsPerDay, format: countText, emptyText: noBookings),
      ),
      ChartBox(
        key: const ValueKey('chart-fare-per-day'),
        title: 'Your fare per day',
        subtitle: '${inr(v.yourFarePaise)} in total',
        child: VBarChart(
          points: v.farePerDay,
          format: moneyText,
          emptyText: v.rows.tooMany ? noBookings : 'No fare earned in this period.',
        ),
      ),
      ChartBox(
        key: const ValueKey('chart-gross-split'),
        title: 'Where the gross sales went',
        subtitle: '${inr(v.grossPaise)} gross'
            '${v.refundedByAbraPaise > 0 ? ' · ${inr(v.refundedByAbraPaise)} refunded by Abra, not charged to you' : ''}',
        child: DonutChart(
          slices: v.grossSplit,
          format: moneyText,
          emptyText: v.rows.tooMany ? noBookings : 'No sales in this period.',
        ),
      ),
      ChartBox(
        key: const ValueKey('chart-seat-types'),
        title: 'Bookings by seat type',
        subtitle: '${v.bookingCount} booking${v.bookingCount == 1 ? '' : 's'}',
        child: DonutChart(slices: v.bookingsBySeatType, format: countText, emptyText: noBookings, solid: true),
      ),
      ChartBox(
        key: const ValueKey('chart-occupancy'),
        title: 'Occupancy per trip',
        subtitle: v.trips.isEmpty
            ? 'No trips ran in this period'
            : '${v.seatsSold} of ${v.seatsTotal} seats sold (${pctText(v.occupancy)})',
        child: HBarList(
          points: v.occupancyPerTrip,
          format: percentText,
          max: 100,
          emptyText: 'No trips ran in this period.',
        ),
      ),
      ChartBox(
        key: const ValueKey('chart-captains'),
        title: 'Trips, captain assigned or not',
        subtitle: '${v.trips.length} trip${v.trips.length == 1 ? '' : 's'}',
        child: DonutChart(slices: v.captainAssigned, format: countText, emptyText: 'No trips ran in this period.'),
      ),
    ];
    return Column(
      children: [
        for (var i = 0; i < charts.length; i += perRow) ...[
          if (i > 0) const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var j = i; j < i + perRow && j < charts.length; j++) ...[
                if (j > i) const SizedBox(width: 16),
                Expanded(child: charts[j]),
              ],
              // keep the last row's boxes the same width as the others
              for (var k = charts.length; k < i + perRow; k++) ...[
                const SizedBox(width: 16),
                const Expanded(child: SizedBox.shrink()),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _header(BuildContext context, String firstName, String companyName, bool isVerified) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hello, $firstName',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: AbraColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              // Wraps on a narrow (half screen) window instead of overflowing
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    companyName,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AbraColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (isVerified) ...[
                    const SizedBox(width: 6),
                    const Text('·', style: TextStyle(color: AbraColors.textSecondary)),
                    const SizedBox(width: 6),
                    const Text(
                      'verified partner',
                      style: TextStyle(color: AbraColors.teal, fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.add, size: 18),
          label: const Text('New trip', style: TextStyle(fontWeight: FontWeight.w700)),
          style: FilledButton.styleFrom(
            backgroundColor: AbraColors.blue,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AbraRadius.md)),
          ),
          onPressed: () => context.go(PortalRoutes.trips),
        ),
      ],
    );
  }

  Widget _attention(BuildContext context, List<Map<String, dynamic>> alerts) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Needs your attention',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: AbraColors.textPrimary,
          ),
        ),
        const SizedBox(height: AbraSpacing.sm),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AbraRadius.lg),
            border: Border.all(color: AbraColors.border),
            boxShadow: AbraShadows.soft,
          ),
          child: Column(
            children: [
              for (final alert in alerts)
                InkWell(
                  borderRadius: BorderRadius.circular(AbraRadius.lg),
                  onTap: () => context.go(alert['route'] as String),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AbraSpacing.lg, vertical: AbraSpacing.md),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: alert['info'] == true
                                ? AbraColors.blue.withValues(alpha: 0.12)
                                : AbraColors.orangeContainer,
                            borderRadius: BorderRadius.circular(AbraRadius.md),
                          ),
                          child: Icon(
                            alert['info'] == true
                                ? Icons.info_outline
                                : Icons.bar_chart_outlined,
                            size: 18,
                            color: alert['info'] == true
                                ? AbraColors.blue
                                : AbraColors.orangeDark,
                          ),
                        ),
                        const SizedBox(width: AbraSpacing.md),
                        Expanded(
                          child: Text(
                            alert['msg'] as String,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AbraColors.textPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const Icon(Icons.chevron_right, color: AbraColors.textSecondary, size: 20),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.title, required this.detail, required this.onRetry});
  final String title, detail;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 48, color: AbraColors.danger),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 8),
          Text(detail, style: const TextStyle(color: AbraColors.textSecondary, fontSize: 13)),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

String _shortDate(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF7ED),
      border: Border.all(color: const Color(0xFFFED7AA)),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(text, style: const TextStyle(fontSize: 13, color: DashboardColors.warning)),
  );
}
