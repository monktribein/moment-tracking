import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../models/lead.dart';
import '../../theme/app_theme.dart';
import '../../widgets/lead_photos_field.dart';

/// The field agent's update of a lead. Pops with the saved [Lead].
class FieldUpdateLeadScreen extends StatefulWidget {
  const FieldUpdateLeadScreen({super.key, required this.lead});

  final Lead lead;

  @override
  State<FieldUpdateLeadScreen> createState() => _FieldUpdateLeadScreenState();
}

class _FieldUpdateLeadScreenState extends State<FieldUpdateLeadScreen> {
  static const _interests = [
    'Interested',
    'Follow-up Required',
    'Not Interested',
  ];

  late final _owner = TextEditingController(text: widget.lead.contact.ownerName);
  late final _phone = TextEditingController(text: widget.lead.contact.phone);
  late final _notes = TextEditingController(text: widget.lead.agentNotes);
  late String _interest = widget.lead.interest;
  final _photos = LeadPhotos();
  bool _saving = false;

  @override
  void dispose() {
    _owner.dispose();
    _phone.dispose();
    _notes.dispose();
    _photos.dispose();
    super.dispose();
  }

  void _say(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _save() async {
    final lead = widget.lead;
    final owner = _owner.text.trim();
    final phone = _phone.text.trim();
    final notes = _notes.text.trim();
    final contactChanged =
        owner != lead.contact.ownerName || phone != lead.contact.phone;
    if (!contactChanged &&
        notes == lead.agentNotes &&
        _interest == lead.interest &&
        _photos.isEmpty) {
      _say('Change something first: interest, contact, update note or photo.');
      return;
    }
    if (phone != lead.contact.phone &&
        phone.replaceAll(RegExp(r'\D'), '').length != 10) {
      _say('Please enter a 10-digit mobile number');
      return;
    }

    setState(() => _saving = true);
    final api = context.read<ApiService>();
    try {
      final urls = await _photos.upload(api);
      final saved = await api.fieldUpdateLead(lead.id, {
        'interest': _interest,
        'agentNotes': notes,
        if (contactChanged) 'contact': {'ownerName': owner, 'phone': phone},
        if (urls.isNotEmpty) 'images': [...lead.images, ...urls],
      });
      if (!mounted) return;
      Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) _say('Could not update the lead: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Update Lead')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.lead.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            const Text(
              'Interest Level',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final item in _interests)
                  ChoiceChip(
                    label: Text(item),
                    selected: _interest == item,
                    onSelected: (_) => setState(() => _interest = item),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _notes,
              maxLines: 4,
              maxLength: 5000,
              decoration: const InputDecoration(
                labelText: 'Update note',
                hintText: 'What happened on this visit?',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _owner,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Owner / Contact Person',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              maxLength: 30,
              decoration: const InputDecoration(
                labelText: 'Phone Number (10 digits)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 20),
            LeadPhotosField(photos: _photos, title: 'Add Photos'),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  : const Text('Save Update'),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}
