import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../models/lead.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui.dart';

/// A supervisor corrects a lead of their district while it is still open. Pops with the saved [Lead].
/// Only what was changed is sent, so an update the agent makes in the meantime is not overwritten.
class LeadEditScreen extends StatefulWidget {
  const LeadEditScreen({super.key, required this.lead});

  final Lead lead;

  @override
  State<LeadEditScreen> createState() => _LeadEditScreenState();
}

class _LeadEditScreenState extends State<LeadEditScreen> {
  static const _interests = ['Interested', 'Follow-up Required', 'Not Interested'];

  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.lead.name);
  late final _owner = TextEditingController(text: widget.lead.contact.ownerName);
  late final _phone = TextEditingController(text: widget.lead.contact.phone);
  late final _address = TextEditingController(text: widget.lead.location.address);
  late final _city = TextEditingController(text: widget.lead.location.city);
  late final _notes = TextEditingController(text: widget.lead.notes);
  late String _interest = widget.lead.interest;
  bool _busy = false;
  bool _leaving = false;

  List<TextEditingController> get _all => [_name, _owner, _phone, _address, _city, _notes];

  @override
  void initState() {
    super.initState();
    for (final c in _all) {
      c.addListener(_typed);
    }
  }

  void _typed() => setState(() {});

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  /// What differs from the lead as it was opened, in the server's shape.
  Map<String, dynamic> get _changes {
    final lead = widget.lead;
    Map<String, dynamic> changed(Map<String, (TextEditingController, String)> fields) => {
          for (final f in fields.entries)
            if (f.value.$1.text.trim() != f.value.$2.trim()) f.key: f.value.$1.text.trim(),
        };
    final contact = changed({'ownerName': (_owner, lead.contact.ownerName), 'phone': (_phone, lead.contact.phone)});
    final location = changed({'address': (_address, lead.location.address), 'city': (_city, lead.location.city)});
    return {
      ...changed({'name': (_name, lead.name), 'notes': (_notes, lead.notes)}),
      if (_interest != lead.interest) 'interest': _interest,
      if (contact.isNotEmpty) 'contact': contact,
      if (location.isNotEmpty) 'location': location,
    };
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final saved = await context.read<ApiService>().fieldUpdateLead(widget.lead.id, _changes);
      if (!mounted) return;
      appSnack(context, 'Lead updated');
      setState(() => _leaving = true);
      Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      appSnack(context, '$e', error: true);
    }
  }

  Future<void> _leave() async {
    if (!await appConfirm(context, title: 'Leave without saving?', message: 'Your changes to this lead are not saved.', action: 'Leave', danger: true)) return;
    if (!mounted) return;
    setState(() => _leaving = true);
    // The guard below is lifted with the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  Widget _heading(String text, IconData icon) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 12),
        child: Row(children: [
          Icon(icon, size: 18, color: AppColors.primary),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final lead = widget.lead;
    final changed = _changes.isNotEmpty;
    final place = [lead.location.district, lead.location.state].where((x) => x.trim().isNotEmpty).join(', ');
    return PopScope(
      canPop: _leaving || !changed,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy) _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Edit lead')),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: ElevatedButton(
              onPressed: _busy || !changed ? null : _save,
              child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(changed ? 'Save changes' : 'Nothing changed yet'),
            ),
          ),
        ),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(12)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.info_outline, size: 18, color: AppColors.info),
                const SizedBox(width: 10),
                Expanded(child: Text('Added by ${lead.capturedByName.isEmpty ? 'Admin' : lead.capturedByName}. Your name is saved with the change.', style: const TextStyle(fontSize: 13))),
              ]),
            ),
            _heading('Shop / customer', Icons.storefront_outlined),
            TextFormField(
              controller: _name,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Shop / business name', counterText: ''),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the shop name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _owner, maxLength: 120, decoration: const InputDecoration(labelText: 'Owner / contact person', counterText: '')),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              inputFormatters: [LengthLimitingTextInputFormatter(30)],
              decoration: const InputDecoration(labelText: 'Phone number (10 digits)'),
              // An old number that is not touched stays as it is.
              validator: (v) => (v ?? '').trim() == lead.contact.phone.trim() || RegExp(r'^[6-9]\d{9}$').hasMatch((v ?? '').trim()) ? null : 'Enter a 10-digit mobile number',
            ),
            _heading('Address', Icons.location_on_outlined),
            TextFormField(controller: _address, minLines: 1, maxLines: 3, maxLength: 300, decoration: const InputDecoration(labelText: 'Street / landmark', counterText: '')),
            const SizedBox(height: 12),
            TextFormField(
              controller: _city,
              maxLength: 120,
              decoration: InputDecoration(labelText: 'City', counterText: '', helperText: place.isEmpty ? null : 'In $place. The lead stays in your district.', helperMaxLines: 2),
            ),
            _heading('Interest and notes', Icons.flag_outlined),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final item in [..._interests, if (!_interests.contains(lead.interest)) lead.interest])
                ChoiceChip(label: Text(item), selected: _interest == item, onSelected: (_) => setState(() => _interest = item)),
            ]),
            const SizedBox(height: 14),
            TextFormField(controller: _notes, minLines: 3, maxLines: 6, maxLength: 5000, decoration: const InputDecoration(labelText: 'Notes', counterText: '', alignLabelWithHint: true)),
          ]),
        ),
      ),
    );
  }
}
