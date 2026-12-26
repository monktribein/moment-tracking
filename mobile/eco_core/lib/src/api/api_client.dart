import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_kit/app_kit.dart';
import 'package:dio/dio.dart';
import 'package:http_parser/http_parser.dart';

import '../config.dart';
import 'token_store.dart';

/// An error from the API or the network, with a message fit to show the user.
class ApiException implements Exception {
  ApiException(this.message, {this.status, this.code, this.offline = false});

  final String message;
  final int? status;

  /// The API's error code, if it sent one (e.g. 'MODULE_DISABLED').
  final String? code;

  /// True when no answer came (no internet, timeout). What was sent may still have reached the server.
  final bool offline;

  /// There is a connection, but the server did not answer in time.
  bool get timedOut => code == _timedOut;
  static const _timedOut = 'TIMEOUT';

  /// The platform owner switched this module off for the company (HR, Sales, ...).
  bool get moduleDisabled => status == 403 && code == 'MODULE_DISABLED';

  @override
  String toString() => message;
}

/// One page of a list: the rows and the total count.
class Paged {
  Paged({required this.items, required this.page, required this.limit, required this.total, this.extra = const {}});

  final List<Map<String, dynamic>> items;
  final int page;
  final int limit;
  final int total;

  /// Other top-level fields of the response (e.g. `unread` on notifications).
  final Map<String, dynamic> extra;

  bool get hasMore => page * limit < total;

  /// The same list with other rows.
  Paged withItems(List<Map<String, dynamic>> items, {Map<String, dynamic>? extra}) => Paged(items: items, page: page, limit: limit, total: total, extra: extra ?? this.extra);
}

