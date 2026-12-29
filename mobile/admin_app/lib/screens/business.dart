import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/form.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';

/// Eco Sor business modules: sales, orders and payments, service.

String _s(Json r, String key) => '${r[key] ?? ''}';
String _join(List<Object?> parts) => parts.where((p) => p != null && '$p'.isNotEmpty && '$p' != '—').join(' · ');

const complaintCategories = [
  'inverter_not_working', 'inverter_error_code', 'inverter_power_or_charging', 'inverter_noise_or_heating',
  'battery_not_charging', 'battery_low_backup', 'battery_leakage_or_damage', 'installation_or_wiring', 'other',
];
const _productCategories = ['inverter', 'battery'];
const _paymentMethods = ['upi', 'neft', 'rtgs', 'imps', 'bank_transfer', 'cheque', 'cash'];
const _leadStatuses = ['pending', 'approved', 'rejected', 'converted'];
const _interests = ['Interested', 'Not Interested', 'Follow-up Required'];

// ------------------------------------------------------------------ pickers

final employeePick = PickSource('/v1/employees', label: (r) => _s(r, 'name'), subtitle: (r) => _join([words(r['role']), r['employeeCode']]));
PickSource employeesOfRole(String role) => PickSource('/v1/employees', query: {'role': role}, label: (r) => _s(r, 'name'), subtitle: (r) => _s(r, 'employeeCode'));
final distributorPick = PickSource('/v1/distributors', label: (r) => _s(r, 'firmName'), subtitle: (r) => _join([r['distributorCode'], r['city']]));
final productPick = PickSource('/v1/products', label: (r) => _s(r, 'name'), subtitle: (r) => _join([r['model'], r['sku']]));

// ------------------------------------------------------------------ products

List<Field> get _productFields => const [
      Field('name', 'Product name', required: true),
      Field('category', 'Category', type: FieldType.choice, required: true, options: [Choice('inverter'), Choice('battery')]),
      Field('model', 'Model', required: true),
      Field('sku', 'SKU', required: true),
      Field('warrantyMonths', 'Warranty (months)', type: FieldType.number, help: 'A customer who claims within 30 days of buying gets this automatically.'),
      Field('description', 'Description', type: FieldType.multiline),
    ];

Resource productsResource() => Resource(
      title: 'Products',
      path: '/v1/products',
      icon: Icons.inventory_2_outlined,
      color: AppColors.violet,
      name: (r) => _s(r, 'name'),
      subtitle: (r) => _join([words(r['category']), r['model'], r['sku']]),
      status: (r) => r['isActive'] == false ? 'inactive' : 'active',
      filters: [ListFilter('category', 'Categories', choices(_productCategories))],
      createLabel: 'Add product',
      createFields: [const Field('productCode', 'Product code', help: 'Leave empty to generate one'), ..._productFields],
      create: (api, v) => api.post('/v1/products', body: v),
      detail: (api, r) => api.getMap('/v1/products/${r['id']}'),
      actions: [
        RecordAction('Edit', Icons.edit_outlined, (api, r, v) {
          // Emptied in the form: the product has no warranty period any more.
          final noWarranty = r['warrantyMonths'] != null && v['warrantyMonths'] == null;
          return api.patch('/v1/products/${r['id']}', {...v, if (noWarranty) 'warrantyMonths': null});
        }, fields: _productFields),
        RecordAction('Upload photo', Icons.add_a_photo_outlined, (api, r, v) {
          final file = v['photo'] as Picked;
          return api.upload('/v1/products/${r['id']}/image', bytes: file.bytes, filename: file.name);
        }, fields: const [Field('photo', 'Photo', type: FieldType.image, required: true)]),
        RecordAction('Deactivate', Icons.block, (api, r, v) => api.patch('/v1/products/${r['id']}/active', {'isActive': false}), when: (r) => r['isActive'] != false, danger: true, confirmText: 'Stop selling this product?'),
        RecordAction('Activate', Icons.check_circle_outline, (api, r, v) => api.patch('/v1/products/${r['id']}/active', {'isActive': true}), when: (r) => r['isActive'] == false),
      ],
    );

// ------------------------------------------------------------------ distributors

