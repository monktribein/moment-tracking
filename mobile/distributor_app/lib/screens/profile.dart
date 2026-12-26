import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.session});

  final Session session;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Json? _distributor;
  String? _error;

  Session get session => widget.session;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final found = dataOf(await session.api.get('/v1/distributors/${session.user?['distributorId']}'));
      if (mounted) {
        setState(() {
          _distributor = found;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _signOut() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (yes == true) await session.signOut();
  }

  Widget _link(IconData icon, String label, VoidCallback onTap, [Color color = Palette.ink]) => Tile(
        onTap: onTap,
        child: Row(children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700))),
          const Icon(Icons.chevron_right, color: Palette.muted),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final d = _distributor;
    final firm = '${d?['firmName'] ?? session.name}';
    final company = session.user?['company'] is Map ? (session.user!['company'] as Map)['name'] : null;
    final address = [d?['address'], d?['city'], d?['state'], d?['pin']].where((x) => '${x ?? ''}'.isNotEmpty).join(', ');
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(gradient: Palette.gradient, borderRadius: BorderRadius.circular(22)),
            child: Column(children: [
              CircleAvatar(radius: 34, backgroundColor: Palette.gold, child: Text(firm.isEmpty ? '?' : firm[0].toUpperCase(), style: const TextStyle(color: Palette.deep, fontSize: 28, fontWeight: FontWeight.w900))),
              const SizedBox(height: 12),
              Text(firm, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
              Padding(padding: const EdgeInsets.only(top: 6), child: Pill((session.roleLabel, Colors.white))),
              // The line keeps its place while the details load.
              if (d == null || '${d['distributorCode'] ?? ''}'.isNotEmpty) Text(d == null ? ' ' : '${d['distributorCode']}', style: const TextStyle(color: Colors.white70)),
            ]),
          ),
          if (d == null && _error != null)
            Message(_error!, icon: Icons.cloud_off, onRetry: _load)
          else if (d == null) ...const [Heading('Business details'), LinesSkeleton(lines: 7)]
          else ...[
            if (_error != null) StaleNote(_error!, onRetry: _load),
            const Heading('Business details'),
            Tile(
              child: Column(children: [
                Info('Contact person', d['contactPerson']),
                Info('Mobile', d['mobile']),
                Info('Other mobile', d['altMobile']),
                Info('Email', d['email']),
                Info('GSTIN', d['gstin']),
                Info('Address', address),
                Info('Your executive', d['executiveName']),
                Info('Company', company),
              ]),
            ),
          ],
          const Heading('Account'),
          _link(Icons.lock_outline, 'Change password', () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PasswordScreen(session: session)))),
          _link(Icons.logout, 'Sign out', _signOut, Palette.red),
        ]),
      ),
    );
  }
}

class PasswordScreen extends StatefulWidget {
  const PasswordScreen({super.key, required this.session});

  final Session session;

  @override
  State<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<PasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final problem = _current.text.isEmpty
        ? 'Enter your current password.'
        : _next.text.length < 4 || _next.text.length > 6
            ? 'The new password must be 4 to 6 characters.'
            : _next.text != _again.text
                ? 'The new passwords do not match.'
                : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.session.changePassword(_current.text, _next.text);
      messenger.showSnackBar(const SnackBar(content: Text('Password changed')));
      navigator.pop();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Widget _field(String label, TextEditingController controller) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(controller: controller, obscureText: true, decoration: InputDecoration(labelText: label)),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Change password')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          _field('Current password', _current),
          _field('New password (4 to 6 characters)', _next),
          _field('New password again', _again),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: const TextStyle(color: Palette.red))),
          FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save password')),
        ]),
      );
}
