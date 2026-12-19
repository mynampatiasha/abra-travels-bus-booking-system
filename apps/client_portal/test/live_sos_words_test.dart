import 'package:client_portal/features/live/client_live_tracking_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SOS status uses the same words as the admin SOS page', () {
    expect(sosStatusLabel('CANCELLED'), 'Marked safe');
    expect(sosStatusLabel('TRIGGERED'), 'New');
    expect(sosStatusLabel('FALSE_ALARM'), 'False alarm');
    expect(sosStatusLabel('ACKNOWLEDGED'), 'Acknowledged');
    expect(sosStatusLabel('SOMETHING_ELSE'), 'Something else');
  });
}
