import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../services/location_service.dart';
import '../../services/pincode_service.dart';
import '../../services/voice_note_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/lead_photos_field.dart';
import 'voice_notes_section.dart';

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
  final _pinController = TextEditingController();
  final _addressController = TextEditingController();
  final _cityController = TextEditingController();
  final _districtController = TextEditingController(text: 'Mathura');
  final _stateController = TextEditingController(text: 'Uttar Pradesh');
  final _roomsController = TextEditingController();
  final _priceController = TextEditingController();
  final _notesController = TextEditingController();

  /// The areas of the PIN typed, and the address text filled in from it.
  List<PincodePlace> _places = [];
  int? _area;
  String _filled = '';
  String _lastPin = '';
  String? _pinHint;

  /// Voice notes recorded here; linked to the lead once it is submitted.
  final _voiceNotes = PendingVoiceNotes();
  final _photos = LeadPhotos();

  double? _lat;
  double? _lng;
  bool _detectingGps = false;
  bool _submitting = false;

  String _interest = 'Interested';
  // A new lead is either interested or not. Follow-up and the customer's review come later, when the
  // lead is updated and completed.
  final List<String> _interests = ['Interested', 'Not Interested'];

  @override
  void initState() {
    super.initState();
    _photos.addListener(_onPhotos);
    _handleAutoGps();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ownerNameController.dispose();
    _ownerPhoneController.dispose();
    _pinController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    _districtController.dispose();
    _stateController.dispose();
    _roomsController.dispose();
    _priceController.dispose();
    _notesController.dispose();
    _photos.removeListener(_onPhotos);
    _photos.dispose();
    super.dispose();
  }

  /// The first photo also fixes the shop's live location.
  void _onPhotos() {
    final where = _photos.where;
    if (where != null && mounted && (_lat != where.latitude || _lng != where.longitude)) {
      setState(() {
        _lat = where.latitude;
        _lng = where.longitude;
      });
    }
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Shop location saved.')));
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

  void _fillPlace(PincodePlace place) {
    _addressController.text = PincodeService.fillAddress(
      _addressController.text,
      _filled,
      place.fullAddress,
    );
    _filled = place.fullAddress;
    _cityController.text = place.area.isNotEmpty ? place.area : place.district;
    _districtController.text = place.district;
    _stateController.text = place.state;
  }

  /// Looks the PIN up once it has 6 digits and fills in the address.
  Future<void> _handlePin(String pin) async {
    if (pin == _lastPin) return;
    _lastPin = pin;
    setState(() {
      _places = [];
      _area = null;
      _pinHint = pin.length == 6 ? 'Finding the address...' : null;
    });
    if (pin.length != 6) return;
    List<PincodePlace>? found;
    try {
      found = await PincodeService.lookup(pin);
    } catch (_) {
      found = null;
    }
    // The agent may have left the form or typed another PIN meanwhile.
    if (!mounted || pin != _lastPin) return;
    final places = found;
    setState(() {
      if (places == null) {
        _pinHint = 'Could not look up this PIN. Type the address yourself.';
      } else if (places.isEmpty) {
        _pinHint = 'No place found for this PIN code. Check it.';
      } else {
        _places = places;
        _pinHint = places.length > 1
            ? 'Now choose the area.'
            : 'Address filled in. Add the house no. and street.';
        _fillPlace(places.length > 1 ? places.first.withoutArea : places.first);
      }
    });
  }

  /// The address to save; a PIN that could not be looked up is added to it.
  String get _addressToSave {
    final address = _addressController.text.trim();
    final pin = _pinController.text;
    if (pin.length != 6 || address.contains(pin)) return address;
    return address.isEmpty ? pin : '$address - $pin';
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
    if (_voiceNotes.isRecording) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Stop the voice recording before submitting.'),
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    final api = context.read<ApiService>();

    final payload = {
      'name': _nameController.text.trim(),
      'contact': {
        'ownerName': _ownerNameController.text.trim(),
        'phone': phone,
      },
      'location': {
        'address': _addressToSave,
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
      'notes': _notesController.text.trim(),
    };

    try {
      final images = await _photos.upload(api);
      final lead = await api.fieldCreateLead({
        ...payload,
        if (images.isNotEmpty) 'images': images,
      });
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
            content: Text(
              'Lead saved. Next: open it, tap Update, then Complete.',
            ),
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
                controller: _pinController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'PIN Code',
                  counterText: '',
                  helperText:
                      _pinHint ?? 'Type 6 digits to fill in the address',
                  helperMaxLines: 2,
                ),
                validator: (v) => v == null || v.isEmpty || v.length == 6
                    ? null
                    : 'PIN code is 6 digits',
                onChanged: _handlePin,
              ),
              const SizedBox(height: 12),
              if (_places.length > 1) ...[
                DropdownButtonFormField<int>(
                  key: ValueKey(_lastPin),
                  initialValue: _area,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Area'),
                  items: [
                    for (var i = 0; i < _places.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          _places[i].area,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (i) {
                    if (i == null) return;
                    setState(() {
                      _area = i;
                      _pinHint =
                          'Address filled in. Add the house no. and street.';
                      _fillPlace(_places[i]);
                    });
                  },
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _addressController,
                minLines: 1,
                maxLines: 3,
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

              LeadPhotosField(photos: _photos, title: 'Shop Photos'),
              const SizedBox(height: 20),

              VoiceNotesSection(pending: _voiceNotes),
              const SizedBox(height: 20),

              ElevatedButton(
                onPressed: _submitting ? null : _handleSubmit,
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
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}
