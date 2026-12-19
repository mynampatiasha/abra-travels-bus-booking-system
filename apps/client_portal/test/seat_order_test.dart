import 'package:client_portal/features/trips/trips_client_manage_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('trip pop-up seats are in counting order, not stored order', () {
    final seats = <String>['17', '18', '28', '27', '8', '25', '1', '10', '2'];
    seats.sort(compareSeatNumbers);
    expect(seats, <String>['1', '2', '8', '10', '17', '18', '25', '27', '28']);
  });

  test('sleeper seats sort by letter, then number', () {
    final seats = <String>['U2', 'L10', 'U1', 'L2', 'L1'];
    seats.sort(compareSeatNumbers);
    expect(seats, <String>['L1', 'L2', 'L10', 'U1', 'U2']);
  });

  test('numbers with a letter after them stay together', () {
    final seats = <String>['2B', '10A', '2A', '1A'];
    seats.sort(compareSeatNumbers);
    expect(seats, <String>['1A', '2A', '2B', '10A']);
  });
}
