import '../services/api_service.dart';

class AuthRepository {
  final ApiService _api;

  AuthRepository(this._api);

  Future<Map<String, dynamic>> register({
    required String fullName,
    required String email,
    required String password,
    required String role,
    String? phone,
  }) async {
    final response = await _api.post(
      '/auth/register',
      body: {
        'fullName': fullName,
        'email': email,
        'password': password,
        'role': role,
        if (phone != null &&
            phone.trim().isNotEmpty)
          'phone': phone.trim(),
      },
    );

    return _asMap(response);
  }

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final response = await _api.post(
      '/auth/login',
      body: {
        'email': email,
        'password': password,
      },
    );

    return _asMap(response);
  }

  /// Ask the backend to email a 6-digit reset code.
  ///
  /// The backend always answers 202 whether or not the address is registered,
  /// so a successful call does not prove the account exists.
  Future<void> requestPasswordReset(String email) async {
    await _api.post(
      '/auth/password-reset/request',
      body: {'email': email.trim()},
    );
  }

  /// Exchange a reset code for a new password.
  ///
  /// On success every existing session for the account is revoked server-side.
  Future<void> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    await _api.post(
      '/auth/password-reset/confirm',
      body: {
        'email': email.trim(),
        'code': code.trim(),
        'newPassword': newPassword,
      },
    );
  }

  Future<Map<String, dynamic>> me() async {
    final response = await _api.get('/auth/me');
    return _extractUser(response);
  }

  Future<void> logout() async {
    // Tokens are stateless JWTs and the backend has no revocation endpoint,
    // so logging out means discarding them on this device.
    await _api.clearTokens();
  }

  Map<String, dynamic> _asMap(dynamic response) {
    if (response is Map<String, dynamic>) {
      return response;
    }
    return {};
  }

  Map<String, dynamic> _extractUser(
    dynamic response,
  ) {
    final map = _asMap(response);
    final data = map['data'];

    if (data is Map<String, dynamic>) {
      final user =
          data['user'] ?? data['userDto'];

      if (user is Map<String, dynamic>) {
        return user;
      }

      return data;
    }

    return map;
  }
}
