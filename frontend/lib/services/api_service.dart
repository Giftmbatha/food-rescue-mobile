import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../core/config/app_config.dart';
import '../core/errors/app_exception.dart';
import '../core/storage/token_storage.dart';

/// Result of trying to exchange the stored refresh token for a new access
/// token.
enum RefreshOutcome {
  /// A new access token was stored; the caller may retry its request.
  success,

  /// The server rejected the refresh token. Tokens were cleared and
  /// [TokenStorage.sessionExpired] was emitted.
  invalidSession,

  /// Could not reach or understand the server. The session is kept so a later
  /// attempt can succeed.
  networkError,
}

class ApiService {
  ApiService({
    http.Client? client,
    TokenStorage? tokenStorage,
  })  : _client = client ?? http.Client(),
        _tokens = tokenStorage ?? TokenStorage.shared;

  final http.Client _client;
  final TokenStorage _tokens;

  /// The refresh currently running, shared by every [ApiService] instance so
  /// concurrent 401s trigger exactly one /auth/refresh request.
  static Future<RefreshOutcome>? _refreshInFlight;

  Future<String?> get accessToken => _tokens.accessToken;

  /// Whether a refresh token is still stored. A 401 with a stored refresh
  /// token means the refresh attempt failed transiently (for example offline),
  /// so the session should not be discarded.
  Future<String?> get refreshToken => _tokens.refreshToken;

  /// Emits when the server rejects the refresh token and the stored session
  /// has been discarded.
  Stream<void> get sessionExpired => _tokens.sessionExpired;

  /// Visible for testing: forget an in-flight refresh between tests.
  static void resetRefreshState() {
    _refreshInFlight = null;
  }

  Future<dynamic> get(
    String endpoint, {
    Map<String, String>? queryParameters,
  }) {
    return _request(
      'GET',
      endpoint,
      queryParameters: queryParameters,
    );
  }

