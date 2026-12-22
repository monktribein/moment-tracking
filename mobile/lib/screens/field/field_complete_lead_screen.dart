import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_service.dart';
import '../../models/lead.dart';
import '../../services/location_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/lead_photos_field.dart';

/// Finishes a lead with proof: a GPS position and a camera photo, both
/// required. Pops with the completed [Lead].
class FieldCompleteLeadScreen extends StatefulWidget {
  const FieldCompleteLeadScreen({super.key, required this.lead});

  final Lead lead;

  @override
  State<FieldCompleteLeadScreen> createState() =>
      _FieldCompleteLeadScreenState();
}

class _FieldCompleteLeadScreenState extends State<FieldCompleteLeadScreen> {
  final _note = TextEditingController();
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

  Future<void> _complete() async {
    final fix = _location;
    if (fix == null || _photos.isEmpty) return;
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not complete the lead: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fix = _location;
    return Scaffold(
      appBar: AppBar(title: const Text('Complete Lead')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.lead.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Your location and a photo are saved with the lead. The person '
              'who gave you the lead can see them.',
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                leading: Icon(
                  fix != null ? Icons.gps_fixed : Icons.gps_not_fixed,
                  color: fix != null ? AppColors.success : AppColors.muted,
                ),
                title: const Text('Location (required)'),
                subtitle: Text(
                  _locating
                      ? 'Locating...'
                      : _locationError ??
                            (fix == null
                                ? 'Not found yet'
                                : '${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)}'),
                ),
                trailing: IconButton(
                  tooltip: 'Find my location again',
                  icon: const Icon(Icons.my_location),
                  onPressed: _locating || _saving ? null : _locate,
                ),
              ),
            ),
            const SizedBox(height: 16),
            LeadPhotosField(
              photos: _photos,
              title: 'Photo (required)',
              cameraOnly: true,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _note,
              maxLines: 3,
              maxLength: 2000,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 24),
            ListenableBuilder(
              listenable: _photos,
              builder: (context, _) => ElevatedButton.icon(
                onPressed:
                    _saving || _locating || fix == null || _photos.isEmpty
                    ? null
                    : _complete,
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
