import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../config/visit_review.dart';

typedef _Figures = ({Map<String, dynamic> me, Map<String, dynamic>? recent, int unread, int waiting});

/// Home (design: 12 customer app): greeting, tiles, latest request.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<_Figures> _load(ApiClient api, bool reviews) async {
    final me = api.get('/v1/customers/me');
    final recent = api.page('/v1/complaints', query: {'limit': 1});
    final notes = api.page('/v1/notifications', query: {'limit': 1});
    // Visits waiting for a review (only when the server has them; never blocks the home screen).
    final waiting = reviews
        ? api.page('/v1/visit-reviews', query: {'limit': 100}).then((p) => p.items.where((r) => r['status'] != 'done').length).catchError((_) => 0)
        : Future.value(0);
    await Future.wait([me, recent, notes, waiting]);
    return (
      me: ((await me) as Map).cast<String, dynamic>(),
      recent: (await recent).items.firstOrNull,
      unread: ((await notes).extra['unread'] as num?)?.toInt() ?? 0,
      waiting: await waiting,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth is! SignedIn) return const SizedBox.shrink();
    final reviews = ref.watch(visitReviewEnabledProvider);
    return Scaffold(
      body: SafeArea(
        child: Loader<_Figures>(
          load: () => _load(ref.read(apiClientProvider), reviews),
          // Everything but the figures is known before they arrive.
          skeleton: _Home(name: auth.user.name, reviews: reviews),
          builder: (_, d, _) => _Home(name: '${d.me['name'] ?? auth.user.name}', reviews: reviews, figures: d),
        ),
      ),
    );
  }
}

class _Home extends StatelessWidget {
  const _Home({required this.name, required this.reviews, this.figures});

  final String name;
  final bool reviews;

  /// Null while they are loading.
  final _Figures? figures;

  @override
  Widget build(BuildContext context) {
    final d = figures;
    final unread = d?.unread ?? 0;
    final recent = d?.recent;
    return ListView(children: [
      Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(children: [
          const EcoLogo(size: 26),
          const Spacer(),
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => context.push('/notifications'),
            icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined, color: EcoColors.blue, size: 28)),
          ),
        ]),
      ),
      GreetingHeader(name: name, subtitle: '${_count(d?.me['products'], 'product')} registered · ${_count(d?.me['openComplaints'], 'open request')}', waiting: d == null),
      Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (reviews) ...[
            _ReviewBanner(waiting: d?.waiting ?? 0, onTap: () => context.push('/visit-reviews')),
            const SizedBox(height: 12),
          ],
          TileGrid([
            IconTile(icon: Icons.add_circle_rounded, label: 'Register Product', color: EcoColors.blueBright, onTap: () => context.push('/products/new')),
            IconTile(icon: Icons.verified_user_rounded, label: 'My Products & Warranty', color: EcoColors.orange, onTap: () => context.go('/products')),
            IconTile(icon: Icons.build_rounded, label: 'Raise a Service Request', color: EcoColors.orangeDark, onTap: () => context.push('/complaints/new')),
            IconTile(icon: Icons.assignment_rounded, label: 'My Requests (Track Status)', color: EcoColors.blue, onTap: () => context.go('/requests')),
            IconTile(icon: Icons.notifications_active_rounded, label: 'Alerts & Updates', color: EcoColors.violet, badge: unread, onTap: () => context.push('/notifications')),
            IconTile(icon: Icons.support_agent_rounded, label: 'Support & Contact Us', color: EcoColors.teal, onTap: () => context.push('/support')),
          ], columns: 2),
          if (d == null || recent != null) const SectionTitle('Recent request'),
          if (d == null) const SkeletonList(rows: 1, lines: 2, inList: true, radius: 16, gap: 6, padding: EdgeInsets.only(top: 6)),
          if (recent != null)
            EcoCard(
              onTap: () => context.push('/complaints/${recent['id']}'),
              child: Row(children: [
                const CircleAvatar(backgroundColor: Color(0xFFFFF1E6), child: Icon(Icons.build, color: EcoColors.orange)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${recent['complaintNo']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text('${words(recent['category'])} · ${recent['model']}', style: const TextStyle(color: EcoColors.muted)),
                    Text(inDate(recent['createdAt']), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                  ]),
                ),
                StatusChip('${recent['status']}'),
              ]),
            ),
        ]),
      ),
    ]);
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
