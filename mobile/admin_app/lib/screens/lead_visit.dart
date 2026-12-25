import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

/// The parts of a lead shown by [LeadVisitCards].
const leadVisitKeys = ['visit', 'completion', 'review'];

/// What happened at the shop: the agent's check-in and check-out, the photos the lead
/// was completed with, and what the customer said about the visit.
class LeadVisitCards extends StatelessWidget {
  const LeadVisitCards(this.lead, {super.key});

  final Json lead;

  Json? _part(String key) => lead[key] is Map ? Json.from(lead[key] as Map) : null;

  @override
  Widget build(BuildContext context) {
    final visit = _part('visit'), done = _part('completion');
    final review = _part('review') ?? (done?['review'] is Map ? Json.from(done!['review'] as Map) : null);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (visit?['checkedInAt'] != null) ...[const SectionHeader('Shop visit'), _visit(context, visit!)],
      if (done != null) ...[const SectionHeader('Completed with'), _completion(context, done)],
      if (review != null) ...[const SectionHeader('Customer review'), _review(review)],
    ]);
  }

  Widget _visit(BuildContext context, Json v) {
    final inAt = DateTime.tryParse('${v['checkedInAt']}'), outAt = DateTime.tryParse('${v['checkedOutAt'] ?? ''}');
    final metres = v['distanceFromShopM'] as num?;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if ('${v['agentName'] ?? ''}'.isNotEmpty) _Line(Icons.person_outline, 'Field agent', '${v['agentName']}'),
        _Line(Icons.login, 'Checked in', dateTime(v['checkedInAt']), onTap: _map(context, v['checkInLocation'])),
        _Line(
          Icons.logout,
          'Checked out',
          outAt == null ? 'Still at the shop' : '${dateTime(v['checkedOutAt'])}${inAt == null ? '' : ' · ${minutes(outAt.difference(inAt).inMinutes)}'}',
          onTap: _map(context, v['checkOutLocation']),
        ),
        if (metres != null) _Line(Icons.social_distance_outlined, 'From the shop', metres >= 1000 ? '${(metres / 1000).toStringAsFixed(1)} km' : '${metres.round()} m', color: metres > 300 ? AppColors.amber : null),
        _Line(
          v['otpVerifiedAt'] == null ? Icons.gpp_maybe_outlined : Icons.verified_user_outlined,
          "Customer's OTP",
          v['otpVerifiedAt'] == null ? 'Not verified' : 'Verified · ${dateTime(v['otpVerifiedAt'])}',
          color: v['otpVerifiedAt'] == null ? AppColors.amber : AppColors.green,
        ),
      ]),
    );
  }

  Widget _completion(BuildContext context, Json c) {
    final photos = [for (final p in (c['images'] as List? ?? const [])) if ('$p'.startsWith('http')) '$p'];
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Line(Icons.check_circle_outline, 'Completed', dateTime(c['completedAt']), color: AppColors.green, onTap: _map(context, c['location'])),
        if ('${c['byName'] ?? ''}'.isNotEmpty) _Line(Icons.person_outline, 'By', [c['byName'], c['byCode']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ')),
        if ('${c['note'] ?? ''}'.isNotEmpty) _Line(Icons.notes, 'Note', '${c['note']}'),
        if (photos.isNotEmpty) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: photos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => InkWell(
                onTap: () => push<void>(context, _PhotoScreen(photos, i)),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(photos[i], width: 92, height: 92, fit: BoxFit.cover, errorBuilder: (_, _, _) => const _NoPhoto()),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _review(Json r) {
    final rating = r['rating'] as num?;
    if (rating == null) {
      return AppCard(child: _Line(Icons.hourglass_empty, 'Waiting', 'Asked on ${dateTime(r['requestedAt'])}. The customer has not answered yet.', color: AppColors.amber));
    }
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          for (var i = 1; i <= 5; i++) Icon(i <= rating ? Icons.star_rounded : Icons.star_outline_rounded, color: AppColors.amber, size: 26),
          const SizedBox(width: 8),
          Text('$rating / 5', style: const TextStyle(fontWeight: FontWeight.w800)),
        ]),
        if ('${r['comment'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('“${r['comment']}”', style: const TextStyle(fontSize: 14, height: 1.35))),
        const SizedBox(height: 6),
        Text(
          ['Reviewed ${dateTime(r['reviewedAt'])}', if (r['otpVerified'] == true) 'confirmed with an OTP' else if ('${r['phone'] ?? ''}'.isNotEmpty) 'through the link sent to ${r['phone']}'].join(' · '),
          style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
        ),
      ]),
    );
  }

  VoidCallback? _map(BuildContext context, Object? at) => at is Map && at['lat'] != null && at['lng'] != null ? () => openLink(context, 'https://www.google.com/maps/search/?api=1&query=${at['lat']},${at['lng']}') : null;
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.label, this.value, {this.color, this.onTap});

  final IconData icon;
  final String label;
  final String value;
  final Color? color;

  /// Opens the place on the map.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 18, color: color ?? AppColors.muted),
            const SizedBox(width: 10),
            SizedBox(width: 104, child: Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 13))),
            Expanded(child: Text(value, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: color))),
            if (onTap != null) const Icon(Icons.place_outlined, size: 18, color: AppColors.primary),
          ]),
        ),
      );
}

class _NoPhoto extends StatelessWidget {
  const _NoPhoto();

  @override
  Widget build(BuildContext context) => Container(width: 92, height: 92, color: AppColors.line, child: const Icon(Icons.image_not_supported_outlined, color: AppColors.muted));
}

/// The photos full screen: swipe between them, pinch to zoom.
class _PhotoScreen extends StatelessWidget {
  const _PhotoScreen(this.photos, this.first);

  final List<String> photos;
  final int first;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(count(photos.length, 'photo'), style: const TextStyle(color: Colors.white))),
        body: PageView(
          controller: PageController(initialPage: first),
          children: [for (final p in photos) InteractiveViewer(child: Center(child: Image.network(p, errorBuilder: (_, _, _) => const _NoPhoto())))],
        ),
      );
}
