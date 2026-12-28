import 'dart:convert';

import 'package:flutter/material.dart';
import '../../core/widgets/pinned_actions_table.dart';
import '../../shell/portal_refresh_provider.dart';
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
import '../../core/widgets/portal_filter_bar.dart';
import '../../core/widgets/portal_kpi_card.dart';
import '../../core/widgets/portal_table_style.dart';
import '../../core/widgets/portal_status_chip.dart';
import '../dashboard/portal_dashboard_scope.dart';

/// "₹850" for 85000 paise (whole rupees; paise only when there are some); "-₹108" below zero.
String money(int paise) {
  if (paise < 0) return '-${money(-paise)}';
  final whole = paise ~/ 100;
  final rest = paise % 100;
  final digits = whole.toString();
  final grouped = digits.length <= 3
      ? digits
      : '${digits.substring(0, digits.length - 3).replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+$)'), (m) => '${m[1]},')},${digits.substring(digits.length - 3)}';
  return rest == 0 ? '₹$grouped' : '₹$grouped.${rest.toString().padLeft(2, '0')}';
}

/// `29 Oct 2026, 9:30 pm` in India time, or a dash.
String dayTime(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '-';
  return formatIndiaDayTime(iso);
}

String readable(String code) {
  if (code.isEmpty) return '-';
  final text = code.replaceAll(RegExp(r'[_-]+'), ' ').toLowerCase();
  return text[0].toUpperCase() + text.substring(1);
}

/// One booking of this company, as the list shows it.
@immutable
class ClientBooking {
  const ClientBooking({
    required this.id,
    required this.pnr,
    required this.status,
    required this.customerName,
    required this.customerPhone,
    required this.route,
    required this.departureAt,
    required this.seats,
    required this.amountPaise,
    this.displayStatus = '',
    this.statusLabel = '',
    this.activeSeats = '',
    this.cancelledSeats = '',
    this.refundedPaise = 0,
    this.netPaidPaise,
  });

  final String id;
  final String pnr;
  final String status;
  final String customerName;
  final String customerPhone;
  final String route;
  final String? departureAt;
  final String seats;
  final int amountPaise;

  /// What the booking really is now (CONFIRMED = upcoming, COMPLETED, PARTIALLY_CANCELLED...),
  /// worked out by the server from the seats and the trip. Empty from an older server.
  final String displayStatus;

  /// The words for [displayStatus], e.g. "Part cancelled".
  final String statusLabel;
  final String activeSeats;
  final String cancelledSeats;

  /// Refund money of the booking (paid or on its way).
  final int refundedPaise;

  /// What the customer paid less [refundedPaise].
  final int? netPaidPaise;

  String get shownStatus => displayStatus.isEmpty ? status : displayStatus;
  String get shownLabel => statusLabel.isEmpty ? readable(status) : statusLabel;

  /// Seats that stand, with the cancelled ones after: "1 (2 cancelled)".
  String get seatsText {
    final standing = activeSeats.isEmpty && cancelledSeats.isEmpty ? seats : activeSeats;
    if (cancelledSeats.isEmpty) return standing;
    return standing.isEmpty ? '$cancelledSeats cancelled' : '$standing ($cancelledSeats cancelled)';
  }

  static ClientBooking fromJson(JsonMap json) => ClientBooking(
    id: '${json['id']}',
    pnr: '${json['pnr']}',
    status: '${json['status']}',
    customerName: '${json['customerName'] ?? ''}',
    customerPhone: '${json['customerPhone'] ?? ''}',
    route: '${json['route'] ?? ''}',
    departureAt: json['departureAt'] as String?,
    seats: '${json['seats'] ?? ''}',
    amountPaise: (json['amountPaise'] as num?)?.toInt() ?? 0,
    displayStatus: '${json['displayStatus'] ?? ''}',
    statusLabel: '${json['statusLabel'] ?? ''}',
    activeSeats: '${json['activeSeats'] ?? ''}',
    cancelledSeats: '${json['cancelledSeats'] ?? ''}',
    refundedPaise: (json['refundedPaise'] as num?)?.toInt() ?? 0,
    netPaidPaise: (json['netPaidPaise'] as num?)?.toInt(),
  );
}

