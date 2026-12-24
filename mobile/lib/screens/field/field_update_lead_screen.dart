import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../config/lead_features.dart';
import '../../config/lead_video.dart';
import '../../config/lead_visit.dart';
import '../../models/lead.dart';
import '../../models/lead_visit.dart';
import '../../services/auth_service.dart';
import '../../services/location_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/customer_otp_card.dart';
import '../../widgets/lead_photos_field.dart';
import '../../widgets/lead_video_field.dart';

/// The field agent's update of a lead. Pops with the saved [Lead].
///
/// With [visitCheckIn] on (see config/lead_features.dart) the update is a visit: check in at the shop first,
/// then fill the update, then "Save & check out". The form stays locked until the agent has checked in.
class FieldUpdateLeadScreen extends StatefulWidget {
  FieldUpdateLeadScreen({super.key, required this.lead, bool? visitCheckIn, bool? video, StepNeed? customerOtp, this.locate})
      : visitCheckIn = visitCheckIn ?? LeadFeatures.current.visitCheckIn,
        customerOtp = customerOtp ?? LeadFeatures.current.customerOtp,
        video = video ?? leadVideoReady;

  final Lead lead;
  final bool visitCheckIn;

  /// The customer's OTP. [StepNeed.required]: the update cannot be saved before it is verified.
  final StepNeed customerOtp;

  /// Offers a short video next to the photos (see config/lead_video.dart).
  final bool video;

  /// Finds the agent's position (the phone's GPS unless a test gives its own).
  final Future<LocationResult> Function()? locate;

  @override
  State<FieldUpdateLeadScreen> createState() => _FieldUpdateLeadScreenState();
}

class _FieldUpdateLeadScreenState extends State<FieldUpdateLeadScreen> {
  // Interested or not. An older lead may still say Follow-up Required; it keeps showing until changed.
  static const _interests = ['Interested', 'Not Interested'];

  late final _owner = TextEditingController(text: widget.lead.contact.ownerName);
  late final _phone = TextEditingController(text: widget.lead.contact.phone);
  late final _notes = TextEditingController(text: widget.lead.agentNotes);
  late String _interest = widget.lead.interest;
  final _photos = LeadPhotos();
  final _video = LeadVideo();
  bool _otpVerified = false;
  bool _saving = false;

  late LeadVisit? _visit = _mine(widget.lead.visit);
  bool _working = false; // checking in or out
  String? _visitError;
  String? _farWarning;
  Lead? _saved; // the lead as saved, once the update went through

  bool get _in => _visit?.open ?? false;
  bool get _out => _visit?.finished ?? false;

  /// The visit on the lead, unless it is a colleague's or an old one: then the agent checks in again.
  LeadVisit? _mine(LeadVisit? visit) => visit != null && visit.countsFor(context.read<AuthService?>()?.session?.id) ? visit : null;

  /// The OTP goes to the phone saved on the lead. Without a mobile number there the server does not ask for one.
  late final bool _otpOffered = widget.customerOtp != StepNeed.off && RegExp(r'[6-9]\d{9}$').hasMatch(widget.lead.contact.phone.replaceAll(RegExp(r'\D'), ''));
  bool get _otpDone => _otpVerified || (_visit?.otpVerified ?? false);

  @override
  void initState() {
    super.initState();
    if (widget.visitCheckIn && _visit == null) _loadVisit();
  }

  @override
  void dispose() {
    _owner.dispose();
    _phone.dispose();
    _notes.dispose();
    _photos.dispose();
    _video.dispose();
    super.dispose();
  }

