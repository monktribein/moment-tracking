import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_kit/app_kit.dart';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final String message;

  /// 0 when no answer came.
  final int statusCode;

  /// The server's own name for the error, if it sent one (e.g. 'SAVE_IN_PROGRESS').
  final String? code;

  ApiException(this.message, {this.statusCode = 0, this.code});

  @override
  String toString() => message;
}

/// The connection broke off or was never there.
class _Unreachable extends ApiException {
  _Unreachable(super.message);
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

  final _saves = SaveOnce();

  /// No answer, or the server broke off: the save may have been done or not.
  static bool _unsure(Object e) => e is ApiException && (e.statusCode == 0 || e.statusCode >= 500 || e.code == 'SAVE_IN_PROGRESS');

  /// A weak moment of the connection, or the server was just restarting: worth a second try.
  static bool _passing(Object e) => e is _Unreachable || (e is ApiException && (e.statusCode == 502 || e.statusCode == 503));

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
    String? code;
    if (body is Map<String, dynamic>) {
      code = body['code']?.toString();
      message =
          body['message']?.toString() ?? body['error']?.toString() ?? message;
    } else if (body is String && body.isNotEmpty) {
      message = body;
    }

    throw ApiException(message, statusCode: res.statusCode, code: code);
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
      throw _Unreachable(
        'Cannot reach server. Please check internet connection.',
      );
    } on http.ClientException {
      throw _Unreachable(
        'The connection to the server broke off. Please try again.',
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
    return readTwice(() => _send(() => _h.get(uri, headers: _headers())), dropped: _passing);
  }

  /// Like [get], but returns the whole response body (not just its `data`).
  Future<dynamic> getEnvelope(String path, {Map<String, dynamic>? query}) {
    final uri = _uri(path, query);
    return readTwice(() => _send(() => _h.get(uri, headers: _headers()), raw: true), dropped: _passing);
  }

  /// A save of the signed-in person: done once, even when it is tapped twice or sent again after its answer
  /// was lost. [what] is its content as text.
  Future<dynamic> _save(String what, Future<http.Response> Function(Map<String, String> headers) request) {
    if (token?.isNotEmpty != true) return _send(() => request(_headers()));
    return _saves.run('$token $what', (key) => _send(() => request({..._headers(), 'Idempotency-Key': key})), unsure: _unsure);
  }

  /// [repeatable] is for calls the server takes any number of times without harm; they need no key.
  Future<dynamic> post(String path, {dynamic body, bool repeatable = false}) {
    final uri = Uri.parse('$baseUrl$path');
    final text = body != null ? jsonEncode(body) : null;
    if (repeatable) return _send(() => _h.post(uri, headers: _headers(), body: text));
    return _save('POST $path $text', (headers) => _h.post(uri, headers: headers, body: text));
  }

  /// Sends the file at [filePath] as the form field "file".
  Future<dynamic> upload(
    String path,
    String filePath, {
    Map<String, String> fields = const {},
  }) {
    final uri = Uri.parse('$baseUrl$path');
    return _save('POST $path $filePath $fields', (headers) async {
      final request = http.MultipartRequest('POST', uri);
      // The multipart request sets its own Content-Type.
      request.headers.addAll(headers..remove('Content-Type'));
      request.fields.addAll(fields);
      request.files.add(await http.MultipartFile.fromPath('file', filePath));
      return http.Response.fromStream(await (_client?.send(request) ?? request.send()));
    });
  }

  Future<dynamic> put(String path, {dynamic body}) {
    final uri = Uri.parse('$baseUrl$path');
    final text = body != null ? jsonEncode(body) : null;
    return _save('PUT $path $text', (headers) => _h.put(uri, headers: headers, body: text));
  }

  Future<dynamic> delete(String path, {dynamic body}) {
    final uri = Uri.parse('$baseUrl$path');
    final text = body != null ? jsonEncode(body) : null;
    return _save('DELETE $path $text', (headers) => _h.delete(uri, headers: headers, body: text));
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