const _distributorFields = [
  Field('firmName', 'Firm name', required: true),
  Field('contactPerson', 'Contact person', required: true),
  Field('mobile', 'Mobile', type: FieldType.phone, required: true),
  Field('altMobile', 'Alternate mobile', type: FieldType.phone),
  Field('email', 'Email', type: FieldType.email),
  Field('gstin', 'GSTIN', help: '15 letters/digits'),
  Field('address', 'Address', type: FieldType.multiline),
  Field('city', 'City'),
  Field('state', 'State'),
  Field('pin', 'PIN code', type: FieldType.number),
  Field('termsAndConditions', 'Terms and conditions', type: FieldType.multiline),
  Field('remarks', 'Remarks', type: FieldType.multiline),
];

/// The PIN is digits but the server wants it as text.
Json _pinAsText(Json v) => {...v, if (v['pin'] != null) 'pin': '${v['pin']}'};

Resource distributorsResource() => Resource(
      title: 'Distributors',
      path: '/v1/distributors',
      icon: Icons.storefront_outlined,
      color: AppColors.accent,
      name: (r) => _s(r, 'firmName'),
      subtitle: (r) => _join([r['contactPerson'], r['city'], r['distributorCode']]),
      status: (r) => r['isActive'] == false ? 'inactive' : 'active',
      trailing: (r) => _s(r, 'executiveName'),
      createLabel: 'Add distributor',
      createFields: [
        const Field('distributorCode', 'Distributor code', help: 'Leave empty to generate one'),
        ..._distributorFields,
        Field('assignedExecutiveId', 'Sales executive', type: FieldType.pick, source: employeePick),
      ],
      create: (api, v) => api.post('/v1/distributors', body: _pinAsText(v)),
      detail: (api, r) => api.getMap('/v1/distributors/${r['id']}'),
      actions: [
        RecordAction('Edit', Icons.edit_outlined, (api, r, v) => api.patch('/v1/distributors/${r['id']}', _pinAsText(v)), fields: _distributorFields),
        RecordAction('Assign executive', Icons.person_add_alt, (api, r, v) => api.post('/v1/distributors/${r['id']}/assign', body: v), fields: [
          Field('employeeId', 'Sales executive', type: FieldType.pick, required: true, source: employeePick),
          const Field('reason', 'Reason'),
        ], row: (_) => {}),
        RecordAction('Give portal login', Icons.vpn_key_outlined, (api, r, v) => api.post('/v1/distributors/${r['id']}/portal-access', body: {'enabled': true}), when: (r) => r['portalAccess'] != true, confirmText: 'Create a portal login for this distributor?'),
        RecordAction('Remove portal login', Icons.lock_outline, (api, r, v) => api.post('/v1/distributors/${r['id']}/portal-access', body: {'enabled': false}), when: (r) => r['portalAccess'] == true, danger: true, confirmText: 'The distributor will no longer be able to sign in.'),
        RecordAction('Deactivate', Icons.block, (api, r, v) => api.patch('/v1/distributors/${r['id']}', {'isActive': false}), when: (r) => r['isActive'] != false, danger: true, confirmText: 'Deactivate this distributor?'),
        RecordAction('Activate', Icons.check_circle_outline, (api, r, v) => api.patch('/v1/distributors/${r['id']}', {'isActive': true}), when: (r) => r['isActive'] == false),
      ],
      listActions: [
        RecordAction('Import from CSV', Icons.upload_file, (api, r, v) async {
          final file = v['file'] as Picked;
          final dryRun = v['dryRun'] == true;
          final res = await api.upload('/v1/distributors/import', bytes: file.bytes, filename: file.name, query: {'dryRun': dryRun});
          // A check-only run keeps the form open and shows the result.
          if (dryRun) throw ApiException('Check finished, nothing saved: $res');
          return res;
        }, fields: const [
          Field('file', 'CSV file', type: FieldType.file, required: true),
          Field('dryRun', 'Only check, do not save', type: FieldType.toggle, initial: true),
        ]),
      ],
      extra: (context, r) => _HistorySection('/v1/distributors/${r['id']}/history'),
    );

/// A record's history endpoint, shown under its details.
class _HistorySection extends StatelessWidget {
  const _HistorySection(this.path);

  final String path;

  @override
  Widget build(BuildContext context) => FutureBuilder<Object?>(
        future: context.api.get(path),
        builder: (context, snap) {
          final data = snap.data;
          if (data == null) return const SizedBox.shrink();
          final map = data is Map ? Json.from(data) : <String, dynamic>{'history': data};
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: detailSections(context, map, title: 'History'));
        },
      );
}

// ------------------------------------------------------------------ sales

