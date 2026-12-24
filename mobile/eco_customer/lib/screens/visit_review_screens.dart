import 'dart:async';

import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../config/visit_review.dart';

/// Visits waiting for the customer's review, then the ones already reviewed.
class VisitReviewsScreen extends ConsumerWidget {
  const VisitReviewsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(apiClientProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Visit reviews')),
      body: Loader<List<Map<String, dynamic>>>(
        load: () async => (await api.page('/v1/visit-reviews')).items.cast<Map<String, dynamic>>(),
        isEmpty: (rows) => rows.isEmpty,
        empty: const EmptyView(icon: Icons.rate_review_outlined, text: 'No visits to review', hint: 'When a field agent visits you, the visit shows up here for your review.'),
        builder: (context, rows, reload) {
          final waiting = rows.where((r) => r['status'] != 'done').toList();
          final done = rows.where((r) => r['status'] == 'done').toList();
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.all(14), children: [
              _Explain(waiting: waiting.length),
              if (waiting.isNotEmpty) ...[
                const SectionTitle('Waiting for your review'),
                for (final r in waiting) _VisitTile(row: r, onTap: () async {
                  await context.push('/visit-reviews/${r['id']}');
                  await reload();
                }),
              ],
              if (done.isNotEmpty) ...[
                const SectionTitle('Reviewed'),
                for (final r in done) _VisitTile(row: r, onTap: () => context.push('/visit-reviews/${r['id']}')),
              ],
            ]),
          );
        },
      ),
    );
  }
}

class _Explain extends StatelessWidget {
  const _Explain({required this.waiting});

  final int waiting;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(14)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.verified_user_rounded, color: EcoColors.blueBright),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            waiting == 0
                ? 'You have reviewed all visits. Thank you.'
                : '$waiting visit${waiting == 1 ? '' : 's'} waiting. Rate the visit, then confirm it with the OTP sent to your phone. The field agent cannot write or change your review.',
            style: const TextStyle(height: 1.4, fontWeight: FontWeight.w600),
          ),
        ),
      ]),
    );
  }
}

class _VisitTile extends StatelessWidget {
  const _VisitTile({required this.row, required this.onTap});

  final Map<String, dynamic> row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final done = row['status'] == 'done';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: EcoCard(
        onTap: onTap,
        child: Row(children: [
          CircleAvatar(
            backgroundColor: done ? const Color(0xFFDCFCE7) : const Color(0xFFFFF1E6),
            child: Icon(done ? Icons.check_circle : Icons.storefront, color: done ? EcoColors.green : EcoColors.orange),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${row['shopName']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              Text('Visited by ${row['agentName']}', style: const TextStyle(color: EcoColors.muted)),
              Text(inDateTime(row['visitedAt']), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
              if (done) Padding(padding: const EdgeInsets.only(top: 4), child: StarRating(value: (row['rating'] as num?)?.toInt() ?? 0, size: 18)),
            ]),
          ),
          if (!done) const _Pill('Review now'),
        ]),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: EcoColors.orange, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
      );
}

/// Review of one visit: rate it, ask for the OTP, type it, submit. Shows the saved review once done.
class VisitReviewScreen extends ConsumerWidget {
  const VisitReviewScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(apiClientProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Review the visit')),
      body: Loader<Map<String, dynamic>>(
        load: () async => ((await api.get('/v1/visit-reviews/$id')) as Map).cast<String, dynamic>(),
        builder: (context, row, reload) => ListView(padding: const EdgeInsets.all(14), children: [
          _VisitHeader(row: row),
          const SizedBox(height: 14),
          if (row['status'] == 'done') _DoneCard(row: row) else _ReviewForm(row: row, onDone: reload),
        ]),
      ),
    );
  }
}

class _VisitHeader extends StatelessWidget {
  const _VisitHeader({required this.row});

  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final minutes = (row['minutes'] as num?)?.toInt();
    return EcoCard(
      child: Row(children: [
        const CircleAvatar(radius: 24, backgroundColor: Color(0xFFE0E7FF), child: Icon(Icons.storefront, color: EcoColors.blue)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${row['shopName']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            const SizedBox(height: 2),
            Text('Visited by ${row['agentName']}', style: const TextStyle(color: EcoColors.muted)),
            Text('${inDateTime(row['visitedAt'])}${minutes != null ? ' · $minutes min' : ''}', style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
          ]),
        ),
      ]),
    );
  }
}

class _DoneCard extends StatelessWidget {
  const _DoneCard({required this.row});

  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final comment = '${row['comment'] ?? ''}'.trim();
    // A review given through the WhatsApp link needed no OTP.
    final byOtp = row['otpVerified'] == true;
    return EcoCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(byOtp ? Icons.verified : Icons.check_circle, color: EcoColors.green),
          const SizedBox(width: 8),
          Expanded(child: Text(byOtp ? 'Review verified with OTP' : 'You reviewed this visit', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: EcoColors.green))),
        ]),
        const SizedBox(height: 10),
        StarRating(value: (row['rating'] as num?)?.toInt() ?? 0, size: 30),
        const SizedBox(height: 8),
        Text(comment.isEmpty ? 'You rated the visit without writing a review.' : comment, style: TextStyle(height: 1.45, color: comment.isEmpty ? EcoColors.muted : null)),
        if (row['reviewedAt'] != null) ...[
          const SizedBox(height: 8),
          Text(inDateTime(row['reviewedAt']), style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
        ],
      ]),
    );
  }
}

