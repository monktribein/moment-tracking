import 'dart:io';

import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const expenseCategories = ['Travel (field visit)', 'Fuel', 'Meals / local conveyance', 'Stay', 'Mobile / internet', 'Other'];

/// The person's own expense claims.
class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({super.key, this.employeeId});

  /// The person's own number: someone who approves claims gets those of the team without it.
  final String? employeeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Expenses')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: EcoColors.orange,
        foregroundColor: Colors.white,
        onPressed: () => context.push('/expenses/new'),
        icon: const Icon(Icons.add),
        label: const Text('New expense claim'),
      ),
      body: PagedList(
        load: (page) => ref.read(apiClientProvider).page('/v1/expenses', query: {'page': page, 'limit': 50, 'sort': 'expenseDate', 'employeeId': employeeId}),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
        empty: const EmptyView(text: 'No expense claims yet', hint: 'Tap "New expense claim" to ask for money you spent on work.', icon: Icons.receipt_long_outlined),
        header: (all) => all.items.isEmpty ? null : Padding(padding: const EdgeInsets.only(bottom: 8), child: SummaryStrip(items: _totals(all))),
        row: (_, x, __) => _ClaimCard(x),
      ),
    );
  }
}

/// What waits for a decision, was approved and was refused.
List<({String label, String value, Color color})> _totals(Paged all) {
  // The server adds up all claims. An older one does not: then it is those that are loaded.
  num sum(String key, Set<String> statuses, List<String> fields) =>
      ((all.extra['summary'] as Map?)?[key] as num?) ??
      all.items.where((x) => statuses.contains(x['status'])).fold<num>(0, (a, x) => a + ((fields.map((f) => x[f]).firstWhere((v) => v != null, orElse: () => 0)) as num));
  return [
    (label: 'Pending', value: inr(sum('pending', {'submitted'}, ['claimedAmount', 'amount'])), color: EcoColors.orange),
    (label: 'Approved', value: inr(sum('approved', {'approved', 'reimbursed'}, ['amount'])), color: EcoColors.green),
    (label: 'Rejected', value: inr(sum('rejected', {'rejected'}, ['claimedAmount', 'amount'])), color: EcoColors.red),
  ];
}

class _ClaimCard extends StatelessWidget {
  const _ClaimCard(this.x);

  final Map<String, dynamic> x;

  @override
  Widget build(BuildContext context) => EcoCard(
        child: CardRow(
          leading: const CircleAvatar(backgroundColor: Color(0xFFF1EBFF), child: Icon(Icons.receipt_long, color: EcoColors.violet)),
          lines: [
            Text(words(x['category']), style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('${inDate(x['expenseDate'])}${(x['description'] ?? '').toString().isEmpty ? '' : ' · ${x['description']}'}', style: const TextStyle(color: EcoColors.muted), maxLines: 2),
            if (((x['remainingAmount'] as num?) ?? 0) > 0)
              Text('Claimed ${inr(x['claimedAmount'])} · Approved ${inr(x['amount'])} · ${inr(x['remainingAmount'])} remaining', style: const TextStyle(color: EcoColors.orange, fontSize: 12)),
            if (x['approvalReason'] != null && x['approvalReason'].toString().isNotEmpty)
              Text('Note: ${x['approvalReason']}', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
            if (x['rejectionReason'] != null) Text('Reason: ${x['rejectionReason']}', style: const TextStyle(color: EcoColors.red, fontSize: 12)),
          ],
          end: [
            Text(inr(x['amount']), style: const TextStyle(fontWeight: FontWeight.w800)),
            StatusChip('${x['status']}'),
          ],
        ),
      );
}

/// New expense claim with an optional receipt photo (required above the company limit).
class NewExpenseScreen extends ConsumerStatefulWidget {
  const NewExpenseScreen({super.key});

  @override
  ConsumerState<NewExpenseScreen> createState() => _NewExpenseScreenState();
}

class _NewExpenseScreenState extends ConsumerState<NewExpenseScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _submitKey = SubmitKey();
  String _category = expenseCategories.first;
  DateTime _date = DateTime.now();
  List<File> _receipt = [];
  String? _receiptKey;
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final api = ref.read(apiClientProvider);
    final ok = await runSubmit(context, () async {
      if (_receipt.isNotEmpty && _receiptKey == null) _receiptKey = await api.uploadPrivate(_receipt.first, 'receipt');
      await api.post('/v1/expenses', headers: {'Idempotency-Key': _submitKey.value}, body: {
        'expenseDate': apiDay(_date),
        'category': _category,
        'amount': double.parse(_amount.text.trim()),
        if (_description.text.trim().isNotEmpty) 'description': _description.text.trim(),
        if (_receiptKey != null) 'receiptKey': _receiptKey,
      });
    }, success: 'Expense submitted for approval');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _submitKey.reset();
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New expense claim')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          DropdownButtonFormField<String>(
            value: _category,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [for (final c in expenseCategories) DropdownMenuItem(value: c, child: Text(c))],
            onChanged: (v) => setState(() => _category = v ?? _category),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount (₹)', prefixText: '₹ '),
            validator: (v) {
              final n = double.tryParse((v ?? '').trim());
              if (n == null || n <= 0) return 'Enter the amount';
              if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(v!.trim())) return 'Up to 2 decimals';
              return null;
            },
          ),
          const SizedBox(height: 14),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today, color: EcoColors.blue),
            title: const Text('Date'),
            subtitle: Text(inDate(apiDay(_date))),
            trailing: const Icon(Icons.edit_calendar),
            onTap: () async {
              final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime.now().subtract(const Duration(days: 90)), lastDate: DateTime.now());
              if (d != null) setState(() => _date = d);
            },
          ),
          TextFormField(controller: _description, maxLength: 500, maxLines: 2, decoration: const InputDecoration(labelText: 'Description')),
          const SizedBox(height: 8),
          const Text('Receipt / bill photo', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          PhotoStrip(files: _receipt, max: 1, label: 'Receipt', onChanged: (f) => setState(() {
                _receipt = f;
                _receiptKey = null;
              })),
          const Text('A receipt is required above the company limit (₹500 by default).', style: TextStyle(fontSize: 12, color: EcoColors.muted)),
          const SizedBox(height: 20),
          ElevatedButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Sending…' : 'Submit claim')),
        ]),
      ),
    );
  }
}
