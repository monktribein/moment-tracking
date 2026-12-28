import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'theme.dart';

final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _number = NumberFormat.decimalPattern('en_IN');

String money(Object? v) {
  final n = v is num ? v : num.tryParse('$v');
  return n == null ? '—' : _money.format(n);
}

String number(Object? v) {
  final n = v is num ? v : num.tryParse('$v');
  return n == null ? '—' : _number.format(n);
}

/// "in_progress" -> "In progress"; "visitDate" -> "Visit date".
String words(Object? v) {
  if (v == 'followups') return 'Follow-ups';
  final s = '${v ?? ''}'.replaceAll('_', ' ').replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]!.toLowerCase()}').trim();
  return s.isEmpty ? '—' : s[0].toUpperCase() + s.substring(1);
}

final _dayOnly = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _isoTime = RegExp(r'^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}');

bool looksLikeDate(Object? v) => v is String && (_dayOnly.hasMatch(v) || _isoTime.hasMatch(v));

String day(Object? v) {
  final d = DateTime.tryParse('${v ?? ''}');
  if (d == null) return '—';
  return DateFormat('dd MMM yyyy').format(_dayOnly.hasMatch('$v') ? d : d.toLocal());
}

String dateTime(Object? v) {
  final d = DateTime.tryParse('${v ?? ''}');
  return d == null ? '—' : DateFormat('dd MMM, hh:mm a').format(d.toLocal());
}

String smartDate(Object? v) => v is String && _dayOnly.hasMatch(v) ? day(v) : dateTime(v);

String isoDay(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
String isoMonth(DateTime d) => DateFormat('yyyy-MM').format(d);

/// "2026-12" -> "December 2026".
String monthName(Object? v) {
  final d = DateTime.tryParse('${v ?? ''}-01');
  return d == null ? '${v ?? ''}' : DateFormat('MMMM yyyy').format(d);
}

/// "1 row", "2 rows".
String count(Object? n, String noun) => '$n $noun${'$n' == '1' ? '' : 's'}';

/// A distance with at most one decimal: 14.600000000000001 is shown as 14.6.
String km(Object? v) => (num.tryParse('$v') ?? 0).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');

String minutes(Object? v) {
  final n = v is num ? v.round() : int.tryParse('$v');
  if (n == null) return '—';
  return '${n ~/ 60}h ${n % 60}m';
}

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

Color statusColor(Object? status) {
  switch ('$status'.toLowerCase()) {
    case 'approved' || 'verified' || 'completed' || 'resolved' || 'done' || 'reimbursed' || 'processed' || 'converted' || 'dispatched' || 'active' || 'present' || 'eligible' || 'finalized' || 'checked_out' || 'interested' || 'under_warranty':
      return AppColors.green;
    case 'pending' || 'under_review' || 'in_progress' || 'submitted' || 'checked_in' || 'report_submitted' || 'half_day' || 'follow-up required' || 'high' || 'correction_required' || 'draft' || 'bill_to_check' || 'not_checked_yet':
      return AppColors.amber;
    case 'rejected' || 'cancelled' || 'suspended' || 'inactive' || 'absent' || 'not_eligible' || 'urgent' || 'duplicate' || 'not interested' || 'reopened' || 'out_of_warranty':
      return AppColors.red;
    default:
      return AppColors.blue;
  }
}