Resource visitsResource() => Resource(
      title: 'Sales visits',
      path: '/v1/sales/visits',
      icon: Icons.place_outlined,
      color: AppColors.blue,
      searchable: false,
      name: (r) => _s(r, 'distributorName'),
      subtitle: (r) => _join([r['employeeName'], r['purpose']]),
      status: (r) => r['status'],
      trailing: (r) => day(r['visitDate']),
      filters: [ListFilter('status', 'Statuses', choices(['scheduled', 'checked_in', 'report_submitted', 'completed', 'cancelled', 'rescheduled']))],
      createLabel: 'Plan visit',
      createFields: [
        Field('distributorId', 'Distributor', type: FieldType.pick, required: true, source: distributorPick),
        Field('employeeId', 'Executive', type: FieldType.pick, required: true, source: employeePick),
        const Field('visitDate', 'Visit date', type: FieldType.date, required: true),
        const Field('purpose', 'Purpose'),
        Field('priority', 'Priority', type: FieldType.choice, options: choices(['low', 'normal', 'high', 'urgent'])),
        const Field('instructions', 'Instructions', type: FieldType.multiline),
      ],
      create: (api, v) => api.post('/v1/sales/visits', body: v),
      detail: (api, r) => api.getMap('/v1/sales/visits/${r['id']}'),
      actions: [
        RecordAction('Mark completed', Icons.done_all, (api, r, v) => api.post('/v1/sales/visits/${r['id']}/complete'), when: (r) => r['status'] == 'report_submitted', confirmText: 'Accept the report and close this visit?'),
        RecordAction('Reschedule', Icons.event_repeat, (api, r, v) => api.post('/v1/sales/visits/${r['id']}/reschedule', body: v), when: (r) => r['status'] == 'scheduled', fields: [
          const Field('visitDate', 'New date', type: FieldType.date, required: true),
          Field('employeeId', 'Another executive', type: FieldType.pick, source: employeePick),
          const Field('reason', 'Reason', required: true),
        ], row: (_) => {}),
        RecordAction('Cancel visit', Icons.cancel_outlined, (api, r, v) => api.post('/v1/sales/visits/${r['id']}/cancel', body: v), when: (r) => r['status'] == 'scheduled', danger: true, fields: const [Field('reason', 'Reason', required: true)]),
      ],
    );

Resource salesLeadsResource() => Resource(
      title: 'Sales leads',
      path: '/v1/sales/leads',
      icon: Icons.trending_up,
      color: AppColors.pink,
      name: (r) => _s(r, 'name'),
      subtitle: (r) => _join([valueAt(r, 'contact.ownerName'), valueAt(r, 'location.city'), r['assignedAgentName']]),
      status: (r) => r['status'],
      trailing: (r) => _s(r, 'interest'),
      filters: [ListFilter('status', 'Statuses', choices(_leadStatuses))],
      createLabel: 'Add lead',
      createFields: [
        const Field('name', 'Business name', required: true),
        const Field('contactPerson', 'Contact person'),
        const Field('mobile', 'Mobile', type: FieldType.phone),
        const Field('email', 'Email', type: FieldType.email),
        const Field('address', 'Address'),
        const Field('city', 'City'),
        const Field('state', 'State'),
        Field('interest', 'Interest', type: FieldType.choice, options: choices(_interests)),
        Field('distributorId', 'Distributor', type: FieldType.pick, source: distributorPick),
        Field('assignedAgentId', 'Assign to', type: FieldType.pick, source: PickSource('/v1/sales/leads/agents', label: (r) => _s(r, 'name'), subtitle: (r) => words(r['role']))),
        const Field('notes', 'Notes', type: FieldType.multiline),
      ],
      create: (api, v) => api.post('/v1/sales/leads', body: v),
      actions: [
        RecordAction('Assign', Icons.person_add_alt, (api, r, v) => api.post('/v1/sales/leads/${r['id']}/assign', body: v), fields: [
          Field('employeeId', 'Executive', type: FieldType.pick, required: true, source: employeePick),
          const Field('notes', 'Notes', type: FieldType.multiline),
        ], row: (_) => {}),
        RecordAction('Change status', Icons.swap_horiz, (api, r, v) => api.patch('/v1/sales/leads/${r['id']}/status', v), fields: [
          Field('status', 'Status', type: FieldType.choice, required: true, options: choices(_leadStatuses)),
          const Field('notes', 'Notes', type: FieldType.multiline),
        ]),
        RecordAction('Raise complaint', Icons.build_outlined, (api, r, v) => api.post('/v1/sales/leads/${r['id']}/service-request', body: v), fields: [
          Field('productCategory', 'Product', type: FieldType.choice, required: true, options: choices(_productCategories)),
          const Field('model', 'Model', required: true),
          const Field('serialNo', 'Serial number'),
          Field('category', 'Problem', type: FieldType.choice, required: true, options: choices(complaintCategories)),
          const Field('description', 'Description', type: FieldType.multiline, required: true),
          const Field('customerName', 'Customer name'),
          const Field('mobile', 'Mobile', type: FieldType.phone),
          const Field('serviceAddress', 'Service address'),
        ], row: (_) => {}),
      ],
    );

