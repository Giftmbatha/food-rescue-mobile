import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/storage/token_storage.dart';
import '../models/user_model.dart';
import '../repositories/auth_repository.dart';
import '../repositories/profile_repository.dart';
import '../services/api_service.dart';
import 'cache_provider.dart';
import 'outbox_provider.dart';
import 'push_notification_provider.dart';

part 'auth_provider.g.dart';

enum AuthStatus {
  checking,
  unauthenticated,
  needsProfile,
  authenticated,
}

class AuthState {
  final AuthStatus status;
  final UserModel? user;
  final bool hasOrganizationProfile;
  final String? error;

  const AuthState({
    required this.status,
    this.user,
    this.hasOrganizationProfile = false,
    this.error,
  });

  bool get isAuthenticated =>
      status == AuthStatus.authenticated || status == AuthStatus.needsProfile;

  bool get needsOrganizationSetup => status == AuthStatus.needsProfile;

  AuthState copyWith({
    AuthStatus? status,
    UserModel? user,
    bool? hasOrganizationProfile,
    String? error,
  }) {
    return AuthState(
      status: status ?? this.status,
      user: user ?? this.user,
      hasOrganizationProfile:
          hasOrganizationProfile ?? this.hasOrganizationProfile,
      error: error,
    );
  }
}

@riverpod
class Auth extends _$Auth {
  late ApiService _api;
  late AuthRepository _authRepository;
  late ProfileRepository _profileRepository;

  StreamSubscription<void>? _sessionSubscription;
  bool _isRestoring = false;

  @override
  Future<AuthState> build() async {
    _api = ApiService();
    _authRepository = AuthRepository(_api);
    _profileRepository = ProfileRepository(_api);

    // A rejected refresh token clears the tokens and emits on this stream.
    _sessionSubscription?.cancel();
    _sessionSubscription = TokenStorage.shared.sessionExpired.listen((_) {
      _handleSessionExpired();
    });
    ref.onDispose(() {
      _sessionSubscription?.cancel();
    });

    final restored = await _restoreSession();
    _syncCacheUser(restored.isAuthenticated ? restored.user : null);

    return restored;
  }

  /// Opens (or closes) the encrypted offline cache for [user]. Failures are
  /// ignored here so a cache problem never blocks sign-in.
  void _syncCacheUser(UserModel? user) {
    unawaited(_setCacheUser(user?.id));
  }

  Future<void> _setCacheUser(String? userId) async {
    try {
      await ref.read(localCacheServiceProvider).setActiveUser(userId);
    } catch (_) {
      // Cache unavailable (for example missing secure storage); fall back to
      // network-only reads.
    }

    if (userId != null && ref.mounted) {
      // Sign-in/session restore opens this user's encrypted cache; drain any
      // writes that were queued offline for the same account.
      unawaited(ref.read(syncCoordinatorProvider).sync(force: true));
    }
  }

  void _handleSessionExpired() {
    // During startup restore the returned AuthState already reflects the
    // missing session, and setting state mid-build is unnecessary.
    if (_isRestoring || !ref.mounted) {
      return;
    }

    _syncCacheUser(null);

    state = const AsyncData(
      AuthState(
        status: AuthStatus.unauthenticated,
      ),
    );
  }

  Future<AuthState> _restoreSession() async {
    _isRestoring = true;

    try {
      final token = await _api.accessToken;

      if (token == null) {
        return const AuthState(
          status: AuthStatus.unauthenticated,
        );
      }

      try {
        final userJson = await _authRepository.me();

        final user = UserModel.fromJson(userJson);

        final hasProfile = await _checkProfile(user.role);

        return AuthState(
          status:
              hasProfile ? AuthStatus.authenticated : AuthStatus.needsProfile,
          user: user,
          hasOrganizationProfile: hasProfile,
        );
      } catch (_) {
        await _api.clearTokens();

        return const AuthState(
          status: AuthStatus.unauthenticated,
        );
      }
    } finally {
      _isRestoring = false;
    }
  }

  /// Re-validate the session when the app returns to the foreground.
  ///
  /// A request made after the access token expired refreshes transparently
  /// in [ApiService]; if the refresh token is rejected, the session-expired
  /// listener signs the user out. Network errors leave the session intact so
  /// the app keeps working until connectivity returns.
  Future<void> refreshSessionOnResume() async {
    final current = state.value;

    if (current == null || !current.isAuthenticated) {
      return;
    }

    try {
      final userJson = await _authRepository.me();
      final user = UserModel.fromJson(userJson);
      final hasProfile = await _checkProfile(user.role);

      _syncCacheUser(user);

      state = AsyncData(
        AuthState(
          status:
              hasProfile ? AuthStatus.authenticated : AuthStatus.needsProfile,
          user: user,
          hasOrganizationProfile: hasProfile,
        ),
      );
    } catch (_) {
      // Handled by the session-expired listener or left for the next resume.
    }
  }

