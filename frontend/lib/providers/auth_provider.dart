import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/errors/app_exception.dart';
import '../core/storage/session_store.dart';
import '../models/user_model.dart';
import '../repositories/auth_repository.dart';
import '../repositories/profile_repository.dart';
import '../services/api_service.dart';
import 'cache_provider.dart';
import 'connectivity_provider.dart';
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

/// The HTTP client used by the auth notifier. Overridable in tests.
final apiServiceProvider = Provider<ApiService>((ref) => ApiService());

/// Secure storage for the offline session snapshot.
final sessionStoreProvider =
    Provider<SessionStore>((ref) => SessionStore.shared);

@riverpod
class Auth extends _$Auth {
  late ApiService _api;
  late AuthRepository _authRepository;
  late ProfileRepository _profileRepository;
  late SessionStore _sessionStore;

  StreamSubscription<void>? _sessionSubscription;
  StreamSubscription<bool>? _connectivitySubscription;
  bool _isRestoring = false;

  @override
  Future<AuthState> build() async {
    _api = ref.read(apiServiceProvider);
    _sessionStore = ref.read(sessionStoreProvider);
    _authRepository = AuthRepository(_api);
    _profileRepository = ProfileRepository(
      _api,
      cache: ref.watch(cacheLookupProvider),
    );

    // A rejected refresh token clears the tokens and emits on this stream.
    _sessionSubscription?.cancel();
    _sessionSubscription = _api.sessionExpired.listen((_) {
      _handleSessionExpired();
    });

    // Re-validate the session (and refresh cached identity) as soon as the
    // device gets connectivity back after starting offline.
    _connectivitySubscription?.cancel();
    try {
      _connectivitySubscription =
          ref.read(connectivityServiceProvider).onConnectivityChanged.listen(
        (online) {
          if (online) {
            unawaited(refreshSessionOnResume());
          }
        },
        onError: (_) {},
      );
    } catch (_) {
      // Connectivity notifications unavailable; resume/sign-in still work.
    }

    ref.onDispose(() {
      _sessionSubscription?.cancel();
      _connectivitySubscription?.cancel();
    });

    final restored = await _restoreSession();
    _syncCacheUser(restored.isAuthenticated ? restored.user : null);

    return restored;
  }

  /// Opens (or closes) the encrypted offline cache for [user]. Failures are
  /// ignored here so a cache problem never blocks sign-in.
  void _syncCacheUser(UserModel? user) {
    if (!ref.mounted) {
      return;
    }
    unawaited(_setCacheUser(user?.id));
  }

  Future<void> _setCacheUser(String? userId) async {
    if (!ref.mounted) {
      return;
    }
    final service = ref.read(localCacheServiceProvider);

    try {
      if (userId == null) {
        await service.setActiveUser(null);
        return;
      }

      await service.setActiveUser(userId);
      if (!ref.mounted) {
        return;
      }

      // A different account signed in on this device: delete the previous
      // account's encrypted cache, keys and staged media.
      final purged = await service.purgeOtherUsers(userId);
      if (purged && ref.mounted) {
        await ref.read(outboxServiceProvider).cleanupOrphanedMedia();
      }
    } catch (_) {
      // Cache unavailable (for example missing secure storage or a corrupt
      // database that could not be reset); fall back to network-only reads.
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
    unawaited(_sessionStore.clear());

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

      if (token == null || token.isEmpty) {
        await _sessionStore.clear();

        return const AuthState(
          status: AuthStatus.unauthenticated,
        );
      }

      // Starting with no network interface at all: use the snapshot directly
      // instead of waiting for a request timeout.
      if (await _isDefinitelyOffline()) {
        final snapshot = await _sessionStore.read();

        if (snapshot != null) {
          return _stateFromSnapshot(snapshot);
        }
      }

      try {
        final userJson = await _authRepository.me();

        final user = UserModel.fromJson(userJson);

        final hasProfile = await _checkProfile(user.role);

        await _saveSessionSnapshot(user, hasProfile);

        return AuthState(
          status:
              hasProfile ? AuthStatus.authenticated : AuthStatus.needsProfile,
          user: user,
          hasOrganizationProfile: hasProfile,
        );
      } catch (error) {
        if (await _isDefinitiveAuthFailure(error)) {
          await _api.clearTokens();
          await _sessionStore.clear();

          return const AuthState(
            status: AuthStatus.unauthenticated,
          );
        }

        // Offline, timeout or transient server failure: keep the tokens and
        // rebuild the signed-in state from the last successful session.
        final snapshot = await _sessionStore.read();

        if (snapshot != null) {
          return _stateFromSnapshot(snapshot);
        }

        return const AuthState(
          status: AuthStatus.unauthenticated,
        );
      }
    } finally {
      _isRestoring = false;
    }
  }

