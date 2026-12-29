import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../auth/session.dart';
import '../theme/eco_theme.dart';
import '../util/device.dart';
import '../util/format.dart';
import '../widgets/eco_widgets.dart';
import 'desk_form.dart';
import 'desk_maps.dart';
import 'desk_records.dart';
import 'desk_widgets.dart';

/// Every kind of record on the work desk. Fields, statuses and conditions are the server's own rules;
/// a button is offered only when the server would accept it from this person.

String _s(Json r, String key) => '${r[key] ?? ''}';
String _days(Object? from, Object? to) => from == to ? inDate(from) : '${inDate(from)} – ${inDate(to)}';
String _time(Object? v) => v == null ? '' : inDateTime(v);
String _date(Object? v) => v == null ? '' : inDate(v);
Map _map(Object? v) => v is Map ? v : const {};
List<Json> _list(Object? v) => v is List ? [for (final x in v.whereType<Map>()) Json.from(x)] : const [];
DeskFigure _figure(String label, Object? value, Color color) => (label: label, value: '${value ?? 0}', color: color);

const _productCategories = ['inverter', 'battery'];
const _complaintCategories = [
  'inverter_not_working', 'inverter_error_code', 'inverter_power_or_charging', 'inverter_noise_or_heating',
  'battery_not_charging', 'battery_low_backup', 'battery_leakage_or_damage', 'installation_or_wiring', 'other',
];

// ------------------------------------------------------------------ who and what to choose from

final employeePick = DeskPick('/v1/employees', query: const {'active': 'true'}, label: (r) => _s(r, 'name'), subtitle: (r) => joinParts([r['roleName'] ?? words(r['role']), r['employeeCode']]));

/// Sales people of the company, for visits, leads and distributors.
final salesPersonPick = DeskPick('/v1/sales/leads/agents', paged: false, label: (r) => _s(r, 'name'), subtitle: (r) => joinParts([words(r['role']), r['employeeCode']]));
final distributorPick = DeskPick('/v1/distributors', query: const {'active': 'true'}, label: (r) => _s(r, 'firmName'), subtitle: (r) => joinParts([r['distributorCode'], r['city']]));

// ------------------------------------------------------------------ approvals

/// Nobody decides on their own claim or leave; the server refuses it too.
bool _notMine(Json r, EcoUser me) => r['employeeId'] != me.employeeId;

final expensesKind = DeskKind(
  title: 'Expense claims',
  path: '/v1/expenses',
  icon: Icons.receipt_long_outlined,
  color: EcoColors.amber,
  searchHint: 'Search name, category or note',
  dates: true,
  name: (r) => _s(r, 'employeeName'),
  subtitle: (r) => joinParts([words(r['category']), _date(r['expenseDate']), r['description']]),
  status: (r) => _s(r, 'status'),
  trailing: (r) => inr(r['amount']),
  filters: [DeskFilter('status', deskChoices(const ['submitted', 'approved', 'reimbursed', 'rejected']), initial: 'submitted')],
  empty: 'No claims here',
  emptyHint: 'New claims from your team appear here.',
  sections: (r) => [
    DeskSection('Claim', [
      DeskInfo('Claimed', inr(r['claimedAmount'] ?? r['amount'])),
      if (r['status'] != 'submitted' && r['status'] != 'rejected') DeskInfo('Approved', inr(r['amount']), color: EcoColors.green),
      if ((r['remainingAmount'] as num? ?? 0) > 0) DeskInfo('Not approved', inr(r['remainingAmount']), color: EcoColors.red),
      DeskInfo('Category', words(r['category'])),
      DeskInfo('Spent on', _date(r['expenseDate'])),
      DeskInfo('Note', r['description']),
      DeskInfo('Sent on', _time(r['createdAt'])),
    ]),
    DeskSection('Decision', [
      DeskInfo('Reason', r['approvalReason']),
      DeskInfo('Rejected because', r['rejectionReason'], color: EcoColors.red),
      DeskInfo('Reimbursed on', _time(r['reimbursedAt'])),
      DeskInfo('Payment reference', r['reimbursementRef']),
    ]),
  ],
  extra: (context, r) => [
    if (_s(r, 'receiptKey').isNotEmpty) PrivatePhoto.file(_s(r, 'receiptKey'), label: 'Receipt') else const _Note(Icons.receipt_long_outlined, 'No receipt was attached to this claim.'),
  ],
  actions: [
    DeskAction('Approve', Icons.check_circle_outline, (c) => c.post('/v1/expenses/${c.id}/approve'),
        main: true,
        when: (r, me) => r['status'] == 'submitted' && _notMine(r, me) && me.can('expenses.approve'),
        note: (r) => '${_s(r, 'employeeName')} claimed ${inr(r['claimedAmount'] ?? r['amount'])}. Lower the amount to approve a part of it.',
        start: (r) => {'approvedAmount': r['claimedAmount'] ?? r['amount']},
        fields: const [
          DeskField('approvedAmount', 'Amount to approve (₹)', type: DeskFieldType.number, required: true),
          DeskField('reason', 'Reason', type: DeskFieldType.multiline, max: 300, help: 'Needed only when you approve less than the claim'),
        ]),
    DeskAction('Reject', Icons.close, (c) => c.post('/v1/expenses/${c.id}/reject'),
        main: true, danger: true, when: (r, me) => r['status'] == 'submitted' && _notMine(r, me) && me.can('expenses.approve'), fields: const [DeskField('reason', 'Reason', type: DeskFieldType.multiline, required: true, max: 300)]),
    DeskAction('Mark reimbursed', Icons.payments_outlined, (c) => c.post('/v1/expenses/${c.id}/reimburse'),
        main: true, when: (r, me) => r['status'] == 'approved' && _notMine(r, me) && me.can('expenses.approve'), fields: const [DeskField('reference', 'Payment reference', help: 'UTR, voucher or cheque number')]),
  ],
);