/// The numbers on top of the page. Each paid booking is in one group, so the groups add up to
/// [total]; the money is what customers paid less what went (or is going) back to them.
@immutable
class ClientBookingSummary {
  const ClientBookingSummary({
    required this.total,
    required this.upcoming,
    required this.completed,
    required this.partCancelled,
    required this.cancelled,
    required this.paidPaise,
    required this.refundedPaise,
    required this.netPaidPaise,
  });

  final int total;
  final int upcoming;
  final int completed;
  final int partCancelled;
  final int cancelled;
  final int paidPaise;
  final int refundedPaise;
  final int netPaidPaise;

  static ClientBookingSummary fromJson(JsonMap json) {
    int n(String key) => (json[key] as num?)?.toInt() ?? 0;
    return ClientBookingSummary(
      total: n('total'),
      upcoming: json.containsKey('upcoming') ? n('upcoming') : n('confirmed'),
      completed: n('completed'),
      partCancelled: n('partCancelled'),
      cancelled: n('cancelled'),
      paidPaise: json.containsKey('paidPaise') ? n('paidPaise') : n('confirmedAmountPaise'),
      refundedPaise: n('refundedPaise'),
      netPaidPaise: json.containsKey('netPaidPaise') ? n('netPaidPaise') : n('confirmedAmountPaise'),
    );
  }
}

@immutable
class BookingsQuery {
  const BookingsQuery({this.search = '', this.status = '', this.page = 1, this.from = '', this.to = '', this.scope});

  static const pageSize = 20;
  final String search;
  final String status;
  final int page;

  /// Booked on or after this day (YYYY-MM-DD), or ''. The server filters by it.
  final String from;

  /// Booked on or before this day (YYYY-MM-DD), or ''.
  final String to;

  /// The dashboard's filters; its days are [from] and [to].
  final PortalDashboardScope? scope;

  /// What the server filters by: the same for the list, the numbers on top and the file.
  Map<String, String> filters() => <String, String>{
    if (search.trim().isNotEmpty) 'search': search.trim(),
    if (status.isNotEmpty) 'status': status,
    if (from.isNotEmpty) 'from': from,
    if (to.isNotEmpty) 'to': to,
    ...?scope?.listFiltersWithout(const <String>{'from', 'to'}),
  };

  BookingsQuery copyWith({String? search, String? status, int? page, String? from, String? to}) => BookingsQuery(
    search: search ?? this.search,
    status: status ?? this.status,
    page: page ?? this.page,
    from: from ?? this.from,
    to: to ?? this.to,
    scope: scope,
  );

  @override
  bool operator ==(Object other) =>
      other is BookingsQuery &&
      other.search == search &&
      other.status == status &&
      other.page == page &&
      other.from == from &&
      other.to == to &&
      other.scope == scope;

  @override
  int get hashCode => Object.hash(search, status, page, from, to, scope);
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _day(String ymd) => ymd.isEmpty ? null : DateTime.tryParse(ymd);

@immutable
class ClientBookingsPage {
  const ClientBookingsPage({required this.items, required this.page, required this.pageSize, required this.total});

  final List<ClientBooking> items;
  final int page;
  final int pageSize;
  final int total;

