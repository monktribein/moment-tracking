import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

typedef Json = Map<String, dynamic>;

class ApiException implements Exception {
  ApiException(this.message, {this.status = 0, this.code});

  final String message;
  final int status;
  final String? code;

  @override
  String toString() => message;
}

/// One page of any list endpoint, whatever shape the server wraps it in.
class Paged {
  Paged(this.items, this.total, [this.extra = const {}]);

  final List<Json> items;
  final int total;
  final Json extra;

  static List<Json> _rows(Object? v) => v is List
      ? [
          for (final e in v)
            if (e is Map) Json.from(e),
        ]
      : <Json>[];

  /// `/v1`: {data: [...], meta: {total}}; lead admin: {data: {items, total}};
  /// announcements: {data: [...], pagination: {total}}; plain: {data: [...]}.
  static Paged from(Object? body) {
    if (body is List) {
      final rows = _rows(body);
      return Paged(rows, rows.length);
    }
    if (body is! Map) return Paged(const [], 0);
    final map = Json.from(body);
    final data = map['data'];
    if (data is Map) {
      final rows = _rows(data['items'] ?? data['rows']);
      return Paged(rows, (data['total'] as num?)?.toInt() ?? rows.length, Json.from(data));
    }
    final rows = _rows(data);
    final meta = map['meta'] ?? map['pagination'];
    final total = meta is Map ? (meta['total'] as num?)?.toInt() : null;
    return Paged(rows, total ?? rows.length, map);
  }
}

class Api {
  Api({http.Client? client, this.baseUrl = defaultBaseUrl}) : _client = client ?? http.Client();

  static const defaultBaseUrl = String.fromEnvironment('API_URL', defaultValue: 'https://moment-tracking.onrender.com/api');

  /// The free server sleeps when idle and can take close to a minute to wake.
  static const timeout = Duration(seconds: 70);

  final String baseUrl;
  final http.Client _client;
  String? token;
  void Function(String reason)? onUnauthorized;

  Uri uri(String path, [Map<String, dynamic>? query]) {
    final u = Uri.parse('$baseUrl$path');
    final q = <String, String>{
      for (final e in (query ?? const <String, dynamic>{}).entries)
        if (e.value != null && '${e.value}'.isNotEmpty) e.key: '${e.value}',
    };
    return q.isEmpty ? u : u.replace(queryParameters: q);
  }

  Map<String, String> _headers([Map<String, String>? extra]) => {
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
        ...?extra,
      };

  Future<http.Response> _run(Future<http.Response> Function() send) async {
    try {
      return await send().timeout(timeout);
    } on TimeoutException {
      throw ApiException('The server is taking too long (it may be waking up). Try again in a minute.');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('Cannot reach the server. Check your internet connection.');
    }
  }

  Object? _decode(http.Response res) {
    Object? body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      body = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return body;
    var message = 'Request failed (${res.statusCode})';
    String? code;
    if (body is Map) {
      final m = body['message'];
      if (m is List) message = m.join('\n');
      if (m is String && m.isNotEmpty) message = m;
      code = body['code']?.toString();
    }
    if (res.statusCode == 401 && token != null) onUnauthorized?.call(message);
    throw ApiException(message, status: res.statusCode, code: code);
  }

  static Object? _data(Object? body) => body is Map && body.containsKey('data') ? body['data'] : body;

  Future<Object?> send(String method, String path, {Object? body, Map<String, dynamic>? query, Map<String, String>? headers}) async {
    final res = await _run(() async {
      final req = http.Request(method, uri(path, query));
      req.headers.addAll(_headers(headers));
      if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      return http.Response.fromStream(await _client.send(req));
    });
    return _data(_decode(res));
  }

  Future<Object?> get(String path, {Map<String, dynamic>? query}) => send('GET', path, query: query);
  Future<Json> getMap(String path, {Map<String, dynamic>? query}) async {
    final v = await get(path, query: query);
    return v is Map ? Json.from(v) : <String, dynamic>{};
  }

  Future<List<Json>> getList(String path, {Map<String, dynamic>? query}) async => (await list(path, query: query)).items;

  Future<Object?> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, String>? headers}) =>
      send('POST', path, body: body ?? <String, dynamic>{}, query: query, headers: headers);
  Future<Object?> put(String path, Object body) => send('PUT', path, body: body);
  Future<Object?> patch(String path, Object body) => send('PATCH', path, body: body);
  Future<Object?> delete(String path, {Map<String, dynamic>? query}) => send('DELETE', path, query: query);

  Future<Paged> list(String path, {Map<String, dynamic>? query}) async {
    final res = await _run(() => _client.get(uri(path, query), headers: _headers()));
    return Paged.from(_decode(res));
  }

  /// A raw text download (CSV reports).
  Future<String> text(String path, {Map<String, dynamic>? query}) async {
    final res = await _run(() => _client.get(uri(path, query), headers: _headers()));
    if (res.statusCode < 200 || res.statusCode >= 300) _decode(res);
    return utf8.decode(res.bodyBytes);
  }

  Future<Object?> upload(String path, {required List<int> bytes, required String filename, Map<String, String> fields = const {}, Map<String, dynamic>? query}) async {
    final ext = filename.split('.').last.toLowerCase();
    final type = switch (ext) {
      'png' => MediaType('image', 'png'),
      'jpg' || 'jpeg' => MediaType('image', 'jpeg'),
      'webp' => MediaType('image', 'webp'),
      'pdf' => MediaType('application', 'pdf'),
      'csv' => MediaType('text', 'csv'),
      _ => MediaType('application', 'octet-stream'),
    };
    final res = await _run(() async {
      final req = http.MultipartRequest('POST', uri(path, query))
        ..headers.addAll(_headers())
        ..fields.addAll(fields)
        ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename, contentType: type));
      return http.Response.fromStream(await _client.send(req));
    });
    return _data(_decode(res));
  }
}