final leavesKind = DeskKind(
  title: 'Leave requests',
  path: '/v1/leaves',
  icon: Icons.beach_access_outlined,
  color: EcoColors.orange,
  searchHint: 'Search name or reason',
  dates: true,
  name: (r) => _s(r, 'employeeName'),
  subtitle: (r) => joinParts(['${words(r['leaveType'])} leave', _days(r['fromDate'], r['toDate'])]),
  status: (r) => _s(r, 'status'),
  trailing: (r) => _leaveDays(r),
  filters: [DeskFilter('status', deskChoices(const ['pending', 'approved', 'rejected', 'cancelled']), initial: 'pending')],
  empty: 'No leave requests here',
  emptyHint: 'New requests from your team appear here.',
  detail: (api, r) async => {'messages': await api.get('/v1/leaves/${r['id']}/messages')},
  sections: (r) => [
    DeskSection('Request', [
      DeskInfo('Leave type', words(r['leaveType'])),
      DeskInfo('Dates', _days(r['fromDate'], r['toDate'])),
      DeskInfo('Days', _leaveDays(r)),
      DeskInfo('Reason', r['reason']),
      DeskInfo('Applied on', _time(r['createdAt'])),
    ]),
    DeskSection('Decision', [DeskInfo('Decided on', _time(r['decidedAt'])), DeskInfo('Note', r['decisionNote'])]),
  ],
  extra: (context, r) {
    final messages = _list(r['messages']);
    return [
      if (messages.isNotEmpty) const SectionTitle('Messages to the employee'),
      for (final m in messages)
        EcoCard(
          color: const Color(0xFFEFF4FF),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${m['message'] ?? ''}', style: const TextStyle(height: 1.35)),
            const SizedBox(height: 4),
            Text(joinParts([_s(m, 'title').replaceFirst('Leave message · ', ''), inDateTime(m['createdAt'])]), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
          ]),
        ),
    ];
  },
  actions: [
    DeskAction('Approve', Icons.check_circle_outline, (c) => c.post('/v1/leaves/${c.id}/approve'),
        main: true, when: (r, me) => r['status'] == 'pending' && _notMine(r, me) && me.can('leaves.approve'), note: (r) => '${_s(r, 'employeeName')} · ${_days(r['fromDate'], r['toDate'])}', fields: const [DeskField('note', 'Note for the employee', type: DeskFieldType.multiline, max: 300)]),
    DeskAction('Reject', Icons.close, (c) => c.post('/v1/leaves/${c.id}/reject'),
        main: true, danger: true, when: (r, me) => r['status'] == 'pending' && _notMine(r, me) && me.can('leaves.approve'), fields: const [DeskField('note', 'Reason', type: DeskFieldType.multiline, required: true, max: 300)]),
    DeskAction('Send a message', Icons.chat_bubble_outline, (c) => c.post('/v1/leaves/${c.id}/message'),
        when: (r, me) => _notMine(r, me) && me.can('leaves.approve'), note: (_) => 'Ask for a document or more details before you decide. The employee gets a notification.', fields: const [DeskField('message', 'Message', type: DeskFieldType.multiline, required: true, max: 500)]),
  ],
);

String _leaveDays(Json r) {
  final from = DateTime.tryParse(_s(r, 'fromDate')), to = DateTime.tryParse(_s(r, 'toDate'));
  if (from == null || to == null) return '';
  final n = DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays + 1;
  return '$n day${n == 1 ? '' : 's'}';
}

// ------------------------------------------------------------------ people

const _weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

final employeesKind = DeskKind(
  title: 'Employees',
  path: '/v1/employees',
  icon: Icons.badge_outlined,
  searchHint: 'Search name, mobile or employee code',
  filters: [
    const DeskFilter('active', [DeskChoice('true', 'Active'), DeskChoice('false', 'Inactive')], initial: 'true', all: 'Everyone'),
  ],
  name: (r) => _s(r, 'name'),
  subtitle: (r) => joinParts([r['roleName'] ?? words(r['role']), r['designation']]),
  status: (r) => r['isActive'] == false ? 'inactive' : 'active',
  trailing: (r) => _s(r, 'employeeCode'),
  detail: (api, r) async => Json.from(await api.get('/v1/employees/${r['id']}') as Map),
  sections: (r) => [
    DeskSection('Contact', [DeskInfo('Mobile', r['mobile'], phone: true), DeskInfo('Email', r['email']), DeskInfo('Address', r['address'], map: true)]),
    DeskSection('Work', [
      DeskInfo('Reports to', r['managerName']),
      DeskInfo('Department', r['department']),
      DeskInfo('Designation', r['designation']),
      DeskInfo('Joined on', _date(r['joiningDate'])),
      DeskInfo('Weekly off', (r['weeklyOff'] as List?)?.map(words).join(', ')),
      DeskInfo('Monthly salary', r['fixedSalary'] == null ? null : inr(r['fixedSalary'])),
    ]),
  ],
  // Adding people, roles, passwords and switching accounts off belong to the Super Admin.
  actions: [
    DeskAction('Edit details', Icons.edit_outlined, (c) => c.patch('/v1/employees/${c.id}'), when: (r, me) => me.can('employees.manage'), start: (r) => r, fields: [
      const DeskField('name', 'Full name', required: true, section: 'Contact'),
      const DeskField('mobile', 'Mobile', type: DeskFieldType.phone, required: true, help: 'This is also their sign-in number'),
      const DeskField('email', 'Email', type: DeskFieldType.email),
      const DeskField('address', 'Address', type: DeskFieldType.multiline, max: 300),
      DeskField('managerId', 'Reports to', type: DeskFieldType.pick, source: employeePick, section: 'Work'),
      const DeskField('designation', 'Designation'),
      const DeskField('department', 'Department'),
      const DeskField('joiningDate', 'Joining date', type: DeskFieldType.date),
      const DeskField('fixedSalary', 'Monthly salary (₹)', type: DeskFieldType.number),
      DeskField('weeklyOff', 'Weekly off', type: DeskFieldType.multi, options: deskChoices(_weekdays)),
    ]),
  ],
);

final staffAttendanceKind = DeskKind(
  title: 'Staff attendance',
  path: '/v1/attendance',
  icon: Icons.event_available_outlined,
  color: EcoColors.green,
  searchHint: 'Search name or employee code',
  dates: true,
  name: (r) => _s(r, 'agentName'),
  subtitle: (r) => joinParts([_date(r['date']), r['checkInTime'] == null ? null : 'In ${inTime(r['checkInTime'])}', r['checkOutTime'] == null ? null : 'Out ${inTime(r['checkOutTime'])}']),
  status: (r) => _s(r, 'status'),
  trailing: (r) => joinParts([r['formattedWorkingHours'], r['distanceKm'] == null ? null : '${r['distanceKm']} km']),
  empty: 'No attendance found',
  emptyHint: 'Choose other dates, or wait for the first check-in.',
  sections: (r) => [
    DeskSection('Day', [
      DeskInfo('Date', _date(r['date'])),
      DeskInfo('Check-in', _time(r['checkInTime'])),
      DeskInfo('Check-out', _time(r['checkOutTime'])),
      DeskInfo('Worked', r['formattedWorkingHours']),
      DeskInfo('Travelled', r['distanceKm'] == null ? null : '${r['distanceKm']} km'),
      DeskInfo('Notes', r['notes']),
      DeskInfo('Employee code', r['employeeCode']),
    ]),
  ],
  extra: (context, r) => [
    if (r['checkInTime'] != null)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: OutlinedButton.icon(
          onPressed: () => context.openDesk<void>(DeskRouteScreen(title: '${r['agentName']} · ${inDate(r['date'])}', attendanceId: '${r['id']}')),
          icon: const Icon(Icons.route),
          label: const Text('View route on map'),
        ),
      ),
  ],
  actions: [
    DeskAction('Correct attendance', Icons.edit_calendar_outlined, (c) => c.post('/v1/attendance/corrections', {'attendanceId': c.row['id'], ...c.values}),
        when: (r, me) => me.can('attendance.correct'),
        note: (_) => 'The old times and your reason are kept in the audit log.',
        start: (r) => {'checkInTime': r['checkInTime'], 'checkOutTime': r['checkOutTime'], 'notes': r['notes']},
        fields: [
          const DeskField('checkInTime', 'Check-in time', type: DeskFieldType.dateTime),
          const DeskField('checkOutTime', 'Check-out time', type: DeskFieldType.dateTime),
          DeskField('status', 'Mark the day as', type: DeskFieldType.choice, options: deskChoices(const ['present', 'half_day', 'absent', 'checked_in', 'checked_out']), help: 'Leave empty to work it out from the times'),
          const DeskField('notes', 'Notes', max: 300),
          const DeskField('reason', 'Reason for the correction', type: DeskFieldType.multiline, required: true, max: 300),
        ]),
  ],
);

