// Fixture rows of GET /client/dashboard/rows, shaped like the backend sends them.

const routeHydBlr = 'route-hyd-blr';
const routeHydChn = 'route-hyd-chn';
const busKa = 'bus-ka01';
const busTs = 'bus-ts09';

Map<String, Object?> tripJson(
  String code, {
  required String day,
  String routeId = routeHydBlr,
  String route = 'Hyderabad to Bengaluru',
  String busId = busKa,
  String busReg = 'KA01AB1234',
  String seatType = 'AC Semi-sleeper',
  int seats = 28,
  int booked = 0,
  String? captain,
}) => <String, Object?>{
  'id': 'trip-$code',
  'tripCode': code,
  'departureAt': '${day}T12:00:00.000Z',
  'day': day,
  'routeId': routeId,
  'route': route,
  'busId': busId,
  'busReg': busReg,
  'seatType': seatType,
  'status': 'ARRIVED',
  'seatsTotal': seats,
  'seatsBooked': booked,
  'captainId': captain == null ? null : 'crew-$captain',
  'captainName': captain,
};

Map<String, Object?> bookingJson(
  String pnr, {
  required String day,
  required String tripCode,
  String routeId = routeHydBlr,
  String route = 'Hyderabad to Bengaluru',
  String busId = busKa,
  String busReg = 'KA01AB1234',
  String seatType = 'AC Semi-sleeper',
  int seats = 1,
  int cancelledSeats = 0,
  String status = 'COMPLETED',
  int gross = 88000,
  int commission = 8000,
  int refundBore = 0,
  int refundedByAbra = 0,
}) => <String, Object?>{
  'id': 'b-$pnr',
  'pnr': pnr,
  'bookedAt': '${day}T06:00:00.000Z',
  'day': day,
  'tripId': 'trip-$tripCode',
  'tripCode': tripCode,
  'routeId': routeId,
  'route': route,
  'busId': busId,
  'busReg': busReg,
  'seatType': seatType,
  'seats': seats,
  'cancelledSeats': cancelledSeats,
  'status': status,
  'statusLabel': status == 'COMPLETED' ? 'Completed' : status,
  'grossPaise': gross,
  'commissionPaise': commission,
  'refundBorePaise': refundBore,
  'yourFarePaise': gross - commission - refundBore,
  'refundedByAbraPaise': refundedByAbra,
};

/// The brief's fixture: 6 trips TRP-1001..1006 of 28 seats on one bus; 2 bookings of
/// ₹800 fare + ₹80 commission (₹1,760 gross, ₹160 commission, ₹1,600 your fare); 2 of 168 seats.
Map<String, Object?> briefRows({String period = '30d'}) => <String, Object?>{
  'now': '2026-12-18T06:30:00.000Z',
  'today': '2026-12-18',
  'period': <String, Object?>{'key': period, 'fromDay': '2026-11-19', 'toDay': '2026-12-18'},
  'tooMany': false,
  'bookings': <Object?>[
    bookingJson('PNR-1001A', day: '2026-12-05', tripCode: 'TRP-1001', seatType: 'AC Semi-sleeper'),
    bookingJson('PNR-1003A', day: '2026-12-06', tripCode: 'TRP-1003', seatType: 'AC Seater'),
  ],
  'trips': <Object?>[
    tripJson('TRP-1001', day: '2026-12-07', booked: 1, captain: 'Driver - Tester'),
    tripJson('TRP-1002', day: '2026-12-08', captain: 'Driver Tester'),
    tripJson('TRP-1003', day: '2026-12-09', booked: 1, captain: 'TEST Captain S1'),
    tripJson('TRP-1004', day: '2026-12-10'),
    tripJson('TRP-1005', day: '2026-12-11'),
    tripJson('TRP-1006', day: '2026-12-12'),
  ],
  'upcoming': <Object?>[],
  'buses': <Object?>[
    <String, Object?>{'id': busKa, 'reg': 'KA01AB1234', 'name': 'Volvo 9600', 'status': 'ACTIVE', 'active': true, 'liveNow': false},
  ],
  'captains': <Object?>[
    for (final n in ['Driver - Tester', 'Driver Tester', 'TEST Captain S1'])
      <String, Object?>{'id': 'crew-$n', 'name': n, 'status': 'ACTIVE', 'onDuty': false},
  ],
  'ratings': <Object?>[],
};

/// The real settlement ST-6002: ONE booking (ABRLWASZWS) of 2 seats, ₹1,760 gross, ₹160
/// commission, ₹1,600 net; seat 2 refunded by Abra (₹880), not charged to the operator.
Map<String, Object?> st6002Rows() => <String, Object?>{
  ...briefRows(),
  'bookings': <Object?>[
    bookingJson(
      'ABRLWASZWS',
      day: '2026-12-05',
      tripCode: 'TRP-1001',
      seats: 2,
      cancelledSeats: 1,
      status: 'PARTIALLY_CANCELLED',
      gross: 176000,
      commission: 16000,
      refundedByAbra: 88000,
    ),
  ],
};