  /// True only when the platform reports no usable network interface. Errors
  /// are treated as "maybe online" so the actual request decides.
  Future<bool> _isDefinitelyOffline() async {
    try {
      return !await ref.read(connectivityServiceProvider).hasConnection();
    } catch (_) {
      return false;
    }
  }

  AuthState _stateFromSnapshot(SessionSnapshot snapshot) {
    return AuthState(
      status: snapshot.hasOrganizationProfile
          ? AuthStatus.authenticated
          : AuthStatus.needsProfile,
      user: UserModel.fromJson(snapshot.user),
      hasOrganizationProfile: snapshot.hasOrganizationProfile,
    );
  }

  /// Re-validate the session when the app returns to the foreground or the
  /// connection comes back.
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

    // No network interface: keep the cached identity and try again when the
    // connection returns or the app resumes.
    if (await _isDefinitelyOffline()) {
      return;
    }

    try {
      final userJson = await _authRepository.me();
      final user = UserModel.fromJson(userJson);
      final hasProfile = await _checkProfile(user.role);

      // A transient profile lookup must not downgrade an existing profile.
      final effectiveHasProfile = hasProfile || current.hasOrganizationProfile;

      await _saveSessionSnapshot(user, effectiveHasProfile);

      _syncCacheUser(user);

      if (!ref.mounted) {
        return;
      }

      state = AsyncData(
        AuthState(
          status: effectiveHasProfile
              ? AuthStatus.authenticated
              : AuthStatus.needsProfile,
          user: user,
          hasOrganizationProfile: effectiveHasProfile,
        ),
      );
    } catch (error) {
      if (await _isDefinitiveAuthFailure(error)) {
        await _api.clearTokens();
        await _sessionStore.clear();
        _syncCacheUser(null);

        if (!ref.mounted) {
          return;
        }

        state = const AsyncData(
          AuthState(
            status: AuthStatus.unauthenticated,
          ),
        );
      }
      // Otherwise leave the session intact for the next resume/reconnect.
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

      await _saveSessionSnapshot(user, hasProfile);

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

      // An explicit logout discards this device's offline data: cached
      // personal data, queued writes, staged photos and the session snapshot.
      await _wipeLocalSessionData();

      // Local logout must always succeed, even if the repository throws,
      // so the router can send the user back to the login screen.
      if (ref.mounted) {
        state = const AsyncData(
          AuthState(
            status: AuthStatus.unauthenticated,
          ),
        );
      }
    }
  }

  Future<void> _wipeLocalSessionData() async {
    try {
      await ref.read(localCacheServiceProvider).wipeAllUsers();
    } catch (_) {
      // Cache cleanup is best effort; the files stay encrypted if it fails.
    }

    try {
      await ref.read(outboxServiceProvider).wipeStagedMedia();
    } catch (_) {
      // Staged media cleanup is best effort.
    }

    await _sessionStore.clear();
  }

  Future<void> _saveSessionSnapshot(
    UserModel user,
    bool hasOrganizationProfile,
  ) async {
    final id = user.id;

    if (id == null || id.isEmpty) {
      return;
    }

    await _sessionStore.save(
      user: user.toJson(),
      hasOrganizationProfile: hasOrganizationProfile,
    );
  }

  /// A failure is definitive only when the server rejected the credentials.
  ///
  /// A 401 with a refresh token still stored means the refresh request could
  /// not reach the server, so the session must survive for the next attempt.
  Future<bool> _isDefinitiveAuthFailure(Object error) async {
    if (error is! ApiException) {
      return false;
    }

    final code = error.statusCode;

    if (code == null || code == 408 || code == 429) {
      return false;
    }

    if (code < 400 || code >= 500) {
      return false;
    }

    if (code == 401) {
      final refreshToken = await _api.refreshToken;
      return refreshToken == null || refreshToken.isEmpty;
    }

    return true;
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