const _holidayFields = [
  DeskField('name', 'Holiday', required: true),
  DeskField('holidayDate', 'Date', type: DeskFieldType.date, required: true),
  DeskField('isOptional', 'Optional holiday', type: DeskFieldType.toggle, help: 'People may choose to work on it'),
];

final holidaysKind = DeskKind(
  title: 'Holidays',
  path: '/v1/holidays',
  icon: Icons.celebration_outlined,
  color: EcoColors.violet,
  paged: false,
  searchHint: 'Search holidays',
  name: (r) => _s(r, 'name'),
  subtitle: (r) => inDate(r['holidayDate']),
  status: (r) => r['isOptional'] == true ? 'optional' : null,
  createLabel: 'Add holiday',
  createFields: _holidayFields,
  create: (c) => c.post('/v1/holidays'),
  empty: 'No holidays added',
  sections: (r) => [
    DeskSection('Holiday', [DeskInfo('Date', inDate(r['holidayDate'])), DeskInfo('Type', r['isOptional'] == true ? 'Optional' : 'Office closed')]),
  ],
  actions: [
    DeskAction('Edit', Icons.edit_outlined, (c) => c.patch('/v1/holidays/${c.id}'), start: (r) => r, fields: _holidayFields),
    DeskAction('Delete', Icons.delete_outline, (c) => c.api.delete('/v1/holidays/${c.id}'), danger: true, closes: true, confirm: 'It will be removed from everyone\'s calendar.'),
  ],
);

final payrollKind = DeskKind(
  title: 'Payroll',
  path: '/v1/payroll',
  icon: Icons.account_balance_outlined,
  color: EcoColors.teal,
  name: (r) => _s(r, 'employeeName'),
  subtitle: (r) => joinParts([monthText(r['month']), r['payableDays'] == null ? null : '${r['payableDays']} of ${r['calcDays'] ?? '—'} days']),
  status: (r) => _s(r, 'status'),
  trailing: (r) => inr(r['netPayable']),
  filters: [DeskFilter('status', deskChoices(const ['draft', 'approved', 'finalized']))],
  empty: 'No salaries here',
  emptyHint: 'Use the calculator button above to generate a month.',
  listActions: [
    DeskAction('Generate payroll', Icons.calculate_outlined, (c) => c.api.post('/v1/payroll/generate', query: {'month': c.values['month']}),
        note: (_) => 'Salaries are worked out from attendance, leave and holidays. Approved and finalized salaries are not changed.', fields: const [DeskField('month', 'Month', type: DeskFieldType.month, required: true)]),
  ],
  sections: (r) => [
    DeskSection('Salary', [
      DeskInfo('Month', monthText(r['month'])),
      DeskInfo('Fixed salary', inr(r['fixedSalary'])),
      DeskInfo('Payable days', '${r['payableDays'] ?? '—'} of ${r['calcDays'] ?? '—'}'),
      DeskInfo('Unpaid leave', (r['unpaidLeaveDays'] as num? ?? 0) == 0 ? null : '${r['unpaidLeaveDays']} days'),
      DeskInfo('Adjustment', (r['adjustments'] as num? ?? 0) == 0 ? null : inr(r['adjustments'])),
      DeskInfo('Adjustment note', r['adjustmentNote']),
      DeskInfo('Net payable', inr(r['netPayable']), color: EcoColors.green),
      DeskInfo('Finalized on', _time(r['finalizedAt'])),
    ]),
  ],
  actions: [
    DeskAction('Approve', Icons.check_circle_outline, (c) => c.post('/v1/payroll/${c.id}/approve'), main: true, when: (r, me) => r['status'] == 'draft', confirm: 'The salary can then be finalized.'),
    DeskAction('Finalize', Icons.lock_outline, (c) => c.post('/v1/payroll/${c.id}/finalize'), main: true, when: (r, me) => r['status'] == 'approved', confirm: 'A finalized salary cannot be changed. The employee can see the payslip.'),
    DeskAction('Adjust', Icons.tune, (c) => c.patch('/v1/payroll/${c.id}/adjustment'),
        when: (r, me) => r['status'] == 'draft',
        start: (r) => {'adjustments': r['adjustments'], 'note': r['adjustmentNote']},
        fields: const [
          DeskField('adjustments', 'Amount (₹)', type: DeskFieldType.number, required: true, help: 'Put a minus sign in front to deduct'),
          DeskField('note', 'Why', max: 300, help: 'Shown on the payslip'),
        ]),
  ],
);

// ------------------------------------------------------------------ sales

const _distributorFields = [
  DeskField('firmName', 'Firm name', required: true, section: 'Firm'),
  DeskField('contactPerson', 'Contact person', required: true),
  DeskField('mobile', 'Mobile', type: DeskFieldType.phone, required: true),
  DeskField('altMobile', 'Alternate mobile', type: DeskFieldType.phone),
  DeskField('email', 'Email', type: DeskFieldType.email),
  DeskField('gstin', 'GSTIN', help: '15 letters and digits'),
  DeskField('address', 'Address', type: DeskFieldType.multiline, max: 300, section: 'Address'),
  DeskField('city', 'City'),
  DeskField('state', 'State'),
  DeskField('pin', 'PIN code', max: 6),
  DeskField('remarks', 'Remarks', type: DeskFieldType.multiline, max: 500, section: 'Other'),
];

