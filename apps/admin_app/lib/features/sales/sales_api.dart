
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_core/shared_core.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_network/shared_network.dart';

import '../../app/providers.dart';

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

/// `PAYMENT_PENDING` as "Payment pending".
String readable(String code) {
  if (code.isEmpty) return '-';
  final text = code.replaceAll(RegExp(r'[_-]+'), ' ').toLowerCase();
  return text[0].toUpperCase() + text.substring(1);
}

@immutable
class BookingRow {
  const BookingRow({
    required this.id,
    required this.pnr,
    required this.status,
    required this.customerName,
    required this.customerPhone,
    required this.route,
    required this.operatorName,
    required this.departureAt,
    required this.seats,
    required this.amountPaise,
    required this.paymentStatus,
    this.displayStatus = '',
    this.statusLabel = '',
    this.activeSeats = '',
    this.cancelledSeats = '',
    this.refundedPaise = 0,
    this.netPaidPaise,
  });

  /// What the booking really is now (CONFIRMED = upcoming, COMPLETED, PARTIALLY_CANCELLED...),
  /// worked out by the server from the seats and the trip. Empty from an older server.
  final String displayStatus;
  final String statusLabel;
  final String activeSeats;
  final String cancelledSeats;
  final int refundedPaise;
  final int? netPaidPaise;

  String get shownStatus => displayStatus.isEmpty ? status : displayStatus;

  /// "1 (2 cancelled)".
  String get seatsText {
    final standing = activeSeats.isEmpty && cancelledSeats.isEmpty ? seats : activeSeats;
    if (cancelledSeats.isEmpty) return standing;
    return standing.isEmpty ? '$cancelledSeats cancelled' : '$standing ($cancelledSeats cancelled)';
  }

  final String id;
  final String pnr;
  final String status;
  final String customerName;
  final String customerPhone;
  final String route;
  final String operatorName;
  final String? departureAt;
  final String seats;
  final int amountPaise;
  final String paymentStatus;

  static BookingRow fromJson(JsonMap json) => BookingRow(
    id: '${json['id']}',
    pnr: '${json['pnr']}',
    status: '${json['status']}',
    customerName: '${json['customerName'] ?? ''}',
    customerPhone: '${json['customerPhone'] ?? ''}',
    route: '${json['route'] ?? ''}',
    operatorName: '${json['operatorName'] ?? ''}',
    departureAt: json['departureAt'] as String?,
    seats: '${json['seats'] ?? ''}',
    amountPaise: (json['amountPaise'] as num?)?.toInt() ?? 0,
    paymentStatus: '${json['paymentStatus'] ?? 'NONE'}',
    displayStatus: '${json['displayStatus'] ?? ''}',
    statusLabel: '${json['statusLabel'] ?? ''}',
    activeSeats: '${json['activeSeats'] ?? ''}',
    cancelledSeats: '${json['cancelledSeats'] ?? ''}',
    refundedPaise: (json['refundedPaise'] as num?)?.toInt() ?? 0,
    netPaidPaise: (json['netPaidPaise'] as num?)?.toInt(),
  );
}

@immutable
class BookingDetail {
  const BookingDetail({
    required this.row,
    required this.baseFarePaise,
    required this.gstPaise,
    required this.feePaise,
    required this.discountPaise,
    required this.couponCode,
    required this.boardingPoint,
    required this.droppingPoint,
    required this.email,
    required this.passengers,
    required this.payments,
    this.commissionPaise = 0,
    this.refunds = const <JsonMap>[],
  });

  /// Abra's commission, already inside [baseFarePaise] (the seat prices).
  final int commissionPaise;
  final List<JsonMap> refunds;
  final BookingRow row;
  final int baseFarePaise;
  final int gstPaise;
  final int feePaise;
  final int discountPaise;
  final String? couponCode;
  final String boardingPoint;
  final String droppingPoint;
  final String email;
  final List<JsonMap> passengers;
  final List<JsonMap> payments;

