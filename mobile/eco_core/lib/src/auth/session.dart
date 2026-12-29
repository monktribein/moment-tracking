import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../api/token_store.dart';
import '../demo/demo_server.dart';
import '../util/push.dart';

/// The signed-in user, as GET /api/v1/auth/me returns them.
class EcoUser {
  EcoUser(this.raw);

  final Map<String, dynamic> raw;

  String get id => raw['id'] as String;
  String get name => (raw['name'] as String?) ?? '';
  String get phone => (raw['phone'] as String?) ?? '';
  String get email => (raw['email'] as String?) ?? '';
  String get role => (raw['role'] as String?) ?? '';
  String? get employeeId => raw['employeeId'] as String?;
  String? get customerId => raw['customerId'] as String?;
  String get companyName => ((raw['company'] as Map?)?['name'] as String?) ?? '';

  /// What the company does: 'marketing' or 'pharma' (an older server sends nothing: marketing).
  String get industry => (raw['industry'] as String?) ?? ((raw['company'] as Map?)?['industry'] as String?) ?? 'marketing';

  /// The company logo as a data: URL, or '' for none.
  String get companyLogo => ((raw['company'] as Map?)?['logo'] as String?) ?? '';
  List<String> get permissions => ((raw['permissions'] as List?) ?? []).map((e) => e.toString()).toList();

  /// The modules the company may use: sales, orders, service, hr, field_tracking. The platform
  /// owner switches the rest off (the server refuses them). An older server sends no list: all on.
  List<String> get modules => raw['modules'] is List
      ? (raw['modules'] as List).map((e) => e.toString()).toList()
      : const ['sales', 'orders', 'service', 'hr', 'field_tracking'];

  /// Extra screens the server has ready for this person, such as 'visit_reviews' for a customer.
  /// An older server sends no list: none.
  List<String> get features => raw['features'] is List ? (raw['features'] as List).map((e) => e.toString()).toList() : const [];

  bool can(String permission) => permissions.contains('*') || permissions.contains(permission);

  /// A role the Super Admin added: what the person may do is decided by its permissions, not its name.
  bool get isCustomRole => !_builtInRoles.contains(role);

  static const _builtInRoles = {
    'admin', 'sales_manager', 'tele_sales', 'field_sales', 'support_manager', 'field_support', 'hr', 'logistics', 'distributor', 'customer', //
    'nsm', 'zsm', 'rsm', 'asm', 'mr', 'super_admin', 'platform_owner', '',
  };

  bool hasModule(String module) => modules.contains(module);

  bool hasFeature(String feature) => features.contains(feature);
}

sealed class AuthState {
  const AuthState();
}

class AuthLoading extends AuthState {
  const AuthLoading();
}

class SignedOut extends AuthState {
  const SignedOut([this.message, this.kept = false]);
  final String? message;

  /// The phone still has the sign-in, but the server gave no answer about it: [AuthController.restore] asks again.
  final bool kept;
}

class SignedIn extends AuthState {
  const SignedIn(this.user);
  final EcoUser user;
}

/// Which roles may use this app, and what to tell everyone else. Each app overrides it.
class AuthConfig {
  const AuthConfig({required this.allowedRoles, required this.wrongAppMessage, this.tokenKey = 'eco_token', this.app = 'employee', this.allowedIndustries, this.customRoles = false});

  final Set<String> allowedRoles;

  /// Roles the Super Admin added may sign in too: the app shows what their permissions allow.
  final bool customRoles;
  final String wrongAppMessage;
  final String tokenKey;

  /// The company types this app serves ('marketing', 'pharma'); null = any. Staff of the other
  /// type are sent to their own app with [wrongAppMessage].
  final Set<String>? allowedIndustries;

  /// Which app this is when the phone registers for push: 'employee' or 'customer'.
  final String app;

  bool admits(EcoUser user) => (allowedRoles.contains(user.role) || (customRoles && user.isCustomRole)) && (allowedIndustries?.contains(user.industry) ?? true);
}