final distributorsKind = DeskKind(
  title: 'Distributors',
  path: '/v1/distributors',
  icon: Icons.storefront_outlined,
  color: EcoColors.orange,
  searchHint: 'Search firm, contact, mobile or city',
  filters: const [DeskFilter('active', [DeskChoice('true', 'Active'), DeskChoice('false', 'Inactive')], initial: 'true')],
  figures: (s) => [_figure('Total', s['total'], EcoColors.blue), _figure('Assigned', s['assigned'], EcoColors.green), _figure('Unassigned', s['unassigned'], EcoColors.orange)],
  name: (r) => _s(r, 'firmName'),
  subtitle: (r) => joinParts([r['contactPerson'], r['city'], r['distributorCode']]),
  status: (r) => r['isActive'] == false ? 'inactive' : 'active',
  trailing: (r) => _s(r, 'executiveName').isEmpty ? 'No executive' : _s(r, 'executiveName'),
  createLabel: 'Add distributor',
  createFields: [..._distributorFields, DeskField('assignedExecutiveId', 'Sales executive', type: DeskFieldType.pick, source: salesPersonPick)],
  create: (c) => c.post('/v1/distributors'),
  detail: (api, r) async => Json.from(await api.get('/v1/distributors/${r['id']}') as Map),
  sections: (r) => [
    DeskSection('Contact', [
      DeskInfo('Contact person', r['contactPerson']),
      DeskInfo('Mobile', r['mobile'], phone: true),
      DeskInfo('Other mobile', r['altMobile'], phone: true),
      DeskInfo('Email', r['email']),
      DeskInfo('Address', joinParts([r['address'], r['city'], r['state'], r['pin']]).replaceAll(' · ', ', '), map: true),
    ]),
    DeskSection('Business', [
      DeskInfo('Code', r['distributorCode']),
      DeskInfo('Type', words(r['partnerType'])),
      DeskInfo('GSTIN', r['gstin']),
      DeskInfo('Executive', r['executiveName']),
      DeskInfo('App login', r['portalAccess'] == true ? 'On' : 'Off'),
      DeskInfo('Remarks', r['remarks']),
    ]),
  ],
  actions: [
    DeskAction('Edit', Icons.edit_outlined, (c) => c.patch('/v1/distributors/${c.id}'), when: (r, me) => me.can('distributors.manage'), start: (r) => r, fields: _distributorFields),
    DeskAction('Assign executive', Icons.person_add_alt, (c) => c.post('/v1/distributors/${c.id}/assign'), when: (r, me) => me.can('distributors.manage'), fields: [
      DeskField('employeeId', 'Sales executive', type: DeskFieldType.pick, required: true, source: salesPersonPick),
      const DeskField('reason', 'Reason', max: 300),
    ]),
    DeskAction('Give app login', Icons.vpn_key_outlined, (c) => c.post('/v1/distributors/${c.id}/portal-access', {'enabled': true}), when: (r, me) => r['portalAccess'] != true && me.can('distributors.manage'), confirm: 'The distributor can sign in with their mobile number and a temporary password.'),
    DeskAction('Remove app login', Icons.lock_outline, (c) => c.post('/v1/distributors/${c.id}/portal-access', {'enabled': false}), when: (r, me) => r['portalAccess'] == true && me.can('distributors.manage'), danger: true, confirm: 'The distributor will not be able to sign in any more.'),
    DeskAction('Deactivate', Icons.block, (c) => c.patch('/v1/distributors/${c.id}', {'isActive': false}), when: (r, me) => r['isActive'] != false && me.can('distributors.manage'), danger: true, confirm: 'No new visits or orders can be made for this distributor.'),
    DeskAction('Activate', Icons.check_circle_outline, (c) => c.patch('/v1/distributors/${c.id}', {'isActive': true}), when: (r, me) => r['isActive'] == false && me.can('distributors.manage'), confirm: 'Visits and orders can be made again.'),
  ],
);

final teamVisitsKind = DeskKind(
  title: 'Team visits',
  path: '/v1/sales/visits',
  icon: Icons.place_outlined,
  color: EcoColors.blueBright,
  dates: true,
  query: const {'sort': 'visitDate', 'order': 'desc'},
  name: (r) => _s(r, 'distributorName'),
  subtitle: (r) => joinParts([r['employeeName'], r['purpose']]),
  status: (r) => _s(r, 'status'),
  trailing: (r) => _date(r['visitDate']),
  filters: [DeskFilter('status', deskChoices(const ['scheduled', 'checked_in', 'report_submitted', 'completed', 'rescheduled', 'cancelled']))],
  createLabel: 'Plan visit',
  createFields: [
    DeskField('distributorId', 'Distributor', type: DeskFieldType.pick, required: true, source: distributorPick),
    DeskField('employeeId', 'Executive', type: DeskFieldType.pick, required: true, source: salesPersonPick),
    const DeskField('visitDate', 'Visit date', type: DeskFieldType.date, required: true),
    DeskField('priority', 'Priority', type: DeskFieldType.choice, options: deskChoices(const ['low', 'normal', 'high', 'urgent']), initial: 'normal'),
    const DeskField('purpose', 'Purpose', max: 300),
    const DeskField('instructions', 'Instructions', type: DeskFieldType.multiline),
  ],
  create: (c) => c.post('/v1/sales/visits'),
  detail: (api, r) async => Json.from(await api.get('/v1/sales/visits/${r['id']}') as Map),
  empty: 'No visits here',
  emptyHint: 'Plan a visit and the executive gets a notification.',
  sections: (r) {
    final report = _map(r['report']);
    return [
      DeskSection('Visit', [
        DeskInfo('Executive', r['employeeName']),
        DeskInfo('Date', _date(r['visitDate'])),
        DeskInfo('Priority', words(r['priority'])),
        DeskInfo('Purpose', r['purpose']),
        DeskInfo('Instructions', r['instructions']),
        DeskInfo('Reached at', _time(r['checkinAt']), color: EcoColors.green),
        DeskInfo(r['status'] == 'rescheduled' ? 'Rescheduled because' : 'Cancelled because', r['cancelReason'], color: EcoColors.red),
      ]),
      DeskSection('Report', [
        DeskInfo('Notes', report['notes']),
        for (final p in _list(report['productRequirements'])) DeskInfo('Needs', joinParts([p['productName'], p['quantity'] == null ? null : '${p['quantity']} pcs', p['note']])),
        DeskInfo('Next follow-up', _date(report['nextFollowupDate'])),
        DeskInfo('Sent at', _time(report['submittedAt'])),
      ]),
    ];
  },
  extra: (context, r) => [
    if (r['checkinLat'] != null)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: OutlinedButton.icon(onPressed: () => openMaps('${r['checkinLat']},${r['checkinLng']}'), icon: const Icon(Icons.map_outlined), label: const Text('Check-in place on map')),
      ),
    for (final p in (_map(r['report'])['photos'] as List? ?? const [])) PrivatePhoto.file('$p', label: 'Visit photo'),
  ],
  actions: [
    DeskAction('Mark completed', Icons.done_all, (c) => c.post('/v1/sales/visits/${c.id}/complete'), main: true, when: (r, me) => r['status'] == 'report_submitted' && me.can('visits.assign'), confirm: 'You have read the report and the visit is finished.'),
    DeskAction('Reschedule', Icons.event_repeat, (c) => c.post('/v1/sales/visits/${c.id}/reschedule'), when: (r, me) => r['status'] == 'scheduled' && me.can('visits.assign'), fields: [
      const DeskField('visitDate', 'New date', type: DeskFieldType.date, required: true),
      DeskField('employeeId', 'Give it to someone else', type: DeskFieldType.pick, source: salesPersonPick),
      const DeskField('reason', 'Reason', type: DeskFieldType.multiline, required: true, max: 300),
    ]),
    DeskAction('Cancel visit', Icons.cancel_outlined, (c) => c.post('/v1/sales/visits/${c.id}/cancel'), when: (r, me) => r['status'] == 'scheduled' && me.can('visits.assign'), danger: true, fields: const [DeskField('reason', 'Reason', type: DeskFieldType.multiline, required: true, max: 300)]),
  ],
);