  int get firstIndex => total == 0 ? 0 : (page - 1) * pageSize + 1;
  int get lastIndex => (page - 1) * pageSize + items.length;
}

final clientBookingsProvider = FutureProvider.autoDispose.family<ClientBookingsPage, BookingsQuery>((ref, query) async {
  final client = ref.watch(appDependenciesProvider).apiClient;
  final response = await client.get(
    'client/bookings',
    query: <String, Object?>{
      ...query.filters(),
      'page': query.page,
      'pageSize': BookingsQuery.pageSize,
    },
  );
  final info = response.page;
  if (info == null) throw const AppException(ServerFailure());
  return ClientBookingsPage(items: response.decodeList(ClientBooking.fromJson), page: info.page, pageSize: info.pageSize, total: info.total);
});

/// The numbers on top: of every booking (no query), or of the dashboard's filters.
final clientBookingSummaryProvider = FutureProvider.autoDispose.family<ClientBookingSummary, BookingsQuery?>((ref, query) async {
  final client = ref.watch(appDependenciesProvider).apiClient;
  return (await client.get('client/bookings/summary', query: query?.filters() ?? const <String, String>{})).decodeObject(ClientBookingSummary.fromJson);
});

final clientBookingDetailProvider = FutureProvider.autoDispose.family<JsonMap, String>((ref, id) async {
  final client = ref.watch(appDependenciesProvider).apiClient;
  return (await client.get('client/bookings/${Uri.encodeComponent(id)}')).decodeObject((json) => json);
});

/// The status filter: the same groups as the cards (the server matches what the list shows).
const _statuses = <String, String>{
  'CONFIRMED': 'Upcoming',
  'COMPLETED': 'Completed',
  'PARTIALLY_CANCELLED': 'Part cancelled',
  'CANCELLED': 'Cancelled',
  'REFUND_PENDING': 'Cancelled, refund pending',
  'REFUNDED': 'Cancelled, refunded',
};

/// The bookings on this company's trips, from the server. Filters and pages are asked of the server.
class ClientBookingsScreen extends ConsumerStatefulWidget {
  const ClientBookingsScreen({this.initialOpenId, this.scope, super.key});

  final String? initialOpenId;

  /// The dashboard's filters, when one of its cards opened the page.
  final PortalDashboardScope? scope;

  @override
  ConsumerState<ClientBookingsScreen> createState() => _ClientBookingsScreenState();
}

class _ClientBookingsScreenState extends ConsumerState<ClientBookingsScreen> {
  final _search = TextEditingController();
  late BookingsQuery _query = BookingsQuery(
    from: widget.scope?.from ?? '',
    to: widget.scope?.to ?? '',
    scope: widget.scope,
  );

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
      await client.get('client/bookings/${Uri.encodeComponent(id)}');
      if (!mounted) return;
      _open(id);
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

  void _set(BookingsQuery query) => setState(() => _query = query);