Resource followupsResource() => Resource(
      title: 'Follow-ups',
      path: '/v1/sales/followups',
      icon: Icons.checklist,
      color: AppColors.amber,
      searchable: false,
      name: (r) => _s(r, 'distributorName'),
      subtitle: (r) => _join([r['employeeName'], r['notes']]),
      status: (r) => r['status'],
      trailing: (r) => 'Due ${day(r['dueDate'])}',
      filters: [ListFilter('status', 'Statuses', choices(['pending', 'done', 'cancelled']))],
      createLabel: 'Add follow-up',
      createFields: [
        Field('distributorId', 'Distributor', type: FieldType.pick, required: true, source: distributorPick),
        Field('source', 'Came from', type: FieldType.choice, required: true, options: choices(['visit', 'call', 'lead']), initial: 'call', help: 'Then choose that call, visit or lead below'),
        Field('callLogId', 'Which call', type: FieldType.pick, source: PickSource('/v1/sales/call-logs', label: (r) => _s(r, 'distributorName'), subtitle: (r) => _join([dateTime(r['calledAt']), r['outcome']]))),
        Field('visitId', 'Which visit', type: FieldType.pick, source: PickSource('/v1/sales/visits', label: (r) => _s(r, 'distributorName'), subtitle: (r) => _join([day(r['visitDate']), r['employeeName']]))),
        Field('leadId', 'Which lead', type: FieldType.pick, source: PickSource('/v1/sales/leads', label: (r) => _s(r, 'name'), subtitle: (r) => words(r['status']))),
        const Field('dueDate', 'Due date', type: FieldType.date, required: true),
        Field('employeeId', 'Executive', type: FieldType.pick, source: employeePick),
        const Field('notes', 'Notes', type: FieldType.multiline),
      ],
      create: (api, v) => api.post('/v1/sales/followups', body: v),
      actions: [
        RecordAction('Mark done', Icons.check, (api, r, v) => api.post('/v1/sales/followups/${r['id']}/complete'), when: (r) => r['status'] == 'pending'),
        RecordAction('Cancel', Icons.close, (api, r, v) => api.post('/v1/sales/followups/${r['id']}/cancel'), when: (r) => r['status'] == 'pending', danger: true, confirmText: 'Cancel this follow-up?'),
      ],
    );

Resource callsResource() => Resource(
      title: 'Call log',
      path: '/v1/sales/call-logs',
      icon: Icons.phone_in_talk_outlined,
      color: AppColors.green,
      searchable: false,
      name: (r) => _s(r, 'distributorName'),
      subtitle: (r) => _join([r['employeeName'], r['outcome'], r['notes']]),
      status: (r) => r['direction'] == 'in' ? 'incoming' : 'outgoing',
      trailing: (r) => dateTime(r['calledAt']),
      createLabel: 'Log call',
      createFields: [
        Field('distributorId', 'Distributor', type: FieldType.pick, required: true, source: distributorPick),
        const Field('direction', 'Direction', type: FieldType.choice, required: true, options: [Choice('out', 'Outgoing'), Choice('in', 'Incoming')], initial: 'out'),
        const Field('outcome', 'Outcome'),
        const Field('notes', 'Notes', type: FieldType.multiline),
        const Field('nextFollowupDate', 'Next follow-up', type: FieldType.date),
        Field('employeeId', 'Executive', type: FieldType.pick, source: employeePick),
      ],
      create: (api, v) => api.post('/v1/sales/call-logs', body: v),
    );

// ------------------------------------------------------------------ orders & payments

bool _awaiting(Json r) => const ['submitted', 'under_review'].contains(r['status']);

