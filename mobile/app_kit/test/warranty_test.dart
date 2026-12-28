import 'package:app_kit/app_kit.dart';
import 'package:flutter_test/flutter_test.dart';

String _day(Object? v) => '$v';

void main() {
  test('says what the warranty is today, not what was once approved', () {
    final expired = {'warrantyStatus': 'eligible', 'warrantyState': 'expired', 'warrantyDaysLeft': 0, 'warrantyEndDate': '2026-10-03'};
    expect(warrantyTag(expired), 'out_of_warranty');
    expect(warrantyTime(expired, _day), 'Ended on 2026-10-03');
    Map<String, dynamic> active(int? left) => {'warrantyState': 'active', 'warrantyDaysLeft': left, 'warrantyEndDate': left == null ? null : '2027-01-09'};
    expect(warrantyTag(active(12)), 'under_warranty');
    expect(warrantyTime(active(12), _day), '12 days left · until 2027-01-09');
    expect(warrantyTime(active(1), _day), startsWith('1 day left'));
    expect(warrantyTime(active(0), _day), 'Ends today');
    expect(warrantyTime(active(null), _day), '');
    expect(warrantyTag({'warrantyState': 'pending', 'warrantyReason': 'bill_review'}), 'bill_to_check');
    expect(warrantyTag({'warrantyState': 'pending'}), 'not_checked_yet');
    expect(warrantyTime({'warrantyState': 'not_covered', 'warrantyReason': 'claim_window_closed'}, _day), 'Not claimed within 30 days of buying');
  });

  test('an older server sends only the status', () {
    expect(warrantyTag({'warrantyStatus': 'eligible'}), 'under_warranty');
    expect(warrantyTag({'warrantyStatus': 'not_eligible'}), 'out_of_warranty');
    expect(warrantyTag({'warrantyStatus': 'pending'}), 'not_checked_yet');
  });
}
