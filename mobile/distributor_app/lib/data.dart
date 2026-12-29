import 'dart:async';
import 'dart:convert';

import 'package:app_kit/app_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

/// Server access and everything the screens share. The server limits a
/// distributor login to its own orders, payments and profile.

typedef Json = Map<String, dynamic>;

const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'https://moment-tracking.onrender.com/api');

class ApiException implements Exception {
  const ApiException(this.message, [this.status = 0, this.code]);

  final String message;
  final int status;

  /// The server's own word for the problem, when it has one.
  final String? code;

  @override
  String toString() => message;
}

/// The connection broke off or was never there.
class _Unreachable extends ApiException {
  const _Unreachable() : super('Could not reach the server. Check your internet and try again.');
}

/// Where the sign-in token is kept (the Android Keystore; a fake in tests).
abstract class TokenVault {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

class SecureVault implements TokenVault {
  static const _key = 'distributor_token';
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);
  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// Phone numbers the distributor saves for the Connect tab, kept on the phone.
abstract class NumberBook {
  Future<String?> read(String key);
  Future<void> write(String key, String? number);
}

class SecureNumberBook implements NumberBook {
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: 'contact.$key');
  @override
  Future<void> write(String key, String? number) => number == null ? _storage.delete(key: 'contact.$key') : _storage.write(key: 'contact.$key', value: number);
}

class Api {
  Api({this.baseUrl = apiUrl, http.Client? client}) : _client = client ?? http.Client();

  /// The free server sleeps when idle and may need most of a minute to wake.
  static const timeout = Duration(seconds: 70);

  final String baseUrl;
  final http.Client _client;
  String? token;
  void Function(String reason)? onUnauthorized;
  final _saves = SaveOnce();

  /// No answer, or the server broke off: the save may have been done or not.
  static bool _unsure(Object e) => e is ApiException && (e.status == 0 || e.status >= 500 || e.code == 'SAVE_IN_PROGRESS');

  /// A weak moment of the connection, or the server was just restarting: worth a second try.
  static bool _passing(Object e) => e is _Unreachable || (e is ApiException && (e.status == 502 || e.status == 503));

  Future<dynamic> get(String path, [Map<String, String>? query]) => readTwice(() => _finish(http.Request('GET', Uri.parse('$baseUrl$path').replace(queryParameters: query))), dropped: _passing);
  Future<dynamic> post(String path, [Json? body, Map<String, String>? headers]) => _write('POST', path, body, headers);
  Future<dynamic> patch(String path, Json body) => _write('PATCH', path, body);

  /// A form with one photo.
  Future<dynamic> upload(String path, Map<String, String> fields, List<int> bytes, String name) => _save('POST $path $fields $name ${Object.hashAll(bytes)}', (key) => _finish(http.MultipartRequest('POST', Uri.parse('$baseUrl$path'))
    ..headers.addAll(key)
    ..fields.addAll(fields)
    ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: name, contentType: MediaType('image', name.toLowerCase().endsWith('.png') ? 'png' : 'jpeg')))));

  Future<dynamic> _write(String method, String path, Json? body, [Map<String, String>? headers]) {
    final text = body == null ? null : jsonEncode(body);
    return _save('$method $path $text', given: headers, (key) {
      final request = http.Request(method, Uri.parse('$baseUrl$path'))..headers.addAll(key);
      if (text != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = text;
      }
      return _finish(request);
    });
  }

  /// A save of the signed-in person: done once, even when it is tapped twice or sent again after its answer was lost.
  /// [what] is its content as text. A caller that has its own key ([given]) keeps it.
  Future<dynamic> _save(String what, Future<dynamic> Function(Map<String, String> headers) send, {Map<String, String>? given}) {
    if (token == null || given != null) return send({...?given});
    return _saves.run<dynamic>('$token $what', (key) => send({'Idempotency-Key': key}), unsure: _unsure);
  }

  Future<dynamic> _finish(http.BaseRequest request) async {
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    final http.Response response;
    try {
      response = await _client.send(request).then(http.Response.fromStream).timeout(timeout);
    } on TimeoutException {
      throw const ApiException('The server is taking too long. It may be waking up: try again in a minute.');
    } catch (_) {
      throw const _Unreachable();
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      decoded = null;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return decoded;
    final raw = decoded is Map ? decoded['message'] : null;
    final message = raw is List ? raw.join('\n') : '${raw ?? 'Something went wrong (${response.statusCode})'}';
    if (response.statusCode == 401 && token != null) onUnauthorized?.call(message);
    throw ApiException(message, response.statusCode, decoded is Map ? decoded['code']?.toString() : null);
  }
}