  Future<void> _open(String id) => showDialog<void>(
    context: context,
    builder: (_) => _BookingDialog(id: id),
  );

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(
      clientBookingSummaryProvider(
        _query.scope == null ? null : BookingsQuery(from: _query.from, to: _query.to, scope: _query.scope),
      ),
    );
    final page = ref.watch(clientBookingsProvider(_query));
    return PortalPageRefreshHook(
      onRefresh: () => ref.invalidate(clientBookingsProvider(_query)),
      child: SingleChildScrollView(
        padding: PortalListLayout.padding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _filterBar(context),
          const SizedBox(height: PortalListLayout.gap),
          summary.when(
            loading: () => const SizedBox(height: 90, child: Center(child: CircularProgressIndicator())),
            error: (_, _) => const SizedBox.shrink(),
            data: (s) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                PortalKpiRow(
                  cards: <Widget>[
                    PortalKpiCard(key: const Key('kpi-total'), icon: Icons.confirmation_number_outlined, value: '${s.total}', label: 'Bookings', tone: PortalKpiTone.at(0)),
                    PortalKpiCard(key: const Key('kpi-upcoming'), icon: Icons.schedule, value: '${s.upcoming}', label: 'Upcoming', tone: PortalKpiTone.at(1)),
                    PortalKpiCard(key: const Key('kpi-completed'), icon: Icons.check_circle_outline, value: '${s.completed}', label: 'Completed', tone: PortalKpiTone.at(2)),
                    PortalKpiCard(key: const Key('kpi-part'), icon: Icons.remove_circle_outline, value: '${s.partCancelled}', label: 'Part cancelled', tone: PortalKpiTone.at(3)),
                    PortalKpiCard(key: const Key('kpi-cancelled'), icon: Icons.cancel_outlined, value: '${s.cancelled}', label: 'Cancelled', tone: PortalKpiTone.at(4)),
                    PortalKpiCard(key: const Key('kpi-net'), icon: Icons.payments_outlined, value: money(s.netPaidPaise), label: 'Paid, after refunds', tone: PortalKpiTone.at(5)),
                  ],
                ),
                const SizedBox(height: AbraSpacing.xs),
                Text(
                  'Customers paid ${money(s.paidPaise)}; ${money(s.refundedPaise)} was refunded or is being refunded. '
                  'This is what customers paid, not your fare: your fare is on the Dashboard and in Earnings.',
                  key: const Key('kpi-money-note'),
                  style: const TextStyle(fontSize: 12, color: AbraColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: PortalListLayout.gap),
          AsyncValueView<ClientBookingsPage>(
            value: page,
            onRetry: () => ref.invalidate(clientBookingsProvider(_query)),
            data: (context, data) => data.items.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(AbraSpacing.xxl),
                    child: Center(child: Text(_query.filters().isEmpty ? 'No bookings yet.' : 'No bookings match these filters.', style: const TextStyle(fontWeight: FontWeight.w700))),
                  )
                : DecoratedBox(
                    decoration: PortalTableStyle.frame(context),
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      PinnedActionsTable(
                        table: DataTable(
                          showCheckboxColumn: false,
                          columns: const <DataColumn>[
                            DataColumn(label: Text('PNR')),
                            DataColumn(label: Text('Passenger')),
                            DataColumn(label: Text('Route')),
                            DataColumn(label: Text('Departure')),
                            DataColumn(label: Text('Seats')),
                            DataColumn(label: Text('Paid')),
                            DataColumn(label: Text('Status')),
                            DataColumn(label: Text('')),
                          ],
                          rows: <DataRow>[
                            for (final b in data.items)
                              DataRow(
                                onSelectChanged: (_) => _open(b.id),
                                cells: <DataCell>[
                                  DataCell(Text(b.pnr, style: const TextStyle(fontWeight: FontWeight.w700))),
                                  DataCell(Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: <Widget>[Text(b.customerName), Text(b.customerPhone, style: const TextStyle(fontSize: 12))],
                                  )),
                                  DataCell(Text(b.route)),
                                  DataCell(Text(dayTime(b.departureAt))),
                                  DataCell(Text(b.seatsText)),
                                  DataCell(
                                    b.refundedPaise > 0
                                        ? Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: <Widget>[
                                              Text(money(b.amountPaise)),
                                              Text('-${money(b.refundedPaise)} refunded', style: const TextStyle(fontSize: 12, color: AbraColors.danger)),
                                            ],
                                          )
                                        : Text(money(b.amountPaise)),
                                  ),
                                  DataCell(PortalStatusChip(status: b.shownStatus, label: b.shownLabel)),
                                  DataCell(TextButton(onPressed: () => _open(b.id), child: const Text('View'))),
                                ],
                              ),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          Text('${data.firstIndex}-${data.lastIndex} of ${data.total}'),
                          IconButton(
                            onPressed: data.page > 1 ? () => _set(_query.copyWith(page: _query.page - 1)) : null,
                            icon: const Icon(Icons.chevron_left),
                            tooltip: 'Previous',
                          ),
                          IconButton(
                            onPressed: data.page * data.pageSize < data.total ? () => _set(_query.copyWith(page: _query.page + 1)) : null,
                            icon: const Icon(Icons.chevron_right),
                            tooltip: 'Next',
                          ),
                        ],
                      ),
                    ],
                  ),
                  ),
          ),
        ],
      ),
    ));
  }
}

