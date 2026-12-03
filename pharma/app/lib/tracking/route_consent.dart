import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'route_tracker.dart';

/// Before the first check-in: explains route recording on duty and records the person's agreement.
/// Returns false when they do not agree (check-in then does not go ahead) or it cannot be saved.
Future<bool> ensureRouteConsent(BuildContext context, RouteTracker tracker) async {
  if (tracker.consentGranted) return true;
  await tracker.refresh();
  if (tracker.consentGranted) return true;
  if (!context.mounted) return false;
  final agreed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.route, color: EcoColors.blue, size: 36),
      title: const Text('Route recording while on duty'),
      content: const SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('From check-in to check-out, Eco Sor records your location about every 30 seconds, also when the screen is off or you are using other apps.'),
          SizedBox(height: 8),
          Text('Your manager, HR and the admin can see your route, distance and stops for the day. Nothing is recorded after you check out.'),
          SizedBox(height: 8),
          Text('A notification stays on the phone while recording is on.'),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Agree and continue')),
      ],
    ),
  );
  if (!context.mounted) return false;
  if (agreed != true) {
    showSnack(context, 'Check-in needs route recording to be on.', error: true);
    return false;
  }
  if (!await runSubmit(context, tracker.grantConsent)) return false;
  // Android 13 and later: lets the "on duty" notification show. Recording works without it, but the person should see it.
  await Permission.notification.request();
  return true;
}
