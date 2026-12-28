import 'package:customer_app/features/booking/controllers/seat_selection_controller.dart';
import 'package:customer_app/features/discovery/models/discovery_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'payment_to_ticket_test.dart' show tripWithPoints;

void main() {
  final start = DateTime.utc(2027, 1, 5, 16);
  TripPoint at(String id, int minutes) =>
      TripPoint(id: id, name: id, time: start.add(Duration(minutes: minutes)));

  // Chennai, Salem (get on or off), Coimbatore
  final trip = tripWithPoints(
    boarding: <TripPoint>[at('chennai', 0), at('salem-on', 330), at('coimbatore-on', 480)],
    dropping: <TripPoint>[at('salem-off', 330), at('coimbatore-off', 480)],
  );
  List<String> ids(List<TripPoint> points) => points.map((p) => p.id).toList();

  test('only stops after the boarding stop can be chosen to get off', () {
    expect(ids(droppingPointsAfter(trip, 'chennai')), <String>['salem-off', 'coimbatore-off']);
    expect(ids(droppingPointsAfter(trip, 'salem-on')), <String>['coimbatore-off']);
    expect(ids(droppingPointsAfter(trip, null)), <String>['salem-off', 'coimbatore-off']);
  });

  test('the last stop is not offered for getting on', () {
    expect(ids(usableBoardingPoints(trip)), <String>['chennai', 'salem-on']);
  });
}
