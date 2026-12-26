import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'router.dart';
import 'tracking/route_tracker.dart';

/// Staff roles that use this app. Admins use the web dashboard; distributors the portal; customers their own app.
// Pharma companies' staff use their own app, Eco Sor Pharma (pharma/app).
const employeeRoles = {'field_sales', 'tele_sales', 'sales_manager', 'field_support', 'support_manager', 'hr', 'logistics'};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('en_IN');
  // Push works only once the Firebase files are added (see mobile/README.md).
  if (!ecoDemo) await PushSetup.init();
  runApp(ProviderScope(
    overrides: [
      authConfigProvider.overrideWithValue(const AuthConfig(
        allowedRoles: employeeRoles,
        customRoles: true,
        wrongAppMessage: 'This app is for Eco Sor staff. Pharma field staff use the Eco Sor Pharma app; distributors use the web portal; customers use the Eco Sor customer app.',
        allowedIndustries: {'marketing'},
        tokenKey: 'eco_employee_token',
        app: 'employee',
      )),
    ],
    child: const EcoEmployeeApp(),
  ));
}

class EcoEmployeeApp extends ConsumerWidget {
  const EcoEmployeeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Created at start-up: it follows the sign-in and resumes route recording during a shift.
    ref.watch(routeTrackerProvider);
    return MaterialApp.router(
      title: 'Eco Sor',
      debugShowCheckedModeBanner: false,
      // A push that arrives while the app is open shows here.
      scaffoldMessengerKey: ecoMessengerKey,
      theme: ecoTheme(),
      routerConfig: ref.watch(routerProvider),
      builder: (_, child) => CentredApp(child: child!),
    );
  }
}
