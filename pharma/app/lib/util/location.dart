import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

/// A single GPS fix for a check-in or check-out. Throws a readable message on failure. (The route
/// on duty is recorded by RouteTracker.) It lives in the employee app so the customer app has no location code.
Future<Position> currentFix(BuildContext context) async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw Exception('Location is turned off. Turn on GPS and try again.');
  }
  if (!context.mounted) throw Exception('Cancelled');
  final ok = await askPermission(context, Permission.locationWhenInUse,
      title: 'Location on duty',
      why: 'Eco Sor uses your location at check-in and check-out, and records your route while you are on duty, also in the background. Nothing is recorded after you check out.');
  if (!ok) throw Exception('Location permission is needed to check in.');
  return Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 25)));
}