/// [status]: opens with this filter chosen.
Resource purchasesResource({String? status}) => Resource(
      title: 'Purchase requests',
      path: '/v1/purchase-requests',
      icon: Icons.shopping_bag_outlined,
      color: AppColors.violet,
      name: (r) => _s(r, 'requestNo'),
      subtitle: (r) => _join([r['distributorName'], r['totalQuantity'] == null ? null : '${r['totalQuantity']} units', r['totalAmount'] == null ? null : money(r['totalAmount']), day(r['createdAt']), r['creatorName']]),
      status: (r) => r['status'],
      trailing: (r) => r['paymentStatus'] == null ? day(r['createdAt']) : 'Payment ${words(r['paymentStatus']).toLowerCase()}',
      filters: [ListFilter('status', 'Statuses', choices(['draft', 'submitted', 'under_review', 'correction_required', 'approved', 'rejected', 'processed', 'cancelled']), initial: status)],
      createLabel: 'New request',
      createFields: [
        Field('distributorId', 'Distributor', type: FieldType.pick, required: true, source: distributorPick),
        Field('items', 'Products', type: FieldType.items, required: true, source: productPick),
        const Field('remarks', 'Remarks', type: FieldType.multiline),
      ],
      create: (api, v) => api.post('/v1/purchase-requests', body: {...v, 'source': 'android'}),
      detail: (api, r) async {
        final full = await api.getMap('/v1/purchase-requests/${r['id']}');
        return _lift(full, 'request');
      },
      actions: [
        RecordAction('Submit', Icons.send, (api, r, v) => api.post('/v1/purchase-requests/${r['id']}/submit'), when: (r) => r['status'] == 'draft', confirmText: 'Submit this request?'),
        RecordAction('Add payment proof', Icons.receipt_long, (api, r, v) {
          final file = v['proof'] as Picked;
          return api.upload('/v1/purchase-requests/${r['id']}/payment-proof', bytes: file.bytes, filename: file.name, fields: {
            'amount': '${v['amount']}',
            'method': '${v['method']}',
            'paymentDate': '${v['paymentDate']}',
            'utr': '${v['utr']}',
          });
        }, when: (r) => const ['draft', 'submitted', 'correction_required'].contains(r['status']), fields: [
          const Field('amount', 'Amount (₹)', type: FieldType.number, required: true),
          Field('method', 'Method', type: FieldType.choice, required: true, options: choices(_paymentMethods)),
          const Field('paymentDate', 'Payment date', type: FieldType.date, required: true),
          const Field('utr', 'UTR / reference', required: true),
          const Field('proof', 'Proof photo', type: FieldType.image, required: true),
        ], row: (_) => {}),
        RecordAction('Verify payment', Icons.verified_outlined, (api, r, v) => api.post('/v1/purchase-requests/${r['id']}/verify-payment', body: v), when: (r) => _awaiting(r) && r['paymentStatus'] == 'pending', fields: const [Field('note', 'Note')], row: (_) => {}),
        RecordAction('Reject payment', Icons.money_off, (api, r, v) => api.post('/v1/purchase-requests/${r['id']}/reject-payment', body: v), when: (r) => _awaiting(r) && r['paymentStatus'] == 'pending', danger: true, fields: const [Field('reason', 'Reason', required: true)], row: (_) => {}),
        RecordAction('Approve', Icons.check_circle_outline, (api, r, v) => api.post('/v1/purchase-requests/${r['id']}/approve'), when: (r) => _awaiting(r) && r['paymentStatus'] == 'verified', confirmText: 'Approve this order?'),
        RecordAction('Process', Icons.local_shipping_outlined, (api, r, v) => api.post('/v1/purchase-requests/${r['id']}/process', body: v), when: (r) => r['status'] == 'approved', fields: const [Field('externalInvoiceRef', 'Invoice reference')], row: (_) => {}),
        RecordAction('Make invoice', Icons.receipt_long_outlined, (api, r, v) => api.post('/v1/purchase-requests/${r['id']}/invoice'), when: (r) => const ['approved', 'processed'].contains(r['status']) && r['hasInvoice'] == false && r['externalInvoiceRef'] == null, confirmText: 'It is made from the prices of this order and cannot be changed afterwards. The distributor can open it in their app.'),
        RecordAction('Reject', Icons.thumb_down_outlined, (api, r, v) => api.post('/v1/purchase-requests/${r['id']}/reject', body: v), when: _awaiting, danger: true, fields: const [Field('reason', 'Reason', required: true)], row: (_) => {}),
        RecordAction('Cancel request', Icons.cancel_outlined, (api, r, v) => api.post('/v1/purchase-requests/${r['id']}/cancel', body: v), when: (r) => const ['draft', 'submitted', 'under_review', 'correction_required'].contains(r['status']), danger: true, fields: const [Field('reason', 'Reason')], row: (_) => {}),
      ],
      extra: (context, r) => _HistorySection('/v1/purchase-requests/${r['id']}/history'),
    );