/// `{data: ...}` unwrapped.
Json dataOf(dynamic body) => body is Map && body['data'] is Map ? Json.from(body['data'] as Map) : <String, dynamic>{};

List<Json> listOf(Object? value) => value is List ? [for (final x in value) if (x is Map) Json.from(x)] : <Json>[];

// ------------------------------------------------------------------ session

class Session extends ChangeNotifier {
  Session(this.api, {TokenVault? vault, NumberBook? numbers})
      : vault = vault ?? SecureVault(),
        numbers = numbers ?? SecureNumberBook() {
    api.onUnauthorized = (reason) => signOut(reason: reason);
  }

  final Api api;
  final TokenVault vault;
  final NumberBook numbers;

  bool loading = true;
  Json? user;
  String? notice;

  /// A saved login that could not be checked (offline): offer a retry.
  String? restoreError;

  bool get signedIn => user != null;
  String get name => '${user?['name'] ?? ''}';

  /// 'distributor' or 'dealer': both use this app, with their own account. The server gives both the role
  /// `distributor` and tells them apart with `partnerType` (an older server does not).
  String get role => '${user?['partnerType'] ?? 'distributor'}';
  bool get isDealer => role == 'dealer';
  String get roleLabel => isDealer ? 'Dealer' : 'Distributor';

  Future<void> restore() async {
    loading = true;
    restoreError = null;
    notifyListeners();
    try {
      final saved = await vault.read();
      if (saved != null) {
        api.token = saved;
        user = _distributor(dataOf(await api.get('/v1/auth/me')));
        // A login lasts a few hours; renewing it on opening keeps a regular user signed in.
        try {
          final fresh = dataOf(await api.post('/v1/auth/refresh'))['token'];
          if (fresh is String) await _keep(fresh);
        } on ApiException {
          // The current login still works.
        }
      }
    } on ApiException catch (e) {
      if (e.status != 401) restoreError = e.message;
    } catch (_) {
      await vault.clear();
    }
    loading = false;
    notifyListeners();
  }

  Future<void> signIn(String identifier, String password, {String? expectedRole}) async {
    api.token = null;
    final data = dataOf(await api.post('/v1/auth/login', {'identifier': identifier.trim(), 'password': password}));
    final profile = _distributor(Json.from(data['user'] as Map), expectedRole: expectedRole);
    await _keep('${data['token']}');
    user = profile;
    notice = null;
    notifyListeners();
  }

  Json _distributor(Json profile, {String? expectedRole}) {
    if (profile['role'] != 'distributor' || profile['distributorId'] == null) {
      api.token = null;
      vault.clear();
      throw const ApiException('This app is only for distributor and dealer accounts.', 403);
    }
    // An older server does not say which of the two it is; then the choice on the sign-in screen stands.
    final kind = profile['partnerType'];
    if (expectedRole != null && kind != null && expectedRole != kind) {
      api.token = null;
      vault.clear();
      final actual = kind == 'dealer' ? 'Dealer' : 'Distributor';
      throw ApiException('This is a ${actual.toLowerCase()} account. Choose $actual and sign in again.', 403);
    }
    return profile;
  }

  Future<void> _keep(String token) async {
    api.token = token;
    await vault.write(token);
  }

  Future<void> changePassword(String current, String next) async {
    final data = dataOf(await api.post('/v1/auth/change-password', {'currentPassword': current, 'newPassword': next}));
    if (data['token'] is String) await _keep('${data['token']}');
    // The server forgot this phone for push: listeners register it again with the new token.
    notifyListeners();
  }

  Future<void> signOut({String? reason}) async {
    if (reason == null && api.token != null) {
      try {
        await api.post('/v1/auth/logout');
      } on ApiException {
        // Signing out on the phone still works.
      }
    }
    api.token = null;
    user = null;
    notice = reason;
    await vault.clear();
    notifyListeners();
  }
}

// ------------------------------------------------------------------ orders

/// Where an order stands: the server's status, moved on by its shipment. The server keeps an order `approved` or
/// `processed` while the goods travel; only the shipment says that they were sent or delivered.
String orderStage(Json order) {
  final status = '${order['status'] ?? ''}';
  if (status != 'approved' && status != 'processed') return status;
  return switch (order['shipment']) {
    {'status': 'delivered'} => 'delivered',
    {'status': 'dispatched'} => 'processed',
    _ => status,
  };
}

/// What the products of an order cost. Null: a product had no price, or the order is from before prices were kept.
double? orderTotal(Json order) => (order['totalAmount'] as num?)?.toDouble();

