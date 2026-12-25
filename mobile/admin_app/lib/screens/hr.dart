import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/form.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';
import 'business.dart';
import 'maps.dart';

String _s(Json r, String key) => '${r[key] ?? ''}';
String _join(List<Object?> parts) => parts.where((p) => p != null && '$p'.isNotEmpty && '$p' != '—').join(' · ');

// ------------------------------------------------------------------ employees

List<String> employeeRoles(bool pharma) => pharma
    ? ['admin', 'nsm', 'zsm', 'rsm', 'asm', 'mr', 'hr']
    : ['admin', 'sales_manager', 'tele_sales', 'field_sales', 'support_manager', 'field_support', 'logistics', 'hr'];

const _weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

List<Field> _employeeFields(bool pharma) => [
      const Field('name', 'Full name', required: true),
      const Field('mobile', 'Mobile', type: FieldType.phone, required: true),
      const Field('email', 'Email', type: FieldType.email),
      Field('roleCode', 'Role', type: FieldType.choice, required: true, options: choices(employeeRoles(pharma))),
      Field('managerId', 'Manager', type: FieldType.pick, source: employeePick),
      const Field('designation', 'Designation'),
      const Field('department', 'Department'),
      const Field('joiningDate', 'Joining date', type: FieldType.date),
      const Field('fixedSalary', 'Monthly salary (₹)', type: FieldType.number),
      Field('weeklyOff', 'Weekly off', type: FieldType.multi, options: choices(_weekdays)),
      const Field('address', 'Address', type: FieldType.multiline),
    ];

/// [canAdd]: the menu's list has the add button; the Team tab is a plain list.
Resource employeesResource({bool pharma = false, bool canAdd = false}) => Resource(
      title: 'Employees',
      path: '/v1/employees',
      icon: Icons.badge_outlined,
      name: (r) => _s(r, 'name'),
      subtitle: (r) => _join([words(r['role']), r['mobile'], r['employeeCode']]),
      status: (r) => r['isActive'] == false ? 'inactive' : 'active',
      trailing: (r) => _s(r, 'department'),
      createLabel: 'Add employee',
      createFields: [
        ..._employeeFields(pharma),
        const Field('employeeCode', 'Employee code'),
        const Field('password', 'Password', type: FieldType.password, help: '4 to 6 characters. Leave empty for a temporary password'),
      ],
      create: canAdd ? (api, v) => api.post('/v1/employees', body: v) : null,
      detail: (api, r) => api.getMap('/v1/employees/${r['id']}'),
      actions: [
        RecordAction('Edit', Icons.edit_outlined, (api, r, v) => api.patch('/v1/employees/${r['id']}', v), fields: _employeeFields(pharma), row: (r) => {...r, 'roleCode': r['role']}),
        RecordAction('Reset password', Icons.lock_reset, (api, r, v) => api.post('/v1/employees/${r['id']}/reset-password'), confirmText: 'Create a new temporary password for this employee?'),
        RecordAction('Deactivate', Icons.person_off_outlined, (api, r, v) => api.post('/v1/employees/${r['id']}/deactivate', body: v), when: (r) => r['isActive'] != false, danger: true, fields: const [Field('reason', 'Reason')], row: (_) => {}),
        RecordAction('Activate', Icons.how_to_reg_outlined, (api, r, v) => api.post('/v1/employees/${r['id']}/activate'), when: (r) => r['isActive'] == false),
      ],
    );

// ------------------------------------------------------------------ attendance

Resource hrAttendanceResource() => Resource(
      title: 'Staff attendance',
      path: '/v1/attendance',
      icon: Icons.event_available_outlined,
      color: AppColors.green,
      searchable: false,
      name: (r) => _s(r, 'agentName'),
      subtitle: (r) => _join([day(r['date']), r['checkInTime'] == null ? null : 'In ${dateTime(r['checkInTime']).split(', ').last}', r['checkOutTime'] == null ? null : 'Out ${dateTime(r['checkOutTime']).split(', ').last}']),
      status: (r) => r['status'],
      trailing: (r) => _s(r, 'formattedWorkingHours'),
      actions: [
        RecordAction('Correct attendance', Icons.edit_calendar_outlined, (api, r, v) => api.post('/v1/attendance/corrections', body: {'attendanceId': r['id'], ...v}), fields: [
          const Field('checkInTime', 'Check-in time', type: FieldType.dateTime),
          const Field('checkOutTime', 'Check-out time', type: FieldType.dateTime),
          Field('status', 'Status', type: FieldType.choice, options: choices(['checked_in', 'checked_out', 'present', 'half_day', 'absent'])),
          const Field('notes', 'Notes'),
          const Field('reason', 'Reason for the correction', required: true),
        ]),
      ],
      extra: (context, r) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: OutlinedButton.icon(
          onPressed: () => push(context, RouteMapScreen(title: '${r['agentName']} · ${day(r['date'])}', load: (api) => api.getMap('/v1/attendance/${r['id']}/route'))),
          icon: const Icon(Icons.route),
          label: const Text('View route on map'),
        ),
      ),
    );

// ------------------------------------------------------------------ expenses