extension on _ClientBookingsScreenState {
  /// Search (PNR, name, phone), booking dates, status (all asked of the
  /// server, so they cover every booking), ✕ Clear, then Export CSV with the
  /// same filters.
  Widget _filterBar(BuildContext context) {
    return PortalFilterBar(
      search: TextField(
        controller: _search,
        onSubmitted: (text) => _set(_query.copyWith(search: text, page: 1)),
        decoration: portalSearchDecoration(hint: 'Search PNR, name, phone'),
      ),
      filters: <PortalFilter>[
        ...portalDateRangeFilters(
          context: context,
          from: _day(_query.from),
          to: _day(_query.to),
          fromLabel: 'Booked from',
          toLabel: 'Booked to',
          onChanged: (range) => _set(_query.copyWith(from: _ymd(range.start), to: _ymd(range.end), page: 1)),
        ),
        PortalFilter(
          width: 200,
          child: DropdownButtonFormField<String>(
            // Keyed by the value so ✕ Clear shows "All statuses" again.
            key: ValueKey<String>('bookings-status-${_query.status}'),
            initialValue: _query.status,
            isExpanded: true,
            decoration: portalFilterDecoration(label: 'Status'),
            items: <DropdownMenuItem<String>>[
              const DropdownMenuItem<String>(value: '', child: Text('All statuses')),
              for (final s in _statuses.entries) DropdownMenuItem<String>(value: s.key, child: Text(s.value)),
            ],
            onChanged: (value) => _set(_query.copyWith(status: value ?? '', page: 1)),
          ),
        ),
      ],
      trailing: FilledButton.tonal(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
        onPressed: () => _set(_query.copyWith(search: _search.text, page: 1)),
        child: const Text('Search'),
      ),
      onClear: () {
        _search.clear();
        _set(const BookingsQuery());
      },
      actions: <Widget>[
        OutlinedButton.icon(
          key: const Key('bookings-export'),
          icon: const Icon(Icons.download, size: 16),
          label: const Text('Export Excel'),
          onPressed: () async {
            final messenger = AbraToast.of(context);
            try {
              final query = _query.filters();
              final bytes = await ref.read(appDependenciesProvider).apiClient.getBytes('client/bookings/export?${Uri(queryParameters: query).query}');
              final excelBytes = AbraExcel.fromCsv(utf8.decode(bytes), sheetName: 'Bookings');
              downloadBytesFile(AbraExcel.fileName('bookings'), excelBytes, AbraExcel.mimeType);
            } on Object {
              messenger.error(
                'The file could not be made.',
                message: 'Try again.',
              );
            }
          },
        ),
      ],
      chips: <PortalFilterChipData>[
        ...?_query.scope?.chips(showDays: false),
        if (_query.search.trim().isNotEmpty) PortalFilterChipData('Search', _query.search.trim()),
        if (_query.from.isNotEmpty) PortalFilterChipData('Booked from', PortalDateField.show(_day(_query.from)!)),
        if (_query.to.isNotEmpty) PortalFilterChipData('Booked to', PortalDateField.show(_day(_query.to)!)),
        if (_query.status.isNotEmpty) PortalFilterChipData('Status', _statuses[_query.status] ?? _query.status),
      ],
    );
  }
}

class _BookingDialog extends ConsumerWidget {
  const _BookingDialog({required this.id});

