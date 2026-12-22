import 'package:flutter_test/flutter_test.dart';
import 'package:movement_tracking/models/lead.dart';

Lead lead({required Duration age, String status = 'pending'}) => Lead.fromJson({
  'id': 'l1',
  'name': 'Radhe Guest House',
  'status': status,
  'capturedAt': DateTime.now().subtract(age).toUtc().toIso8601String(),
});

void main() {
  test('a pending lead is escalated after 2 days', () {
    expect(lead(age: const Duration(days: 2, minutes: 1)).escalationDue, isTrue);
    expect(lead(age: const Duration(days: 1, hours: 23)).escalationDue, isFalse);
  });

  test('it is flagged as soon within the last 24 hours', () {
    final l = lead(age: const Duration(days: 1, hours: 20));
    expect(l.escalationSoon, isTrue);
    expect(l.escalatesIn!.inHours, inInclusiveRange(3, 4));
    expect(lead(age: const Duration(hours: 5)).escalationSoon, isFalse);
  });

  test('leads that are not pending never escalate', () {
    for (final s in ['approved', 'rejected', 'converted']) {
      final l = lead(age: const Duration(days: 9), status: s);
      expect(l.escalationDue, isFalse, reason: s);
      expect(l.escalatesIn, isNull, reason: s);
    }
  });
}
