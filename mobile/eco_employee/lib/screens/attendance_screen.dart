import 'dart:async';

import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../tracking/route_consent.dart';
import '../tracking/route_tracker.dart';
import '../util/location.dart';

String _km(Object? v) => v is num ? '${v.toStringAsFixed(1)} km' : '—';

String _ago(DateTime? at) {
  if (at == null) return 'no point yet';
  final m = DateTime.now().difference(at).inMinutes;
  if (m <= 0) return 'just now';
  if (m < 60) return '$m min ago';
  return '${m ~/ 60} h ${m % 60} min ago';
}

/// Daily attendance (design: "Attendance" screen): GPS check-in/out card, work hours, the route
/// recorded on duty, and the history.
class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({super.key});

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  final _days = GlobalKey<PagedListState>();
  bool _busy = false;

  Future<void> _mark(bool checkIn) async {
    final tracker = ref.read(routeTrackerProvider);
    // Route recording is part of being on duty: agreed once, before the first check-in.
    if (checkIn && !await ensureRouteConsent(context, tracker)) return;
    if (!mounted) return;
    setState(() => _busy = true);
    // Check-out: send the last route points first, so the day's distance includes them.
    if (!checkIn) await tracker.endShift();
    if (!mounted) {
      if (!checkIn) await tracker.startShift(); // not checked out after all: keep recording
      return;
    }
    final api = ref.read(apiClientProvider);
    final ok = await runSubmit(context, () async {
      final fix = await currentFix(context);
      try {
        await api.post('/v1/attendance/${checkIn ? 'check-in' : 'check-out'}', body: {'lat': fix.latitude, 'lng': fix.longitude, 'accuracy': fix.accuracy, 'mode': 'field'});
      } on ApiException catch (e) {
        // Already done (e.g. a retry after a lost response): nothing to repeat.
        if (e.status != 409 || !e.message.toLowerCase().contains('already')) rethrow;
      }
    }, success: checkIn ? 'Checked in. Your route is recorded until you check out.' : 'Checked out. Route recording has stopped.');
    // Checked in: start recording. Check-out failed: still on duty, so keep recording.
    if (checkIn == ok) await tracker.startShift();
    if (mounted) setState(() => _busy = false);
    await _days.currentState?.reload();
  }

  /// One page of the history. The first one brings today along.
  Future<Paged> _load(int page) async {
    final api = ref.read(apiClientProvider);
    final days = api.page('/v1/attendance/history', query: {'limit': 30, 'page': page});
    if (page > 1) return days;
    unawaited(ref.read(routeTrackerProvider).refresh());
    final today = api.get('/v1/attendance/today');
    await Future.wait([days, today]);
    return (await days).withItems((await days).items, extra: {'today': await today});
  }

  @override
  Widget build(BuildContext context) {
    final tracker = ref.read(routeTrackerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Attendance')),
      body: PagedList(
        key: _days,
        load: _load,
        skeleton: const EcoBoard(tiles: 0, panels: 1, rows: 5),
        empty: const EmptyView(text: 'No attendance yet', hint: 'Your days show here once you check in.', icon: Icons.event_available_outlined),
        header: (all) {
          final today = all.extra['today'] as Map?;
          final checkedIn = today?['checkedIn'] == true;
          final checkedOut = today?['checkedOut'] == true;
          final start = DateTime.tryParse('${today?['checkInTime'] ?? ''}');
          final minutes = checkedOut ? (today?['totalWorkingMinutes'] as num?) : (start == null ? null : DateTime.now().difference(start.toLocal()).inMinutes);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            EcoCard(
              color: checkedIn ? const Color(0xFFEFFAF3) : null,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(checkedIn ? Icons.check_circle : Icons.radio_button_unchecked, color: checkedIn ? EcoColors.green : EcoColors.muted, size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(checkedOut ? 'Checked out' : (checkedIn ? 'Checked in' : 'Not checked in'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: EcoColors.green)),
                      Text(checkedIn ? 'Today, ${inTime(today?['checkInTime'])}' : inDate(todayIst()), style: const TextStyle(color: EcoColors.muted)),
                    ]),
                  ),
                  const Icon(Icons.location_on, color: EcoColors.blue),
                ]),
                const SizedBox(height: 12),
                IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: StatTile(label: 'Work hours', value: hoursText(minutes), icon: Icons.schedule, color: EcoColors.blue)),
                  const SizedBox(width: 8),
                  Expanded(child: StatTile(label: 'Check-out', value: checkedOut ? inTime(today?['checkOutTime']) : '—', icon: Icons.logout, color: EcoColors.orange)),
                ])),
                const SizedBox(height: 8),
                if (!checkedIn)
                  ElevatedButton.icon(onPressed: _busy ? null : () => _mark(true), icon: const Icon(Icons.login), label: Text(_busy ? 'Getting location…' : 'Check-in (GPS)'))
                else if (!checkedOut)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: EcoColors.red, side: const BorderSide(color: EcoColors.red)),
                    onPressed: _busy ? null : () => _mark(false),
                    icon: const Icon(Icons.logout),
                    label: Text(_busy ? 'Getting location…' : 'Check-out'),
                  )
                else
                  const Text('Attendance complete for today.', style: TextStyle(color: EcoColors.muted)),
                const SizedBox(height: 4),
                const Text('Your route is recorded while you are checked in (a notification shows on the phone). It stops when you check out.', style: TextStyle(fontSize: 12, color: EcoColors.muted)),
              ]),
            ),
            if (checkedIn) _RouteCard(tracker: tracker, onDuty: !checkedOut, savedKm: today?['distanceKm']),
            const SectionTitle('History'),
          ]);
        },
        row: (_, a, __) => EcoCard(
          child: CardRow(
            lines: [
              Text(inDate(a['date']), style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('In ${inTime(a['checkInTime'])} · Out ${a['checkOutTime'] == null ? '—' : inTime(a['checkOutTime'])}', style: const TextStyle(color: EcoColors.muted)),
              if (a['distanceKm'] is num) Text('Route ${_km(a['distanceKm'])}', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
            ],
            end: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (a['totalWorkingMinutes'] is num) Padding(padding: const EdgeInsets.only(right: 8), child: Text(hoursText(a['totalWorkingMinutes'] as num), style: const TextStyle(fontWeight: FontWeight.w600))),
                StatusChip('${a['status']}'),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// Today's route recording: on or paused (and why), distance so far, points waiting to upload.
class _RouteCard extends StatelessWidget {
  const _RouteCard({required this.tracker, required this.onDuty, required this.savedKm});

  final RouteTracker tracker;
  final bool onDuty;
  final Object? savedKm;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: tracker,
      builder: (context, _) {
        if (!onDuty) {
          return EcoCard(
            child: Row(children: [
              const Icon(Icons.route, color: EcoColors.blue),
              const SizedBox(width: 10),
              Expanded(child: Text('Route today: ${_km(savedKm ?? tracker.todayKm)}', style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
          );
        }
        final problem = tracker.problem;
        final ok = tracker.isRecording && problem == null;
        final colour = ok ? EcoColors.green : EcoColors.amber;
        return EcoCard(
          color: ok ? null : const Color(0xFFFFF7ED),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(ok ? Icons.route : Icons.warning_amber_rounded, color: colour, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ok ? 'Route recording on' : 'Route recording paused', style: TextStyle(fontWeight: FontWeight.w800, color: colour)),
                  Text('Last point ${_ago(tracker.lastPointAt)} · ${_km(tracker.todayKm)} today', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                  if (tracker.pendingPoints > 0) Text('${tracker.pendingPoints} point(s) waiting to upload', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                ]),
              ),
            ]),
            if (problem != null) ...[
              const SizedBox(height: 8),
              Text(problem, style: const TextStyle(color: EcoColors.text)),
              const SizedBox(height: 8),
              Row(children: [
                if (tracker.locationBlocked) ...[
                  Expanded(child: OutlinedButton(onPressed: () => openAppSettings(), child: const Text('Open settings'))),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      await tracker.startShift();
                      await tracker.flush();
                    },
                    child: const Text('Try again'),
                  ),
                ),
              ]),
            ],
            const SizedBox(height: 6),
            const Text(
              'If recording stops when the screen is off, set the battery use of Eco Sor Employee to "Unrestricted" (Settings → Apps → Eco Sor Employee → Battery) and do not swipe the app away while on duty.',
              style: TextStyle(fontSize: 11, color: EcoColors.muted),
            ),
          ]),
        );
      },
    );
  }
}