  final String id;

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[SizedBox(width: 130, child: Text(label, style: const TextStyle(color: AbraColors.textSecondary))), Expanded(child: Text(value))],
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(clientBookingDetailProvider(id));
    final canCancel = ref.watch(accessProvider).can(PermissionKeys.operatorBookingsCancel);
    final booking = detail.asData?.value;
    final cancellable = booking != null && _cancellableStatuses.contains('${booking['status']}');
    return AlertDialog(
      title: const Text('Booking'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: AsyncValueView<JsonMap>(
            value: detail,
            onRetry: () => ref.invalidate(clientBookingDetailProvider(id)),
            data: (context, d) {
              final passengers = <JsonMap>[
                if (d['passengers'] is List)
                  for (final p in d['passengers'] as List<Object?>)
                    if (p is Map) asJsonMap(p),
              ];
              int paise(String key) => (d[key] as num?)?.toInt() ?? 0;
              final refunds = <JsonMap>[
                if (d['refunds'] is List)
                  for (final r in d['refunds'] as List<Object?>)
                    if (r is Map && r['rejected'] != true) asJsonMap(r),
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _line('PNR', '${d['pnr']}'),
                  _line('Status', '${d['statusLabel'] ?? ''}'.isEmpty ? readable('${d['status']}') : '${d['statusLabel']}'),
                  _line('Route', '${d['route'] ?? ''}'),
                  _line('Departure', dayTime(d['departureAt'] as String?)),
                  _line('Boarding', '${d['boardingPoint'] ?? '-'}'),
                  _line('Dropping', '${d['droppingPoint'] ?? '-'}'),
                  _line('Contact', '${d['customerPhone'] ?? ''}  ${d['customerEmail'] ?? ''}'),
                  const Divider(height: 24),
                  const Text('Passengers', style: TextStyle(fontWeight: FontWeight.w700)),
                  for (final p in passengers)
                    _line('Seat ${p['seatId']}', '${p['name']}, ${p['age']}, ${readable('${p['gender']}')}  ${readable('${p['status']}')}'),
                  const Divider(height: 24),
                  _line('Seat fare', money(paise('baseFarePaise'))),
                  if (paise('commissionPaise') > 0) _line('  Abra commission', money(paise('commissionPaise'))),
                  if (paise('gstPaise') > 0) _line('GST', money(paise('gstPaise'))),
                  if (paise('convenienceFeePaise') > 0) _line('Convenience fee', money(paise('convenienceFeePaise'))),
                  if (paise('discountPaise') > 0) _line('Coupon discount', '-${money(paise('discountPaise'))}'),
                  _line('Customer paid', money(paise('amountPaise'))),
                  for (final r in refunds)
                    _line(
                      'Refund ${r['refundNo'] ?? ''}',
                      '-${money((r['amountPaise'] as num?)?.toInt() ?? 0)} for seat ${(r['seatIds'] as List<Object?>?)?.join(', ') ?? ''}, ${readable('${r['status']}')}',
                    ),
                  if (refunds.isNotEmpty) _line('Customer paid, after refunds', money(paise('netPaidPaise'))),
                ],
              );
            },
          ),
        ),
      ),
      actions: <Widget>[
        if ('${detail.asData?.value['customerPhone'] ?? ''}'.trim().isNotEmpty)
          TextButton.icon(
            key: const Key('call-passenger'),
            icon: const Icon(Icons.call, size: 16),
            label: const Text('Call passenger'),
            onPressed: () => openLink('tel:${'${detail.asData!.value['customerPhone']}'.replaceAll(RegExp(r'[^0-9+]'), '')}'),
          ),
        if (canCancel && cancellable)
          TextButton.icon(
            key: const Key('cancel-booking'),
            style: TextButton.styleFrom(foregroundColor: AbraColors.danger),
            icon: const Icon(Icons.cancel_outlined, size: 16),
            label: const Text('Cancel booking'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => CancelBookingDialog(bookingId: id, booking: booking),
            ),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ],
    );
  }
}

/// Bookings whose seats the operator can still cancel.
const _cancellableStatuses = <String>{'CONFIRMED', 'PARTIALLY_CANCELLED'};

/// What the customer gets back for the seats, as the server works it out (always everything paid).
final operatorCancelQuoteProvider = FutureProvider.autoDispose.family<JsonMap, ({String bookingId, String seats})>((ref, key) async {
  final client = ref.watch(appDependenciesProvider).apiClient;
  return (await client.get(
    'client/bookings/${Uri.encodeComponent(key.bookingId)}/cancel-quote',
    query: <String, Object?>{if (key.seats.isNotEmpty) 'seats': key.seats},
  )).decodeObject((json) => json);
});

/// The operator cancels all or some seats of one customer booking, with a reason. The customer
/// gets back everything paid for those seats (fare, GST and fee) and the company pays it: the
/// refund is taken off its next settlement.
class CancelBookingDialog extends ConsumerStatefulWidget {
  const CancelBookingDialog({super.key, required this.bookingId, required this.booking});

  final String bookingId;
  final JsonMap booking;