class _ReviewForm extends ConsumerStatefulWidget {
  const _ReviewForm({required this.row, required this.onDone});

  final Map<String, dynamic> row;
  final Future<void> Function() onDone;

  @override
  ConsumerState<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends ConsumerState<_ReviewForm> {
  static const _lines = {1: 'Very bad', 2: 'Not good', 3: 'Okay', 4: 'Good', 5: 'Excellent'};

  final _comment = TextEditingController();
  final _otp = TextEditingController();
  Timer? _timer;
  int _rating = 0;
  bool _sent = false;
  bool _busy = false;
  int _wait = 0;
  String? _otpError;
  late String _phone = '${widget.row['phoneMasked'] ?? 'your phone'}';

  String get _path => '/v1/visit-reviews/${widget.row['id']}';
  bool get _otpReady => _otp.text.length == visitReviewOtpLength;

  @override
  void dispose() {
    _timer?.cancel();
    _comment.dispose();
    _otp.dispose();
    super.dispose();
  }

  void _countdown(int seconds) {
    _timer?.cancel();
    setState(() => _wait = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _wait <= 1) {
        t.cancel();
        if (mounted) setState(() => _wait = 0);
        return;
      }
      setState(() => _wait--);
    });
  }

  Future<void> _sendOtp() async {
    setState(() {
      _busy = true;
      _otpError = null;
    });
    final api = ref.read(apiClientProvider);
    Map? res;
    final ok = await runSubmit(context, () async {
      final r = await api.post('$_path/send-otp');
      if (r is Map) res = r;
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    _phone = '${res?['phoneMasked'] ?? _phone}';
    setState(() => _sent = true);
    _countdown((res?['resendAfterSeconds'] as num?)?.toInt() ?? 30);
    showSnack(context, 'OTP sent to $_phone');
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _otpError = null;
    });
    final api = ref.read(apiClientProvider);
    String? wrong;
    final ok = await runSubmit(
      context,
      () async {
        try {
          await api.post('$_path/submit', body: {'otp': _otp.text, 'rating': _rating, if (_comment.text.trim().isNotEmpty) 'comment': _comment.text.trim()});
        } on ApiException catch (e) {
          // A wrong OTP is shown under the OTP box, where the customer can fix it.
          if (e.status == 400 || e.status == 422) {
            wrong = e.message;
            return;
          }
          rethrow;
        }
      },
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _otpError = wrong;
    });
    if (ok && wrong == null) {
      showSnack(context, 'Thank you. Your review is saved.');
      await widget.onDone();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Step(
        number: 1,
        title: 'Rate the visit',
        done: _rating > 0,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: StarRating(value: _rating, size: 40, onChanged: _busy ? null : (v) => setState(() => _rating = v))),
          Center(child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(_rating == 0 ? 'Tap the stars' : _lines[_rating]!, style: TextStyle(fontWeight: FontWeight.w700, color: _rating == 0 ? EcoColors.muted : EcoColors.orange)))),
          const SizedBox(height: 12),
          TextField(
            controller: _comment,
            minLines: 3,
            maxLines: 4,
            maxLength: 500,
            enabled: !_busy,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Write a few lines about the visit (optional)', alignLabelWithHint: true, border: OutlineInputBorder()),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      _Step(
        number: 2,
        title: 'Confirm with OTP',
        locked: _rating == 0,
        lockedText: 'Rate the visit first',
        done: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(_sent ? 'We sent a $visitReviewOtpLength-digit OTP to $_phone.' : 'We will send a $visitReviewOtpLength-digit OTP to $_phone, so we know the review is really yours.', style: const TextStyle(color: EcoColors.muted, height: 1.4)),
          const SizedBox(height: 10),
          if (!_sent)
            FilledButton.icon(
              onPressed: _busy ? null : _sendOtp,
              icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.sms_outlined),
              label: const Text('Send OTP'),
            )
          else ...[
            TextField(
              controller: _otp,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              maxLength: visitReviewOtpLength,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 10),
              onChanged: (_) => setState(() => _otpError = null),
              decoration: InputDecoration(hintText: '••••••', counterText: '', errorText: _otpError, border: const OutlineInputBorder()),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busy || _wait > 0 ? null : () {
                  _otp.clear();
                  _sendOtp();
                },
                child: Text(_wait > 0 ? 'Resend OTP in ${_wait}s' : 'Resend OTP'),
              ),
            ),
          ],
        ]),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: _busy || _rating == 0 || !_sent || !_otpReady ? null : _submit,
        icon: _busy && _sent ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.verified),
        label: const Text('Submit verified review'),
      ),
      const SizedBox(height: 8),
      const Text('Your review goes to the company. The field agent cannot see it before you submit, and cannot change it.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: EcoColors.muted)),
      const SizedBox(height: 24),
    ]);
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.title, required this.child, required this.done, this.locked = false, this.lockedText = ''});

  final int number;
  final String title;
  final Widget child;
  final bool done;
  final bool locked;
  final String lockedText;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: locked ? 0.55 : 1,
      child: EcoCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(
              radius: 13,
              backgroundColor: done ? EcoColors.green : EcoColors.blueBright,
              child: done ? const Icon(Icons.check, size: 16, color: Colors.white) : Text('$number', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
            if (locked) Text(lockedText, style: const TextStyle(color: EcoColors.muted, fontSize: 12)),
          ]),
          const SizedBox(height: 12),
          IgnorePointer(ignoring: locked, child: child),
        ]),
      ),
    );
  }
}
