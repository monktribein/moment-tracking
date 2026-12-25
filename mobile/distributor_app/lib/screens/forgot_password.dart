import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data.dart';
import '../ui.dart';

/// Forgot password: the server sends a code to the account's WhatsApp number, and the code sets a new password.
/// Pops with the mobile number or email once the password is changed.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.api, this.identifier = ''});

  final Api api;

  /// What was already typed on the sign-in screen.
  final String identifier;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const _wait = 30;

  final _form = GlobalKey<FormState>();
  late final _identifier = TextEditingController(text: widget.identifier);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _again = TextEditingController();
  Timer? _timer;
  int _left = 0;
  bool _sent = false;
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_identifier, _code, _password, _again]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sendCode() => _run(() async {
        await widget.api.post('/v1/auth/forgot-password', {'identifier': _identifier.text.trim()});
        if (!mounted) return;
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (t) {
          setState(() => _left--);
          if (_left <= 0) t.cancel();
        });
        setState(() {
          _sent = true;
          _left = _wait;
        });
      });

  void _submit() {
    if (!_form.currentState!.validate()) return;
    if (!_sent) {
      _sendCode();
      return;
    }
    _run(() async {
      final identifier = _identifier.text.trim();
      await widget.api.post('/v1/auth/reset-password', {'identifier': identifier, 'otp': _code.text, 'newPassword': _password.text});
      if (mounted) Navigator.of(context).pop(identifier);
    });
  }

  void _change() {
    _timer?.cancel();
    _code.clear();
    setState(() {
      _sent = false;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Forgot password')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 12, 24, 32), children: [
            Center(
              child: CircleAvatar(radius: 34, backgroundColor: Palette.brand.withValues(alpha: 0.12), child: Icon(_sent ? Icons.mark_chat_read_outlined : Icons.lock_reset, color: Palette.brand, size: 34)),
            ),
            const SizedBox(height: 16),
            Text(_sent ? 'Enter the code' : 'Get a code on WhatsApp', textAlign: TextAlign.center, style: const TextStyle(color: Palette.ink, fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(
              _sent
                  ? 'If ${_identifier.text.trim()} has an account, a code was sent to its WhatsApp number.'
                  : 'Enter the mobile number or email you sign in with. The code goes to the WhatsApp number of your account.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.muted, height: 1.4),
            ),
            const SizedBox(height: 24),
            if (!_sent)
              TextFormField(
                controller: _identifier,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(labelText: 'Mobile number or email', prefixIcon: Icon(Icons.person_outline)),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your mobile number or email' : null,
              )
            else ...[
              TextFormField(
                controller: _code,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: const InputDecoration(labelText: '6-digit code', prefixIcon: Icon(Icons.pin_outlined)),
                validator: (v) => (v ?? '').length == 6 ? null : 'Enter the 6-digit code',
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: _hidden,
                decoration: InputDecoration(
                  labelText: 'New password (4 to 6 characters)',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(tooltip: _hidden ? 'Show password' : 'Hide password', icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hidden = !_hidden)),
                ),
                validator: (v) => (v ?? '').length < 4 || v!.length > 6 ? 'Use 4 to 6 characters' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _again,
                obscureText: _hidden,
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(labelText: 'New password again', prefixIcon: Icon(Icons.lock_outline)),
                validator: (v) => v == _password.text ? null : 'The two passwords are not the same',
              ),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_error!, style: const TextStyle(color: Palette.red, fontWeight: FontWeight.w600))),
            const SizedBox(height: 22),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Please wait…' : (_sent ? 'Change password' : 'Send code'))),
            if (_sent) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: _busy || _left > 0 ? null : _sendCode, child: Text(_left > 0 ? 'Send the code again in $_left s' : 'Send the code again')),
              TextButton(onPressed: _busy ? null : _change, child: const Text('Use another number or email')),
            ],
            const SizedBox(height: 10),
            const Text('No code? Ask the company to check the mobile number of your account.', textAlign: TextAlign.center, style: TextStyle(color: Palette.muted, fontSize: 12.5)),
          ]),
        ),
      );
}