final authConfigProvider = Provider<AuthConfig>((ref) => throw UnimplementedError('Override authConfigProvider in main()'));

final tokenStoreProvider = Provider<TokenStore>((ref) => TokenStore(key: ref.watch(authConfigProvider).tokenKey, inMemory: ecoDemo));

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient(ref.watch(tokenStoreProvider), adapter: ecoDemo ? DemoAdapter() : null));

final authControllerProvider = StateNotifierProvider<AuthController, AuthState>((ref) {
  final controller = AuthController(ref.watch(apiClientProvider), ref.watch(authConfigProvider));
  controller.restore();
  return controller;
});

/// Sign-in, sign-out and the session lifetime. A rejected or expired token signs the user out.
class AuthController extends StateNotifier<AuthState> {
  AuthController(this._api, this._config) : super(const AuthLoading()) {
    _api.onUnauthorized = () => _end(_ended);
  }

  static const _ended = 'Your session has ended. Please sign in again.';

  final ApiClient _api;
  final AuthConfig _config;
  Timer? _expiry;

  EcoUser? get user => state is SignedIn ? (state as SignedIn).user : null;

  Future<void> restore() async {
    final token = await _api.tokens.read();
    if (token == null) {
      state = const SignedOut();
      return;
    }
    try {
      await _loadMe(token);
    } on ApiException catch (e) {
      if (e.status == 401) return _end(_ended);
      // No answer at start-up: keep the user out until the server confirms the session.
      state = SignedOut(e.message, e.offline || e.status == 429 || (e.status ?? 0) >= 500);
    } catch (_) {
      // Anything unexpected (e.g. a malformed response) must not leave the splash screen spinning.
      await _api.tokens.clear();
      state = const SignedOut();
    }
  }

  Future<void> _loadMe(String token) async {
    final me = EcoUser(((await _api.get('/v1/auth/me')) as Map).cast<String, dynamic>());
    if (!_config.admits(me)) {
      await _api.tokens.clear();
      throw ApiException(_config.wrongAppMessage);
    }
    _scheduleExpiry(token);
    state = SignedIn(me);
    // This phone receives the person's notifications as push messages (when Firebase is set up).
    unawaited(PushSetup.register(_api, app: _config.app));
  }

  /// [identifier] is the 10-digit mobile number (or email).
  Future<void> login(String identifier, String password) async {
    final res = (await _api.post('/v1/auth/login', body: {'identifier': identifier.trim(), 'password': password}, auth: false)) as Map;
    final token = res['token'] as String;
    if (!_config.admits(EcoUser(((res['user'] as Map?) ?? {}).cast<String, dynamic>()))) throw ApiException(_config.wrongAppMessage);
    await _api.tokens.write(token);
    await _loadMe(token);
  }

  /// The server ends every session of the person and forgets their phones for push.
  Future<void> logout() async {
    try {
      await _api.post('/v1/auth/logout');
    } catch (_) {
      // Signing out locally is enough when offline.
    }
    await _end(null);
  }

  /// The server already ended the session (the account was deleted): the sign-in page shows [message].
  Future<void> ended(String message) => _end(message);

  /// Stores a new token after a password change (other sessions were ended).
  Future<void> replaceToken(String token) async {
    await _api.tokens.write(token);
    await _loadMe(token);
  }

  Future<void> refreshUser() async {
    final token = await _api.tokens.read();
    if (token != null) await _loadMe(token);
  }

  void _scheduleExpiry(String token) {
    _expiry?.cancel();
    final exp = TokenStore.expiryOf(token);
    if (exp == null) return;
    final left = exp.difference(DateTime.now());
    _expiry = Timer(left.isNegative ? Duration.zero : left, () => _end('Your session has expired. Please sign in again.'));
  }

  Future<void> _end(String? message) async {
    _expiry?.cancel();
    PushSetup.forget();
    await _api.tokens.clear();
    if (mounted) state = SignedOut(message);
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }
}
