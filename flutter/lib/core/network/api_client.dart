import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/env.dart';
import '../storage/token_store.dart';

/// Bumps every time a stored sign-in token is rejected by the server (401) and
/// dropped — e.g. after the account was removed, or the app was pointed at a
/// different server. Listeners switch the UI to the guest state.
final sessionExpired = ValueNotifier<int>(0);

/// The single HTTP client (ARCHITECTURE.md §7).
///
/// Every API error carries a stable `error_code`; the app switches on that,
/// never on `message`, which is localized server-side.
class ApiClient {
  ApiClient(this._tokens, {Dio? dio})
      : _dio = dio ?? Dio(BaseOptions(baseUrl: Env.apiBase)) {
    _dio.options
      ..connectTimeout = const Duration(seconds: 15)
      ..receiveTimeout = const Duration(seconds: 20)
      ..headers['Accept'] = 'application/json';

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          // A runtime server override (developer setting) wins per request.
          options.baseUrl = Env.current;
          final token = await _tokens.read();
          if (token != null) options.headers['Authorization'] = 'Bearer $token';
          options.headers['Accept-Language'] = await _tokens.locale();
          handler.next(options);
        },
        onError: (error, handler) async {
          // An expired token should drop the session rather than leave the app
          // in a half-authenticated state. The app is told (see main.dart) so
          // every signed-in cache flips to the guest state at once.
          if (error.response?.statusCode == 401 && await _tokens.hasToken()) {
            await _tokens.clear();
            sessionExpired.value++;
          }
          // Server unreachable (no response, or the tunnel's own 5xx page):
          // test builds look up the live address and replay a GET once. Only
          // GETs — a POST whose result is unknown must not be sent twice.
          if (_unreachable(error) && error.requestOptions.extra['discoveryRetried'] != true) {
            final moved = await Env.discover(force: true);
            if (moved && error.requestOptions.method == 'GET') {
              try {
                final opts = error.requestOptions
                  ..baseUrl = Env.current
                  ..extra['discoveryRetried'] = true;
                return handler.resolve(await _dio.fetch(opts));
              } on DioException catch (e) {
                return handler.next(e);
              }
            }
          }
          handler.next(error);
        },
      ),
    );
  }

  final Dio _dio;
  final TokenStore _tokens;

  Dio get dio => _dio;

  /// The API itself never answered: a transport failure, or a gateway error
  /// page (502/503/530 — what a dead tunnel edge returns).
  static bool _unreachable(DioException e) {
    final status = e.response?.statusCode;
    if (status != null) return const {502, 503, 530}.contains(status);
    return const {
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.connectionError,
      DioExceptionType.badCertificate,
    }.contains(e.type);
  }

  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) async {
    final response = await _dio.get<Map<String, dynamic>>(path, queryParameters: query);
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> post(String path, {Object? body}) async {
    final response = await _dio.post<Map<String, dynamic>>(path, data: body);
    return response.data ?? const {};
  }

  Future<Map<String, dynamic>> delete(String path) async {
    final response = await _dio.delete<Map<String, dynamic>>(path);
    return response.data ?? const {};
  }
}

/// A failure the UI can act on.
class ApiFailure implements Exception {
  const ApiFailure(this.code, this.message, {this.fromServer = false, this.isConnectionIssue = false});

  final String? code;

  /// NOT automatically safe to show. Only when [fromServer] is true has this
  /// been through the API's own localization; otherwise it is transport or
  /// exception text — "Instance of 'TypeError'", or a Dio timeout string in
  /// English inside an Arabic screen.
  final String message;

  /// Did the message come from the API's localized response body?
  ///
  /// The UI needs this to decide between showing [message] and showing its own
  /// localized fallback. Without it every caller had to choose between leaking
  /// exception text and discarding good server messages.
  final bool fromServer;

  /// The request never received an HTTP response because the connection dropped
  /// mid-flight (send/receive timeout, connection reset). For a POST this means
  /// the result is UNKNOWN — the server may or may not have acted — so a naive
  /// retry risks a duplicate. A connection that never opened, or any response
  /// (even a 5xx), is NOT this: the outcome there is known.
  final bool isConnectionIssue;

  static ApiFailure from(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      // No response body at all AND a mid-flight transport failure = the send
      // may have reached the server. connectionTimeout is excluded: it never
      // opened a connection, so nothing was created.
      final unknownResult = error.response == null &&
          const {
            DioExceptionType.sendTimeout,
            DioExceptionType.receiveTimeout,
            DioExceptionType.connectionError,
          }.contains(error.type);

      if (data is Map<String, dynamic>) {
        final code = data['error_code'] as String?;
        final message = data['message'] as String?;

        // Keep the code either way — SLOT_TAKEN still needs to be recognised
        // when the body carries no message.
        if (message != null && message.trim().isNotEmpty) {
          return ApiFailure(code, message, fromServer: true);
        }

        return ApiFailure(code, 'Request failed');
      }

      return ApiFailure(null, error.message ?? 'Network error', isConnectionIssue: unknownResult);
    }

    return ApiFailure(null, error.toString());
  }

  /// Lost the race for a slot (§6.3) — the app should refresh availability.
  bool get isSlotTaken => code == 'SLOT_TAKEN';

  bool get isStoreNotFound => code == 'STORE_NOT_FOUND';

  @override
  String toString() => 'ApiFailure($code): $message';
}

final tokenStoreProvider = Provider<TokenStore>((ref) => TokenStore());

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(ref.watch(tokenStoreProvider)),
);
