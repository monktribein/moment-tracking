import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/form.dart';
import '../ui/resource.dart';
import 'business.dart';

/// Pharma edition: masters, field visits, daily call reports and tour plans.

String _s(Json r, String key) => '${r[key] ?? ''}';
String _join(List<Object?> parts) => parts.where((p) => p != null && '$p'.isNotEmpty && '$p' != '—').join(' · ');

const _stockistKinds = ['stockist', 'super_stockist', 'distributor', 'cnf'];
const _dosageForms = ['tablet', 'capsule', 'syrup', 'suspension', 'injection', 'ointment', 'cream', 'gel', 'drops', 'powder', 'sachet', 'inhaler', 'spray', 'other'];

List<Field> get _place => [
      const Field('address', 'Address', type: FieldType.multiline),
      const Field('city', 'City'),
      const Field('state', 'State'),
      const Field('pin', 'PIN code'),
      Field('assignedEmployeeId', 'Assigned to', type: FieldType.pick, source: employeePick),
      const Field('notes', 'Notes', type: FieldType.multiline),
    ];

/// A doctor / chemist / stockist / product master: list, add and edit.
Resource _master({
  required String title,
  required String path,
  required IconData icon,
  required Color color,
  required String Function(Json) name,
  required String Function(Json) subtitle,
  required List<Field> fields,
  required String addLabel,
}) =>
    Resource(
      title: title,
      path: path,
      icon: icon,
      color: color,
      name: name,
      subtitle: subtitle,
      status: (r) => r['isActive'] == false ? 'inactive' : 'active',
      createLabel: addLabel,
      createFields: fields,
      create: (api, v) => api.post(path, body: v),
      actions: [
        RecordAction('Edit', Icons.edit_outlined, (api, r, v) => api.put('$path/${r['id']}', v), fields: fields),
        RecordAction('Deactivate', Icons.block, (api, r, v) => api.put('$path/${r['id']}', {'isActive': false}), when: (r) => r['isActive'] != false, danger: true, confirmText: 'Deactivate this record?'),
        RecordAction('Activate', Icons.check_circle_outline, (api, r, v) => api.put('$path/${r['id']}', {'isActive': true}), when: (r) => r['isActive'] == false),
      ],
    );

Resource doctorsResource() => _master(
      title: 'Doctors',
      path: '/v1/pharma/doctors',
      icon: Icons.medical_services_outlined,
      color: AppColors.blue,
      name: (r) => _s(r, 'name'),
      subtitle: (r) => _join([r['specialization'], r['clinicName'], r['city']]),
      addLabel: 'Add doctor',
      fields: [
        const Field('name', 'Doctor name', required: true),
        const Field('qualification', 'Qualification'),
        const Field('specialization', 'Specialization'),
        const Field('clinicName', 'Clinic / hospital'),
        const Field('registrationNo', 'Registration number'),
        const Field('mobile', 'Mobile', type: FieldType.phone),
        const Field('email', 'Email', type: FieldType.email),
        const Field('category', 'Class (A/B/C)'),
        const Field('visitsPerMonth', 'Planned visits per month', type: FieldType.number),
        const Field('preferredTime', 'Preferred time'),
        ..._place,
      ],
    );

Resource chemistsResource() => _master(
      title: 'Chemists',
      path: '/v1/pharma/chemists',
      icon: Icons.local_pharmacy_outlined,
      color: AppColors.green,
      name: (r) => _s(r, 'firmName'),
      subtitle: (r) => _join([r['contactPerson'], r['mobile'], r['city']]),
      addLabel: 'Add chemist',
      fields: [
        const Field('firmName', 'Shop name', required: true),
        const Field('contactPerson', 'Contact person'),
        const Field('mobile', 'Mobile', type: FieldType.phone),
        const Field('email', 'Email', type: FieldType.email),
        const Field('drugLicenceNo', 'Drug licence number'),
        const Field('gstin', 'GSTIN'),
        const Field('category', 'Class (A/B/C)'),
        Field('stockistId', 'Supplied by', type: FieldType.pick, source: PickSource('/v1/pharma/stockists', label: (r) => _s(r, 'firmName'))),
        ..._place,
      ],
    );

