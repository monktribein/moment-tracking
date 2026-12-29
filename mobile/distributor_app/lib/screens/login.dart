import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
import 'forgot_password.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.session});

  final Session session;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidden = true;
  String _role = 'distributor';
  String? _done;
  late String? _error = widget.session.notice;

  @override
  void dispose() {
    _identifier.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_identifier.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your mobile number or email, and the password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
    });
    try {
      await widget.session.signIn(_identifier.text, _password.text, expectedRole: _role);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _forgot() async {
    final identifier = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => ForgotPasswordScreen(api: widget.session.api, identifier: _identifier.text.trim())));
    if (identifier == null || !mounted) return;
    _identifier.text = identifier;
    _password.clear();
    setState(() {
      _error = null;
      _done = 'Password changed. Sign in with the new password.';
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 26, 24, 26),
              decoration: const BoxDecoration(gradient: Palette.gradient, borderRadius: BorderRadius.vertical(bottom: Radius.circular(36))),
              child: const Column(children: [
                CircleAvatar(radius: 36, backgroundColor: Palette.gold, child: Icon(Icons.storefront, color: Palette.deep, size: 38)),
                SizedBox(height: 14),
                FittedBox(fit: BoxFit.scaleDown, child: Text('Eco Sor Distributor', style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900))),
                SizedBox(height: 4),
                Text('For distributors and dealers: orders and payments in one place', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${_role == 'dealer' ? 'Dealer' : 'Distributor'} sign in', style: const TextStyle(color: Palette.ink, fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'distributor', icon: Icon(Icons.warehouse_outlined), label: Text('Distributor')),
                    ButtonSegment(value: 'dealer', icon: Icon(Icons.store_mall_directory_outlined), label: Text('Dealer')),
                  ],
                  selected: {_role},
                  onSelectionChanged: _busy ? null : (s) => setState(() {
                    _role = s.first;
                    _error = null;
                  }),
                ),
                const SizedBox(height: 16),
                TextField(controller: _identifier, keyboardType: TextInputType.emailAddress, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Mobile number or email', prefixIcon: Icon(Icons.person_outline))),
                const SizedBox(height: 14),
                TextField(
                  controller: _password,
                  obscureText: _hidden,
                  onSubmitted: (_) => _signIn(),
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hidden = !_hidden)),
                  ),
                ),
                Align(alignment: Alignment.centerRight, child: TextButton(onPressed: _busy ? null : _forgot, child: const Text('Forgot password?'))),
                if (_done != null) Text(_done!, style: const TextStyle(color: Palette.green, fontWeight: FontWeight.w700)),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(_error!, style: const TextStyle(color: Palette.red))),
                const SizedBox(height: 10),
                FilledButton(onPressed: _busy ? null : _signIn, child: Text(_busy ? 'Signing in…' : 'Sign in')),
                const SizedBox(height: 14),
                const Text('Your login is given by the company.', textAlign: TextAlign.center, style: TextStyle(color: Palette.muted, fontSize: 12.5)),
              ]),
            ),
          ]),
        ),
      );
}
