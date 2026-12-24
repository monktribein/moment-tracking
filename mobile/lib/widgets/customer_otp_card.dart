import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'customer_review_request_card.dart' show maskPhone;

const customerOtpLength = 6;

/// The customer's OTP for a visit: it is sent to the customer's own phone, the customer reads it out at the
/// shop, and the agent types it here. Three looks: not sent, waiting for the code, verified.
class CustomerOtpCard extends StatefulWidget {
  const CustomerOtpCard({
    super.key,
    required this.phone,
    required this.onSend,
    required this.onVerify,
    this.verified = false,
    this.onVerified,
    this.required = true,
  });

  /// The customer's phone (from the lead); shown with its middle hidden.
  final String phone;

  /// Sends the OTP to the customer. Returns the seconds to wait before it can be sent again.
  final Future<int> Function() onSend;

  /// Checks the code the customer gave. Throws with a plain message when it is wrong.
  final Future<void> Function(String otp) onVerify;

  final bool verified;
  final VoidCallback? onVerified;
  final bool required;

  @override
  State<CustomerOtpCard> createState() => _CustomerOtpCardState();
}

class _CustomerOtpCardState extends State<CustomerOtpCard> {
  final _code = TextEditingController();
  Timer? _timer;
  bool _sent = false;
  bool _busy = false;
  bool _done = false;
  int _wait = 0;
  String? _error;

  bool get _verified => _done || widget.verified;

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  String _plain(Object e) => e.toString().replaceFirst('Exception: ', '');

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

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final wait = await widget.onSend();
      if (!mounted) return;
      _code.clear();
      setState(() => _sent = true);
      _countdown(wait);
    } catch (e) {
      if (mounted) setState(() => _error = _plain(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onVerify(_code.text);
      if (!mounted) return;
      _timer?.cancel();
      setState(() => _done = true);
      widget.onVerified?.call();
    } catch (e) {
      if (mounted) setState(() => _error = _plain(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _spinner() => const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white));

  @override
  Widget build(BuildContext context) {
    final phone = maskPhone(widget.phone);
    if (_verified) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.success)),
        child: const Row(
          children: [
            Icon(Icons.verified, color: AppColors.success, size: 28),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Customer OTP verified', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.success)),
                  Text('The customer confirmed this visit.', style: TextStyle(fontSize: 12.5, color: AppColors.text)),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.password, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(widget.required ? 'Customer OTP (required)' : 'Customer OTP (optional)', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _sent ? 'An OTP was sent to $phone. Ask the customer for it and type it here.' : 'We send an OTP to the customer\'s phone ($phone). The customer tells it to you; you type it here.',
            style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.4),
          ),
          const SizedBox(height: 10),
          if (!_sent)
            ElevatedButton.icon(
              onPressed: _busy ? null : _send,
              icon: _busy ? _spinner() : const Icon(Icons.sms_outlined),
              label: const Text('Send OTP to customer'),
            )
          else ...[
            TextField(
              controller: _code,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              maxLength: customerOtpLength,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 10),
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(hintText: '••••••', counterText: '', errorText: _error),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: _busy || _code.text.length != customerOtpLength ? null : _verify,
              icon: _busy ? _spinner() : const Icon(Icons.verified_outlined),
              label: const Text('Verify OTP'),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busy || _wait > 0 ? null : _send,
                child: Text(_wait > 0 ? 'Resend OTP in ${_wait}s' : 'Resend OTP'),
              ),
            ),
          ],
          if (!_sent && _error != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.danger))),
        ],
      ),
    );
  }
}
