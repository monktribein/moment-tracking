/// The warranty of a registered product, in the words every staff app uses.
/// The server sends `warrantyState` (active, expired, pending, not_covered); an older one only
/// `warrantyStatus` (eligible, not_eligible, pending).
String _state(Map<String, dynamic> p) {
  final state = '${p['warrantyState'] ?? ''}';
  if (state.isNotEmpty) return state;
  return switch ('${p['warrantyStatus'] ?? ''}') { 'eligible' => 'active', 'not_eligible' => 'not_covered', _ => 'pending' };
}

/// The status chip: under_warranty, out_of_warranty, bill_to_check or not_checked_yet.
String warrantyTag(Map<String, dynamic> p) => switch (_state(p)) {
      'active' => 'under_warranty',
      'expired' || 'not_covered' => 'out_of_warranty',
      _ => p['warrantyReason'] == 'bill_review' ? 'bill_to_check' : 'not_checked_yet',
    };

/// "42 days left · until 12 Jan 2027", "Ended on 3 Oct 2026"; empty when there is nothing to add.
/// [day] writes a date the way the app does.
String warrantyTime(Map<String, dynamic> p, String Function(Object? day) day) {
  final end = p['warrantyEndDate'];
  final left = (p['warrantyDaysLeft'] as num?)?.toInt();
  switch (_state(p)) {
    case 'active':
      if (left == null) return end == null ? '' : 'Until ${day(end)}';
      return left == 0 ? 'Ends today' : '$left ${left == 1 ? 'day' : 'days'} left · until ${day(end)}';
    case 'expired':
      return end == null ? '' : 'Ended on ${day(end)}';
    case 'not_covered':
      return p['warrantyReason'] == 'claim_window_closed' ? 'Not claimed within 30 days of buying' : '';
    default:
      return '';
  }
}

/// The choices of a warranty list, as one row of chips: key and label.
const warrantyLists = [
  ('bill_review', 'Bills to check'),
  ('pending', 'Not checked'),
  ('active', 'Under warranty'),
  ('expired', 'Expired'),
  ('not_covered', 'Not covered'),
];

/// What the server is asked for one of [warrantyLists]. Bills are a reason, the others a state.
Map<String, dynamic> warrantyQuery(String list) => list == 'bill_review' ? {'warrantyReason': list} : {'warrantyState': list};
