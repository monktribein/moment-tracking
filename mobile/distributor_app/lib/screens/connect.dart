import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data.dart';
import '../ui.dart';

/// Opens the phone's dialer with the number filled in. Replaced in tests.
typedef Dialer = Future<bool> Function(Uri uri);

/// The people a distributor calls. The server gives a distributor the name of
/// its executive but no phone numbers, so each number is saved once on this phone.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key, required this.session, this.dial = launchUrl});

  final Session session;
  final Dialer dial;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  Json? _distributor;
  String? _error;
  final _numbers = <String, String>{};

  Session get session => widget.session;
  String get _account => '${session.user?['distributorId']}';

  /// A new executive gets a new key, so the previous person's number is not shown.
  String get _executiveKey => 'executive_${_distributor?['assignedExecutiveId'] ?? 'none'}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final found = dataOf(await session.api.get('/v1/distributors/$_account'));
      _distributor = found;
      _error = null;
      for (final key in [_executiveKey, 'manager']) {
        final saved = await session.numbers.read('$_account.$key');
        saved == null ? _numbers.remove(key) : _numbers[key] = saved;
      }
    } on ApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() {});
  }

  Future<void> _call(String number) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await widget.dial(Uri(scheme: 'tel', path: number));
    } catch (_) {
      opened = false;
    }
    if (!opened) messenger.showSnackBar(SnackBar(content: Text('Could not open the dialer. Number: $number')));
  }

  Future<void> _edit(String key, String title) async {
    final entered = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _NumberSheet(title: title, initial: _numbers[key] ?? ''),
    );
    if (entered == null) return;
    await session.numbers.write('$_account.$key', entered.isEmpty ? null : entered);
    if (mounted) setState(() => entered.isEmpty ? _numbers.remove(key) : _numbers[key] = entered);
  }

  @override
  Widget build(BuildContext context) {
    final d = _distributor;
    final executive = '${d?['executiveName'] ?? ''}';
    return Scaffold(
      appBar: AppBar(title: const Text('Connect')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(gradient: Palette.gradient, borderRadius: BorderRadius.circular(22)),
            child: const Row(children: [
              CircleAvatar(radius: 26, backgroundColor: Palette.gold, child: Icon(Icons.support_agent, color: Palette.deep, size: 30)),
              SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Need help?', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                  SizedBox(height: 2),
                  Text('Call your company about an order or a payment.', style: TextStyle(color: Colors.white70, fontSize: 13)),
                ]),
              ),
            ]),
          ),
          if (d == null)
            _error != null
                ? Message(_error!, icon: Icons.cloud_off, onRetry: _load)
                : const CardsSkeleton(rows: 2, lines: 4, picture: true)
          else ...[
            if (_error != null) StaleNote(_error!, onRetry: _load),
            _Contact(
              role: 'Sales executive',
              name: executive.isEmpty ? 'Not assigned yet' : executive,
              note: 'For orders and daily help',
              icon: Icons.person,
              color: Palette.brand,
              number: _numbers[_executiveKey],
              onCall: _call,
              onEdit: () => _edit(_executiveKey, 'Sales executive'),
            ),
            _Contact(
              role: 'Manager',
              name: 'Sales manager',
              note: 'When something needs a decision',
              icon: Icons.manage_accounts,
              color: Palette.blue,
              number: _numbers['manager'],
              onCall: _call,
              onEdit: () => _edit('manager', 'Manager'),
            ),
          ],
        ]),
      ),
    );
  }
}

class _Contact extends StatelessWidget {
  const _Contact({required this.role, required this.name, required this.note, required this.icon, required this.color, required this.number, required this.onCall, required this.onEdit});

  final String role;
  final String name;
  final String note;
  final IconData icon;
  final Color color;
  final String? number;
  final ValueChanged<String> onCall;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Tile(
        child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(radius: 24, backgroundColor: color.withValues(alpha: 0.12), child: Icon(icon, color: color)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(role.toUpperCase(), style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
                const SizedBox(height: 2),
                Text(name, style: const TextStyle(color: Palette.ink, fontSize: 16.5, fontWeight: FontWeight.w800)),
                Text(number ?? note, style: const TextStyle(color: Palette.muted, fontSize: 13)),
              ]),
            ),
            if (number != null) IconButton(tooltip: 'Change $role number', onPressed: onEdit, icon: const Icon(Icons.edit_outlined, size: 20, color: Palette.muted)),
          ]),
          const SizedBox(height: 14),
          number == null
              ? OutlinedButton.icon(
                  onPressed: onEdit,
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: const StadiumBorder()),
                  icon: const Icon(Icons.add_call),
                  label: const Text('Add number'),
                )
              : FilledButton.icon(
                  onPressed: () => onCall(number!),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: const StadiumBorder(), backgroundColor: Palette.green),
                  icon: const Icon(Icons.call),
                  label: const Text('Call'),
                ),
        ]),
      );
}

/// Returns the number, an empty string to remove it, or null when dismissed.
class _NumberSheet extends StatefulWidget {
  const _NumberSheet({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_NumberSheet> createState() => _NumberSheetState();
}

class _NumberSheetState extends State<_NumberSheet> {
  late final _field = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _save() {
    final number = _field.text.replaceAll(RegExp(r'[\s\-()]'), '');
    if (!RegExp(r'^\+?\d{10,13}$').hasMatch(number)) {
      setState(() => _error = 'Enter a phone number of 10 digits or more.');
      return;
    }
    Navigator.pop(context, number);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${widget.title} number', style: const TextStyle(color: Palette.ink, fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Saved on this phone only.', style: TextStyle(color: Palette.muted, fontSize: 13)),
          const SizedBox(height: 14),
          TextField(
            controller: _field,
            autofocus: true,
            keyboardType: TextInputType.phone,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(labelText: 'Phone number', errorText: _error, prefixIcon: const Icon(Icons.phone_outlined)),
          ),
          const SizedBox(height: 14),
          FilledButton(onPressed: _save, child: const Text('Save')),
          if (widget.initial.isNotEmpty) TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Remove number', style: TextStyle(color: Palette.red))),
        ]),
      );
}
