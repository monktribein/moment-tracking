import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../api/team_api.dart';
import '../../models/team.dart';
import '../../services/auth_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';

/// Adds a member to the supervisor's district, or changes one.
class TeamFormScreen extends StatefulWidget {
  const TeamFormScreen({super.key, this.member});

  final TeamMember? member;

  @override
  State<TeamFormScreen> createState() => _TeamFormScreenState();
}

class _TeamFormScreenState extends State<TeamFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.member?.name);
  late final _phone = TextEditingController(text: widget.member?.phone);
  late final _email = TextEditingController(text: widget.member?.email);
  late final _code = TextEditingController(text: widget.member?.employeeCode);
  late final _notes = TextEditingController(text: widget.member?.notes);
  final _password = TextEditingController();
  late String _role = widget.member?.role ?? 'field_agent';
  bool _hidden = true;
  bool _busy = false;

  bool get _new => widget.member == null;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _code, _notes, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final me = context.read<AuthService>().session;
    final email = _email.text.trim();
    final body = <String, dynamic>{
      'name': _name.text.trim(),
      'phone': _phone.text.replaceAll(RegExp(r'\D'), ''),
      if (email.isNotEmpty) 'email': email,
      'role': _role,
      'employeeCode': _code.text.trim(),
      'notes': _notes.text.trim(),
      // The server asks for the place and then uses the supervisor's own.
      if (_new) ...{'password': _password.text, 'state': me?.state ?? '', 'district': me?.district ?? ''},
    };
    setState(() => _busy = true);
    try {
      await context.read<ApiService>().saveTeamMember(widget.member?.id, body);
      if (!mounted) return;
      appSnack(context, _new ? '${_name.text.trim()} can sign in now' : 'Saved');
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      appSnack(context, '$e', error: true);
    }
  }

  Widget _field(TextEditingController c, String label, {IconData? icon, TextInputType? type, String? Function(String)? check, int? max, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          controller: c,
          keyboardType: type,
          maxLines: lines,
          maxLength: max,
          textCapitalization: type == null ? TextCapitalization.words : TextCapitalization.none,
          decoration: InputDecoration(labelText: label, prefixIcon: icon == null ? null : Icon(icon), counterText: ''),
          validator: (v) => check?.call((v ?? '').trim()),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(_new ? 'Add member' : 'Edit member')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, children: [
            const Text('What they do', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final r in ['field_agent', 'lead_executive', 'document_verifier']) ChoiceChip(label: Text(teamRoleNames[r]!), showCheckmark: false, selected: _role == r, onSelected: (_) => setState(() => _role = r)),
            ]),
            const SizedBox(height: 16),
            _field(_name, 'Full name', icon: Icons.person_outline, max: 120, check: (v) => v.length < 2 ? 'Enter the name' : null),
            _field(_phone, 'Mobile number', icon: Icons.phone_outlined, type: TextInputType.phone, max: 15, check: (v) => v.replaceAll(RegExp(r'\D'), '').length < 10 ? 'Enter a 10-digit mobile number' : null),
            if (_new)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: TextFormField(
                  controller: _password,
                  obscureText: _hidden,
                  maxLength: 6,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Password (4 to 6 characters)',
                    counterText: '',
                    helperText: 'They sign in with the mobile number and this password.',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(tooltip: _hidden ? 'Show password' : 'Hide password', onPressed: () => setState(() => _hidden = !_hidden), icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined)),
                  ),
                  validator: (v) => (v ?? '').length < 4 ? 'Use 4 to 6 characters' : null,
                ),
              ),
            _field(_code, 'Employee code (optional)', icon: Icons.badge_outlined, max: 40),
            _field(_email, 'Email (optional)', icon: Icons.email_outlined, type: TextInputType.emailAddress, max: 160, check: (v) => v.isNotEmpty && !RegExp(r'^\S+@\S+\.\S+$').hasMatch(v) ? 'Enter a valid email' : null),
            _field(_notes, 'Notes (optional)', max: 500, lines: 3),
          ]),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
            child: ElevatedButton(
              onPressed: _busy ? null : _save,
              child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.primary)) : Text(_new ? 'Add member' : 'Save changes'),
            ),
          ),
        ),
      );
}