/// The tabs of the order list, in the order the company asked for.
enum OrderTab {
  all('All'),
  pending('Pending'),
  rejected('Rejected'),
  delivered('Delivered'),
  approved('Approved'),
  dispatch('Dispatch');

  const OrderTab(this.label);

  final String label;

  bool holds(Json order) {
    final status = orderStage(order);
    return switch (this) {
      all => true,
      pending => const ['draft', 'submitted', 'under_review', 'correction_required'].contains(status),
      rejected => status == 'rejected' || status == 'cancelled',
      delivered => status == 'delivered',
      approved => status == 'approved',
      dispatch => status == 'processed',
    };
  }
}

// ------------------------------------------------------------------ payments

enum PayState {
  paid('Paid', 'Payment verified by the company'),
  fresh('New', 'Payment received, waiting for the company to check it'),
  due('Due', 'Payment not received yet');

  const PayState(this.label, this.hint);

  final String label;
  final String hint;
}

/// The money side of one order. Null: nothing is owed (a draft, or a rejected
/// or cancelled order without a payment).
class Bill {
  const Bill(this.order, this.state, this.payment);

  final Json order;
  final PayState state;
  final Json? payment;

  bool get rejected => payment?['status'] == 'rejected' || order['paymentStatus'] == 'rejected';
  double? get amount => (payment?['amount'] as num?)?.toDouble();

  static Bill? of(Json order) {
    final payment = order['payment'] is Map ? Json.from(order['payment'] as Map) : null;
    final status = payment?['status'];
    if (status == 'verified' || order['paymentStatus'] == 'verified') return Bill(order, PayState.paid, payment);
    if (const ['draft', 'rejected', 'cancelled'].contains(order['status'])) return null;
    return Bill(order, status == 'pending' ? PayState.fresh : PayState.due, payment);
  }
}

/// The distributor's orders, shared by the Orders and Payments tabs.
class OrderStore extends ChangeNotifier with ProductList {
  OrderStore(this.api);

  @override
  final Api api;

  /// Set at sign-in: the server lets this login place and change orders.
  bool mayOrder = false;

  /// An older server's list has no payments and deliveries. They are read order by order then, for the newest ones only.
  static const billLimit = 40;

  /// The list says how each order was paid and where it is.
  bool _complete = false;

  List<Json> orders = [];
  bool loading = false;
  String? error;
  bool loaded = false;

  List<Bill> bills = [];
  bool billsLoading = false;
  bool billsLoaded = false;
  String? billsError;
  bool _billsWanted = false;

  /// Only the payments of the newest orders were read.
  bool billsPartial = false;

  /// From an older server: deliveries read from the full record of each order that may have been sent.
  /// Kept over a refresh, so a delivered order is read only once.
  final _shipments = <String, Json>{};
  bool deliveriesLoading = false;
  bool deliveriesLoaded = false;
  String? deliveriesError;

  /// There are more sent orders than are read at once.
  bool deliveriesPartial = false;

  /// Full records read since the last refresh, shared by payments and deliveries.
  final _records = <String, Future<Json>>{};
  int _generation = 0;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<void> load() async {
    final generation = ++_generation;
    loading = true;
    deliveriesLoading = false;
    error = null;
    notifyListeners();
    try {
      final all = <Json>[];
      for (var page = 1; page <= 5; page++) {
        final body = await api.get('/v1/purchase-requests', {'page': '$page', 'limit': '100'});
        final rows = listOf(body is Map ? body['data'] : null);
        all.addAll(rows);
        final total = body is Map && body['meta'] is Map ? (body['meta']['total'] as num?)?.toInt() ?? 0 : 0;
        if (rows.isEmpty || all.length >= total) break;
      }
      if (generation != _generation) return;
      _records.clear();
      _complete = all.every((o) => o.containsKey('payment') && o.containsKey('shipment'));
      orders = _complete ? all : [for (final o in all) _withShipment(o)];
      loaded = true;
    } on ApiException catch (e) {
      if (generation != _generation) return;
      error = e.message;
    }
    loading = false;
    notifyListeners();
    if (error == null) await Future.wait([loadDeliveries(), if (_billsWanted) loadBills()]);
  }

  Json _withShipment(Json order) => order['shipment'] == null && _shipments['${order['id']}'] != null ? {...order, 'shipment': _shipments['${order['id']}']} : order;

  Future<Json> order(String id) async {
    final record = dataOf(await api.get('/v1/purchase-requests/$id'));
    final shipment = record['shipment'];
    if (shipment is Map) {
      final before = _shipments[id]?['status'];
      _shipments[id] = Json.from(shipment);
      if (before != shipment['status']) {
        orders = [for (final o in orders) '${o['id']}' == id ? {...o, 'shipment': _shipments[id]} : o];
        notifyListeners();
      }
    }
    return record;
  }

