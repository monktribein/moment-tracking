import '../api/api_client.dart';
import '../auth/session.dart';
import '../theme/eco_theme.dart';
import '../util/format.dart';
import '../widgets/eco_widgets.dart';
import '../widgets/loading.dart';
import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "2026-12" -> "December 2026" style, short: "Dec 2026".
String monthLabel(Object? month) {
  final m = RegExp(r'^(\d{4})-(\d{2})').firstMatch('$month');
  if (m == null) return '$month';
  final i = int.parse(m.group(2)!) - 1;
  return i >= 0 && i < 12 ? '${_months[i]} ${m.group(1)}' : '$month';
}

String _days(Object? v) {
  final n = (v as num?) ?? 0;
  return n == n.roundToDouble() ? '${n.toInt()}' : n.toStringAsFixed(1);
}

/// The employee's own salary slips, once HR has finalized them.
class PayslipsScreen extends ConsumerWidget {
  const PayslipsScreen({super.key, this.employeeId});

  /// The person's own number: someone who manages payroll gets the slips of all staff without it.
  final String? employeeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(apiClientProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Payslips')),
      body: Loader<Paged>(
        load: () => api.page('/v1/payroll', query: {'limit': 100, 'sort': 'month', 'status': 'finalized', 'employeeId': employeeId}),
        skeleton: ListView(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(14), children: [
          Skeleton(child: SkeletonBox(height: 52 + 2 * lineHeight(context, 14) + lineHeight(context, 32), radius: 20)),
          const SectionTitle('All months'),
          const SkeletonList(rows: 6, inList: true, radius: 16, gap: 12, padding: EdgeInsets.only(top: 6)),
        ]),
        isEmpty: (p) => p.items.isEmpty,
        empty: const EmptyView(text: 'No payslips yet', icon: Icons.receipt_long_outlined, hint: 'Your payslip shows here once HR finalizes the month.'),
        builder: (context, p, reload) {
          final rows = [...p.items]..sort((a, b) => '${b['month']}'.compareTo('${a['month']}'));
          return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(14), children: [
            _Latest(rows.first),
            const SectionTitle('All months'),
            for (final r in rows) _PayslipTile(r),
          ]);
        },
      ),
    );
  }
}

class _Latest extends StatelessWidget {
  const _Latest(this.p);

  final Map p;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(gradient: const LinearGradient(colors: [EcoColors.navy, EcoColors.blue], begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Net pay · ${monthLabel(p['month'])}', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(inr(p['netPayable']), style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900))),
        const SizedBox(height: 10),
        Text('${_days(p['payableDays'])} paid days of ${_days(p['calcDays'])}', style: const TextStyle(color: Colors.white70)),
      ]),
    );
  }
}

class _PayslipTile extends StatelessWidget {
  const _PayslipTile(this.p);

  final Map p;

  @override
  Widget build(BuildContext context) {
    final adj = (p['adjustments'] as num?) ?? 0;
    return EcoCard(
      onTap: () => showModalBottomSheet<void>(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) => _Detail(p)),
      child: Row(children: [
        const CircleAvatar(backgroundColor: Color(0xFFEAF0FF), child: Icon(Icons.receipt_long, color: EcoColors.blue)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(monthLabel(p['month']), style: const TextStyle(fontWeight: FontWeight.w800)),
            Text('${_days(p['payableDays'])} / ${_days(p['calcDays'])} days${adj != 0 ? ' · ${adj > 0 ? '+' : '-'}${inr(adj.abs())} adjustment' : ''}', style: const TextStyle(color: EcoColors.muted, fontSize: 12.5)),
          ]),
        ),
        Text(inr(p['netPayable']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
      ]),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.p);

  final Map p;

  @override
  Widget build(BuildContext context) {
    final adj = (p['adjustments'] as num?) ?? 0;
    final unpaid = (p['unpaidLeaveDays'] as num?) ?? 0;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Payslip · ${monthLabel(p['month'])}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          InfoRow('Fixed salary', inr(p['fixedSalary'])),
          InfoRow('Days in month (for pay)', _days(p['calcDays'])),
          InfoRow('Paid days', _days(p['payableDays'])),
          if (unpaid > 0) InfoRow('Unpaid leave days', _days(unpaid)),
          if (adj != 0) InfoRow(adj > 0 ? 'Addition' : 'Deduction', inr(adj.abs())),
          if ('${p['adjustmentNote'] ?? ''}'.isNotEmpty) InfoRow('Note', '${p['adjustmentNote']}'),
          const Divider(height: 24),
          Row(children: [
            const Expanded(child: Text('Net pay', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
            Text(inr(p['netPayable']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: EcoColors.green)),
          ]),
          if (p['finalizedAt'] != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Finalized ${inDate(p['finalizedAt'])}', style: const TextStyle(color: EcoColors.muted, fontSize: 12))),
        ]),
      ),
    );
  }
}
