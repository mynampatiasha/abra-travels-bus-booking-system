// A seat the operator marked for ladies, and the seat beside a woman, take a woman only.
import 'package:customer_app/features/booking/controllers/booking_validation.dart';
import 'package:customer_app/features/booking/models/booking_models.dart';
import 'package:customer_app/features/booking/models/seat_models.dart';
import 'package:flutter_test/flutter_test.dart';

Seat _seat({
  SeatStatus status = SeatStatus.available,
  bool reservedForLadies = false,
}) => Seat(
  id: '3',
  deck: SeatDeck.lower,
  row: 0,
  column: 3,
  status: status,
  farePaise: 88000,
  reservedForLadies: reservedForLadies,
);

bool _refused(Seat seat, Gender gender) => BookingValidation.check(
  seats: <Seat>[seat],
  passengers: <String, PassengerEntry>{
    '3': PassengerEntry(name: 'Test', age: '30', gender: gender),
  },
  contact: const ContactEntry(),
  gst: const GstEntry(),
).passengers['3']!.ladiesOnlyViolation;

void main() {
  test('a seat marked for ladies refuses a man and takes a woman', () {
    final seat = _seat(reservedForLadies: true);
    expect(_refused(seat, Gender.male), isTrue);
    expect(_refused(seat, Gender.other), isTrue);
    expect(_refused(seat, Gender.female), isFalse);
  });

  test('the seat beside a woman still refuses a man and takes a woman', () {
    final seat = _seat(status: SeatStatus.ladiesOnly);
    expect(_refused(seat, Gender.male), isTrue);
    expect(_refused(seat, Gender.female), isFalse);
  });

  test('every other seat takes anyone', () {
    for (final gender in Gender.values) {
      expect(_refused(_seat(), gender), isFalse);
    }
  });
}