Resource expensesResource() => Resource(
      title: 'Expenses',
      path: '/v1/expenses',
      icon: Icons.receipt_long_outlined,
      color: AppColors.amber,
      searchable: false,
      name: (r) => _s(r, 'employeeName'),
      subtitle: (r) => _join([words(r['category']), day(r['expenseDate']), r['description']]),
      status: (r) => r['status'],
      trailing: (r) => money(r['amount']),
      filters: [ListFilter('status', 'Statuses', choices(['submitted', 'approved', 'rejected', 'reimbursed']), initial: 'submitted')],
      actions: [
        RecordAction('Approve', Icons.check_circle_outline, (api, r, v) => api.post('/v1/expenses/${r['id']}/approve', body: v), when: (r) => r['status'] == 'submitted', fields: const [
          Field('approvedAmount', 'Approved amount (₹)', type: FieldType.number, help: 'Leave empty to approve the full amount'),
          Field('reason', 'Reason'),
        ], row: (_) => {}),
        RecordAction('Reject', Icons.thumb_down_outlined, (api, r, v) => api.post('/v1/expenses/${r['id']}/reject', body: v), when: (r) => r['status'] == 'submitted', danger: true, fields: const [Field('reason', 'Reason', required: true)], row: (_) => {}),
        RecordAction('Reimbursed', Icons.payments_outlined, (api, r, v) => api.post('/v1/expenses/${r['id']}/reimburse', body: v), when: (r) => r['status'] == 'approved', fields: const [Field('reference', 'Payment reference')], row: (_) => {}),
      ],
    );

// ------------------------------------------------------------------ leave & holidays

Resource leavesResource() => Resource(
      title: 'Leave requests',
      path: '/v1/leaves',
      icon: Icons.beach_access_outlined,
      color: AppColors.accent,
      searchable: false,
      name: (r) => _s(r, 'employeeName'),
      subtitle: (r) => _join([words(r['leaveType']), r['fromDate'] == r['toDate'] ? day(r['fromDate']) : '${day(r['fromDate'])} – ${day(r['toDate'])}', r['reason']]),
      status: (r) => r['status'],
      filters: [ListFilter('status', 'Statuses', choices(['pending', 'approved', 'rejected', 'cancelled']), initial: 'pending')],
      actions: [
        RecordAction('Approve', Icons.check_circle_outline, (api, r, v) => api.post('/v1/leaves/${r['id']}/approve', body: v), when: (r) => r['status'] == 'pending', fields: const [Field('note', 'Note')], row: (_) => {}),
        RecordAction('Reject', Icons.thumb_down_outlined, (api, r, v) => api.post('/v1/leaves/${r['id']}/reject', body: v), when: (r) => r['status'] == 'pending', danger: true, fields: const [Field('note', 'Reason', required: true)], row: (_) => {}),
        RecordAction('Send message', Icons.chat_bubble_outline, (api, r, v) => api.post('/v1/leaves/${r['id']}/message', body: v), fields: const [Field('message', 'Message', type: FieldType.multiline, required: true)], row: (_) => {}),
      ],
      detail: (api, r) async => {'messages': await api.getList('/v1/leaves/${r['id']}/messages')},
    );

const _holidayFields = [
  Field('name', 'Holiday', required: true),
  Field('holidayDate', 'Date', type: FieldType.date, required: true),
  Field('isOptional', 'Optional holiday', type: FieldType.toggle),
];

Resource holidaysResource() => Resource(
      title: 'Holidays',
      path: '/v1/holidays',
      icon: Icons.celebration_outlined,
      color: AppColors.pink,
      paged: false,
      name: (r) => _s(r, 'name'),
      subtitle: (r) => day(r['holidayDate']),
      status: (r) => r['isOptional'] == true ? 'optional' : null,
      createLabel: 'Add holiday',
      createFields: _holidayFields,
      create: (api, v) => api.post('/v1/holidays', body: v),
      actions: [
        RecordAction('Edit', Icons.edit_outlined, (api, r, v) => api.patch('/v1/holidays/${r['id']}', {'isOptional': false, ...v}), fields: _holidayFields),
        RecordAction('Delete', Icons.delete_outline, (api, r, v) => api.delete('/v1/holidays/${r['id']}'), danger: true, closes: true, confirmText: 'Delete this holiday?'),
      ],
    );

// ------------------------------------------------------------------ payroll

Resource payrollResource() => Resource(
      title: 'Payroll',
      path: '/v1/payroll',
      icon: Icons.account_balance_outlined,
      color: AppColors.violet,
      searchable: false,
      name: (r) => _s(r, 'employeeName'),
      subtitle: (r) => _join([monthName(r['month']), r['employeeCode'], r['payableDays'] == null ? null : '${r['payableDays']} payable days']),
      status: (r) => r['status'],
      trailing: (r) => money(r['netPayable']),
      filters: [ListFilter('status', 'Statuses', choices(['draft', 'approved', 'finalized']))],
      listActions: [
        RecordAction('Generate payroll', Icons.calculate_outlined, (api, r, v) => api.post('/v1/payroll/generate', query: {'month': v['month']}), fields: const [Field('month', 'Month', type: FieldType.month, required: true)]),
      ],
      actions: [
        RecordAction('Adjust', Icons.tune, (api, r, v) => api.patch('/v1/payroll/${r['id']}/adjustment', v), when: (r) => r['status'] == 'draft', fields: const [
          Field('adjustments', 'Adjustment (₹, minus to deduct)', type: FieldType.number, required: true),
          Field('note', 'Note'),
        ], row: (r) => {'adjustments': r['adjustments'], 'note': r['adjustmentNote']}),
        RecordAction('Approve', Icons.check_circle_outline, (api, r, v) => api.post('/v1/payroll/${r['id']}/approve'), when: (r) => r['status'] == 'draft', confirmText: 'Approve this salary?'),
        RecordAction('Finalize', Icons.lock_outline, (api, r, v) => api.post('/v1/payroll/${r['id']}/finalize'), when: (r) => r['status'] == 'approved', confirmText: 'A finalized salary cannot be changed.'),
      ],
    );