  /// The address of the invoice page of an order. It works for a few minutes only.
  Future<Uri> invoice(String id) async => Uri.parse('${api.baseUrl}${dataOf(await api.get('/v1/purchase-requests/$id/invoice'))['path']}');

  Future<Json> _record(String id) => _records[id] ??= order(id);

  /// Finds out which of the approved and sent orders were delivered.
  Future<void> loadDeliveries() async {
    if (_complete) {
      deliveriesLoaded = true;
      deliveriesPartial = false;
      deliveriesError = null;
      return notifyListeners();
    }
    final generation = _generation;
    final open = [
      for (final o in orders)
        if (const ['approved', 'processed'].contains(orderStage(o))) '${o['id']}',
    ];
    deliveriesLoading = true;
    deliveriesError = null;
    deliveriesPartial = open.length > billLimit;
    notifyListeners();
    try {
      final ids = open.take(billLimit).toList();
      for (var i = 0; i < ids.length; i += 5) {
        await Future.wait(ids.skip(i).take(5).map(_record));
        if (generation != _generation) return;
      }
      deliveriesLoaded = true;
    } on ApiException catch (e) {
      if (generation != _generation) return;
      _records.clear();
      deliveriesError = e.message;
    }
    deliveriesLoading = false;
    notifyListeners();
  }

  Future<List<Json>> history(String id) async => listOf(dataOf(await api.get('/v1/purchase-requests/$id/history'))['statusLog']);

  Future<void> loadBills() async {
    _billsWanted = true;
    if (!loaded) return;
    if (_complete) {
      bills = [for (final o in orders) ?Bill.of(o)];
      billsLoading = false;
      billsLoaded = true;
      billsPartial = false;
      billsError = null;
      return notifyListeners();
    }
    final generation = _generation;
    billsLoading = true;
    billsPartial = orders.length > billLimit;
    billsError = null;
    notifyListeners();
    try {
      final ids = [for (final o in orders.take(billLimit)) '${o['id']}'];
      final found = <Bill>[];
      // A few at a time, to stay well inside the server's request limit.
      for (var i = 0; i < ids.length; i += 5) {
        final records = await Future.wait(ids.skip(i).take(5).map(_record));
        for (final record in records) {
          final bill = Bill.of(record);
          if (bill != null) found.add(bill);
        }
        if (generation != _generation) return;
      }
      bills = found;
      billsLoaded = true;
    } on ApiException catch (e) {
      if (generation != _generation) return;
      _records.clear();
      billsError = e.message;
    }
    billsLoading = false;
    notifyListeners();
  }
}

// ------------------------------------------------------------------ tracking

/// Where an order stands on its way to the distributor: payment verified,
/// approved by the company, then done (sent out or delivered).
class Track {
  const Track({required this.payment, required this.approved, required this.done, required this.closed});

  final bool payment;
  final bool approved;
  final bool done;

  /// Rejected or cancelled: the order will not move further.
  final bool closed;

  /// 0 to 3 steps finished.
  int get steps => (payment ? 1 : 0) + (approved ? 1 : 0) + (done ? 1 : 0);

  factory Track.of(Json order) {
    final status = orderStage(order);
    return Track(
      payment: order['paymentStatus'] == 'verified',
      approved: status == 'approved' || status == 'processed' || status == 'delivered',
      done: status == 'processed' || status == 'delivered',
      closed: status == 'rejected' || status == 'cancelled',
    );
  }
}

// ------------------------------------------------------------------ products

/// The company's active products, read-only for a distributor.
mixin ProductList on ChangeNotifier {
  Api get api;

  List<Json> products = [];
  bool productsLoading = false;
  bool productsLoaded = false;
  String? productsError;

  Future<void> loadProducts() async {
    productsLoading = true;
    productsError = null;
    notifyListeners();
    try {
      final all = <Json>[];
      for (var page = 1; page <= 5; page++) {
        final body = await api.get('/v1/products', {'page': '$page', 'limit': '100'});
        final rows = listOf(body is Map ? body['data'] : null);
        all.addAll(rows);
        final total = body is Map && body['meta'] is Map ? (body['meta']['total'] as num?)?.toInt() ?? 0 : 0;
        if (rows.isEmpty || all.length >= total) break;
      }
      products = all;
      productsLoaded = true;
    } on ApiException catch (e) {
      productsError = e.message;
    }
    productsLoading = false;
    notifyListeners();
  }
}
