import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Change your own name, email and address (PATCH /v1/customers/me). Closes with true when saved.
class EditProfileScreen extends ConsumerWidget {
  const EditProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: Loader<Map<String, dynamic>>(
        skeleton: ecoPage,
        load: () async => ((await ref.read(apiClientProvider).get('/v1/customers/me')) as Map).cast<String, dynamic>(),
        builder: (_, me, _) => _ProfileForm(me),
      ),
    );
  }
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm(this.me);

  final Map<String, dynamic> me;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  final _form = GlobalKey<FormState>();
  late final _name = _text('name');
  late final _email = _text('email');
  late final _pin = _text('pin');
  late final _address = _text('address');
  late final _city = _text('city');
  late final _state = _text('state');
  bool _busy = false;

  TextEditingController _text(String key) => TextEditingController(text: '${widget.me[key] ?? ''}');

  @override
  void dispose() {
    for (final c in [_name, _email, _pin, _address, _city, _state]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final ok = await runSubmit(context, () async {
      await ref.read(apiClientProvider).patch('/v1/customers/me', body: {
        'name': _name.text.trim(),
        'email': _email.text.trim(),
        'pin': _pin.text.trim(),
        'address': _address.text.trim(),
        'city': _city.text.trim(),
        'state': _state.text.trim(),
      });
    }, success: 'Profile saved');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) context.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: ListView(padding: const EdgeInsets.all(18), children: [
        TextFormField(controller: _name, maxLength: 120, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Full name *', counterText: ''), validator: (v) => (v ?? '').trim().length < 2 ? 'Enter your name' : null),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: '+91 ${widget.me['mobile'] ?? ''}',
          enabled: false,
          decoration: const InputDecoration(labelText: 'Mobile number', helperText: 'You sign in with this number. It cannot be changed here.'),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Email'),
          validator: (v) => (v ?? '').trim().isEmpty || RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v!.trim()) ? null : 'Enter a valid email',
        ),
        const SizedBox(height: 12),
        PincodeField(pin: _pin, address: _address, city: _city, state: _state),
        const SizedBox(height: 12),
        TextFormField(controller: _address, maxLines: 2, maxLength: 300, decoration: const InputDecoration(labelText: 'Address (used for service visits)', counterText: '')),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TextFormField(controller: _city, maxLength: 80, decoration: const InputDecoration(labelText: 'City', counterText: ''))),
          const SizedBox(width: 10),
          Expanded(child: TextFormField(controller: _state, maxLength: 80, decoration: const InputDecoration(labelText: 'State', counterText: ''))),
        ]),
        const SizedBox(height: 8),
        const Text('A new address is used for your next requests. Requests you already raised keep theirs.', style: TextStyle(color: EcoColors.muted, fontSize: 12.5)),
        const SizedBox(height: 16),
        ElevatedButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save')),
      ]),
    );
  }
}

/// Delete the account for good (POST /v1/customers/me/delete): what goes, what stays, and the password to confirm.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_password.text.isEmpty) {
      showSnack(context, 'Enter your password', error: true);
      return;
    }
    if (!await confirmDialog(context, title: 'Delete your account?', message: 'This cannot be undone.', confirm: 'Delete', danger: true) || !mounted) return;
    setState(() => _busy = true);
    final ok = await runSubmit(context, () => ref.read(apiClientProvider).post('/v1/customers/me/delete', body: {'password': _password.text}));
    if (ok) return ref.read(authControllerProvider.notifier).ended('Your account was deleted.');
    if (mounted) setState(() => _busy = false);
  }

  Widget _line(IconData icon, Color color, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: color, size: 20), const SizedBox(width: 10), Expanded(child: Text(text, style: const TextStyle(height: 1.4)))]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Delete account')),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        EcoCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('What happens', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            _line(Icons.delete_outline, EcoColors.red, 'Your name, mobile number, email, address, notifications, bills and photos are deleted.'),
            _line(Icons.cancel_outlined, EcoColors.red, 'Requests that are still open are cancelled.'),
            _line(Icons.shield_outlined, EcoColors.red, 'Your registered products and their warranty are removed from the app.'),
            _line(Icons.history, EcoColors.muted, 'The company keeps the record of past service work, without your name and address.'),
          ]),
        ),
        const SizedBox(height: 12),
        TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Your password')),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: EcoColors.red, minimumSize: const Size.fromHeight(48)),
          onPressed: _busy ? null : _delete,
          icon: const Icon(Icons.delete_forever),
          label: Text(_busy ? 'Deleting…' : 'Delete my account'),
        ),
      ]),
    );
  }
}
