import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../config/lead_features.dart';
import '../../models/lead.dart';
import '../../models/lead_review.dart';
import '../../services/location_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/customer_review_request_card.dart';
import '../../widgets/lead_photos_field.dart';

/// Finishes the agent's part of a lead, in order:
///  1. Visit proof: GPS position and a camera photo (a note is optional).
///  2. The customer's review, given by the customer on their own phone. Here the agent only sends the request;
///     the review appears when the customer is done.
/// Step 2 only shows when [customerReview] is on (see config/lead_features.dart), and completing waits for it
/// only when it is required. The lead is closed later by the company, never here. Pops with the completed [Lead].
class FieldCompleteLeadScreen extends StatefulWidget {
  FieldCompleteLeadScreen({super.key, required this.lead, StepNeed? customerReview}) : customerReview = customerReview ?? LeadFeatures.current.customerReview;

  final Lead lead;
  final StepNeed customerReview;

  @override
  State<FieldCompleteLeadScreen> createState() => _FieldCompleteLeadScreenState();
}

class _FieldCompleteLeadScreenState extends State<FieldCompleteLeadScreen> {
  final _note = TextEditingController();
  LeadReviewStatus? _review;
  final _photos = LeadPhotos();
  LocationResult? _location;
  String? _locationError;
  bool _locating = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  @override
  void dispose() {
    _note.dispose();
    _photos.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      final fix = await LocationService.getCurrentLocation();
      if (mounted) setState(() => _location = fix);
    } catch (e) {
      if (mounted) setState(() => _locationError = '$e');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  bool get _proofDone => _location != null && !_photos.isEmpty;
  bool get _reviewDone => _review?.done ?? false;
  bool get _ready => _proofDone && (widget.customerReview != StepNeed.required || _reviewDone);

  Future<void> _complete() async {
    final fix = _location;
    if (fix == null || !_ready) return;
    setState(() => _saving = true);
    final api = context.read<ApiService>();
    try {
      final urls = await _photos.upload(api, fromCamera: true);
      final saved = await api.fieldCompleteLead(
        widget.lead.id,
        latitude: fix.latitude,
        longitude: fix.longitude,
        accuracy: fix.accuracy,
        images: urls,
        note: _note.text.trim(),
      );
      if (!mounted) return;
      Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not complete the lead: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fix = _location;
    final review = widget.customerReview != StepNeed.off;
    final optional = widget.customerReview == StepNeed.optional;
    return Scaffold(
      appBar: AppBar(title: const Text('Complete Lead')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.lead.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              review ? 'Two steps: your visit proof, then the customer\'s review from their own phone.' : 'Your location and a photo are saved with the lead as proof of your visit.',
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            const SizedBox(height: 14),
            _Step(
              number: 1,
              title: 'Visit proof',
              done: _proofDone,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(fix != null ? Icons.gps_fixed : Icons.gps_not_fixed, color: fix != null ? AppColors.success : AppColors.muted),
                    title: const Text('Location (required)'),
                    subtitle: Text(
                      _locating
                          ? 'Locating...'
                          : _locationError ?? (fix == null ? 'Not found yet' : '${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)}'),
                    ),
                    trailing: IconButton(
                      tooltip: 'Find my location again',
                      icon: const Icon(Icons.my_location),
                      onPressed: _locating || _saving ? null : _locate,
                    ),
                  ),
                  const SizedBox(height: 8),
                  LeadPhotosField(photos: _photos, title: 'Photo (required)', cameraOnly: true, locationOption: false),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _note,
                    maxLines: 3,
                    maxLength: 2000,
                    decoration: const InputDecoration(labelText: 'Note (optional)', counterText: ''),
                  ),
                ],
              ),
            ),
            if (review)
              ListenableBuilder(
                listenable: _photos,
                builder: (context, _) => _Step(
                  number: 2,
                  title: optional ? 'Customer review (optional)' : 'Customer review',
                  done: _reviewDone,
                  locked: !_proofDone,
                  lockedText: 'Finish step 1 first',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CustomerReviewRequestCard(
                        phone: widget.lead.contact.phone,
                        enabled: !_saving,
                        onSend: () => context.read<ApiService>().fieldSendLeadReviewRequest(widget.lead.id),
                        onCheck: () => context.read<ApiService>().fieldLeadReviewStatus(widget.lead.id),
                        onDone: (status) => setState(() => _review = status),
                      ),
                      if (optional && !_reviewDone)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text('You need not wait: complete the lead now, and the customer can still answer later.', style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(10)),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 18, color: AppColors.info),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'You cannot close the lead. After you complete it, the company checks the visit and closes it.',
                      style: TextStyle(fontSize: 12.5, color: AppColors.info, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ListenableBuilder(
              listenable: _photos,
              builder: (context, _) => ElevatedButton.icon(
                onPressed: _saving || _locating || !_ready ? null : _complete,
                icon: const Icon(Icons.check_circle),
                label: Text(_saving ? 'Saving...' : 'Complete Lead'),
              ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}

/// One numbered step of the screen. A locked step is shown greyed out until the one before it is done.
class _Step extends StatelessWidget {
  const _Step({required this.number, required this.title, required this.done, required this.child, this.locked = false, this.lockedText = ''});

  final int number;
  final String title;
  final bool done;
  final bool locked;
  final String lockedText;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: done ? AppColors.success : AppColors.border, width: done ? 1.5 : 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: done ? AppColors.success : (locked ? AppColors.border : AppColors.primary)),
                  child: done
                      ? const Icon(Icons.check, size: 16, color: Colors.white)
                      : Center(child: Text('$number', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: locked ? AppColors.muted : Colors.white))),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: locked ? AppColors.muted : AppColors.text))),
                if (locked) const Icon(Icons.lock_outline, size: 18, color: AppColors.faint),
              ],
            ),
            const SizedBox(height: 10),
            if (locked)
              Text(lockedText, style: const TextStyle(fontSize: 13, color: AppColors.muted))
            else
              child,
          ],
        ),
      ),
    );
  }
}
