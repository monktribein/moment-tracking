import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final String message;
  final int statusCode;

  ApiException(this.message, {this.statusCode = 0});

  @override
  String toString() => message;
}

class ApiClient {
  /// Another server: build with `--dart-define=API_URL=https://…/api`.
  static const String defaultBaseUrl = String.fromEnvironment('API_URL', defaultValue: 'https://moment-tracking.onrender.com/api');

  /// The server sleeps when idle and can take close to a minute to wake.
  static const Duration timeout = Duration(seconds: 60);

  final String baseUrl;
  String? token;

  /// Called when the server rejects the saved login (expired or revoked),
  /// so the app can sign the agent out instead of failing every request.
  void Function()? onUnauthorized;

  // ignore: prefer_initializing_formals
  ApiClient({this.baseUrl = defaultBaseUrl, this.token, http.Client? client}) : _client = client;

  /// Demo mode and tests pass their own client; otherwise the package's one-off calls are used.
  final http.Client? _client;

  _Calls get _h => _client == null ? const _Calls() : _Calls(_client);

  Map<String, String> _headers() {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null && token!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  /// [raw] keeps the whole response body: by default only its `data` is
  /// returned, which drops sibling fields such as a list's `unread` count.
  dynamic _handleResponse(http.Response res, {bool raw = false}) {
    dynamic body;
    try {
      body = jsonDecode(res.body);
    } catch (_) {
      body = res.body;
    }

    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (!raw && body is Map<String, dynamic> && body.containsKey('data')) {
        return body['data'];
      }
      return body;
    }

    // 401 with a saved login means it expired; a wrong password at sign-in
    // (no saved login yet) is reported normally below.
    if (res.statusCode == 401 && (token?.isNotEmpty ?? false)) {
      onUnauthorized?.call();
      throw ApiException(
        'Your session has expired. Please sign in again.',
        statusCode: 401,
      );
    }

    String message = 'Request failed (${res.statusCode})';
    if (body is Map<String, dynamic>) {
      message =
          body['message']?.toString() ?? body['error']?.toString() ?? message;
    } else if (body is String && body.isNotEmpty) {
      message = body;
    }

    throw ApiException(message, statusCode: res.statusCode);
  }

  /// Sends a request and turns network failures into readable messages.
  Future<dynamic> _send(
    Future<http.Response> Function() request, {
    bool raw = false,
  }) async {
    try {
      final res = await request().timeout(timeout);
      return _handleResponse(res, raw: raw);
    } on SocketException {
      throw ApiException(
        'Cannot reach server. Please check internet connection.',
      );
    } on TimeoutException {
      throw ApiException(
        'The server is taking too long to respond (it may be starting up). '
        'Please try again in a minute.',
      );
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException(e.toString());
    }
  }

  Uri _uri(String path, Map<String, dynamic>? query) {
    var uri = Uri.parse('$baseUrl$path');
    if (query != null && query.isNotEmpty) {
      final stringQuery = query.map((k, v) => MapEntry(k, v.toString()));
      uri = uri.replace(queryParameters: stringQuery);
    }
    return uri;
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    final uri = _uri(path, query);
    return _send(() => _h.get(uri, headers: _headers()));
  }

  /// Like [get], but returns the whole response body (not just its `data`).
  Future<dynamic> getEnvelope(String path, {Map<String, dynamic>? query}) {
    final uri = _uri(path, query);
    return _send(() => _h.get(uri, headers: _headers()), raw: true);
  }

  Future<dynamic> post(String path, {dynamic body}) {
    final uri = Uri.parse('$baseUrl$path');
    return _send(
      () => _h.post(
        uri,
        headers: _headers(),
        body: body != null ? jsonEncode(body) : null,
      ),
    );
  }

  /// Sends the file at [filePath] as the form field "file".
  Future<dynamic> upload(
    String path,
    String filePath, {
    Map<String, String> fields = const {},
  }) {
    final uri = Uri.parse('$baseUrl$path');
    return _send(() async {
      final request = http.MultipartRequest('POST', uri);
      // The multipart request sets its own Content-Type.
      request.headers.addAll(_headers()..remove('Content-Type'));
      request.fields.addAll(fields);
      request.files.add(await http.MultipartFile.fromPath('file', filePath));
      return http.Response.fromStream(await (_client?.send(request) ?? request.send()));
    });
  }

  Future<dynamic> put(String path, {dynamic body}) {
    final uri = Uri.parse('$baseUrl$path');
    return _send(
      () => _h.put(
        uri,
        headers: _headers(),
        body: body != null ? jsonEncode(body) : null,
      ),
    );
  }

  Future<dynamic> delete(String path, {dynamic body}) {
    final uri = Uri.parse('$baseUrl$path');
    return _send(
      () => _h.delete(
        uri,
        headers: _headers(),
        body: body != null ? jsonEncode(body) : null,
      ),
    );
  }
}

/// The four calls the client makes, through [client] when there is one.
class _Calls {
  const _Calls([this.client]);

  final http.Client? client;

  Future<http.Response> get(Uri uri, {Map<String, String>? headers}) => client == null ? http.get(uri, headers: headers) : client!.get(uri, headers: headers);
  Future<http.Response> post(Uri uri, {Map<String, String>? headers, Object? body}) => client == null ? http.post(uri, headers: headers, body: body) : client!.post(uri, headers: headers, body: body);
  Future<http.Response> put(Uri uri, {Map<String, String>? headers, Object? body}) => client == null ? http.put(uri, headers: headers, body: body) : client!.put(uri, headers: headers, body: body);
  Future<http.Response> delete(Uri uri, {Map<String, String>? headers, Object? body}) => client == null ? http.delete(uri, headers: headers, body: body) : client!.delete(uri, headers: headers, body: body);
}