  @override
  ConsumerState<CancelBookingDialog> createState() => _CancelBookingDialogState();
}

class _CancelBookingDialogState extends ConsumerState<CancelBookingDialog> {
  final _reason = TextEditingController();
  late final List<JsonMap> _active;
  late final Set<String> _chosen;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _active = <JsonMap>[
      if (widget.booking['passengers'] is List)
        for (final p in widget.booking['passengers'] as List<Object?>)
          if (p is Map && '${p['status']}' != 'CANCELLED') asJsonMap(p),
    ];
    _chosen = <String>{for (final p in _active) '${p['seatId']}'};
    _reason.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  List<String> get _seats => <String>[
    for (final p in _active)
      if (_chosen.contains('${p['seatId']}')) '${p['seatId']}',
  ];

  bool get _ready => !_saving && _seats.isNotEmpty && _reason.text.trim().length >= 3;

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = AbraToast.of(context);
    try {
      final result = (await ref.read(appDependenciesProvider).apiClient.post(
        'client/bookings/${Uri.encodeComponent(widget.bookingId)}/cancel',
        body: <String, Object?>{'seatIds': _seats, 'reason': _reason.text.trim()},
      )).decodeObject((json) => json);
      final refund = result['refund'];
      final amount = refund is Map ? (refund['amountPaise'] as num?)?.toInt() ?? 0 : 0;
      ref
        ..invalidate(clientBookingDetailProvider(widget.bookingId))
        ..invalidate(clientBookingsProvider)
        ..invalidate(clientBookingSummaryProvider);
      navigator.pop();
      messenger.success(
        'Booking cancelled.',
        message: 'Refund of ${money(amount)} started; the customer is told.',
      );
    } on AppException catch (e) {
      setState(() {
        _saving = false;
        _error = e.failure is ApiFailure ? (e.failure as ApiFailure).message : 'The booking could not be cancelled. Try again.';
      });
    } on Object {
      setState(() {
        _saving = false;
        _error = 'The booking could not be cancelled. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = _seats.isEmpty
        ? null
        : ref.watch(operatorCancelQuoteProvider((bookingId: widget.bookingId, seats: _seats.join(','))));
    final refundPaise = (quote?.asData?.value['refundPaise'] as num?)?.toInt();
    return AlertDialog(
      title: Text('Cancel booking ${widget.booking['pnr'] ?? ''}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('Seats to cancel', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final p in _active)
                CheckboxListTile(
                  key: Key('cancel-seat-${p['seatId']}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _chosen.contains('${p['seatId']}'),
                  title: Text('Seat ${p['seatId']}: ${p['name'] ?? ''}'),
                  onChanged: _saving
                      ? null
                      : (on) => setState(() => on == true ? _chosen.add('${p['seatId']}') : _chosen.remove('${p['seatId']}')),
                ),
              const SizedBox(height: AbraSpacing.sm),
              TextField(
                key: const Key('cancel-reason'),
                controller: _reason,
                enabled: !_saving,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Reason (required, the customer sees it)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AbraSpacing.sm),
              Container(
                key: const Key('cancel-refund-note'),
                padding: const EdgeInsets.all(AbraSpacing.md),
                decoration: BoxDecoration(color: AbraColors.danger.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(8)),
                child: Text(
                  refundPaise == null
                      ? 'The customer gets back everything paid for these seats (fare, GST and fee). Your company pays it: it is taken off your next settlement.'
                      : 'The customer gets back ${money(refundPaise)} (fare, GST and fee: everything paid for these seats). Your company pays it: it is taken off your next settlement.',
                ),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: AbraSpacing.sm),
                Text(_error!, key: const Key('cancel-error'), style: const TextStyle(color: AbraColors.danger)),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Keep booking')),
        FilledButton(
          key: const Key('confirm-cancel'),
          style: FilledButton.styleFrom(backgroundColor: AbraColors.danger),
          onPressed: _ready ? _submit : null,
          child: Text(_saving ? 'Cancelling...' : 'Cancel and refund in full'),
        ),
      ],
    );
  }
}
