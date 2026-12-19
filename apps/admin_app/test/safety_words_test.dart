import 'package:admin_app/features/safety/admin_incidents_page.dart';
import 'package:admin_app/features/settings/admin_approvers_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SOS level hints show the minutes saved in Safety settings', () {
    final settings = <String, dynamic>{'acknowledgeWithinMinutes': 3, 'escalateAfterMinutes': 7};
    expect(approverHint('Told after {ack} if nobody has acknowledged.', settings), 'Told after 3 minutes if nobody has acknowledged.');
    expect(approverHint('Told after {esc} if nobody has acknowledged.', settings), 'Told after 7 minutes if nobody has acknowledged.');
    expect(approverHint('Told after {ack}.', <String, dynamic>{'acknowledgeWithinMinutes': 1}), 'Told after 1 minute.');
    // Settings not readable: no made-up number
    expect(approverHint('Told after {esc}.', null), 'Told after the time set in Safety settings.');
  });

  test('status words are plain, never raw capitals', () {
    expect(statusWords('EXPIRED'), 'Expired');
    expect(statusWords('MEDIUM'), 'Medium');
    expect(statusWords('IN_PROGRESS'), 'In progress');
    expect(statusWords(''), '-');
  });

  test('the secret share token is never shown whole', () {
    expect(maskedShareToken('0123456789abcdef0123456789abcdef'), '••••abcdef');
    expect(maskedShareToken('abc'), '••••');
    expect(maskedShareToken(''), '-');
  });
}
