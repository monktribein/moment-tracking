import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../config/visit_review.dart';

/// Home (design: 12 customer app): greeting, tiles, latest request.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth is! SignedIn) return const SizedBox.shrink();
    final api = ref.read(apiClientProvider);
    final reviews = ref.watch(visitReviewEnabledProvider);
    return Scaffold(
      body: SafeArea(
        child: Loader<Map<String, dynamic>>(
          load: () async {
            final me = ((await api.get('/v1/customers/me')) as Map).cast<String, dynamic>();
            final recent = await api.page('/v1/complaints', query: {'limit': 1});
            final notes = await api.page('/v1/notifications', query: {'limit': 1});
            // Visits waiting for a review (only when the server has them; never blocks the home screen).
            var waiting = 0;
            if (reviews) {
              try {
                waiting = (await api.page('/v1/visit-reviews')).items.where((r) => (r as Map)['status'] != 'done').length;
              } catch (_) {}
            }
            return {'me': me, 'recent': recent.items, 'unread': notes.extra['unread'] ?? 0, 'waiting': waiting};
          },
          builder: (context, d, reload) {
            final me = d['me'] as Map<String, dynamic>;
            final recent = (d['recent'] as List).cast<Map<String, dynamic>>();
            final unread = (d['unread'] as num?)?.toInt() ?? 0;
            final waiting = (d['waiting'] as num?)?.toInt() ?? 0;
            return ListView(children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                child: Row(children: [
                  const EcoLogo(size: 26),
                  const Spacer(),
                  IconButton(
                    onPressed: () => context.push('/notifications'),
                    icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined, color: EcoColors.blue, size: 28)),
                  ),
                ]),
              ),
              GreetingHeader(name: '${me['name'] ?? auth.user.name}', subtitle: '${_count(me['products'], 'product')} registered · ${_count(me['openComplaints'], 'open request')}'),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (reviews) ...[
                    _ReviewBanner(waiting: waiting, onTap: () async {
                      await context.push('/visit-reviews');
                      await reload();
                    }),
                    const SizedBox(height: 12),
                  ],
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.25,
                    children: [
                      IconTile(icon: Icons.add_circle_rounded, label: 'Register Product', color: EcoColors.blueBright, onTap: () => context.push('/products/new')),
                      IconTile(icon: Icons.verified_user_rounded, label: 'My Products & Warranty', color: EcoColors.orange, onTap: () => context.go('/products')),
                      IconTile(icon: Icons.build_rounded, label: 'Raise a Service Request', color: EcoColors.orangeDark, onTap: () => context.push('/complaints/new')),
                      IconTile(icon: Icons.assignment_rounded, label: 'My Requests (Track Status)', color: EcoColors.blue, onTap: () => context.go('/requests')),
                      IconTile(icon: Icons.notifications_active_rounded, label: 'Alerts & Updates', color: EcoColors.violet, badge: unread, onTap: () => context.push('/notifications')),
                      IconTile(icon: Icons.support_agent_rounded, label: 'Support & Contact Us', color: EcoColors.teal, onTap: () => context.push('/support')),
                    ],
                  ),
                  if (recent.isNotEmpty) ...[
                    const SectionTitle('Recent request'),
                    EcoCard(
                      onTap: () async {
                        await context.push('/complaints/${recent.first['id']}');
                        await reload();
                      },
                      child: Row(children: [
                        const CircleAvatar(backgroundColor: Color(0xFFFFF1E6), child: Icon(Icons.build, color: EcoColors.orange)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${recent.first['complaintNo']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text('${words(recent.first['category'])} · ${recent.first['model']}', style: const TextStyle(color: EcoColors.muted)),
                            Text(inDate(recent.first['createdAt']), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                          ]),
                        ),
                        StatusChip('${recent.first['status']}'),
                      ]),
                    ),
                  ],
                ]),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

/// Visits waiting for the customer's review (or a quiet link to the list when there are none).
class _ReviewBanner extends StatelessWidget {
  const _ReviewBanner({required this.waiting, required this.onTap});

  final int waiting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final has = waiting > 0;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: has ? const Color(0xFFFFF1E6) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: has ? EcoColors.orange : EcoColors.border),
        ),
        child: Row(children: [
          Icon(Icons.rate_review_rounded, color: has ? EcoColors.orangeDark : EcoColors.blue, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(has ? '$waiting visit${waiting == 1 ? '' : 's'} waiting for your review' : 'Visit reviews', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              Text(has ? 'Rate it and confirm with an OTP' : 'See visits you have reviewed', style: const TextStyle(color: EcoColors.muted, fontSize: 12.5)),
            ]),
          ),
          const Icon(Icons.chevron_right),
        ]),
      ),
    );
  }
}

/// "1 product", "3 products".
String _count(Object? n, String noun) => '${n ?? 0} $noun${n == 1 ? '' : 's'}';