  Future<dynamic> post(
    String endpoint, {
    Map<String, dynamic>? body,
    String? idempotencyKey,
  }) {
    return _request(
      'POST',
      endpoint,
      body: body,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<dynamic> put(
    String endpoint, {
    Map<String, dynamic>? body,
    String? idempotencyKey,
  }) {
    return _request(
      'PUT',
      endpoint,
      body: body,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<dynamic> delete(
    String endpoint, {
    Map<String, String>? queryParameters,
    String? idempotencyKey,
  }) {
    return _request(
      'DELETE',
      endpoint,
      queryParameters: queryParameters,
      idempotencyKey: idempotencyKey,
    );
  }

  Future<dynamic> uploadFile(
    String endpoint,
    String filePath, {
    String? mimeType,
    Map<String, String>? extraFields,
    String? idempotencyKey,
  }) async {
    final uri = Uri.parse(
      '${AppConfig.baseUrl}$endpoint',
    );

    final token = await _tokens.accessToken;

    var response = await _sendMultipart(
      uri,
      filePath,
      token: token,
      mimeType: mimeType,
      extraFields: extraFields,
      idempotencyKey: idempotencyKey,
    );

    if (response.statusCode == 401) {
      final recovered = await _recoverFromUnauthorized(
        tokenUsed: token,
      );

      if (recovered) {
        response = await _sendMultipart(
          uri,
          filePath,
          token: await _tokens.accessToken,
          mimeType: mimeType,
          extraFields: extraFields,
          idempotencyKey: idempotencyKey,
        );
      }
    }

    return _handleResponse(response);
  }

  Future<dynamic> _request(
    String method,
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? queryParameters,
    String? idempotencyKey,
    bool canRetry = true,
  }) async {
    final uri = Uri.parse(
      '${AppConfig.baseUrl}$endpoint',
    ).replace(
      queryParameters: queryParameters,
    );

    final token = await _tokens.accessToken;

    final response = await _send(
      method,
      uri,
      token: token,
      body: body,
      idempotencyKey: idempotencyKey,
    );

    if (response.statusCode == 401 &&
        canRetry &&
        !_isPublicAuthEndpoint(endpoint)) {
      final recovered = await _recoverFromUnauthorized(
        tokenUsed: token,
      );

      if (recovered) {
        // Retry at most once. A second 401 is surfaced to the caller.
        return _request(
          method,
          endpoint,
          body: body,
          queryParameters: queryParameters,
          idempotencyKey: idempotencyKey,
          canRetry: false,
        );
      }
    }

    return _handleResponse(response);
  }

  Future<http.Response> _send(
    String method,
    Uri uri, {
    String? token,
    Map<String, dynamic>? body,
    String? idempotencyKey,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };

    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
      headers['Idempotency-Key'] = idempotencyKey;
    }

    try {
      switch (method) {
        case 'GET':
          return await _client.get(uri, headers: headers).timeout(
                AppConfig.receiveTimeout,
              );

        case 'POST':
          return await _client
              .post(
                uri,
                headers: headers,
                body: body == null ? null : jsonEncode(body),
              )
              .timeout(
                AppConfig.receiveTimeout,
              );

        case 'PUT':
          return await _client
              .put(
                uri,
                headers: headers,
                body: body == null ? null : jsonEncode(body),
              )
              .timeout(
                AppConfig.receiveTimeout,
              );

        case 'DELETE':
          return await _client.delete(uri, headers: headers).timeout(
                AppConfig.receiveTimeout,
              );

        default:
          throw ApiException(
            'Unsupported HTTP method: $method',
          );
      }
    } on TimeoutException {
      throw const ApiException(
        'The server took too long to respond.',
      );
    } on SocketException {
      throw const ApiException(
        'Unable to connect to the server.',
      );
    }
  }

  Future<http.Response> _sendMultipart(
    Uri uri,
    String filePath, {
    String? token,
    String? mimeType,
    Map<String, String>? extraFields,
    String? idempotencyKey,
  }) async {
    final request = http.MultipartRequest('POST', uri);

    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }

    if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
      request.headers['Idempotency-Key'] = idempotencyKey;
    }

    final detectedMime = mimeType ?? _mimeTypeFromPath(filePath);

    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        filePath,
        contentType: MediaType.parse(detectedMime),
        filename: File(filePath).uri.pathSegments.last,
      ),
    );

    if (extraFields != null) {
      request.fields.addAll(extraFields);
    }

    try {
      final streamed =
          await _client.send(request).timeout(AppConfig.receiveTimeout);

      return await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw const ApiException(
        'The server took too long to respond.',
      );
    } on SocketException {
      throw const ApiException(
        'Unable to connect to the server.',
      );
    }
  }

  /// Decide what to do after a 401.
  ///
  /// Returns true when the request should be retried with a (possibly newly
  /// refreshed) access token.
  Future<bool> _recoverFromUnauthorized({
    String? tokenUsed,
  }) async {
    // Another request may already have refreshed while this one was in
    // flight. If the stored token changed, just retry with the new one.
    final current = await _tokens.accessToken;
    if (current != null && current.isNotEmpty && current != tokenUsed) {
      return true;
    }

    final outcome = await refreshAccessToken();
    return outcome == RefreshOutcome.success;
  }

  /// Exchange the stored refresh token for a new access token.
  ///
  /// Concurrent callers share one in-flight request (single-flight), so a
  /// burst of 401s produces exactly one /auth/refresh call.
  Future<RefreshOutcome> refreshAccessToken() {
    final inFlight = _refreshInFlight;
    if (inFlight != null) {
      return inFlight;
    }

    final future = _performRefresh().whenComplete(() {
      _refreshInFlight = null;
    });

    _refreshInFlight = future;
    return future;
  }

  Future<RefreshOutcome> _performRefresh() async {
    final refreshToken = await _tokens.refreshToken;

    if (refreshToken == null || refreshToken.isEmpty) {
      await _tokens.expireSession();
      return RefreshOutcome.invalidSession;
    }

    final uri = Uri.parse(
      '${AppConfig.baseUrl}/auth/refresh',
    );

    http.Response response;

    try {
      response = await _client
          .post(
            uri,
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'refreshToken': refreshToken,
            }),
          )
          .timeout(
            AppConfig.receiveTimeout,
          );
    } on TimeoutException {
      return RefreshOutcome.networkError;
    } on SocketException {
      return RefreshOutcome.networkError;
    } catch (_) {
      return RefreshOutcome.networkError;
    }

    if (response.statusCode == 400 ||
        response.statusCode == 401 ||
        response.statusCode == 403) {
      // The refresh token is invalid or expired: the session is over.
      await _tokens.expireSession();
      return RefreshOutcome.invalidSession;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Server-side or transient failure: keep the session for a later try.
      return RefreshOutcome.networkError;
    }

    try {
      final decoded = jsonDecode(response.body);
      final data = _unwrapData(decoded);

      final newAccessToken = data?['accessToken'];
      final rotatedRefreshToken = data?['refreshToken'];

      if (newAccessToken is! String || newAccessToken.isEmpty) {
        return RefreshOutcome.networkError;
      }

      await _tokens.saveTokens(
        accessToken: newAccessToken,
        refreshToken:
            rotatedRefreshToken is String && rotatedRefreshToken.isNotEmpty
                ? rotatedRefreshToken
                : refreshToken,
      );

      return RefreshOutcome.success;
    } catch (_) {
      return RefreshOutcome.networkError;
    }
  }

  Map<String, dynamic>? _unwrapData(
    dynamic decoded,
  ) {
    if (decoded is! Map<String, dynamic>) {
      return null;
    }

    final data = decoded['data'];

    if (data is Map<String, dynamic>) {
      return data;
    }

    return decoded;
  }

  /// Endpoints that must never trigger a token refresh: they either have no
  /// session yet or are the refresh call itself (avoiding retry loops).
  bool _isPublicAuthEndpoint(String endpoint) {
    return endpoint == '/auth/login' ||
        endpoint == '/auth/register' ||
        endpoint == '/auth/refresh' ||
        endpoint == '/auth/password-reset/request' ||
        endpoint == '/auth/password-reset/confirm';
  }

  dynamic _handleResponse(
    http.Response response,
  ) {
    dynamic decoded;

    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(response.body);
      } catch (_) {
        decoded = response.body;
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }

    final message = _extractErrorMessage(decoded);

    throw ApiException(
      message,
      statusCode: response.statusCode,
      details: decoded,
    );
  }

  String _extractErrorMessage(dynamic data) {
    if (data is Map<String, dynamic>) {
      final candidates = [
        data['message'],
        data['error'],
        data['detail'],
      ];

      for (final value in candidates) {
        if (value != null && value.toString().trim().isNotEmpty) {
          return value.toString();
        }

        final nested = data['data'];

        if (nested is Map<String, dynamic>) {
          final nestedMessage = nested['message'] ?? nested['error'];

          if (nestedMessage != null) {
            return nestedMessage.toString();
          }
        }
      }
    }

    return 'Request failed.';
  }

  String _mimeTypeFromPath(String path) {
    switch (path.split('.').last.toLowerCase()) {
      case 'png':
        return 'image/png';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      case 'bmp':
        return 'image/bmp';
      default:
        return 'image/jpeg';
    }
  }

  Future<void> saveTokens(
    String accessToken,
    String refreshToken,
  ) {
    return _tokens.saveTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
  }

  Future<void> clearTokens() {
    return _tokens.clear();
  }

  Future<void> dispose() async {
    _client.close();
  }
}