Resource paymentsResource() => Resource(
      title: 'Payment verification',
      path: '/v1/payments/verification-queue',
      icon: Icons.account_balance_wallet_outlined,
      color: AppColors.green,
      name: (r) => _s(r, 'distributorName'),
      subtitle: (r) => _join([r['requestNo'], words(r['method']), r['utr'] ?? r['utrNormalized']]),
      status: (r) => r['status'],
      trailing: (r) => money(r['amount']),
      filters: [ListFilter('status', 'Statuses', choices(['pending', 'verified', 'rejected', 'duplicate']), initial: 'pending')],
      emptyText: 'No payments to verify',
      actions: [
        RecordAction('Verify', Icons.verified_outlined, (api, r, v) => api.post('/v1/purchase-requests/${r['requestId']}/verify-payment', body: v), when: (r) => r['status'] == 'pending', fields: const [Field('note', 'Note')], row: (_) => {}),
        RecordAction('Reject', Icons.money_off, (api, r, v) => api.post('/v1/purchase-requests/${r['requestId']}/reject-payment', body: v), when: (r) => r['status'] == 'pending', danger: true, fields: const [Field('reason', 'Reason', required: true)], row: (_) => {}),
      ],
      extra: (context, r) => _fileButton(context, 'View payment proof', '/v1/payments/${r['id']}/proof-url'),
    );

/// Opens a private file; [path] answers with a link that works for a short time.
Widget _fileButton(BuildContext context, String label, String path, [Map<String, dynamic>? query]) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: OutlinedButton.icon(
        onPressed: () async {
          final api = context.api;
          try {
            final res = await api.getMap(path, query: query);
            var url = '${res['url']}';
            if (url.startsWith('/')) url = Uri.parse(api.baseUrl).resolve(url).toString();
            if (context.mounted) await openLink(context, url);
          } catch (e) {
            if (context.mounted) toast(context, '$e', error: true);
          }
        },
        icon: const Icon(Icons.image_outlined),
        label: Text(label),
      ),
    );

// ------------------------------------------------------------------ service

Resource complaintsResource() => Resource(
      title: 'Complaints',
      path: '/v1/complaints',
      icon: Icons.build_circle_outlined,
      color: AppColors.red,
      name: (r) => _s(r, 'complaintNo'),
      subtitle: (r) => _join([r['customerName'], words(r['category']), r['engineerName']]),
      status: (r) => r['status'],
      trailing: (r) => day(r['createdAt']),
      filters: [ListFilter('status', 'Statuses', choices(['open', 'assigned', 'in_progress', 'pending', 'resolved', 'closed', 'reopened', 'cancelled']))],
      detail: (api, r) async {
        final full = await api.getMap('/v1/complaints/${r['id']}');
        return _lift(full, 'complaint');
      },
      actions: [
        RecordAction('Assign engineer', Icons.engineering_outlined, (api, r, v) => api.post('/v1/complaints/${r['id']}/assign', body: v), when: (r) => const ['open', 'reopened'].contains(r['status']), fields: [
          Field('engineerId', 'Engineer', type: FieldType.pick, required: true, source: employeesOfRole('field_support')),
          const Field('scheduledDate', 'Visit date', type: FieldType.date),
          const Field('note', 'Note', type: FieldType.multiline),
        ], row: (_) => {}),
        RecordAction('Reassign', Icons.swap_horiz, (api, r, v) => api.post('/v1/complaints/${r['id']}/reassign', body: v), when: (r) => const ['assigned', 'in_progress', 'pending'].contains(r['status']), fields: [
          Field('engineerId', 'New engineer', type: FieldType.pick, required: true, source: employeesOfRole('field_support')),
          const Field('scheduledDate', 'Visit date', type: FieldType.date),
          const Field('reason', 'Reason', required: true),
        ], row: (_) => {}),
        RecordAction('Reopen', Icons.restart_alt, (api, r, v) => api.post('/v1/complaints/${r['id']}/reopen', body: v), when: (r) => const ['resolved', 'closed'].contains(r['status']), fields: const [Field('reason', 'Reason', required: true)], row: (_) => {}),
      ],
    );