/// The single HTTP client of an app. Adds the token, unwraps `{ success, data }`, turns
/// failures into [ApiException], and reports a rejected token through [onUnauthorized].
/// Reads are tried a second time after a weak moment; saves are done once however often they are sent.
class ApiClient {
  ApiClient(this._store, {HttpClientAdapter? adapter}) {
    _dio = Dio(BaseOptions(
      baseUrl: EcoConfig.apiUrl,
      connectTimeout: const Duration(seconds: 15),
      // The free server sleeps when idle and may need most of a minute to wake.
      receiveTimeout: const Duration(seconds: 70),
      sendTimeout: const Duration(seconds: 60),
      headers: {'Accept': 'application/json'},
    ));
    if (adapter != null) _dio.httpClientAdapter = adapter;
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await _store.read();
        if (token != null && options.extra['auth'] != false) options.headers['Authorization'] = 'Bearer $token';
        handler.next(options);
      },
      onError: (error, handler) async {
        final sentToken = error.requestOptions.headers['Authorization'] != null;
        if (error.response?.statusCode == 401 && sentToken) {
          await _store.clear();
          onUnauthorized?.call();
        }
        handler.next(error);
      },
    ));
  }

  final TokenStore _store;
  late final Dio _dio;
  final _saves = SaveOnce();

  /// Called when the server rejects the stored token (expired, logged out, deactivated).
  void Function()? onUnauthorized;

  TokenStore get tokens => _store;

  static String _messageOf(dynamic data, int? status) {
    if (data is Map && data['message'] != null) {
      final m = data['message'];
      return m is List ? m.join('. ') : m.toString();
    }
    if (status == 401) return 'Your session has ended. Please sign in again.';
    if (status == 413) return 'The file is too large.';
    return 'Something went wrong (${status ?? 'no response'}). Please try again.';
  }

  static String? _codeOf(dynamic data) => data is Map && data['code'] is String ? data['code'] as String : null;

  ApiException _wrap(Object e) {
    if (e is ApiException) return e;
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionError:
        case DioExceptionType.connectionTimeout:
          return ApiException('No internet connection, or the server is not reachable. Check your network and try again.', offline: true);
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return ApiException('The server is taking too long. It may be waking up: try again in a minute.', offline: true, code: ApiException._timedOut);
        default:
          if (e.response == null && e.error is IOException) return ApiException('The connection broke off. Check your network and try again.', offline: true);
          return ApiException(_messageOf(e.response?.data, e.response?.statusCode), status: e.response?.statusCode, code: _codeOf(e.response?.data));
      }
    }
    return ApiException(e.toString());
  }

  Future<Response<dynamic>> _send(Future<Response<dynamic>> Function() call) async {
    try {
      final res = await call();
      final body = res.data;
      if (body is Map && body['success'] == false) throw ApiException(_messageOf(body, res.statusCode), status: res.statusCode, code: _codeOf(body));
      return res;
    } catch (e) {
      throw _wrap(e);
    }
  }

  dynamic _data(Response<dynamic> res) => res.data is Map ? (res.data as Map)['data'] : res.data;

  /// The connection broke off, or the server was just restarting: the same read usually works a moment later.
  static bool _passing(Object e) => e is DioException && (e.type == DioExceptionType.connectionError || (e.response == null && e.error is IOException) || e.response?.statusCode == 502 || e.response?.statusCode == 503);

  /// No answer, or the server broke off: the save may have been done or not.
  static bool _unsure(Object e) => e is ApiException && (e.offline || e.status == null || e.status! >= 500 || e.code == 'SAVE_IN_PROGRESS');

  Future<Response<dynamic>> _read(String path, Map<String, dynamic>? query, [Options? options]) =>
      _send(() => readTwice(() => _dio.get(path, queryParameters: _clean(query), options: options), dropped: _passing));

  /// A save of the signed-in person: done once, even when it is tapped twice or sent again after its answer was
  /// lost. [what] is its content as text. A caller that has its own key in [headers] keeps it.
  Future<dynamic> _save(String what, Future<Response<dynamic>> Function(Options options) send, {Map<String, String>? headers, bool auth = true}) async {
    Future<dynamic> once([String? key]) async =>
        _data(await _send(() => send(Options(headers: {...?headers, if (key != null) 'Idempotency-Key': key}, extra: {'auth': auth}))));
    // Route points come every few seconds, and the server ignores those it has: they need no key.
    final repeatable = what.startsWith('POST /v1/attendance/tracking/fixes ');
    final token = !auth || repeatable || headers?['Idempotency-Key'] != null ? null : await _store.read();
    return token == null ? once() : _saves.run<dynamic>('$token $what', once, unsure: _unsure);
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => _data(await _read(path, query));

  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query, Map<String, String>? headers, bool auth = true}) => _save(
        'POST $path ${_clean(query)} ${jsonEncode(body)}',
        (options) => _dio.post(path, data: body ?? <String, dynamic>{}, queryParameters: _clean(query), options: options),
        headers: headers,
        auth: auth,
      );

  Future<dynamic> patch(String path, {Object? body}) => _save('PATCH $path ${jsonEncode(body)}', (options) => _dio.patch(path, data: body, options: options));

  Future<dynamic> put(String path, {Object? body}) => _save('PUT $path ${jsonEncode(body)}', (options) => _dio.put(path, data: body ?? <String, dynamic>{}, options: options));

  Future<dynamic> delete(String path) => _save('DELETE $path', (options) => _dio.delete(path, options: options));

  /// A text answer such as a CSV report.
  Future<String> text(String path, {Map<String, dynamic>? query}) async => '${(await _read(path, query, Options(responseType: ResponseType.plain))).data ?? ''}';

  /// A paged list (`{ data: [...], meta: { page, limit, total } }`).
  Future<Paged> page(String path, {Map<String, dynamic>? query}) async {
    final res = await _read(path, query);
    final body = (res.data as Map).cast<String, dynamic>();
    final meta = (body['meta'] as Map?)?.cast<String, dynamic>() ?? {};
    final items = ((body['data'] as List?) ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();
    return Paged(
      items: items,
      page: (meta['page'] as num?)?.toInt() ?? 1,
      limit: (meta['limit'] as num?)?.toInt() ?? items.length,
      total: (meta['total'] as num?)?.toInt() ?? items.length,
      extra: Map.of(body)..removeWhere((k, _) => k == 'data' || k == 'meta' || k == 'success'),
    );
  }

  /// multipart/form-data with one JPG/PNG file in field `file`.
  Future<dynamic> upload(String path, File file, {Map<String, String> fields = const {}, Map<String, String>? headers}) async {
    final name = file.path.split(Platform.pathSeparator).last;
    final type = MediaType('image', name.toLowerCase().endsWith('.png') ? 'png' : 'jpeg');
    final bytes = await file.readAsBytes();
    return _save(
      'POST $path $fields ${Object.hashAll(bytes)}',
      // A form can be sent only once, so every try gets its own.
      (options) => _dio.post(path, data: FormData.fromMap({...fields, 'file': MultipartFile.fromBytes(bytes, filename: name, contentType: type)}), options: options),
      headers: headers,
    );
  }

  /// Uploads a private image (`scope`: photo, receipt, warranty, proof) and returns its storage key.
  Future<String> uploadPrivate(File file, String scope) async {
    final r = await upload('/v1/uploads', file, fields: {'scope': scope});
    return (r as Map)['key'] as String;
  }

  static Map<String, dynamic>? _clean(Map<String, dynamic>? q) {
    if (q == null) return null;
    return Map.of(q)..removeWhere((_, v) => v == null || (v is String && v.isEmpty));
  }
}
