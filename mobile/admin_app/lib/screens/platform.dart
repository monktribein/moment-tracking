import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/theme.dart';
import '../ui/form.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';

/// The platform owner: companies, their modules and their Super Admins.

const _modules = {
  'sales': 'Sales',
  'orders': 'Orders & payments',
  'service': 'Service',
  'hr': 'HR',
  'field_tracking': 'Field tracking',
  'pharma_doctors': 'Doctor CRM',
  'pharma_trade': 'Chemists & stockists',
  'pharma_products': 'Product master',
  'pharma_visits': 'Field visits (GPS)',
  'pharma_dcr': 'Daily Call Reports',
  'pharma_tour_plans': 'Tour plans',
};

List<Choice> get _moduleChoices => [for (final e in _modules.entries) Choice(e.key, e.value)];

String _s(Json r, String key) => '${r[key] ?? ''}';

const _companyFields = [
  Field('name', 'Company name', required: true),
  Field('contactPerson', 'Contact person'),
  Field('contactEmail', 'Contact email', type: FieldType.email),
  Field('contactPhone', 'Contact phone', type: FieldType.phone),
  Field('slug', 'Web name', help: 'Used in the company sign-in address'),
  Field('customDomain', 'Own domain', help: 'For example company.com'),
  Field('notes', 'Notes', type: FieldType.multiline),
];

Resource companiesResource() => Resource(
      title: 'Companies',
      path: '/platform/companies',
      icon: Icons.business_outlined,
      paged: false,
      name: (r) => _s(r, 'name'),
      subtitle: (r) {
        final counts = r['counts'] as Map?;
        return '${r['industry'] == 'pharma' ? 'Pharma' : 'Marketing'} · ${counts?['staff'] ?? 0} staff · ${counts?['leads'] ?? 0} leads';
      },
      status: (r) => r['status'],
      createLabel: 'Add company',
      createFields: [
        ..._companyFields,
        const Field('industry', 'Industry', type: FieldType.choice, initial: 'marketing', options: [Choice('marketing'), Choice('pharma', 'Pharmaceutical')], help: 'Cannot be changed later'),
        Field('modules', 'Modules', type: FieldType.multi, options: _moduleChoices, help: 'Choose none to use the default set for the industry'),
        const Field('adminName', 'Super Admin name', required: true),
        const Field('adminEmail', 'Super Admin email', type: FieldType.email, required: true),
        const Field('adminPassword', 'Super Admin password', type: FieldType.password, help: 'Leave empty for a temporary password'),
      ],
      create: (api, v) => api.post('/platform/companies', body: v),
      detail: (api, r) => api.getMap('/platform/companies/${r['id']}'),
      actions: [
        RecordAction('Edit', Icons.edit_outlined, (api, r, v) => api.put('/platform/companies/${r['id']}', v), fields: _companyFields),
        RecordAction('Modules', Icons.extension_outlined, (api, r, v) => api.put('/platform/companies/${r['id']}', {'modules': v['modules'] ?? <String>[]}), fields: [Field('modules', 'Modules switched on', type: FieldType.multi, options: _moduleChoices)]),
        RecordAction('Add admin', Icons.person_add_alt, (api, r, v) => api.post('/platform/companies/${r['id']}/admins', body: v), fields: const [
          Field('name', 'Name', required: true),
          Field('email', 'Email', type: FieldType.email, required: true),
          Field('password', 'Password', type: FieldType.password, help: 'Leave empty for a temporary password'),
        ], row: (_) => {}),
        RecordAction('Link existing admin', Icons.link, (api, r, v) => api.post('/platform/companies/${r['id']}/admins/link', body: {'adminId': v['adminId']}), fields: [
          Field('adminId', 'Super Admin', type: FieldType.pick, required: true, source: PickSource('/platform/admins', label: (a) => _s(a, 'name'), subtitle: (a) => _s(a, 'email'))),
        ], row: (_) => {}),
        RecordAction('Suspend', Icons.block, (api, r, v) => api.put('/platform/companies/${r['id']}', {'status': 'suspended'}), when: (r) => r['status'] == 'active', danger: true, confirmText: 'Everyone in this company will be locked out.'),
        RecordAction('Reactivate', Icons.check_circle_outline, (api, r, v) => api.put('/platform/companies/${r['id']}', {'status': 'active'}), when: (r) => r['status'] == 'suspended'),
      ],
      extra: (context, r) => _Admins(r),
    );

/// A company's Super Admins, with suspend and password reset.
class _Admins extends StatelessWidget {
  const _Admins(this.company);

  final Json company;

  @override
  Widget build(BuildContext context) {
    final admins = [for (final a in (company['admins'] as List? ?? const []).whereType<Map>()) Json.from(a)];
    if (admins.isEmpty) return const SizedBox.shrink();
    Future<void> run(RecordAction action, Json admin) => runAction(context, action, admin);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionHeader('Manage admins'),
      for (final admin in admins)
        AppCard(
          child: Row(children: [
            Avatar(_s(admin, 'name'), color: AppColors.violet),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_s(admin, 'name'), style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(_s(admin, 'email'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
              ]),
            ),
            PopupMenuButton<RecordAction>(
              onSelected: (a) => run(a, admin),
              itemBuilder: (_) => [
                PopupMenuItem(value: RecordAction('Edit admin', Icons.edit, (api, r, v) => api.put('/platform/admins/${r['id']}', v), fields: const [Field('name', 'Name'), Field('email', 'Email', type: FieldType.email)]), child: const Text('Edit')),
                PopupMenuItem(value: RecordAction('Reset password', Icons.lock_reset, (api, r, v) => api.post('/platform/admins/${r['id']}/reset-password'), confirmText: 'Create a new temporary password?'), child: const Text('Reset password')),
                if ('${admin['companyId'] ?? ''}' != _s(company, 'id') && admin['companyId'] != null)
                  PopupMenuItem(value: RecordAction('Remove from this company', Icons.link_off, (api, r, v) => api.delete('/platform/companies/${company['id']}/admins/${r['id']}/link'), confirmText: 'This admin will lose access to this company and be signed out.', danger: true), child: const Text('Remove from this company')),
                if (admin['status'] == 'active')
                  PopupMenuItem(value: RecordAction('Suspend admin', Icons.block, (api, r, v) => api.put('/platform/admins/${r['id']}', {'status': 'suspended'}), confirmText: 'This admin will not be able to sign in.', danger: true), child: const Text('Suspend'))
                else
                  PopupMenuItem(value: RecordAction('Reactivate admin', Icons.check, (api, r, v) => api.put('/platform/admins/${r['id']}', {'status': 'active'})), child: const Text('Reactivate')),
              ],
            ),
          ]),
        ),
    ]);
  }
}