Resource customersResource() => Resource(
      title: 'Customers',
      path: '/v1/customers',
      icon: Icons.people_outline,
      color: AppColors.blue,
      name: (r) => _s(r, 'name'),
      subtitle: (r) => _join([r['mobile'], r['city']]),
      trailing: (r) => '${r['productCount'] ?? 0} products · ${r['complaintCount'] ?? 0} complaints',
    );

/// Registered products and their warranty. [list] is the list it opens on, see [warrantyLists].
Resource warrantyResource({String? list}) => Resource(
      title: 'Warranty checks',
      path: '/v1/customer-products',
      icon: Icons.shield_outlined,
      color: AppColors.accent,
      name: (r) => '${words(r['category'])} ${_s(r, 'model')}',
      subtitle: (r) => _join([r['customerName'], r['serialNo'], if (r['purchaseDate'] != null) 'Bought ${day(r['purchaseDate'])}']),
      status: warrantyTag,
      trailing: (r) => warrantyTime(r, day),
      filters: [ListFilter('list', 'Products', [for (final l in warrantyLists) Choice(l.$1, l.$2)], initial: list ?? 'pending', query: warrantyQuery)],
      emptyText: 'No products here',
      extra: (context, r) => _s(r, 'proofKey').isEmpty
          ? const Padding(padding: EdgeInsets.only(top: 8), child: Text('The customer did not add a bill.', style: TextStyle(color: AppColors.muted)))
          : _fileButton(context, 'View bill', '/v1/uploads/url', {'key': r['proofKey']}),
      actions: [
        RecordAction('Review warranty', Icons.fact_check_outlined, (api, r, v) {
          // Only a product that is covered has an end date.
          if (v['status'] != 'eligible') v.remove('warrantyEndDate');
          return api.post('/v1/customer-products/${r['id']}/warranty', body: v);
        }, fields: const [
          Field('status', 'Result', type: FieldType.choice, required: true, options: [Choice('eligible', 'Under warranty'), Choice('not_eligible', 'Out of warranty')]),
          Field('purchaseDate', 'Purchase date on the bill', type: FieldType.date),
          Field('warrantyEndDate', 'Warranty ends', type: FieldType.date, help: "Leave empty to use the model's warranty period from the purchase date."),
          Field('note', 'Note to the customer', type: FieldType.multiline),
        ], row: (r) => {'purchaseDate': r['purchaseDate']}),
      ],
    );

/// Set (or replace) one executive's targets for a month.
RecordAction targetAction(String month) => RecordAction(
      'Set target',
      Icons.flag_outlined,
      (api, r, v) => api.post('/v1/sales/targets', body: {'targetUnits': 0, 'targetAmount': 0, 'targetVisits': 0, 'targetLeads': 0, ...v}),
      fields: [
        Field('month', 'Month', type: FieldType.month, required: true, initial: month),
        Field('employeeId', 'Executive', type: FieldType.pick, required: true, source: employeePick),
        const Field('targetUnits', 'Units', type: FieldType.number),
        const Field('targetAmount', 'Amount (₹)', type: FieldType.number),
        const Field('targetVisits', 'Visits', type: FieldType.number),
        const Field('targetLeads', 'Leads', type: FieldType.number),
        const Field('notes', 'Notes', type: FieldType.multiline),
      ],
    );

/// Some detail endpoints wrap the record: bring its fields to the top level.
Json _lift(Json full, String key) {
  final inner = full[key];
  if (inner is! Map) return full;
  final out = <String, dynamic>{...Json.from(inner), ...full};
  out.remove(key);
  return out;
}


