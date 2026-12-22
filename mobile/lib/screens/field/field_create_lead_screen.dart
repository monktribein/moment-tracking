import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../services/location_service.dart';
import '../../services/voice_note_service.dart';
import '../../theme/app_theme.dart';
import 'voice_notes_section.dart';
import 'shop_photos_card.dart';

class FieldCreateLeadScreen extends StatefulWidget {
  const FieldCreateLeadScreen({super.key});

  @override
  State<FieldCreateLeadScreen> createState() => _FieldCreateLeadScreenState();
}

class _FieldCreateLeadScreenState extends State<FieldCreateLeadScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _ownerNameController = TextEditingController();
  final _ownerPhoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _cityController = TextEditingController();
  final _districtController = TextEditingController(text: 'Mathura');
  final _stateController = TextEditingController(text: 'Uttar Pradesh');
  final _roomsController = TextEditingController();
  final _priceController = TextEditingController();
  final _notesController = TextEditingController();
  final _reviewController = TextEditingController();

  /// Shop photos taken here, each stamped with where and when.
  final _shopPhotos = ShopPhotos();

  /// Voice notes recorded here; linked to the lead once it is submitted.
  final _voiceNotes = PendingVoiceNotes();

  double? _lat;
  double? _lng;
  bool _detectingGps = false;
  bool _submitting = false;

  /// The customer's review is mandatory: a star rating and a comment.
  int _rating = 0;
  static const _minReviewChars = 10;

  String _interest = 'Interested';
  final List<String> _interests = [
    'Interested',
    'Follow-up Required',
    'Not Interested',
  ];

  @override
  void initState() {
    super.initState();
    _handleAutoGps();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ownerNameController.dispose();
    _ownerPhoneController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    _districtController.dispose();
    _stateController.dispose();
    _roomsController.dispose();
    _priceController.dispose();
    _notesController.dispose();
    _reviewController.dispose();
    _shopPhotos.dispose();
    super.dispose();
  }

  Future<void> _handleAutoGps() async {
    setState(() => _detectingGps = true);
    try {
      final loc = await LocationService.getCurrentLocation();
      // The agent may have left the form while GPS was still searching.
      if (!mounted) return;
      setState(() {
        _lat = loc.latitude;
        _lng = loc.longitude;
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Shop location saved.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not get location: $e'),
            duration: const Duration(seconds: 8),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _detectingGps = false);
    }
  }

  String get _review => _reviewController.text.trim();

  /// A rating and a real comment: both are needed before the lead can be saved.
  bool get _reviewDone => _rating > 0 && _review.length >= _minReviewChars;

  /// The review travels in the lead's notes, ahead of the agent's own notes.
  String _notesWithReview() {
    final notes = _notesController.text.trim();
    final review = 'Customer review: $_rating/5 - $_review';
    return notes.isEmpty ? review : '$review\n\n$notes';
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) return;

    final phone = _ownerPhoneController.text.replaceAll(RegExp(r'\D'), '');
    if (phone.length != 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a 10-digit mobile number')),
      );
      return;
    }
    if (!_reviewDone) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Customer review is required before you can submit.'),
        ),
      );
      return;
    }
    if (_shopPhotos.busy) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Wait for the photo to finish.")),
      );
      return;
    }
    if (_voiceNotes.isRecording) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Stop the voice recording before submitting.'),
        ),
      );
      return;
    }

    setState(() => _submitting = true);

    final payload = {
      'name': _nameController.text.trim(),
      'contact': {
        'ownerName': _ownerNameController.text.trim(),
        'phone': phone,
      },
      'location': {
        'address': _addressController.text.trim(),
        'city': _cityController.text.trim().isNotEmpty
            ? _cityController.text.trim()
            : _districtController.text.trim(),
        'district': _districtController.text.trim(),
        'state': _stateController.text.trim(),
        if (_lat != null && _lng != null)
          'coordinates': {'lat': _lat, 'lng': _lng},
      },
      'roomInventory': {
        'totalRooms': int.tryParse(_roomsController.text),
        'roomPrice': double.tryParse(_priceController.text),
      },
      'interest': _interest,
      'notes': _notesWithReview(),
      if (_shopPhotos.photos.isNotEmpty) 'images': _shopPhotos.dataUris,
    };

    try {
      final lead = await context.read<ApiService>().fieldCreateLead(payload);
      // Voice notes stay on this phone, filed under the new lead's id.
      var voiceNotesLost = false;
      if (lead.id.isNotEmpty) {
        await _voiceNotes.saveFor(
          leadId: lead.id,
          leadName: lead.name.isNotEmpty
              ? lead.name
              : _nameController.text.trim(),
        );
      } else if (_voiceNotes.notes.isNotEmpty) {
        voiceNotesLost = true;
        await _voiceNotes.discard();
      }
      if (mounted && voiceNotesLost) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Lead saved, but its voice notes could not be linked to it.',
            ),
          ),
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Lead saved successfully!'),
            backgroundColor: AppColors.success,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save the lead: $e')));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Leaving with unsaved voice notes asks first; they're deleted if so.
  Future<void> _confirmLeave() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard voice notes?'),
        content: const Text(
          'Voice notes are saved with the lead when you submit it. If you '
          'leave now, they will be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard != true) return;
    await _voiceNotes.discard();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _voiceNotes,
      builder: (context, child) => PopScope(
        canPop: !_voiceNotes.hasUnsaved,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmLeave();
        },
        child: child!,
      ),
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add New Lead')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Shop / Customer Info',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Shop / Business Name *',
                  hintText: 'e.g. Sharma Electronics',
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _ownerNameController,
                decoration: const InputDecoration(
                  labelText: 'Owner / Contact Person *',
                  hintText: 'e.g. Shyam Sundar',
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _ownerPhoneController,
                keyboardType: TextInputType.phone,
                maxLength: 10,
                decoration: const InputDecoration(
                  labelText: 'Phone Number (10 digits) *',
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 16),

              const Text(
                'Shop Location',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _addressController,
                decoration: const InputDecoration(
                  labelText: 'Street / Landmark Address',
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Location:',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.muted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _lat != null && _lng != null
                                ? '${_lat!.toStringAsFixed(5)}, ${_lng!.toStringAsFixed(5)}'
                                : 'Locating...',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      OutlinedButton.icon(
                        onPressed: _detectingGps ? null : _handleAutoGps,
                        icon: const Icon(Icons.my_location, size: 16),
                        label: Text(
                          _detectingGps ? 'Locating...' : 'Update Location',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              const Text(
                'Interest Level',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: _interests.map((item) {
                  final active = _interest == item;
                  return ChoiceChip(
                    label: Text(item),
                    selected: active,
                    onSelected: (_) => setState(() => _interest = item),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),

              TextFormField(
                controller: _notesController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Notes',
                  hintText: 'What does the customer need?',
                ),
              ),
              const SizedBox(height: 20),

              VoiceNotesSection(pending: _voiceNotes),
              const SizedBox(height: 20),

              ShopPhotosCard(controller: _shopPhotos),
              const SizedBox(height: 16),

              _CustomerReviewCard(
                rating: _rating,
                controller: _reviewController,
                minChars: _minReviewChars,
                onRating: (v) => setState(() => _rating = v),
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 16),

              ElevatedButton(
                onPressed: _submitting || !_reviewDone ? null : _handleSubmit,
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Submit Lead'),
              ),
              if (!_reviewDone)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Add the customer review above to enable Submit.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: AppColors.warning),
                  ),
                ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}

/// The customer's own review of the visit: stars and a comment, both required.
class _CustomerReviewCard extends StatelessWidget {
  const _CustomerReviewCard({
    required this.rating,
    required this.controller,
    required this.minChars,
    required this.onRating,
    required this.onChanged,
  });

  final int rating;
  final TextEditingController controller;
  final int minChars;
  final ValueChanged<int> onRating;
  final VoidCallback onChanged;

  static const _labels = ['Poor', 'Fair', 'Good', 'Very good', 'Excellent'];

  @override
  Widget build(BuildContext context) {
    final length = controller.text.trim().length;
    final commentOk = length >= minChars;
    final done = rating > 0 && commentOk;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: done ? AppColors.success : AppColors.border,
          width: done ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.rate_review_rounded, color: AppColors.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Customer Review *',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: done
                        ? AppColors.successLight
                        : AppColors.warningLight,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    done ? 'DONE' : 'REQUIRED',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: done ? AppColors.success : AppColors.warning,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Ask the customer for their review before submitting.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 38,
                      minHeight: 40,
                    ),
                    tooltip: '$i star${i == 1 ? '' : 's'}',
                    onPressed: () => onRating(i),
                    icon: Icon(
                      i <= rating
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 32,
                      color: i <= rating ? AppColors.gold : AppColors.faint,
                    ),
                  ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    rating == 0 ? 'Tap to rate' : _labels[rating - 1],
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: rating == 0 ? AppColors.muted : AppColors.text,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              maxLines: 3,
              maxLength: 500,
              onChanged: (_) => onChanged(),
              decoration: InputDecoration(
                labelText: 'What did the customer say? *',
                hintText: 'Their feedback in their own words',
                helperText: commentOk
                    ? null
                    : 'Write at least $minChars characters ($length so far)',
                helperMaxLines: 2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
