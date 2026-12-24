import 'dart:async';

import 'package:flutter/material.dart';

import '../config/lead_review.dart';
import '../models/lead_review.dart';
import '../theme/app_theme.dart';

/// The last 10 digits of [phone] with the middle hidden, e.g. `98••••3210`.
String maskPhone(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 10) return digits.isEmpty ? 'the customer\'s phone' : digits;
  final ten = digits.substring(digits.length - 10);
  return '${ten.substring(0, 2)}••••${ten.substring(6)}';
}

/// Step "customer review". The customer reviews from their own phone: they get a link there, rate the visit and
/// write a comment themselves. This card only sends the request, waits, and shows the review. The agent types
/// nothing.
class CustomerReviewRequestCard extends StatefulWidget {
  const CustomerReviewRequestCard({
    super.key,
    required this.phone,
    required this.onSend,
    required this.onCheck,
    required this.onDone,
    this.enabled = true,
  });

  /// The lead's own phone: the request goes here, and it cannot be changed on this screen.
  final String phone;

  /// Sends the link. Returns the seconds to wait before sending again.
  final Future<int> Function() onSend;

  /// Asks the server whether the customer has finished.
  final Future<LeadReviewStatus> Function() onCheck;

  /// Called once, when the review has arrived.
  final ValueChanged<LeadReviewStatus> onDone;
  final bool enabled;

  @override
  State<CustomerReviewRequestCard> createState() => _CustomerReviewRequestCardState();
}

class _CustomerReviewRequestCardState extends State<CustomerReviewRequestCard> {
  bool _sent = false;
  bool _sending = false;
  bool _checking = false;
  int _wait = 0;
  String? _error;
  LeadReviewStatus? _result;
  Timer? _tick;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _resume();
  }

  /// The request may have gone out when this screen was open before, and the customer may even have answered.
  Future<void> _resume() async {
    try {
      final status = await widget.onCheck();
      if (!mounted || _sent || _result != null) return;
      if (status.done) {
        _finish(status);
      } else if (status.requested) {
        setState(() => _sent = true);
        _startPolling();
      }
    } catch (_) {
      // Not knowing is fine: the agent sends the request as usual.
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: leadReviewPollSeconds), (_) => _check(quiet: true));
  }

  void _finish(LeadReviewStatus status) {
    _poll?.cancel();
    _tick?.cancel();
    setState(() => _result = status);
    widget.onDone(status);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final seconds = await widget.onSend();
      if (!mounted) return;
      setState(() {
        _sent = true;
        _wait = seconds;
      });
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted || _wait <= 1) {
          t.cancel();
          if (mounted) setState(() => _wait = 0);
          return;
        }
        setState(() => _wait--);
      });
      _startPolling();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _check({bool quiet = false}) async {
    if (_checking || _result != null) return;
    setState(() {
      _checking = true;
      if (!quiet) _error = null;
    });
    try {
      final status = await widget.onCheck();
      if (!mounted) return;
      if (status.done && _result == null) _finish(status);
    } catch (e) {
      if (mounted && !quiet) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    if (result != null) return _Given(result: result);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(10)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.phone_android, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _sent
                      ? 'A link went to ${maskPhone(widget.phone)} on WhatsApp. The customer opens it on their own phone and rates the visit there.'
                      : 'The customer gives the review from their own phone. We send a link to ${maskPhone(widget.phone)} on WhatsApp.',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primaryDark),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (!_sent)
          ElevatedButton.icon(
            onPressed: widget.enabled && !_sending ? _send : null,
            icon: _sending ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded, size: 18),
            label: Text(_sending ? 'Sending...' : 'Send review request'),
          )
        else ...[
          Row(
            children: [
              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 10),
              const Expanded(child: Text('Waiting for the customer...', style: TextStyle(fontWeight: FontWeight.w700))),
              TextButton(onPressed: _checking ? null : () => _check(), child: Text(_checking ? 'Checking...' : 'Check now')),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: widget.enabled && !_sending && _wait == 0 ? _send : null,
              child: Text(_wait > 0 ? 'Send again in ${_wait}s' : (_sending ? 'Sending...' : 'Send again')),
            ),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(_error!, style: const TextStyle(fontSize: 12.5, color: AppColors.danger, fontWeight: FontWeight.w600)),
          ),
      ],
    );
  }
}

/// The customer's review, as it will be saved with the lead.
class _Given extends StatelessWidget {
  const _Given({required this.result});

  final LeadReviewStatus result;

  @override
  Widget build(BuildContext context) {
    final rating = result.rating ?? 0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 1; i <= 5; i++) Icon(i <= rating ? Icons.star_rounded : Icons.star_outline_rounded, size: 24, color: i <= rating ? AppColors.gold : AppColors.faint),
              const Spacer(),
              if (result.otpVerified) ...const [
                Icon(Icons.verified, size: 18, color: AppColors.success),
                SizedBox(width: 4),
                Text('OTP verified', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.success)),
              ],
            ],
          ),
          if (result.comment.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('"${result.comment}"', style: const TextStyle(fontSize: 13.5, fontStyle: FontStyle.italic)),
          ],
          const SizedBox(height: 6),
          const Text('Given by the customer on their own phone.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
    );
  }
}