const _leadStatuses = ['pending', 'approved', 'converted', 'rejected'];

final salesLeadsKind = DeskKind(
  title: 'Leads',
  path: '/v1/sales/leads',
  icon: Icons.trending_up,
  color: EcoColors.violet,
  searchHint: 'Search name, mobile or notes',
  filters: [DeskFilter('status', deskChoices(_leadStatuses))],
  figures: (s) => [_figure('Total', s['total'], EcoColors.blue), _figure('Pending', s['pending'], EcoColors.orange), _figure('Unassigned', s['unassigned'], EcoColors.red), _figure('Converted', s['converted'], EcoColors.green)],
  name: (r) => _s(r, 'name'),
  subtitle: (r) => joinParts([_map(r['contact'])['ownerName'], _map(r['location'])['city'], r['assignedAgentName'] ?? 'Not assigned']),
  status: (r) => _s(r, 'status').isEmpty ? 'pending' : _s(r, 'status'),
  trailing: (r) => _s(r, 'interest'),
  createLabel: 'Add lead',
  createFields: [
    const DeskField('name', 'Business name', required: true, section: 'Business'),
    const DeskField('contactPerson', 'Contact person'),
    const DeskField('mobile', 'Mobile', type: DeskFieldType.phone),
    const DeskField('email', 'Email', type: DeskFieldType.email),
    const DeskField('address', 'Address', max: 300),
    const DeskField('city', 'City'),
    const DeskField('state', 'State'),
    DeskField('interest', 'Interest', type: DeskFieldType.choice, options: deskChoices(const ['Interested', 'Follow-up Required', 'Not Interested']), initial: 'Interested', section: 'Follow-up'),
    DeskField('distributorId', 'Distributor', type: DeskFieldType.pick, source: distributorPick, help: 'If the lead came through a distributor'),
    DeskField('assignedAgentId', 'Assign to', type: DeskFieldType.pick, source: salesPersonPick),
    const DeskField('notes', 'Notes', type: DeskFieldType.multiline),
  ],
  create: (c) => c.post('/v1/sales/leads'),
  empty: 'No leads here',
  sections: (r) {
    final contact = _map(r['contact']), place = _map(r['location']);
    return [
      DeskSection('Contact', [
        DeskInfo('Person', contact['ownerName'] ?? contact['name']),
        DeskInfo('Mobile', contact['phone'] ?? contact['mobile'], phone: true),
        DeskInfo('Email', contact['email']),
        DeskInfo('Address', joinParts([place['address'], place['city'], place['state']]).replaceAll(' · ', ', '), map: true),
      ]),
      DeskSection('Lead', [
        DeskInfo('Interest', r['interest']),
        DeskInfo('Assigned to', r['assignedAgentName'] ?? 'Nobody yet'),
        DeskInfo('Distributor', r['distributorName']),
        DeskInfo('Notes', r['notes']),
        DeskInfo('Added by', r['capturedByName']),
        DeskInfo('Added on', _time(r['createdAt'])),
        DeskInfo('Last change', joinParts([r['lastUpdatedByName'], _time(r['updatedAt'])])),
      ]),
      DeskSection('Service request', [DeskInfo('Complaint', r['complaintNo']), DeskInfo('Status', words(r['complaintStatus'])), DeskInfo('Engineer', r['serviceEngineerName'])]),
    ];
  },
  actions: [
    DeskAction('Change status', Icons.swap_horiz, (c) => c.patch('/v1/sales/leads/${c.id}/status'), main: true, when: (r, me) => me.can('leads.view') && me.role != 'support_manager', start: (r) => {'status': r['status']}, fields: [
      DeskField('status', 'Status', type: DeskFieldType.choice, required: true, options: deskChoices(_leadStatuses)),
      const DeskField('notes', 'Notes', type: DeskFieldType.multiline, max: 500),
    ]),
    DeskAction('Assign', Icons.person_add_alt, (c) => c.post('/v1/sales/leads/${c.id}/assign'), when: (r, me) => me.can('leads.assign'), fields: [
      DeskField('employeeId', 'Sales person', type: DeskFieldType.pick, required: true, source: salesPersonPick),
      const DeskField('notes', 'Notes', type: DeskFieldType.multiline, max: 500),
    ]),
    DeskAction('Raise a complaint', Icons.build_outlined, (c) => c.post('/v1/sales/leads/${c.id}/service-request'),
        when: (r, me) => _s(r, 'complaintNo').isEmpty && (me.can('complaints.raise') || me.can('complaints.assign')) && me.hasModule('service'),
        start: (r) => {'customerName': _map(r['contact'])['ownerName'], 'mobile': _map(r['contact'])['phone'], 'serviceAddress': _map(r['location'])['address']},
        fields: [
          DeskField('productCategory', 'Product', type: DeskFieldType.choice, required: true, options: deskChoices(_productCategories), section: 'Product'),
          const DeskField('model', 'Model', required: true, max: 80),
          const DeskField('serialNo', 'Serial number', max: 80),
          DeskField('category', 'Problem', type: DeskFieldType.choice, required: true, options: deskChoices(_complaintCategories)),
          const DeskField('description', 'Describe the problem', type: DeskFieldType.multiline, required: true, max: 2000),
          const DeskField('customerName', 'Customer name', section: 'Customer'),
          const DeskField('mobile', 'Mobile', type: DeskFieldType.phone),
          const DeskField('serviceAddress', 'Service address', max: 300),
        ]),
  ],
);

