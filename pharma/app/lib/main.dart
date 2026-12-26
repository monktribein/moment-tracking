import 'package:eco_core/eco_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'demo/demo_server.dart';
import 'roles.dart';
import 'router.dart';
import 'tracking/route_tracker.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('en_IN');
  // Push works only once the Firebase files are added (see mobile/README.md).
  if (!ecoDemo) await PushSetup.init();
  runApp(ProviderScope(
    overrides: [
      if (ecoDemo) apiClientProvider.overrideWith((ref) => ApiClient(ref.watch(tokenStoreProvider), adapter: PharmaDemoAdapter())),
      authConfigProvider.overrideWithValue(const AuthConfig(
        allowedRoles: pharmaRoles,
        allowedIndustries: {'pharma'},
        wrongAppMessage: 'This app is for the field staff of pharma companies. Marketing and service staff use the Eco Sor Employee app; admins use the web dashboard.',
        tokenKey: 'eco_pharma_token',
        // The server knows two kinds of app for push: this one is a staff app.
        app: 'employee',
        // Roles the company's Super Admin added get the screens their permissions open.
        customRoles: true,
      )),
    ],
    child: const EcoPharmaApp(),
  ));
}

class EcoPharmaApp extends ConsumerWidget {
  const EcoPharmaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Created at start-up: it follows the sign-in and resumes route recording during a shift.
    ref.watch(routeTrackerProvider);
    return MaterialApp.router(
      title: 'Eco Sor Pharma',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: ecoMessengerKey,
      theme: ecoTheme(),
      builder: (_, child) => CentredApp(child: child!),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
