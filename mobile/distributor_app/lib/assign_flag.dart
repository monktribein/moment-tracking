import 'data.dart';

/// Whether this distributor or dealer assigns the field agent from this app. The server decides: it grants the
/// login `complaints.assign`, which a company can take away from the role. An older server does not grant it, and
/// then the button stays hidden. See `ASSIGN_ENGINEER.md`.
bool mayAssignEngineer(Json? user) => user?['permissions'] is List && (user!['permissions'] as List).contains('complaints.assign');