  static BookingDetail fromJson(JsonMap json) => BookingDetail(
    row: BookingRow.fromJson(json),
    baseFarePaise: (json['baseFarePaise'] as num?)?.toInt() ?? 0,
    gstPaise: (json['gstPaise'] as num?)?.toInt() ?? 0,
    feePaise: (json['convenienceFeePaise'] as num?)?.toInt() ?? 0,
    discountPaise: (json['discountPaise'] as num?)?.toInt() ?? 0,
    couponCode: json['couponCode'] as String?,
    boardingPoint: '${json['boardingPoint'] ?? ''}',
    droppingPoint: '${json['droppingPoint'] ?? ''}',
    email: '${json['customerEmail'] ?? ''}',
    passengers: _maps(json['passengers']),
    payments: _maps(json['payments']),
    commissionPaise: (json['commissionPaise'] as num?)?.toInt() ?? 0,
    refunds: _maps(json['refunds']),
  );
}

@immutable
class PaymentRow {
  const PaymentRow({
    required this.id,
    required this.pnr,
    required this.customerName,
    required this.customerPhone,
    required this.gateway,
    required this.gatewayPaymentId,
    required this.amountPaise,
    required this.refundedPaise,
    required this.status,
    required this.failureReason,
    required this.refundDue,
    required this.createdAt,
  });

  final String id;
  final String pnr;
  final String customerName;
  final String customerPhone;
  final String gateway;
  final String gatewayPaymentId;
  final int amountPaise;
  final int refundedPaise;
  final String status;
  final String failureReason;
  final bool refundDue;
  final String? createdAt;

  static PaymentRow fromJson(JsonMap json) => PaymentRow(
    id: '${json['id']}',
    pnr: '${json['pnr'] ?? ''}',
    customerName: '${json['customerName'] ?? ''}',
    customerPhone: '${json['customerPhone'] ?? ''}',
    gateway: '${json['gateway'] ?? ''}',
    gatewayPaymentId: '${json['gatewayPaymentId'] ?? ''}',
    amountPaise: (json['amountPaise'] as num?)?.toInt() ?? 0,
    refundedPaise: (json['refundedPaise'] as num?)?.toInt() ?? 0,
    status: '${json['status']}',
    failureReason: '${json['failureReason'] ?? ''}',
    refundDue: json['refundDue'] == true,
    createdAt: json['createdAt'] as String?,
  );
}

List<JsonMap> _maps(Object? raw) => <JsonMap>[
  if (raw is List)
    for (final item in raw)
      if (item is Map) asJsonMap(item),
];

/// One page of a list.
@immutable
class SalesPage<T> {
  const SalesPage({required this.items, required this.page, required this.pageSize, required this.total});

  final List<T> items;
  final int page;
  final int pageSize;
  final int total;

  int get firstIndex => total == 0 ? 0 : (page - 1) * pageSize + 1;
  int get lastIndex => (page - 1) * pageSize + items.length;
  bool get hasPrevious => page > 1;
  bool get hasNext => page * pageSize < total;
}

/// What the Bookings page asks for: the filters and the page. Each filter is
/// a query parameter the API defines; '' leaves it out.
@immutable
class SalesQuery {
  const SalesQuery({
    this.search = '',
    this.status = '',
    this.from = '',
    this.to = '',
    this.operatorId = '',
    this.refundDue = '',
    this.extra = const <String, String>{},
    this.page = 1,
  });

  static const pageSize = 20;
  final String search;
  final String status;

  /// The first and last day (`yyyy-mm-dd`) the record was made.
  final String from;
  final String to;

  /// Bookings: one operator's bookings.
  final String operatorId;

  /// Payments: `true` for those with money still to refund.
  final String refundDue;

  /// Filters without a field of their own, from the dashboard card that opened the page.
  final Map<String, String> extra;
  final int page;

  SalesQuery copyWith({
    String? search,
    String? status,
    String? from,
    String? to,
    String? operatorId,
    String? refundDue,
    int? page,
  }) => SalesQuery(
    search: search ?? this.search,
    status: status ?? this.status,
    from: from ?? this.from,
    to: to ?? this.to,
    operatorId: operatorId ?? this.operatorId,
    refundDue: refundDue ?? this.refundDue,
    extra: extra,
    page: page ?? this.page,
  );

