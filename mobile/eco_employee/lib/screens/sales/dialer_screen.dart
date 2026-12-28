import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _dialerChannel = MethodChannel('com.ecosor.employee/dialer');
const _dialerEvents = EventChannel('com.ecosor.employee/dialer_events');

String _uuid() {
  final r = Random.secure();
  final bytes = List<int>.generate(12, (_) => r.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// P0 Sales Dialer: assigned queue, manual dial, server dial-permit, native SIM launch & disposition capture.
class DialerScreen extends ConsumerStatefulWidget {
  const DialerScreen({super.key});

  @override
  ConsumerState<DialerScreen> createState() => _DialerScreenState();
}

class _DialerScreenState extends ConsumerState<DialerScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _queueKey = GlobalKey<LoaderState<List<dynamic>>>();
  final _reportKey = GlobalKey<LoaderState<Map<String, dynamic>>>();

  StreamSubscription<dynamic>? _callSub;
  Timer? _seqTimer;
  int _seqCountdown = 0;
  bool _autoNext = false;
  List<Map<String, String>> _simAccounts = const [];
  String? _selectedSimId;
  List<dynamic> _lastQueue = const [];

  String? _activeAttemptId;
  String? _activeLeadName;
  DateTime? _offhookAt;
  bool _sawOffhook = false;
  int _localSeq = 0;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _restorePendingAttempt();
    _loadSimAccounts();
    _sendPresence('online');
    _callSub = _dialerEvents.receiveBroadcastStream().listen(_onNativeCallState, onError: (_) {});
  }

  @override
  void dispose() {
    _seqTimer?.cancel();
    _callSub?.cancel();
    _sendPresence('offline');
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadSimAccounts() async {
    try {
      final raw = await _dialerChannel.invokeMethod<List<dynamic>>('getSimAccounts');
      if (raw != null && mounted) {
        setState(() {
          _simAccounts = raw.map((e) => Map<String, String>.from(e as Map)).toList();
          if (_simAccounts.isNotEmpty && _selectedSimId == null) {
            _selectedSimId = _simAccounts.first['id'];
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _sendPresence(String status, {String? attemptId}) async {
    try {
      await ref.read(apiClientProvider).post('/v1/dialer/presence/heartbeat', body: {
        'status': status,
        if (attemptId != null) 'activeAttemptId': attemptId,
      });
    } catch (_) {}
  }

  void _cancelSequentialCountdown() {
    _seqTimer?.cancel();
    _seqTimer = null;
    if (mounted && _seqCountdown > 0) setState(() => _seqCountdown = 0);
  }

  void _startSequentialCountdown() {
    _cancelSequentialCountdown();
    if (!_autoNext || _lastQueue.isEmpty) return;
    final next = _lastQueue.first as Map<String, dynamic>;
    setState(() => _seqCountdown = 4);
    _seqTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_seqCountdown <= 1) {
        t.cancel();
        setState(() => _seqCountdown = 0);
        _placePermittedCall(leadId: '${next['id']}', campaignId: '${next['campaignId']}', label: '${next['name']}');
      } else {
        setState(() => _seqCountdown -= 1);
      }
    });
  }

  Future<void> _restorePendingAttempt() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('dialer_pending_attempt');
    if (raw == null || !mounted) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _activeAttemptId = m['attemptId'] as String?;
      _activeLeadName = m['leadName'] as String?;
    } catch (_) {}
  }

  Future<void> _savePendingAttempt(String? attemptId, String? leadName) async {
    final prefs = await SharedPreferences.getInstance();
    if (attemptId == null) {
      await prefs.remove('dialer_pending_attempt');
    } else {
      await prefs.setString('dialer_pending_attempt', jsonEncode({'attemptId': attemptId, 'leadName': leadName}));
    }
  }

  Future<void> _onNativeCallState(dynamic event) async {
    if (event is! Map || _activeAttemptId == null) return;
    final state = '${event['state'] ?? ''}';
    final attemptId = _activeAttemptId!;

    if (state == 'OFFHOOK') {
      _sawOffhook = true;
      _offhookAt ??= DateTime.now();
      await _syncSingleEvent(attemptId, 'CALL_OBSERVED', {'nativeState': 'OFFHOOK'});
    } else if (state == 'IDLE' && _sawOffhook) {
      _sawOffhook = false;
      final durationSec = _offhookAt != null ? DateTime.now().difference(_offhookAt!).inSeconds : 0;
      _offhookAt = null;
      await _syncSingleEvent(attemptId, 'CALL_ENDED', {'durationSec': durationSec});
      if (mounted) {
        _openDispositionSheet(attemptId, _activeLeadName ?? 'Call', durationSec: durationSec);
      }
    }
  }

  Future<void> _syncSingleEvent(String attemptId, String eventType, Map<String, dynamic> payload) async {
    final api = ref.read(apiClientProvider);
    _localSeq += 1;
    try {
      await api.post('/v1/dialer/sync/events', body: {
        'deviceId': 'android-employee',
        'events': [
          {
            'eventId': _uuid(),
            'attemptId': attemptId,
            'localSeq': _localSeq,
            'eventType': eventType,
            'capturedAt': DateTime.now().toUtc().toIso8601String(),
            'payload': payload,
          }
        ],
      });
    } catch (_) {
      // Non-fatal: disposition save will still reconcile the attempt on the server.
    }
  }

  Future<void> _placePermittedCall({String? leadId, String? campaignId, String? manualPhone, required String label}) async {
    final api = ref.read(apiClientProvider);
    final attemptId = _uuid();
    _localSeq = 0;

    // Request runtime CALL_PHONE + READ_PHONE_STATE if not granted (falls back to ACTION_DIAL if denied).
    try {
      await _dialerChannel.invokeMethod('requestCallPermissions');
    } catch (_) {}

    try {
      final authRes = await api.post('/v1/dialer/calls/authorize', body: {
        if (leadId != null) 'leadId': leadId,
        if (campaignId != null) 'campaignId': campaignId,
        if (manualPhone != null) 'phone': manualPhone,
        'attemptId': attemptId,
        'deviceId': 'android-employee',
        if (_selectedSimId != null) 'simAccountId': _selectedSimId,
        'origin': leadId != null ? 'assigned' : 'manual',
      }) as Map<String, dynamic>;

      final permitId = '${authRes['permitId']}';
      final consumeRes = await api.post('/v1/dialer/calls/$permitId/consume', body: {
        'deviceId': 'android-employee',
        if (_selectedSimId != null) 'simAccountId': _selectedSimId,
      }) as Map<String, dynamic>;

      final rawPhone = '${consumeRes['phone'] ?? ''}';
      if (rawPhone.isEmpty) {
        if (mounted) showSnack(context, 'Phone number not available for launch', error: true);
        return;
      }

      _activeAttemptId = attemptId;
      _activeLeadName = label;
      _sawOffhook = false;
      _offhookAt = null;
      await _savePendingAttempt(attemptId, label);
      _sendPresence('on_call', attemptId: attemptId);

      await _dialerChannel.invokeMethod('launchCall', {
        'phone': rawPhone,
        if (_selectedSimId != null) 'simAccountId': _selectedSimId,
      });
      await _syncSingleEvent(attemptId, 'CALL_LAUNCHED', {});

      // In case device OEM blocks IDLE callback or user uses ACTION_DIAL fallback,
      // show a quick action banner / allow manual disposition from the queue/report.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Dialing $label...'),
            action: SnackBarAction(
              label: 'Log Outcome',
              onPressed: () => _openDispositionSheet(attemptId, label),
            ),
            duration: const Duration(seconds: 8),
          ),
        );
      }
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  Future<void> _openManualDial() async {
    final ctrl = TextEditingController();
    final phone = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Manual work dial'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Phone number', hintText: '10-digit mobile number'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Dial')),
        ],
      ),
    );
    if (phone != null && phone.isNotEmpty) {
      await _placePermittedCall(manualPhone: phone, label: phone);
    }
  }

  Future<void> _openDispositionSheet(String attemptId, String label, {int? durationSec}) async {
    String disposition = 'interested';
    String techResult = (durationSec ?? 0) > 0 ? 'connected_evidence' : 'unknown';
    final notesCtrl = TextEditingController();
    DateTime? followupAt;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Call disposition · $label', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: techResult,
                decoration: const InputDecoration(labelText: 'Connection status'),
                items: const [
                  DropdownMenuItem(value: 'connected_evidence', child: Text('Connected')),
                  DropdownMenuItem(value: 'no_connect_evidence', child: Text('Not connected')),
                  DropdownMenuItem(value: 'busy', child: Text('Busy')),
                  DropdownMenuItem(value: 'missed', child: Text('No answer / Missed')),
                  DropdownMenuItem(value: 'unknown', child: Text('Unknown')),
                ],
                onChanged: (v) => setSheet(() => techResult = v ?? techResult),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: disposition,
                decoration: const InputDecoration(labelText: 'Customer response'),
                items: const [
                  DropdownMenuItem(value: 'interested', child: Text('Interested')),
                  DropdownMenuItem(value: 'follow_up', child: Text('Follow-up requested')),
                  DropdownMenuItem(value: 'not_interested', child: Text('Not interested')),
                  DropdownMenuItem(value: 'no_response', child: Text('No response')),
                  DropdownMenuItem(value: 'wrong_number', child: Text('Wrong number')),
                  DropdownMenuItem(value: 'dnc_request', child: Text('Do Not Call (DNC)')),
                  DropdownMenuItem(value: 'converted_reported', child: Text('Converted / Order')),
                  DropdownMenuItem(value: 'other', child: Text('Other')),
                ],
                onChanged: (v) => setSheet(() => disposition = v ?? disposition),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Discussion notes', hintText: 'Summary of call...'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(context: ctx, initialDate: now.add(const Duration(days: 1)), firstDate: now, lastDate: now.add(const Duration(days: 90)));
                  if (d != null) setSheet(() => followupAt = DateTime(d.year, d.month, d.day, 11, 0));
                },
                icon: const Icon(Icons.event_outlined),
                label: Text(followupAt == null ? 'Set follow-up date (optional)' : 'Follow-up: ${followupAt!.toLocal().toString().substring(0, 10)}'),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () async {
                  final api = ref.read(apiClientProvider);
                  final ok = await runSubmit(
                    ctx,
                    () => api.post('/v1/dialer/calls/$attemptId/dispositions', body: {
                      'dispositionCode': disposition,
                      'technicalResult': techResult,
                      if (notesCtrl.text.trim().isNotEmpty) 'notes': notesCtrl.text.trim(),
                      if (durationSec != null) 'durationSec': durationSec,
                      if (followupAt != null) 'nextFollowupAt': followupAt!.toUtc().toIso8601String(),
                    }),
                    success: 'Disposition saved',
                  );
                  if (ok && ctx.mounted) Navigator.pop(ctx, true);
                },
                child: const Text('Save Disposition'),
              ),
            ]),
          ),
        ),
      ),
    );

    if (saved == true) {
      if (_activeAttemptId == attemptId) {
        _activeAttemptId = null;
        _activeLeadName = null;
        await _savePendingAttempt(null, null);
      }
      _sendPresence('online');
      _queueKey.currentState?.reload();
      _reportKey.currentState?.reload();
      _startSequentialCountdown();
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.read(apiClientProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sales Dialer'),
        actions: [
          IconButton(icon: const Icon(Icons.dialpad), tooltip: 'Manual dial', onPressed: _openManualDial),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Call Queue'),
            Tab(text: 'My Report'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          Loader<List<dynamic>>(
            key: _queueKey,
            load: () async {
              final q = (await api.get('/v1/dialer/queue')) as List<dynamic>;
              _lastQueue = q;
              return q;
            },
            isEmpty: (items) => items.isEmpty,
            empty: const EmptyView(
              text: 'No leads in your dialer queue',
              hint: 'Ask your manager to assign leads or use the dialpad button for manual calls.',
              icon: Icons.phone_in_talk_outlined,
            ),
            builder: (context, items, reload) => Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: Row(children: [
                  if (_simAccounts.length > 1)
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _selectedSimId,
                        isDense: true,
                        decoration: const InputDecoration(labelText: 'Work SIM', contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                        items: _simAccounts.map((s) => DropdownMenuItem(value: s['id'], child: Text('${s['label']}'))).toList(),
                        onChanged: (v) => setState(() => _selectedSimId = v),
                      ),
                    ),
                  if (_simAccounts.length > 1) const SizedBox(width: 10),
                  FilterChip(
                    label: const Text('Auto-Next (4s)'),
                    selected: _autoNext,
                    onSelected: (v) {
                      setState(() => _autoNext = v);
                      if (!v) _cancelSequentialCountdown();
                    },
                  ),
                ]),
              ),
              if (_seqCountdown > 0)
                Container(
                  margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: EcoColors.orange.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                  child: Row(children: [
                    Expanded(child: Text('Next call in ${_seqCountdown}s...', style: const TextStyle(fontWeight: FontWeight.w700))),
                    TextButton(onPressed: _cancelSequentialCountdown, child: const Text('Cancel')),
                  ]),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: reload,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final l = items[i] as Map<String, dynamic>;
                      return EcoCard(
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${l['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                              const SizedBox(height: 2),
                              Text('${l['phoneMasked']} · ${l['campaignName'] ?? ''}', style: const TextStyle(color: EcoColors.muted, fontSize: 13)),
                              if ((l['city'] ?? '').toString().isNotEmpty || (l['category'] ?? '').toString().isNotEmpty)
                                Text([l['city'], l['category']].where((e) => (e ?? '').toString().isNotEmpty).join(' · '), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                              if ((l['lastNote'] ?? '').toString().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text('Note: ${l['lastNote']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                                ),
                              const SizedBox(height: 6),
                              Row(children: [
                                StatusChip('${l['status']}'),
                                const SizedBox(width: 8),
                                Text('Attempts: ${l['attemptCount'] ?? 0}', style: const TextStyle(fontSize: 12, color: EcoColors.muted)),
                              ]),
                            ]),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            onPressed: () {
                              _cancelSequentialCountdown();
                              _placePermittedCall(
                                leadId: '${l['id']}',
                                campaignId: '${l['campaignId']}',
                                label: '${l['name']}',
                              );
                            },
                            icon: const Icon(Icons.call, size: 18),
                            label: const Text('Call'),
                          ),
                        ]),
                      );
                    },
                  ),
                ),
              ),
            ]),
          ),
          Loader<Map<String, dynamic>>(
            key: _reportKey,
            load: () async {
              final s = await api.get('/v1/dialer/summary') as Map<String, dynamic>;
              final c = await api.page('/v1/dialer/calls', query: {'limit': 30});
              return {'summary': s, 'calls': c.items};
            },
            builder: (context, data, reload) {
              final s = (data['summary'] as Map<String, dynamic>?) ?? {};
              final calls = (data['calls'] as List<dynamic>?) ?? [];
              return RefreshIndicator(
                onRefresh: reload,
                child: ListView(padding: const EdgeInsets.all(14), children: [
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: 2.0,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 8,
                    children: [
                      StatTile(label: "Today's calls", value: '${s['todayCalls'] ?? 0}', icon: Icons.call_outlined, color: EcoColors.blue),
                      StatTile(label: 'Connected rate', value: '${s['connectionRate'] ?? 0}%', icon: Icons.check_circle_outline, color: EcoColors.green),
                      StatTile(label: 'Total calls', value: '${s['totalCalls'] ?? 0}', icon: Icons.history, color: EcoColors.violet),
                      StatTile(label: 'Talk time (s)', value: '${s['talkTimeSec'] ?? 0}', icon: Icons.timer_outlined, color: EcoColors.orange),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('Recent call attempts', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 8),
                  for (final c in calls)
                    EcoCard(
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${c['leadName'] ?? 'Manual dial'} (${c['phoneMasked']})', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${inDateTime(c['startedAt'])} · ${c['durationSec'] ?? 0}s', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
                            if ((c['notes'] ?? '').toString().isNotEmpty) Text('${c['notes']}', style: const TextStyle(fontSize: 12), maxLines: 2),
                          ]),
                        ),
                        if (c['dispositionCode'] == null)
                          TextButton(
                            onPressed: () => _openDispositionSheet('${c['id']}', '${c['leadName'] ?? c['phoneMasked']}'),
                            child: const Text('Log'),
                          )
                        else
                          StatusChip('${c['dispositionCode']}'),
                      ]),
                    ),
                ]),
              );
            },
          ),
        ],
      ),
    );
  }
}