final teamFollowupsKind = DeskKind(
  title: 'Follow-ups',
  path: '/v1/sales/followups',
  icon: Icons.checklist,
  color: EcoColors.amber,
  searchHint: 'Search distributor or note',
  dates: true,
  query: const {'sort': 'dueDate', 'order': 'asc'},
  filters: [
    DeskFilter('status', deskChoices(const ['pending', 'done', 'cancelled']), initial: 'pending'),
    const DeskFilter('overdue', [DeskChoice('true', 'Overdue only')], all: 'Any due date'),
  ],
  name: (r) => _s(r, 'distributorName'),
  subtitle: (r) => joinParts([r['employeeName'], r['notes'] ?? 'From a ${words(r['source']).toLowerCase()}']),
  status: (r) => r['status'] == 'pending' && _s(r, 'dueDate').compareTo(todayIst()) < 0 ? 'overdue' : _s(r, 'status'),
  trailing: (r) => 'Due ${inDate(r['dueDate'])}',
  createLabel: 'Add follow-up',
  createFields: [
    DeskField('distributorId', 'Distributor', type: DeskFieldType.pick, required: true, source: distributorPick),
    const DeskField('source', 'It came from', type: DeskFieldType.choice, required: true, options: [DeskChoice('call', 'A call'), DeskChoice('visit', 'A visit'), DeskChoice('lead', 'A lead')], initial: 'call'),
    DeskField('callLogId', 'Which call', type: DeskFieldType.pick, required: true, showWhen: (v) => v['source'] == 'call', source: DeskPick('/v1/sales/call-logs', label: (r) => _s(r, 'distributorName'), subtitle: (r) => joinParts([inDateTime(r['calledAt']), r['outcome']]))),
    DeskField('visitId', 'Which visit', type: DeskFieldType.pick, required: true, showWhen: (v) => v['source'] == 'visit', source: DeskPick('/v1/sales/visits', label: (r) => _s(r, 'distributorName'), subtitle: (r) => joinParts([_date(r['visitDate']), r['employeeName']]))),
    DeskField('leadId', 'Which lead', type: DeskFieldType.pick, required: true, showWhen: (v) => v['source'] == 'lead', source: DeskPick('/v1/sales/leads', label: (r) => _s(r, 'name'), subtitle: (r) => words(r['status']))),
    const DeskField('dueDate', 'Due date', type: DeskFieldType.date, required: true),
    const DeskField('notes', 'Notes', type: DeskFieldType.multiline),
  ],
  create: (c) => c.post('/v1/sales/followups'),
  empty: 'No follow-ups here',
  sections: (r) => [
    DeskSection('Follow-up', [
      DeskInfo('Due date', _date(r['dueDate'])),
      DeskInfo('Executive', r['employeeName']),
      DeskInfo('Came from', words(r['source'])),
      DeskInfo('Notes', r['notes']),
      DeskInfo('Added on', _time(r['createdAt'])),
      DeskInfo('Done on', _time(r['completedAt'])),
    ]),
  ],
  actions: [
    DeskAction('Mark done', Icons.check, (c) => c.post('/v1/sales/followups/${c.id}/complete'), main: true, when: (r, me) => r['status'] == 'pending', confirm: 'This follow-up is finished.'),
    DeskAction('Cancel follow-up', Icons.close, (c) => c.post('/v1/sales/followups/${c.id}/cancel'), when: (r, me) => r['status'] == 'pending', danger: true, confirm: 'It will not be needed any more.'),
  ],
);

final callsKind = DeskKind(
  title: 'Call log',
  path: '/v1/sales/call-logs',
  icon: Icons.phone_in_talk_outlined,
  color: EcoColors.green,
  searchHint: 'Search distributor, outcome or note',
  dates: true,
  filters: const [DeskFilter('direction', [DeskChoice('out', 'Outgoing'), DeskChoice('in', 'Incoming')])],
  name: (r) => _s(r, 'distributorName'),
  subtitle: (r) => joinParts([r['employeeName'], r['outcome'], r['notes']]),
  status: (r) => r['direction'] == 'in' ? 'incoming' : 'outgoing',
  trailing: (r) => inDateTime(r['calledAt']),
  createLabel: 'Log call',
  createFields: [
    DeskField('distributorId', 'Distributor', type: DeskFieldType.pick, required: true, source: distributorPick),
    const DeskField('direction', 'Direction', type: DeskFieldType.choice, required: true, options: [DeskChoice('out', 'Outgoing'), DeskChoice('in', 'Incoming')], initial: 'out'),
    DeskField('outcome', 'Outcome', type: DeskFieldType.choice, options: deskChoices(const ['Interested', 'Order expected', 'Call back later', 'Not reachable', 'Not interested'])),
    const DeskField('notes', 'What was discussed', type: DeskFieldType.multiline, max: 2000),
    const DeskField('nextFollowupDate', 'Next follow-up', type: DeskFieldType.date, help: 'Adds a follow-up for that day'),
  ],
  create: (c) => c.post('/v1/sales/call-logs'),
  empty: 'No calls logged',
  sections: (r) => [
    DeskSection('Call', [
      DeskInfo('When', _time(r['calledAt'])),
      DeskInfo('Direction', r['direction'] == 'in' ? 'Incoming' : 'Outgoing'),
      DeskInfo('By', r['employeeName']),
      DeskInfo('Outcome', r['outcome']),
      DeskInfo('Notes', r['notes']),
      DeskInfo('Next follow-up', _date(r['nextFollowupDate'])),
    ]),
  ],
);

// ------------------------------------------------------------------ orders and payments

bool _awaiting(Json r) => const ['submitted', 'under_review'].contains(r['status']);

/// Approved, without an invoice of any kind. [hasInvoice] is missing from an older server, which makes none.
bool _invoiceable(Json r) => const ['approved', 'processed'].contains(r['status']) && r['hasInvoice'] == false && r['externalInvoiceRef'] == null;