  Map<String, String> filters() => <String, String>{
    if (search.trim().isNotEmpty) 'search': search.trim(),
    if (status.isNotEmpty) 'status': status,
    if (from.isNotEmpty) 'from': from,
    if (to.isNotEmpty) 'to': to,
    if (operatorId.isNotEmpty) 'operatorId': operatorId,
    if (refundDue.isNotEmpty) 'refundDue': refundDue,
    ...extra,
  };

  @override
  bool operator ==(Object other) =>
      other is SalesQuery &&
      other.search == search &&
      other.status == status &&
      other.from == from &&
      other.to == to &&
      other.operatorId == operatorId &&
      other.refundDue == refundDue &&
      mapEquals(other.extra, extra) &&
      other.page == page;

  @override
  int get hashCode =>
      Object.hash(search, status, from, to, operatorId, refundDue, page);
}

/// The Bookings and Payments endpoints of the admin API.
class SalesApi {
  SalesApi(this._client);

  final ApiClient _client;

  Future<SalesPage<T>> _page<T>(String path, SalesQuery query, T Function(JsonMap) fromJson) async {
    final response = await _client.get(
      path,
      query: <String, Object?>{...query.filters(), 'page': query.page, 'pageSize': SalesQuery.pageSize},
    );
    final info = response.page;
    if (info == null) throw const AppException(ServerFailure());
    return SalesPage<T>(
      items: response.decodeList(fromJson),
      page: info.page,
      pageSize: info.pageSize,
      total: info.total,
    );
  }

  Future<SalesPage<BookingRow>> bookings(SalesQuery query) => _page('admin/bookings', query, BookingRow.fromJson);

  Future<BookingDetail> booking(String id) async =>
      (await _client.get('admin/bookings/${Uri.encodeComponent(id)}')).decodeObject(BookingDetail.fromJson);

  Future<void> resendTicket(String id) async {
    await _client.post('admin/bookings/${Uri.encodeComponent(id)}/resend-ticket');
  }

  /// "Cancel and refund" (`POST /admin/bookings/:id/cancel`): the seats go back on sale and the
  /// refund waits for approval on the Refunds page. No percent: the slab that applies now.
  Future<void> cancelBooking(
    String id, {
    required String reason,
    required List<String> seatIds,
    int? refundPercent,
    List<String> proofFileIds = const <String>[],
    /// Who pays the refund: `PLATFORM` (Abra) or `OPERATOR` (taken off the operator's next
    /// settlement). None: the server keeps Abra, as before.
    String? refundBearer,
  }) async {
    await _client.post(
      'admin/bookings/${Uri.encodeComponent(id)}/cancel',
      body: <String, Object?>{
        'reason': reason,
        'seatIds': seatIds,
        'refundPercent': ?refundPercent,
        'refundBearer': ?refundBearer,
        if (proofFileIds.isNotEmpty) 'proofFileIds': proofFileIds,
      },
    );
  }

  Future<SalesPage<PaymentRow>> payments(SalesQuery query) => _page('admin/payments', query, PaymentRow.fromJson);

  /// The file the server makes from the same filters.
  Future<Uint8List> export(String path, SalesQuery query) =>
      _client.getBytes('$path/export?${Uri(queryParameters: <String, String>{...query.filters(), 'format': 'csv'}).query}');
}

final salesApiProvider = Provider<SalesApi>((ref) => SalesApi(ref.watch(appDependenciesProvider).apiClient));

final adminBookingsProvider = FutureProvider.autoDispose.family<SalesPage<BookingRow>, SalesQuery>(
  (ref, query) => ref.watch(salesApiProvider).bookings(query),
);

final adminBookingDetailProvider = FutureProvider.autoDispose.family<BookingDetail, String>(
  (ref, id) => ref.watch(salesApiProvider).booking(id),
);

final adminPaymentsProvider = FutureProvider.autoDispose.family<SalesPage<PaymentRow>, SalesQuery>(
  (ref, query) => ref.watch(salesApiProvider).payments(query),
);