  void _say(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  /// The list does not carry the visit, so ask the server whether the agent is already checked in here.
  Future<void> _loadVisit() async {
    try {
      final fresh = await context.read<ApiService>().fieldGetLead(widget.lead.id);
      if (!mounted || _visit != null) return;
      final visit = _mine(fresh.visit);
      if (visit != null) setState(() => _visit = visit);
    } catch (_) {
      // Not knowing is fine: the agent checks in as usual.
    }
  }

  Future<LocationResult> _position() => (widget.locate ?? LocationService.getCurrentLocation)();

  Future<void> _checkIn() async {
    setState(() {
      _working = true;
      _visitError = null;
      _farWarning = null;
    });
    final api = context.read<ApiService>();
    try {
      final fix = await _position();
      final lat = widget.lead.location.lat;
      final lng = widget.lead.location.lng;
      if (lat != null && lng != null) {
        final away = metresBetween(fix.latitude, fix.longitude, lat, lng);
        if (away > leadVisitFarMetres) {
          _farWarning = 'You are about ${away >= 1000 ? '${(away / 1000).toStringAsFixed(1)} km' : '${away.round()} m'} from this shop.';
        }
      }
      final visit = await api.fieldLeadCheckIn(widget.lead.id, latitude: fix.latitude, longitude: fix.longitude, accuracy: fix.accuracy);
      if (mounted) setState(() => _visit = LeadVisit(checkedInAt: visit.checkedInAt ?? DateTime.now()));
    } catch (e) {
      if (mounted) setState(() => _visitError = '$e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<bool> _checkOut() async {
    setState(() {
      _working = true;
      _visitError = null;
    });
    final api = context.read<ApiService>();
    try {
      final fix = await _position();
      final visit = await api.fieldLeadCheckOut(widget.lead.id, latitude: fix.latitude, longitude: fix.longitude, accuracy: fix.accuracy);
      if (mounted) setState(() => _visit = LeadVisit(checkedInAt: visit.checkedInAt ?? _visit?.checkedInAt, checkedOutAt: visit.checkedOutAt ?? DateTime.now()));
      return true;
    } catch (e) {
      if (mounted) setState(() => _visitError = 'Could not check out: $e');
      return false;
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  /// Saves the update. With [thenCheckOut] the agent is checked out afterwards, and only then does the screen close.
  Future<void> _save({bool thenCheckOut = false}) async {
    final lead = widget.lead;
    final owner = _owner.text.trim();
    final phone = _phone.text.trim();
    final notes = _notes.text.trim();
    final contactChanged = owner != lead.contact.ownerName || phone != lead.contact.phone;
    final alreadySaved = _saved != null;
    if (!alreadySaved) {
      if (widget.customerOtp == StepNeed.required && _otpOffered && !_otpDone) {
        _say("Get the customer's OTP and verify it first.");
        return;
      }
      if (widget.video && _video.isEmpty) {
        _say('Record a video (up to 30 seconds). It is required.');
        return;
      }
      if (!contactChanged && notes == lead.agentNotes && _interest == lead.interest && _photos.isEmpty && _video.isEmpty) {
        _say('Change something first: interest, contact, update note or photo.');
        return;
      }
      if (phone != lead.contact.phone && phone.replaceAll(RegExp(r'\D'), '').length != 10) {
        _say('Please enter a 10-digit mobile number');
        return;
      }
    }

    setState(() => _saving = true);
    final api = context.read<ApiService>();
    try {
      if (!alreadySaved) {
        final urls = await _photos.upload(api);
        // The video goes in the same list as the photos; the app knows it by its file ending.
        final videoUrl = widget.video ? await _video.upload(api) : null;
        if (videoUrl != null) urls.add(videoUrl);
        _saved = await api.fieldUpdateLead(lead.id, {
          'interest': _interest,
          'agentNotes': notes,
          if (contactChanged) 'contact': {'ownerName': owner, 'phone': phone},
          // The live position taken with the first photo. The server keeps the rest of the address as it is.
          if (_photos.where != null) 'location': {'coordinates': {'lat': _photos.where!.latitude, 'lng': _photos.where!.longitude}},
          if (urls.isNotEmpty) 'images': [...lead.images, ...urls],
        });
      }
      if (thenCheckOut && _in) {
        // The update is already saved; if the check-out fails the agent can just try that part again.
        if (!await _checkOut()) {
          if (mounted) _say('Update saved. Check out again to finish the visit.');
          return;
        }
      }
      if (!mounted) return;
      Navigator.pop(context, _saved);
    } catch (e) {
      if (mounted) _say('Could not update the lead: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visitOn = widget.visitCheckIn;
    final locked = visitOn && !_in && !_out;
    final busy = _saving || _working;
    return Scaffold(
      appBar: AppBar(title: const Text('Update Lead')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.lead.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (visitOn) ...[
              _VisitCard(visit: _visit, working: _working, error: _visitError, farWarning: _farWarning),
              const SizedBox(height: 16),
            ],
            Opacity(
              opacity: locked ? 0.45 : 1,
              child: IgnorePointer(ignoring: locked, child: _form()),
            ),
            const SizedBox(height: 24),
            if (visitOn && locked)
              ElevatedButton.icon(
                onPressed: busy ? null : _checkIn,
                icon: _working ? _spinner() : const Icon(Icons.login),
                label: Text(_working ? 'Checking in...' : 'Check in at the shop'),
              )
            else if (visitOn && _in)
              ElevatedButton.icon(
                onPressed: busy ? null : () => _save(thenCheckOut: true),
                icon: busy ? _spinner() : const Icon(Icons.logout),
                label: Text(_saved != null ? 'Check out' : 'Save & check out'),
              )
            else
              ElevatedButton(
                onPressed: busy ? null : _save,
                child: _saving ? _spinner(color: AppColors.primary) : const Text('Save Update'),
              ),
            if (visitOn && _in && _saved == null)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Saving the update also checks you out of this shop.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
              ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _spinner({Color color = Colors.white}) => SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: color));

  Widget _form() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Interest Level', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final item in [..._interests, if (!_interests.contains(widget.lead.interest)) widget.lead.interest])
                ChoiceChip(label: Text(item), selected: _interest == item, onSelected: (_) => setState(() => _interest = item)),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _notes,
            maxLines: 4,
            maxLength: 5000,
            decoration: const InputDecoration(labelText: 'Update note', hintText: 'What happened on this visit?', counterText: ''),
          ),
          const SizedBox(height: 12),
          TextField(controller: _owner, maxLength: 120, decoration: const InputDecoration(labelText: 'Owner / Contact Person', counterText: '')),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            maxLength: 30,
            decoration: const InputDecoration(labelText: 'Phone Number (10 digits)', counterText: ''),
          ),
          const SizedBox(height: 20),
          LeadPhotosField(photos: _photos, title: 'Add Photos'),
          if (widget.video) ...[
            const SizedBox(height: 16),
            LeadVideoField(video: _video),
          ],
          if (_otpOffered) ...[
            const SizedBox(height: 16),
            CustomerOtpCard(
              phone: widget.lead.contact.phone,
              required: widget.customerOtp == StepNeed.required,
              verified: _otpDone,
              onSend: () => context.read<ApiService>().fieldSendCustomerOtp(widget.lead.id),
              onVerify: (otp) => context.read<ApiService>().fieldVerifyCustomerOtp(widget.lead.id, otp),
              onVerified: () => setState(() => _otpVerified = true),
            ),
          ],
        ],
      );
}

/// Where the visit stands: not checked in, checked in (with the time so far), or finished.
class _VisitCard extends StatelessWidget {
  const _VisitCard({required this.visit, required this.working, required this.error, required this.farWarning});

  final LeadVisit? visit;
  final bool working;
  final String? error;
  final String? farWarning;

  @override
  Widget build(BuildContext context) {
    final clock = DateFormat('h:mm a');
    final v = visit;
    final in_ = v?.open ?? false;
    final out = v?.finished ?? false;
    final color = out ? AppColors.info : (in_ ? AppColors.success : AppColors.warning);
    final bg = out ? AppColors.infoLight : (in_ ? AppColors.successLight : AppColors.warningLight);
    final title = out ? 'Visit finished' : (in_ ? 'Checked in at the shop' : 'Check in first');
    final detail = out
        ? 'In ${clock.format(v!.checkedInAt!)} · Out ${clock.format(v.checkedOutAt!)} · ${v.minutes} min'
        : in_
            ? 'Since ${clock.format(v!.checkedInAt!)} · ${v.minutes} min. Fill the update, then check out.'
            : 'Be at the shop and check in. The update form opens after that, and your location is saved.';
    Widget step(int n, String label, bool done) => Expanded(
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(shape: BoxShape.circle, color: done ? color : Colors.white, border: Border.all(color: color, width: 1.5)),
                child: done ? const Icon(Icons.check, size: 13, color: Colors.white) : Center(child: Text('$n', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: color))),
              ),
              const SizedBox(width: 6),
              Expanded(child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(out ? Icons.task_alt : (in_ ? Icons.location_on : Icons.location_off_outlined), color: color),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color))),
              if (working) SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: color)),
            ],
          ),
          const SizedBox(height: 4),
          Text(detail, style: const TextStyle(fontSize: 13, color: AppColors.text)),
          const SizedBox(height: 10),
          Row(children: [step(1, 'Check in', in_ || out), step(2, 'Update', out), step(3, 'Check out', out)]),
          if (farWarning != null) ...[
            const SizedBox(height: 8),
            Text('$farWarning Check in only when you are at the shop.', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.warning)),
          ],
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(error!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.danger)),
          ],
        ],
      ),
    );
  }
}