Resource stockistsResource() => _master(
      title: 'Stockists',
      path: '/v1/pharma/stockists',
      icon: Icons.warehouse_outlined,
      color: AppColors.violet,
      name: (r) => _s(r, 'firmName'),
      subtitle: (r) => _join([words(r['kind']), r['contactPerson'], r['city']]),
      addLabel: 'Add stockist',
      fields: [
        const Field('firmName', 'Firm name', required: true),
        Field('kind', 'Type', type: FieldType.choice, options: choices(_stockistKinds)),
        const Field('contactPerson', 'Contact person'),
        const Field('mobile', 'Mobile', type: FieldType.phone),
        const Field('email', 'Email', type: FieldType.email),
        const Field('gstin', 'GSTIN'),
        const Field('drugLicenceNo', 'Drug licence number'),
        const Field('territory', 'Territory'),
        ..._place,
      ],
    );

Resource pharmaProductsResource() => _master(
      title: 'Pharma products',
      path: '/v1/pharma/products',
      icon: Icons.medication_outlined,
      color: AppColors.pink,
      name: (r) => _s(r, 'name'),
      subtitle: (r) => _join([r['composition'], r['strength'], r['packSize']]),
      addLabel: 'Add product',
      fields: [
        const Field('productCode', 'Product code', required: true),
        const Field('name', 'Brand name', required: true),
        const Field('composition', 'Composition'),
        const Field('strength', 'Strength'),
        Field('dosageForm', 'Dosage form', type: FieldType.choice, options: choices(_dosageForms)),
        const Field('therapeuticCategory', 'Therapeutic category'),
        const Field('packSize', 'Pack size'),
        const Field('mrp', 'MRP (₹)', type: FieldType.number),
        const Field('ptr', 'PTR (₹)', type: FieldType.number),
        const Field('description', 'Description', type: FieldType.multiline),
      ],
    );

Resource pharmaVisitsResource() => Resource(
      title: 'Field visits',
      path: '/v1/pharma/visits',
      icon: Icons.pin_drop_outlined,
      color: AppColors.accent,
      searchable: false,
      name: (r) => _s(r, 'partyName'),
      subtitle: (r) => _join([words(r['partyType']), r['employeeName'], r['partyCity']]),
      trailing: (r) => dateTime(r['checkinAt']),
      detail: (api, r) => api.getMap('/v1/pharma/visits/${r['id']}'),
    );

List<RecordAction> _review(String path) => [
      RecordAction('Approve', Icons.check_circle_outline, (api, r, v) => api.post('$path/${r['id']}/approve', body: v), when: (r) => r['status'] == 'submitted', fields: const [Field('note', 'Note')], row: (_) => {}),
      RecordAction('Reject', Icons.thumb_down_outlined, (api, r, v) => api.post('$path/${r['id']}/reject', body: v), when: (r) => r['status'] == 'submitted', danger: true, fields: const [Field('note', 'Reason', required: true)], row: (_) => {}),
    ];

Resource dcrResource() => Resource(
      title: 'Daily Call Reports',
      path: '/v1/pharma/dcr',
      icon: Icons.assignment_turned_in_outlined,
      searchable: false,
      name: (r) => _s(r, 'employeeName'),
      subtitle: (r) => _join([day(r['reportDate']), words(r['workType']), r['area']]),
      status: (r) => r['status'],
      trailing: (r) => '${r['doctorCalls'] ?? 0} Dr · ${r['chemistCalls'] ?? 0} Ch · ${r['stockistCalls'] ?? 0} St',
      filters: [ListFilter('status', 'Statuses', choices(['submitted', 'approved', 'rejected']), initial: 'submitted')],
      actions: _review('/v1/pharma/dcr'),
    );

Resource tourPlansResource() => Resource(
      title: 'Tour plans',
      path: '/v1/pharma/tour-plans',
      icon: Icons.map_outlined,
      color: AppColors.amber,
      searchable: false,
      name: (r) => _s(r, 'employeeName'),
      subtitle: (r) => _join([r['month'], r['employeeCode']]),
      status: (r) => r['status'],
      filters: [ListFilter('status', 'Statuses', choices(['draft', 'submitted', 'approved', 'rejected']))],
      detail: (api, r) => api.getMap('/v1/pharma/tour-plans/${r['id']}'),
      actions: _review('/v1/pharma/tour-plans'),
    );