final ordersKind = DeskKind(
  title: 'Orders',
  path: '/v1/purchase-requests',
  icon: Icons.shopping_bag_outlined,
  color: EcoColors.blueBright,
  searchHint: 'Search order number or distributor',
  dates: true,
  filters: [DeskFilter('status', deskChoices(const ['submitted', 'under_review', 'correction_required', 'approved', 'processed', 'rejected', 'cancelled', 'draft']))],
  name: (r) => _s(r, 'distributorName'),
  subtitle: (r) => joinParts([r['requestNo'], r['totalQuantity'] == null ? null : '${r['totalQuantity']} units', _date(r['createdAt']), r['creatorName']]),
  status: (r) => _s(r, 'status'),
  trailing: (r) => r['paymentStatus'] == null ? '' : 'Payment ${words(r['paymentStatus']).toLowerCase()}',
  detail: (api, r) async {
    final both = await Future.wait([api.get('/v1/purchase-requests/${r['id']}'), api.get('/v1/purchase-requests/${r['id']}/history')]);
    return {...Json.from(both[0] as Map), 'log': _map(both[1])['statusLog']};
  },
  empty: 'No orders here',
  sections: (r) {
    final pay = _map(r['payment']), ship = _map(r['shipment']);
    return [
      DeskSection('Order', [
        DeskInfo('Order number', r['requestNo']),
        DeskInfo('Placed by', joinParts([r['creatorName'], words(r['source'])])),
        DeskInfo('Placed on', _time(r['submittedAt'] ?? r['createdAt'])),
        DeskInfo('Remarks', r['remarks']),
        DeskInfo('Order total', r['totalAmount'] == null ? null : inr(r['totalAmount'])),
        DeskInfo('Invoice', r['externalInvoiceRef']),
        DeskInfo('Reason', r['rejectionReason'], color: EcoColors.red),
      ]),
      DeskSection('Products', [
        for (final i in _list(r['items'])) DeskInfo('${i['quantity']} pcs', joinParts([_map(i['productSnapshot'])['name'], _map(i['productSnapshot'])['model']])),
      ]),
      DeskSection('Payment', [
        DeskInfo('Status', words(pay['status']), color: StatusChip.colorOf('${pay['status']}')),
        DeskInfo('Amount', pay['amount'] == null ? null : inr(pay['amount'])),
        DeskInfo('Method', '${pay['method'] ?? ''}'.length <= 4 ? '${pay['method'] ?? ''}'.toUpperCase() : words(pay['method'])),
        DeskInfo('UTR / reference', pay['utrRaw'] ?? pay['utrNormalized']),
        DeskInfo('Paid on', _date(pay['paymentDate'])),
        DeskInfo('Rejected because', pay['rejectionReason'], color: EcoColors.red),
      ]),
      DeskSection('Delivery', [
        DeskInfo('Shipment', ship['shipmentNo']),
        DeskInfo('Status', words(ship['status'])),
        DeskInfo('Transporter', joinParts([ship['transporter'], ship['vehicleNo']])),
        DeskInfo('Tracking', ship['trackingNo']),
        DeskInfo('Expected', _date(ship['expectedDate'])),
        DeskInfo('Delivered', _time(ship['deliveredAt']), color: EcoColors.green),
      ]),
    ];
  },
  extra: (context, r) {
    final pay = _map(r['payment']);
    final log = _list(r['log']);
    return [
      if (pay['proof'] != null && pay['id'] != null) PrivatePhoto(path: '/v1/payments/${pay['id']}/proof-url', label: 'Payment proof'),
      if (log.isNotEmpty) ...[
        const SectionTitle('History'),
        EcoCard(
          child: TimelineList(items: [
            for (final l in log) (title: words(l['toStatus']), subtitle: joinParts([inDateTime(l['at']), l['actorName'], l['reason']]), done: true, warn: const ['rejected', 'cancelled', 'correction_required'].contains(l['toStatus'])),
          ]),
        ),
      ],
    ];
  },
  // Approving or rejecting an order is for the Super Admin only.
  actions: [
    DeskAction('Verify payment', Icons.verified_outlined, (c) => c.post('/v1/purchase-requests/${c.id}/verify-payment'), main: true, when: (r, me) => _awaiting(r) && r['paymentStatus'] == 'pending' && me.can('payments.verify'), fields: const [DeskField('note', 'Note', max: 300)]),
    DeskAction('Reject payment', Icons.money_off, (c) => c.post('/v1/purchase-requests/${c.id}/reject-payment'), main: true, danger: true, when: (r, me) => _awaiting(r) && r['paymentStatus'] == 'pending' && me.can('payments.verify'), fields: const [DeskField('reason', 'Reason', type: DeskFieldType.multiline, required: true, max: 300)]),
    DeskAction('Mark processed', Icons.inventory_outlined, (c) => c.post('/v1/purchase-requests/${c.id}/process'), main: true, when: (r, me) => r['status'] == 'approved' && me.can('purchases.process'), fields: const [DeskField('externalInvoiceRef', 'Invoice number')]),
    DeskAction('Make invoice', Icons.receipt_long_outlined, (c) => c.post('/v1/purchase-requests/${c.id}/invoice'), when: (r, me) => _invoiceable(r) && me.can('purchases.process'), confirm: 'It is made from the prices of this order and cannot be changed afterwards. The distributor can open it in their app.'),
    DeskAction('Cancel order', Icons.cancel_outlined, (c) => c.post('/v1/purchase-requests/${c.id}/cancel'),
        danger: true,
        when: (r, me) => const ['draft', 'submitted', 'under_review', 'correction_required'].contains(r['status']) && (me.can('purchases.review') || (me.can('purchases.create') && r['creatorUserId'] == me.id)),
        fields: const [DeskField('reason', 'Reason', type: DeskFieldType.multiline, max: 300)]),
  ],
);

final paymentsKind = DeskKind(
  title: 'Payments to verify',
  path: '/v1/payments/verification-queue',
  icon: Icons.account_balance_wallet_outlined,
  color: EcoColors.green,
  searchHint: 'Search order, distributor or UTR',
  filters: [DeskFilter('status', deskChoices(const ['pending', 'verified', 'rejected', 'duplicate']), initial: 'pending')],
  name: (r) => _s(r, 'distributorName'),
  subtitle: (r) => joinParts([r['requestNo'], '${r['method'] ?? ''}'.toUpperCase().replaceAll('_', ' '), r['utrRaw'] ?? r['utrNormalized']]),
  status: (r) => _s(r, 'status'),
  trailing: (r) => inr(r['amount']),
  empty: 'No payments waiting',
  sections: (r) => [
    DeskSection('Payment', [
      DeskInfo('Amount', inr(r['amount'])),
      DeskInfo('Method', '${r['method'] ?? ''}'.toUpperCase().replaceAll('_', ' ')),
      DeskInfo('UTR / reference', r['utrRaw'] ?? r['utrNormalized']),
      DeskInfo('Paid on', _date(r['paymentDate'])),
      DeskInfo('Sent by', joinParts([r['creatorName'], _time(r['createdAt'])])),
      DeskInfo('Order', r['requestNo']),
      DeskInfo('Rejected because', r['rejectionReason'], color: EcoColors.red),
    ]),
  ],
  extra: (context, r) => [
    if (r['utrAlreadyVerified'] == true)
      const _Note(Icons.warning_amber_rounded, 'This UTR was already verified on another order. Check it before you accept it.', color: EcoColors.red)
    else if ((r['duplicateCount'] as num? ?? 0) > 0)
      _Note(Icons.warning_amber_rounded, 'The same UTR was sent ${r['duplicateCount']} more time(s).', color: EcoColors.amber),
    PrivatePhoto(path: '/v1/payments/${r['id']}/proof-url', label: 'Payment proof'),
  ],
  actions: [
    DeskAction('Verify', Icons.verified_outlined, (c) => c.post('/v1/purchase-requests/${c.row['requestId']}/verify-payment'), main: true, when: (r, me) => r['status'] == 'pending' && r['utrAlreadyVerified'] != true, fields: const [DeskField('note', 'Note', max: 300)], note: (r) => 'Check that ${inr(r['amount'])} is in the bank account first.'),
    DeskAction('Reject', Icons.close, (c) => c.post('/v1/purchase-requests/${c.row['requestId']}/reject-payment'), main: true, danger: true, when: (r, me) => r['status'] == 'pending', fields: const [DeskField('reason', 'Reason', type: DeskFieldType.multiline, required: true, max: 300)]),
  ],
);

