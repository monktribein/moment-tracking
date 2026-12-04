import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/lead.dart';
import '../../theme/app_theme.dart';
import 'voice_notes_section.dart';

/// "Today at 10:30 AM", "Yesterday at ...", otherwise "04 Dec 2026, 10:30 AM".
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

/// The lead details sheet: shown from the leads list and from a lead notification.
void showLeadDetailsSheet(BuildContext context, Lead lead) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(ctx).size.height * 0.92,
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
                  Text(
                    'Captured: ${formatLeadDate(lead.capturedAt)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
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
            // Recordings and transcripts kept on this phone for the lead.
            if (lead.id.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Divider(height: 1),
              const SizedBox(height: 16),
              VoiceNotesSection(leadId: lead.id, leadName: lead.name),
            ],
            SizedBox(height: 16 + MediaQuery.of(ctx).padding.bottom),
          ],
        ),
      ),
    ),
  );
}