  Future<bool> login(
    String email,
    String password,
  ) async {
    state = const AsyncLoading();

    try {
      final response = await _authRepository.login(
        email: email,
        password: password,
      );

      final data = _unwrap(response);

      final accessToken = _token(data, [
        'accessToken',
        'access_token',
        'token',
      ]);

      final refreshToken = _token(data, [
        'refreshToken',
        'refresh_token',
      ]);

      if (accessToken == null || refreshToken == null) {
        state = AsyncData(
          const AuthState(
            status: AuthStatus.unauthenticated,
            error: 'Login response did not contain authentication tokens.',
          ),
        );
        return false;
      }

      await _api.saveTokens(
        accessToken,
        refreshToken,
      );

      final userJson = await _authRepository.me();

      final user = UserModel.fromJson(userJson);

      final hasProfile = await _checkProfile(user.role);

      _syncCacheUser(user);

      state = AsyncData(
        AuthState(
          status:
              hasProfile ? AuthStatus.authenticated : AuthStatus.needsProfile,
          user: user,
          hasOrganizationProfile: hasProfile,
        ),
      );

      return true;
    } catch (e) {
      state = AsyncData(
        AuthState(
          status: AuthStatus.unauthenticated,
          error: e.toString(),
        ),
      );

      return false;
    }
  }

  Future<bool> register({
    required String fullName,
    required String email,
    required String password,
    required String role,
    String? phone,
  }) async {
    state = const AsyncLoading();

    try {
      await _authRepository.register(
        fullName: fullName,
        email: email,
        password: password,
        role: role,
        phone: phone,
      );

      // Registration endpoint creates the user.
      // Login is then used to obtain JWT tokens.
      return await login(
        email,
        password,
      );
    } catch (e) {
      state = AsyncData(
        AuthState(
          status: AuthStatus.unauthenticated,
          error: e.toString(),
        ),
      );

      return false;
    }
  }

  Future<bool> completeOrganizationProfile({
    required Map<String, dynamic> payload,
  }) async {
    final current = state.value;

    if (current == null || current.user == null) {
      return false;
    }

    try {
      if (current.user!.role == 'DONOR') {
        await _profileRepository.createDonorProfile(
          orgName: payload['orgName'].toString(),
          orgType: payload['orgType'].toString(),
          address: payload['address'].toString(),
          contactPerson: payload['contactPerson'].toString(),
          phone: payload['phone']?.toString(),
          latitude: payload['latitude'] as double?,
          longitude: payload['longitude'] as double?,
        );
      } else {
        await _profileRepository.createNgoProfile(
          orgName: payload['orgName'].toString(),
          registrationNumber: payload['registrationNumber'].toString(),
          address: payload['address'].toString(),
          contactPerson: payload['contactPerson'].toString(),
          serviceArea: payload['serviceArea'].toString(),
          latitude: payload['latitude'] as double?,
          longitude: payload['longitude'] as double?,
        );
      }

      final refreshed = await _restoreSession();

      _syncCacheUser(
        refreshed.isAuthenticated ? refreshed.user : null,
      );

      state = AsyncData(refreshed);

      return refreshed.hasOrganizationProfile;
    } catch (e) {
      state = AsyncData(
        current.copyWith(
          error: e.toString(),
        ),
      );

      return false;
    }
  }

  Future<void> logout() async {
    // Unregister this device BEFORE clearing the tokens so the request can
    // still authenticate. Best-effort: logout must succeed regardless.
    final push = ref.read(pushNotificationServiceProvider);
    try {
      await push.onSigningOut();
    } catch (_) {
      // Ignore push cleanup failures.
    }

    try {
      await _authRepository.logout();
    } finally {
      push.onSignedOut();
      _syncCacheUser(null);
      // Local logout must always succeed, even if the repository throws,
      // so the router can send the user back to the login screen.
      state = const AsyncData(
        AuthState(
          status: AuthStatus.unauthenticated,
        ),
      );
    }
  }

  Future<bool> _checkProfile(
    String? role,
  ) async {
    switch (role?.toUpperCase()) {
      case 'DONOR':
        return await _profileRepository.getMyDonorProfile() != null;

      case 'NGO':
        return await _profileRepository.getMyNgoProfile() != null;

      default:
        return false;
    }
  }

  Map<String, dynamic> _unwrap(
    Map<String, dynamic> response,
  ) {
    final data = response['data'];

    if (data is Map<String, dynamic>) {
      return data;
    }

    return response;
  }

  String? _token(
    Map<String, dynamic> data,
    List<String> keys,
  ) {
    for (final key in keys) {
      final value = data[key];

      if (value is String && value.isNotEmpty) {
        return value;
      }
    }

    return null;
  }
}

final isAuthenticatedProvider = Provider<bool>((ref) {
  final auth = ref.watch(authProvider);

  return auth.value?.isAuthenticated ?? false;
});

final hasOrganizationProfileProvider = Provider<bool>((ref) {
  final auth = ref.watch(authProvider);

  return auth.value?.hasOrganizationProfile ?? false;
});

final userRoleProvider = Provider<String?>((ref) {
  final auth = ref.watch(authProvider);

  return auth.value?.user?.role;
});