// ------------------------------------------------------------------ service

final customersKind = DeskKind(
  title: 'Customers',
  path: '/v1/customers',
  icon: Icons.people_outline,
  searchHint: 'Search name, mobile or email',
  figures: (s) => [_figure('Total', s['total'], EcoColors.blue), _figure('With products', s['withProducts'], EcoColors.green), _figure('With complaints', s['withComplaints'], EcoColors.orange)],
  name: (r) => _s(r, 'name'),
  subtitle: (r) => joinParts([r['mobile'], r['city']]),
  status: (r) => r['mobileVerified'] == true ? 'verified' : null,
  trailing: (r) => '${_count(r['productCount'], 'product')} · ${_count(r['complaintCount'], 'complaint')}',
  empty: 'No customers yet',
  sections: (r) => [
    DeskSection('Contact', [
      DeskInfo('Mobile', r['mobile'], phone: true),
      DeskInfo('Email', r['email']),
      DeskInfo('City', joinParts([r['city'], r['state']]).replaceAll(' · ', ', ')),
      DeskInfo('Customer since', _date(r['createdAt'])),
    ]),
  ],
  extra: (context, r) => [
    DeskRelated(title: 'Products', load: (api) => api.page('/v1/customer-products', query: {'customerId': r['id'], 'limit': 20}), empty: 'No products registered', line: (p) => (title: '${words(p['category'])} ${_s(p, 'model')}', subtitle: joinParts([p['serialNo'], if (p['purchaseDate'] != null) 'Bought ${inDate(p['purchaseDate'])}', warrantyTime(p, inDate)]), status: warrantyTag(p), kind: warrantyKind)),
    DeskRelated(title: 'Complaints', load: (api) => api.page('/v1/complaints', query: {'customerId': r['id'], 'limit': 20}), empty: 'No complaints', line: (c) => (title: _s(c, 'complaintNo'), subtitle: joinParts([words(c['category']), inDate(c['createdAt'])]), status: _s(c, 'status'), kind: null)),
  ],
);

/// Only a product that is covered has an end date.
bool _covered(Json values) => values['status'] == 'eligible';

final warrantyKind = DeskKind(
  title: 'Warranty checks',
  path: '/v1/customer-products',
  icon: Icons.shield_outlined,
  color: EcoColors.teal,
  searchHint: 'Search customer, model or serial number',
  filters: [DeskFilter('list', [for (final l in warrantyLists) DeskChoice(l.$1, l.$2)], initial: 'pending', query: warrantyQuery)],
  name: (r) => '${words(r['category'])} ${_s(r, 'model')}',
  subtitle: (r) => joinParts([r['customerName'], r['serialNo'], if (r['purchaseDate'] != null) 'Bought ${inDate(r['purchaseDate'])}']),
  status: warrantyTag,
  trailing: (r) => warrantyTime(r, inDate),
  empty: 'No products here',
  sections: (r) => [
    DeskSection('Product', [
      DeskInfo('Customer', r['customerName']),
      DeskInfo('Model', r['model']),
      DeskInfo('Serial number', r['serialNo']),
      DeskInfo('Bought on', _date(r['purchaseDate'])),
      DeskInfo('Registered on', _time(r['createdAt'])),
    ]),
    DeskSection('Warranty', [
      DeskInfo('Now', joinParts([words(warrantyTag(r)), warrantyTime(r, inDate)])),
      DeskInfo('Checked on', _time(r['warrantyReviewedAt'])),
      DeskInfo('Note', r['warrantyNote']),
    ]),
  ],
  extra: (context, r) => [
    if (_s(r, 'proofKey').isNotEmpty) PrivatePhoto.file(_s(r, 'proofKey'), label: 'Bill or warranty card') else const _Note(Icons.receipt_long_outlined, 'The customer did not add a bill or warranty card.'),
  ],
  actions: [
    DeskAction('Set warranty', Icons.fact_check_outlined, (c) => c.post('/v1/customer-products/${c.id}/warranty'), main: true, when: (r, me) => me.can('customers.manage'), fields: const [
      DeskField('status', 'Is it under warranty?', type: DeskFieldType.choice, required: true, options: [DeskChoice('eligible', 'Yes, under warranty'), DeskChoice('not_eligible', 'No, out of warranty')]),
      DeskField('purchaseDate', 'Purchase date on the bill', type: DeskFieldType.date),
      DeskField('warrantyEndDate', 'Warranty ends', type: DeskFieldType.date, showWhen: _covered, help: "Leave empty to use the model's warranty period from the purchase date."),
      DeskField('note', 'Note to the customer', type: DeskFieldType.multiline, max: 500),
    ], start: (r) => {'purchaseDate': r['purchaseDate']}),
  ],
);

// ------------------------------------------------------------------ shared parts

/// Rows that belong to a record, loaded under its details.
class DeskRelated extends StatefulWidget {
  const DeskRelated({super.key, required this.title, required this.load, required this.line, required this.empty});

  final String title;
  final Future<Paged> Function(ApiClient api) load;
  final ({String title, String subtitle, String status, DeskKind? kind}) Function(Json row) line;
  final String empty;

  @override
  State<DeskRelated> createState() => _DeskRelatedState();
}

class _DeskRelatedState extends State<DeskRelated> {
  late final _rows = widget.load(context.ecoApi);

  @override
  Widget build(BuildContext context) => FutureBuilder<Paged>(
        future: _rows,
        builder: (context, snap) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionTitle(widget.title),
          if (snap.connectionState != ConnectionState.done)
            const SkeletonList(rows: 1, inList: true, picture: false, radius: 16, gap: 6, padding: EdgeInsets.only(top: 6))
          else if (snap.hasError)
            _Note(Icons.cloud_off, '${snap.error}')
          else if (snap.data!.items.isEmpty)
            _Note(Icons.inbox_outlined, widget.empty)
          else
            for (final row in snap.data!.items) _row(context, row),
        ]),
      );

  Widget _row(BuildContext context, Json row) {
    final l = widget.line(row);
    return EcoCard(
      onTap: l.kind == null ? null : () => context.openDesk<void>(DeskRecordScreen(kind: l.kind!, row: row)),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(l.title, style: const TextStyle(fontWeight: FontWeight.w700)), Text(l.subtitle, style: const TextStyle(color: EcoColors.muted, fontSize: 13))])),
        StatusChip(l.status),
      ]),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.icon, this.text, {this.color = EcoColors.muted});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [Icon(icon, size: 20, color: color), const SizedBox(width: 10), Expanded(child: Text(text, style: TextStyle(color: color == EcoColors.muted ? EcoColors.muted : color, fontWeight: FontWeight.w600, fontSize: 13)))]),
      );
}

String _count(Object? n, String what) => '${n ?? 0} $what${n == 1 ? '' : 's'}';