/// Shipments of approved orders: where each one is, and the logistics actions its stage allows.
Resource shipmentsResource() => Resource(
      title: 'Shipments',
      path: '/v1/logistics/shipments',
      icon: Icons.local_shipping_outlined,
      color: AppColors.blue,
      name: (r) => _s(r, 'shipmentNo'),
      subtitle: (r) => _join([r['distributorName'], r['distributorCity'], r['requestNo'] == null ? null : 'Order ${r['requestNo']}', r['totalQuantity'] == null ? null : '${r['totalQuantity']} units']),
      status: (r) => r['status'],
      trailing: (r) => r['status'] == 'dispatched' && r['expectedDate'] != null ? 'Expected ${day(r['expectedDate'])}' : _s(r, 'assignedName'),
      filters: [ListFilter('status', 'Statuses', choices(['pending', 'dispatched', 'delivered', 'rejected', 'cancelled']))],
      emptyText: 'No shipments yet. Approved orders appear here.',
      detail: (api, r) => api.getMap('/v1/logistics/shipments/${r['id']}'),
      actions: [
        RecordAction('Dispatch', Icons.local_shipping, (api, r, v) => api.post('/v1/logistics/shipments/${r['id']}/dispatch', body: v), when: (r) => r['status'] == 'pending', fields: _dispatchFields, row: (_) => {}),
        RecordAction('Edit dispatch', Icons.edit_outlined, (api, r, v) => api.patch('/v1/logistics/shipments/${r['id']}/dispatch', v), when: (r) => r['status'] == 'dispatched', fields: _dispatchFields),
        RecordAction('Mark delivered', Icons.verified_outlined, (api, r, v) => api.post('/v1/logistics/shipments/${r['id']}/deliver', body: v), when: (r) => r['status'] == 'dispatched', fields: const [Field('receivedBy', 'Received by', required: true), Field('note', 'Note', type: FieldType.multiline)], row: (_) => {}),
        RecordAction('Reject', Icons.thumb_down_outlined, (api, r, v) => api.post('/v1/logistics/shipments/${r['id']}/reject', body: v), when: (r) => r['status'] == 'dispatched' || r['status'] == 'pending', danger: true, fields: const [Field('reason', 'Reason', type: FieldType.multiline, required: true)], row: (_) => {}),
        RecordAction('Send again', Icons.replay, (api, r, v) => api.post('/v1/logistics/shipments/${r['id']}/redispatch', body: v), when: (r) => r['status'] == 'rejected', fields: _dispatchFields, row: (_) => {}),
        RecordAction('Hand over to someone else', Icons.swap_horiz, (api, r, v) => api.post('/v1/logistics/shipments/${r['id']}/transfer', body: v), when: (r) => r['status'] == 'pending' || r['status'] == 'dispatched' || r['status'] == 'rejected', fields: [Field('employeeId', 'Hand over to', type: FieldType.pick, required: true, source: logisticsStaffPick), const Field('note', 'Note', type: FieldType.multiline)], row: (_) => {}),
        RecordAction('Cancel shipment', Icons.cancel_outlined, (api, r, v) => api.post('/v1/logistics/shipments/${r['id']}/cancel', body: v), when: (r) => r['status'] == 'pending', danger: true, fields: const [Field('reason', 'Reason', required: true)], row: (_) => {}),
      ],
    );

final logisticsStaffPick = PickSource('/v1/logistics/staff', label: (r) => _s(r, 'name'), subtitle: (r) => _join([r['roleName'], '${r['openShipments'] ?? 0} open']));

/// Approved orders that have no shipment in progress (the last one was cancelled), so the admin can queue them again.
Resource awaitingShipmentResource() => Resource(
      title: 'Orders awaiting shipment',
      path: '/v1/logistics/awaiting',
      icon: Icons.inventory_2_outlined,
      color: AppColors.amber,
      paged: false,
      name: (r) => 'Order ${_s(r, 'requestNo')}',
      subtitle: (r) => _s(r, 'distributorName'),
      trailing: (r) => r['approvedAt'] == null ? '' : 'Approved ${day(r['approvedAt'])}',
      emptyText: 'Every approved order already has a shipment.',
      actions: [
        RecordAction('Send to logistics', Icons.send_outlined, (api, r, v) => api.post('/v1/logistics/shipments', body: {'requestId': r['id'], ...v}), fields: const [Field('note', 'Note', type: FieldType.multiline)], row: (_) => {}),
      ],
    );

const _dispatchFields = [
  Field('transporter', 'Transporter'),
  Field('vehicleNo', 'Vehicle number'),
  Field('driverName', 'Driver name'),
  Field('driverPhone', 'Driver mobile', type: FieldType.phone),
  Field('trackingNo', 'LR / AWB / docket number'),
  Field('expectedDate', 'Expected delivery', type: FieldType.date),
  Field('note', 'Note', type: FieldType.multiline),
];
