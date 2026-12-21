import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/lead.dart';
import '../../services/auth_service.dart';
import '../../theme/app_theme.dart';
import 'field_complete_lead_screen.dart';
import 'field_update_lead_screen.dart';
import 'voice_notes_section.dart';

String formatLeadDate(DateTime dt) {
  final now = DateTime.now();
  final isToday =
      dt.year == now.year && dt.month == now.month && dt.day == now.day;
  final yest = now.subtract(const Duration(days: 1));
  final isYesterday =
      dt.year == yest.year && dt.month == yest.month && dt.day == yest.day;

  final time = DateFormat('hh:mm a').format(dt);
  if (isToday) return 'Today at $time';
  if (isYesterday) return 'Yesterday at $time';
  return DateFormat('dd MMM yyyy, hh:mm a').format(dt);
}

Color leadStatusColor(String status) {
  switch (status.toLowerCase()) {
    case 'approved':
      return AppColors.success;
    case 'converted':
      return AppColors.info;
    case 'rejected':
      return AppColors.danger;
    default:
      return AppColors.warning;
  }
}

Color leadStatusBg(String status) {
  switch (status.toLowerCase()) {
    case 'approved':
      return AppColors.successLight;
    case 'converted':
      return AppColors.infoLight;
    case 'rejected':
      return AppColors.dangerLight;
    default:
      return AppColors.warningLight;
  }
}

/// Opens a lead. [onChanged] runs after the agent updates or completes it.
Future<void> showLeadDetails(
  BuildContext context,
  Lead lead, {
  VoidCallback? onChanged,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _LeadDetailsSheet(lead: lead, onChanged: onChanged),
);

/// Uploaded photos of a lead; tap one to open it full size.
class LeadPhotoStrip extends StatelessWidget {
  const LeadPhotoStrip({super.key, required this.urls});

  final List<String> urls;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final url in urls.where((u) => u.startsWith('http')))
          InkWell(
            onTap: () => launchUrl(
              Uri.parse(url),
              mode: LaunchMode.externalApplication,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                url,
                width: 88,
                height: 88,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(
                  width: 88,
                  height: 88,
                  child: Icon(Icons.broken_image, color: AppColors.muted),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _LeadDetailsSheet extends StatefulWidget {
  const _LeadDetailsSheet({required this.lead, this.onChanged});

  final Lead lead;
  final VoidCallback? onChanged;

  @override
  State<_LeadDetailsSheet> createState() => _LeadDetailsSheetState();
}

class _LeadDetailsSheetState extends State<_LeadDetailsSheet> {
  late Lead _lead = widget.lead;

  Future<void> _open(Widget screen) async {
    final saved = await Navigator.push<Lead>(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
    if (saved == null) return;
    widget.onChanged?.call();
    if (mounted) setState(() => _lead = saved);
  }

  /// Update first, then complete; once completed, the proof.
  List<Widget> _work(Lead lead) {
    const gap = SizedBox(height: 16);
    final done = lead.completion;
    if (done != null) {
      final at = done.completedAt;
      return [
        gap,
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.successLight,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Completed by ${done.byName}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.success,
                ),
              ),
              if (at != null)
                Text(formatLeadDate(at), style: const TextStyle(fontSize: 12)),
              if (done.note.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(done.note, style: const TextStyle(fontSize: 13)),
              ],
              if (done.lat != null && done.lng != null)
                TextButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse(
                      'https://www.google.com/maps/search/?api=1&query=${done.lat},${done.lng}',
                    ),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.location_on, size: 16),
                  label: Text(
                    '${done.lat!.toStringAsFixed(5)}, ${done.lng!.toStringAsFixed(5)}',
                  ),
                ),
              const SizedBox(height: 6),
              LeadPhotoStrip(urls: done.images),
            ],
          ),
        ),
      ];
    }
    final session = context.read<AuthService?>()?.session;
    if (lead.id.isEmpty ||
        lead.status != 'pending' ||
        (session != null && session.role != 'field_agent')) {
      return const [];
    }
    // The server asks for an update by the agent who completes the lead.
    final updated =
        lead.updatedByAgentId.isNotEmpty &&
        (session == null || lead.updatedByAgentId == session.id);
    return [
      gap,
      Text(
        updated
            ? 'Updated. Complete it with your location and a photo.'
            : 'Update this lead first. Then you can complete it.',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: ElevatedButton.icon(
              onPressed: () => _open(FieldUpdateLeadScreen(lead: lead)),
              icon: const Icon(Icons.edit, size: 18),
              label: const Text('Update'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ElevatedButton.icon(
              onPressed: updated
                  ? () => _open(FieldCompleteLeadScreen(lead: lead))
                  : null,
              icon: const Icon(Icons.check_circle, size: 18),
              label: const Text('Complete'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.success,
                foregroundColor: Colors.white,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final lead = _lead;
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    lead.name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: leadStatusBg(lead.status),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    lead.status.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: leadStatusColor(lead.status),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(
                backgroundColor: AppColors.primaryLight,
                child: Icon(Icons.person, color: AppColors.primary),
              ),
              title: Text(
                lead.contact.ownerName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                lead.contact.phone.isNotEmpty
                    ? lead.contact.phone
                    : 'No phone provided',
              ),
              trailing: lead.contact.phone.isNotEmpty
                  ? ElevatedButton.icon(
                      onPressed: () =>
                          launchUrl(Uri.parse('tel:${lead.contact.phone}')),
                      icon: const Icon(Icons.phone, size: 16),
                      label: const Text('Call'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.success,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        // The app theme makes buttons full width, which a
                        // ListTile's trailing slot can't hold.
                        minimumSize: const Size(0, 40),
                      ),
                    )
                  : null,
            ),
            const Divider(),
            if (lead.location.formattedAddress.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.location_on,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        lead.location.formattedAddress,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (lead.roomInventory.totalRooms != null ||
                lead.roomInventory.roomPrice != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    const Icon(Icons.hotel, size: 18, color: AppColors.muted),
                    const SizedBox(width: 8),
                    Text(
                      '${lead.roomInventory.totalRooms ?? 0} Rooms'
                      '${lead.roomInventory.roomPrice != null ? ' • ₹${lead.roomInventory.roomPrice!.toStringAsFixed(0)} / night' : ''}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.text,
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.access_time,
                    size: 18,
                    color: AppColors.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Added by ${lead.capturedByName.isEmpty ? 'Admin' : lead.capturedByName}: ${formatLeadDate(lead.capturedAt)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (lead.notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  lead.notes,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
            if (lead.agentNotes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Update: ${lead.agentNotes}',
                style: const TextStyle(fontSize: 13, color: AppColors.text),
              ),
            ],
            if (lead.images.isNotEmpty) ...[
              const SizedBox(height: 12),
              LeadPhotoStrip(urls: lead.images),
            ],
            ..._work(lead),
            // Recordings and transcripts kept on this phone for the lead.
            if (lead.id.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Divider(height: 1),
              const SizedBox(height: 16),
              VoiceNotesSection(leadId: lead.id, leadName: lead.name),
            ],
            SizedBox(height: 16 + MediaQuery.of(context).padding.bottom),
          ],
        ),
      ),
    );
  }
}
