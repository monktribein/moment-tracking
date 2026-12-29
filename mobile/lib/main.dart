import 'package:app_kit/app_kit.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'api/api_client.dart';
import 'api/api_service.dart';
import 'demo/demo_server.dart';
import 'screens/auth/login_screen.dart';
import 'screens/field/field_notifications_screen.dart';
import 'screens/field/field_shell.dart';
import 'services/auth_service.dart';
import 'services/notification_service.dart';
import 'services/tracking_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Demo mode has no push (no Firebase) and no live API.
  if (!demoMode) {
    await Firebase.initializeApp();
    await NotificationService.instance.init();
  }

  final apiClient = demoMode ? ApiClient(baseUrl: 'https://demo.local/api', client: demoClient()) : ApiClient();
  final apiService = ApiService(apiClient);
  final authService = AuthService(apiService);
  final trackingService = TrackingService(apiService, authService);

  runApp(
    MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: apiClient),
        Provider<ApiService>.value(value: apiService),
        ChangeNotifierProvider<AuthService>.value(value: authService),
        ChangeNotifierProvider<TrackingService>.value(value: trackingService),
      ],
      child: const MovementTrackingApp(),
    ),
  );
}

class MovementTrackingApp extends StatefulWidget {
  const MovementTrackingApp({super.key});

  @override
  State<MovementTrackingApp> createState() => _MovementTrackingAppState();
}

class _MovementTrackingAppState extends State<MovementTrackingApp>
    with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final AuthService _auth;
  bool _wasSignedIn = false;

  /// A notification tap waiting for the agent to be signed in and the first
  /// screen to be on display (the app may have been closed when it was tapped).
  Map<String, dynamic>? _pendingTap;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthService>();
    _auth.addListener(_onAuthChanged);
    _auth.init();
    WidgetsBinding.instance.addObserver(this);
    final push = NotificationService.instance;
    push.onNotificationTap = _onNotificationTap;
    final early = push.takeEarlyTap();
    if (early != null) _onNotificationTap(early);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.instance.onNotificationTap = null;
    _auth.removeListener(_onAuthChanged);
    super.dispose();
  }

  /// Back in the foreground: pushes may have arrived meanwhile, and the server may do more (or less) by now.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _auth.isAuthenticated) {
      NotificationService.instance.notifyInboxChanged();
      _auth.refreshFeatures();
    }
  }

  void _onNotificationTap(Map<String, dynamic> data) {
    _pendingTap = data;
    _openPendingTap();
  }

  /// Acts on a waiting tap once the agent is signed in and a screen is up.
  void _openPendingTap() {
    final data = _pendingTap;
    if (data == null || !_auth.isAuthenticated) return;
    final context = _navigatorKey.currentContext;
    if (context == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openPendingTap());
      return;
    }
    _pendingTap = null;
    openPushTap(context, context.read<ApiService>(), data);
  }

  /// On sign-out (including an expired login) close any open screens, so the
  /// agent lands on the login screen rather than a form that can't submit.
  void _onAuthChanged() {
    if (_wasSignedIn && !_auth.isAuthenticated) {
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    _wasSignedIn = _auth.isAuthenticated;
    if (_auth.isAuthenticated) {
      // A tap that opened the app before sign-in finished is acted on now.
      WidgetsBinding.instance.addPostFrameCallback((_) => _openPendingTap());
    } else {
      _pendingTap = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'Eco Sor Field',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      builder: (_, child) => CentredApp(child: child!),
      home: Consumer<AuthService>(
        builder: (context, auth, _) {
          if (!auth.isInitialized) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }

          if (!auth.isAuthenticated) {
            return const LoginScreen();
          }

          // The app is for field staff only.
          return const FieldShell();
        },
      ),
    );
  }
}
