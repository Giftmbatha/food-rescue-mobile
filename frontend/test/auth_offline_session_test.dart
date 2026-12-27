import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:food_rescue_mobile/core/storage/cache_key_storage.dart';
import 'package:food_rescue_mobile/core/storage/session_store.dart';
import 'package:food_rescue_mobile/core/storage/token_storage.dart';
import 'package:food_rescue_mobile/providers/auth_provider.dart';
import 'package:food_rescue_mobile/providers/cache_provider.dart';
import 'package:food_rescue_mobile/providers/connectivity_provider.dart';
import 'package:food_rescue_mobile/providers/outbox_provider.dart';
import 'package:food_rescue_mobile/services/api_service.dart';
import 'package:food_rescue_mobile/services/local_cache_service.dart';
import 'package:food_rescue_mobile/services/outbox_service.dart';
import 'package:food_rescue_mobile/services/sync_coordinator.dart';

import 'support/cache_test_data.dart';
import 'support/outbox_test_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late FakeConnectivityService connectivity;
  late LocalCacheService cacheService;
  late SessionStore sessionStore;

  setUp(() async {
    ApiService.resetRefreshState();
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'stored-access',
      'refresh_token': 'stored-refresh',
    });

    tempDir = await Directory.systemTemp.createTemp('food_rescue_auth');
    connectivity = FakeConnectivityService(online: false);
    sessionStore = SessionStore();
    cacheService = LocalCacheService(
      keyStorage: CacheKeyStorage(),
      supportDirectory: () async => tempDir,
    );
  });

  tearDown(() async {
    await connectivity.dispose();
    await cacheService.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  ProviderContainer createContainer({
    required MockClient client,
    OutboxService? outbox,
  }) {
    final api = ApiService(
      client: client,
      tokenStorage: TokenStorage(),
    );

    final coordinator = SyncCoordinator(
      api: api,
      cacheLookup: () async => null,
      outbox: outbox ??
          OutboxService(
            cache: () async => null,
            connectivity: connectivity,
            outboxDirectory: () async => tempDir,
          ),
      connectivity: connectivity,
    );
    addTearDown(coordinator.dispose);

    final container = ProviderContainer(
      overrides: [
        apiServiceProvider.overrideWithValue(api),
        sessionStoreProvider.overrideWithValue(sessionStore),
        localCacheServiceProvider.overrideWithValue(cacheService),
        connectivityServiceProvider.overrideWithValue(connectivity),
        syncCoordinatorProvider.overrideWithValue(coordinator),
        if (outbox != null) outboxServiceProvider.overrideWithValue(outbox),
      ],
    );

    // Keep the auto-dispose auth provider alive for the duration of the test,
    // mirroring the app's router listener.
    final subscription = container.listen<AsyncValue<AuthState>>(
      authProvider,
      (_, __) {},
    );

    addTearDown(() {
      subscription.close();
      container.dispose();
    });
    return container;
  }

  Future<void> waitFor(bool Function() predicate) async {
    // Allow up to ~10 seconds: cache initialisation can be slow on loaded CI
    // runners and a tight timeout causes intermittent failures.
    for (var i = 0; i < 2000; i++) {
      if (predicate()) return;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('Condition was not met in time.');
  }

  Future<String?> serviceRefreshToken(ProviderContainer container) {
    return container.read(apiServiceProvider).refreshToken;
  }

  test('restores a signed-in session from the snapshot while offline',
      () async {
    await sessionStore.save(
      user: userJson(),
      hasOrganizationProfile: true,
    );

    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response('{}', 503);
    });

    final container = createContainer(client: client);

    final state = await container.read(authProvider.future);

    expect(state.status, AuthStatus.authenticated);
    expect(state.user?.id, 'user-1');
    expect(state.user?.fullName, 'Thandi Mokoena');
    expect(state.hasOrganizationProfile, isTrue);

    // No network interface: use the snapshot straight away instead of
    // waiting for a request timeout.
    expect(requests, 0);

    // Offline is not an authentication failure: the tokens must survive.
    expect(
        await container.read(apiServiceProvider).accessToken, 'stored-access');
    expect(await sessionStore.read(), isNotNull);
  });

  test('keeps the session when /auth/me fails with a network error', () async {
    await sessionStore.save(
      user: userJson(),
      hasOrganizationProfile: true,
    );
    connectivity.setOnline(true);

    final client = MockClient((request) async {
      if (routeOf(request) == '/auth/me') {
        throw const SocketException('network unreachable');
      }
      return http.Response('{}', 503);
    });

    final container = createContainer(client: client);

    final state = await container.read(authProvider.future);

    expect(state.status, AuthStatus.authenticated);
    expect(state.user?.id, 'user-1');
    expect(state.hasOrganizationProfile, isTrue);
    expect(
        await container.read(apiServiceProvider).accessToken, 'stored-access');
    expect(await serviceRefreshToken(container), 'stored-refresh');
    expect(await sessionStore.read(), isNotNull);
  });

  test('keeps the session when the server is transiently unavailable',
      () async {
    await sessionStore.save(
      user: userJson(),
      hasOrganizationProfile: true,
    );
    connectivity.setOnline(true);

    final client = MockClient((request) async {
      return http.Response('{}', 503);
    });

    final container = createContainer(client: client);

    final state = await container.read(authProvider.future);

    expect(state.status, AuthStatus.authenticated);
    expect(state.user?.id, 'user-1');
    expect(
        await container.read(apiServiceProvider).accessToken, 'stored-access');
    expect(await sessionStore.read(), isNotNull);
  });

  test('clears tokens and the snapshot when the server rejects the session',
      () async {
    connectivity.setOnline(true);
    await sessionStore.save(
      user: userJson(),
      hasOrganizationProfile: true,
    );

    final client = MockClient((request) async {
      final route = routeOf(request);

      if (route == '/auth/me') {
        return jsonResponse({'message': 'Unauthorized'}, status: 401);
      }
      if (route == '/auth/refresh') {
        return jsonResponse({'message': 'Invalid refresh token'}, status: 401);
      }

      return http.Response('{}', 404);
    });

    final container = createContainer(client: client);

    final state = await container.read(authProvider.future);

    expect(state.status, AuthStatus.unauthenticated);
    expect(await container.read(apiServiceProvider).accessToken, isNull);
    expect(await container.read(apiServiceProvider).refreshToken, isNull);
    expect(await sessionStore.read(), isNull);
  });

  test('saves the snapshot after a successful online restore', () async {
    connectivity.setOnline(true);

    final client = MockClient((request) async {
      final route = routeOf(request);

      if (route == '/auth/me') {
        return jsonResponse({'data': userJson()});
      }
      if (route == '/donors/me') {
        return jsonResponse({'data': donorProfileJson()});
      }

      return http.Response('{}', 404);
    });

    final container = createContainer(client: client);

    final state = await container.read(authProvider.future);

    expect(state.status, AuthStatus.authenticated);
    expect(state.hasOrganizationProfile, isTrue);

    final snapshot = await sessionStore.read();
    expect(snapshot, isNotNull);
    expect(snapshot!.user['id'], 'user-1');
    expect(snapshot.hasOrganizationProfile, isTrue);
  });

  test('refreshes the session when connectivity comes back', () async {
    await sessionStore.save(
      user: userJson(),
      hasOrganizationProfile: true,
    );

    var online = false;
    final refreshed = Completer<void>();

    final client = MockClient((request) async {
      if (!online) {
        throw const SocketException('offline');
      }

      final route = routeOf(request);

      if (route == '/auth/me') {
        if (!refreshed.isCompleted) {
          refreshed.complete();
        }
        return jsonResponse({
          'data': {
            ...userJson(),
            'fullName': 'Reconnected User',
          },
        });
      }
      if (route == '/donors/me') {
        return jsonResponse({'data': donorProfileJson()});
      }

      return http.Response('{}', 404);
    });

    final container = createContainer(client: client);

    final initial = await container.read(authProvider.future);
    expect(initial.user?.fullName, 'Thandi Mokoena');

    online = true;
    connectivity.setOnline(true);

    await refreshed.future.timeout(const Duration(seconds: 2));
    await waitFor(
      () =>
          container.read(authProvider).value?.user?.fullName ==
          'Reconnected User',
    );

    expect(
      container.read(authProvider).value?.status,
      AuthStatus.authenticated,
    );
  });

  test('logout wipes cached data, queued media and the session snapshot',
      () async {
    connectivity.setOnline(true);
    await sessionStore.save(
      user: userJson(),
      hasOrganizationProfile: true,
    );

    final client = MockClient((request) async {
      final route = routeOf(request);

      if (route == '/auth/me') {
        return jsonResponse({'data': userJson()});
      }
      if (route == '/donors/me') {
        return jsonResponse({'data': donorProfileJson()});
      }

      return http.Response('{}', 404);
    });

    final outbox = OutboxService(
      cache: () async => cacheService.current,
      connectivity: connectivity,
      outboxDirectory: () async => tempDir,
    );

    final container = createContainer(client: client, outbox: outbox);

    final state = await container.read(authProvider.future);
    expect(state.status, AuthStatus.authenticated);

    // Wait for the auth notifier to open the user's cache, then queue a write
    // with staged media.
    await waitFor(() => cacheService.cache != null);
    final cache = await cacheService.current;
    final source = await writeFakeImage(tempDir, 'queued.jpg');
    final staged = await outbox.copyImagesToOutbox([source]);

    await cache!.enqueueOutbox(
      operation: 'listing_create',
      label: 'Publish listing: Queued Bread',
      payload: {
        'localImages': staged,
      },
      idempotencyKey: 'key-logout',
    );

    final cacheFile = File(
      p.join(tempDir.path, 'food_rescue_cache_user-1.sqlite'),
    );
    expect(await cacheFile.exists(), isTrue);

    await container.read(authProvider.notifier).logout();

    expect(
      container.read(authProvider).value?.status,
      AuthStatus.unauthenticated,
    );
    expect(await container.read(apiServiceProvider).accessToken, isNull);
    expect(await sessionStore.read(), isNull);
    expect(await cacheFile.exists(), isFalse);
    expect(
      Directory(p.join(tempDir.path, 'outbox_images')).existsSync(),
      isFalse,
    );

    final keys = await const FlutterSecureStorage().readAll();
    expect(keys.containsKey('cache_db_key_user-1'), isFalse);
  });

  test('signing in as another account purges the previous cache and media',
      () async {
    connectivity.setOnline(true);

    // Previous account left an encrypted cache, its key and a staged photo.
    final previousService = LocalCacheService(
      keyStorage: CacheKeyStorage(),
      supportDirectory: () async => tempDir,
    );
    await previousService.setActiveUser('user-1');
    await (await previousService.current)!.replaceAvailableListings([
      listingJson(id: 'l-1', title: 'Previous User Bread'),
    ]);
    await previousService.close();

    final mediaDir = Directory(p.join(tempDir.path, 'outbox_images'));
    await mediaDir.create(recursive: true);
    final orphan = File(p.join(mediaDir.path, 'orphan.jpg'));
    await orphan.writeAsString('staged-photo');

    final previousCacheFile = File(
      p.join(tempDir.path, 'food_rescue_cache_user-1.sqlite'),
    );
    expect(await previousCacheFile.exists(), isTrue);

    await sessionStore.save(
      user: {
        ...userJson(),
        'id': 'user-2',
        'email': 'new@example.com',
        'fullName': 'New Account',
      },
      hasOrganizationProfile: true,
    );

    final client = MockClient((request) async {
      final route = routeOf(request);

      if (route == '/auth/me') {
        return jsonResponse({
          'data': {
            ...userJson(),
            'id': 'user-2',
            'email': 'new@example.com',
            'fullName': 'New Account',
          },
        });
      }
      if (route == '/donors/me') {
        return jsonResponse({'data': donorProfileJson()});
      }

      return http.Response('{}', 404);
    });

    final outbox = OutboxService(
      cache: () async => cacheService.current,
      connectivity: connectivity,
      outboxDirectory: () async => tempDir,
    );
    final container = createContainer(client: client, outbox: outbox);

    final state = await container.read(authProvider.future);
    expect(state.status, AuthStatus.authenticated);
    expect(state.user?.id, 'user-2');

    await waitFor(() => cacheService.activeUserId == 'user-2');
    await waitFor(
      () => !previousCacheFile.existsSync() && !orphan.existsSync(),
    );

    final keys = await const FlutterSecureStorage().readAll();
    expect(keys.containsKey('cache_db_key_user-1'), isFalse);
    expect(keys.containsKey('cache_db_key_user-2'), isTrue);
    expect(
      File(p.join(tempDir.path, 'food_rescue_cache_user-2.sqlite'))
          .existsSync(),
      isTrue,
    );
    expect(await sessionStore.read(), isNotNull);
  });
}
