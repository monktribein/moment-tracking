import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/resource.dart';
import '../ui/widgets.dart';
import 'business.dart';

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
List<Json> _rows(Object? v) => [for (final r in (v is List ? v : const []).whereType<Map>()) Json.from(r)];
Json _map(Object? v) => v is Map ? Json.from(v) : <String, dynamic>{};

/// Orders and payments at a glance: the pipeline, money waiting and verified, six months, and who orders most.
class OrdersSummaryScreen extends StatelessWidget {
  const OrdersSummaryScreen({super.key});

  /// The statuses in the order an order moves through them.
  static const _steps = ['draft', 'submitted', 'under_review', 'correction_required', 'approved', 'processed', 'rejected', 'cancelled'];

  static Future<void> _orders(BuildContext context, [String? status]) => push(context, ResourceScreen(purchasesResource(status: status)));
  static Future<void> _payments(BuildContext context) => push(context, ResourceScreen(paymentsResource()));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Orders summary')),
        body: Loader<Json>(
          skeleton: const TilesSkeleton(tiles: 4),
          load: () => context.api.getMap('/v1/dashboard/orders'),
          builder: (context, d, reload) {
            final status = _map(d['requestsByStatus']);
            final pay = _map(d['payments']);
            final total = status.values.fold<num>(0, (a, b) => a + _n(b));
            num of(List<String> keys) => keys.fold<num>(0, (a, k) => a + _n(status[k]));
            final shown = [
              for (final s in _steps) if (_n(status[s]) > 0) s,
              for (final s in status.keys) if (!_steps.contains(s) && _n(status[s]) > 0) s,
            ];
            final trend = _rows(d['trend']);
            final methods = _rows(d['paymentsByMethod']);
            final top = _rows(d['topDistributors']);
            final recent = _rows(d['recentRequests']);
            final most = top.fold<num>(1, (m, r) => _n(r['units']) > m ? _n(r['units']) : m);
            // Coming back from a list, the numbers may have changed.
            Future<void> open(Future<void> Function() go) async {
              await go();
              if (context.mounted) await reload();
            }

            return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
              StatGrid([
                StatCard(label: 'Orders · ${number(d['totalUnits'] ?? 0)} units', value: number(total), icon: Icons.shopping_bag_outlined, color: AppColors.blue, onTap: () => open(() => _orders(context))),
                StatCard(label: 'Approved or processed', value: number(of(['approved', 'processed'])), icon: Icons.check_circle_outline, color: AppColors.green),
                StatCard(label: '${count(_n(pay['pendingCount']), 'payment')} to verify', value: money(_n(pay['pendingAmount'])), icon: Icons.hourglass_empty, color: AppColors.amber, onTap: () => open(() => _payments(context))),
                StatCard(label: '${count(_n(pay['verifiedCount']), 'payment')} verified', value: money(_n(pay['verifiedAmount'])), icon: Icons.verified_outlined, color: AppColors.accent),
              ]),
              const SectionHeader('By status'),
              if (shown.isEmpty)
                const AppCard(child: Text('No orders yet', style: TextStyle(color: AppColors.muted)))
              else
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Column(children: [
                    for (final s in shown)
                      _Bar(label: words(s), value: _n(status[s]), of: total, color: statusColor(s), onTap: () => open(() => _orders(context, _steps.contains(s) ? s : null))),
                  ]),
                ),
              if (trend.isNotEmpty) ...[const SectionHeader('Month by month'), _Trend(trend)],
              if (methods.isNotEmpty) ...[
                const SectionHeader('Payments by method'),
                AppCard(
                  child: Column(children: [
                    for (final (i, m) in methods.indexed) ...[
                      if (i > 0) const Divider(height: 20, color: AppColors.line),
                      Row(children: [
                        const Avatar('', icon: Icons.account_balance_wallet_outlined, color: AppColors.violet, size: 34),
                        const SizedBox(width: 12),
                        Expanded(child: Text('${m['key']}'.replaceAll('_', ' ').toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                        const SizedBox(width: 10),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(money(_n(m['amount'])), style: const TextStyle(fontWeight: FontWeight.w800)),
                          Text(count(_n(m['n']), 'payment'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                        ]),
                      ]),
                    ],
                  ]),
                ),
              ],
              if (top.isNotEmpty) ...[
                const SectionHeader('Top distributors'),
                AppCard(
                  child: Column(children: [
                    for (final (i, r) in top.indexed)
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
                        child: Row(children: [
                          SizedBox(width: 24, child: Text('${i + 1}', style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w800))),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${r['firmName'] ?? '—'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(['${r['city'] ?? ''}', count(_n(r['requests']), 'order')].where((x) => x.isNotEmpty).join(' · '), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                              const SizedBox(height: 5),
                              ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: _n(r['units']) / most, minHeight: 6, color: AppColors.primary, backgroundColor: AppColors.bg)),
                            ]),
                          ),
                          const SizedBox(width: 14),
                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(number(_n(r['units'])), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                            const Text('units', style: TextStyle(color: AppColors.muted, fontSize: 11)),
                          ]),
                        ]),
                      ),
                  ]),
                ),
              ],
              if (recent.isNotEmpty) ...[
                SectionHeader('Latest orders', action: 'See all', onAction: () => open(() => _orders(context))),
                for (final r in recent)
                  AppCard(
                    onTap: () => open(() => push(context, RecordScreen(resource: purchasesResource(), row: r))),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${r['requestNo'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w800)),
                          Text('${r['distributorName'] ?? '—'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                          Text('${count(_n(r['units']), 'unit')} · ${day(r['createdAt'])}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                        ]),
                      ),
                      StatusPill(r['status']),
                    ]),
                  ),
              ],
            ]);
          },
        ),
      );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.value, required this.of, required this.color, required this.onTap});

  final String label;
  final num value;
  final num of;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(children: [
            SizedBox(width: 128, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: of == 0 ? 0 : value / of, minHeight: 9, color: color, backgroundColor: AppColors.bg))),
            SizedBox(width: 42, child: Text(number(value), textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800))),
            const Icon(Icons.chevron_right, size: 18, color: AppColors.muted),
          ]),
        ),
      );
}

/// Orders beside verified payments for each month, on one scale.
class _Trend extends StatelessWidget {
  const _Trend(this.rows);

  final List<Json> rows;

  static const _series = [('requests', 'Orders', AppColors.primary), ('verifiedPayments', 'Payments verified', AppColors.accent)];

  @override
  Widget build(BuildContext context) {
    final most = rows.fold<num>(1, (m, r) => _series.fold(m, (m, s) => _n(r[s.$1]) > m ? _n(r[s.$1]) : m));
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 16, children: [
          for (final s in _series)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: s.$3, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 6),
              Text(s.$2, style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
            ]),
        ]),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final r in rows)
            Expanded(
              child: Column(children: [
                Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final s in _series)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Column(children: [
                        Text(number(_n(r[s.$1])), style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppColors.muted)),
                        const SizedBox(height: 2),
                        Container(width: 15, height: 3 + 92 * (_n(r[s.$1]) / most), decoration: BoxDecoration(color: s.$3, borderRadius: const BorderRadius.vertical(top: Radius.circular(4)))),
                      ]),
                    ),
                ]),
                const SizedBox(height: 6),
                Text(monthName(r['month']).split(' ').first.substring(0, 3), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
              ]),
            ),
        ]),
      ]),
    );
  }
}
