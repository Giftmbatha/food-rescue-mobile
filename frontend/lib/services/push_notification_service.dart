import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';

import '../firebase_options.dart';
import '../repositories/claim_repository.dart';
import '../repositories/notification_repository.dart';
import 'api_service.dart';

/// Must match the channel id configured on the backend and in the
/// AndroidManifest metadata.
const String pushChannelId = 'food_rescue_default';
const String pushChannelName = 'Food Rescue alerts';
const String pushChannelDescription =
    'Claim updates and pickup reminders';

/// Handles messages that arrive while the app is terminated or in the
/// background. Notification messages are displayed by FCM automatically; the
/// handler only has to exist and initialise Firebase.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(
  RemoteMessage message,
) async {
  if (kIsWeb || !Platform.isAndroid) {
    return;
  }
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
}

/// Where a notification tap should take the user.
class PushTarget {
  const PushTarget({required this.claimId, required this.route});

  final String? claimId;
  final String route;
}

/// Pure routing decision for a push payload.
///
/// A payload with a [claimId] opens that claim; anything else falls back to
/// the user's notification centre. Donor routes are the default when the role
/// is missing or unknown.
PushTarget resolvePushTarget(
  Map<String, dynamic> data, {
  required String? role,
}) {
  final isNgo = role?.toUpperCase() == 'NGO';
  final prefix = isNgo ? '/ngo' : '/donor';
  final claimId = (data['claimId'] ?? '').toString().trim();

  if (claimId.isNotEmpty) {
    return PushTarget(
      claimId: claimId,
      route: '$prefix/claim/$claimId',
    );
  }

  return PushTarget(
    claimId: null,
    route: '$prefix/notifications',
  );
}

/// Owns the FCM lifecycle for the signed-in session.
///
/// On Android: requests notification permission, registers the FCM token with
/// the backend, shows a local notification for foreground messages, and opens
/// the relevant claim (or the notification centre) when a notification is
/// tapped. On other platforms this is a no-op until iOS is configured.
class PushNotificationService {
  PushNotificationService({
    GoRouter? router,
    ApiService? api,
    FirebaseMessaging? messaging,
  })  : _router = router,
        _api = api ?? ApiService(),
        _messaging = messaging {
    _notifications = NotificationRepository(_api);
    _claims = ClaimRepository(_api);
  }

  GoRouter? _router;
  final ApiService _api;
  final FirebaseMessaging? _messaging;
  late final NotificationRepository _notifications;
  late final ClaimRepository _claims;
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  bool _initialised = false;
  bool _permissionGranted = false;
  bool _handledInitialMessage = false;
  bool _opening = false;

  String? _role;
  String? _token;

  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;

  bool get _isSupported => !kIsWeb && Platform.isAndroid;

  FirebaseMessaging get _fcm =>
      _messaging ?? FirebaseMessaging.instance;

  /// Gives the service the app router once it exists so notification taps can
  /// navigate. Kept separate from construction to avoid a provider cycle with
  /// the router's auth redirect.
  void attachRouter(GoRouter router) {
    _router = router;
  }

  /// Initialise Firebase and register the background handler. Safe to call
  /// when Firebase is not configured: failures are logged and the app starts
  /// without push.
  static Future<void> initializeFirebase() async {
    if (kIsWeb || !Platform.isAndroid) {
      return;
    }

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      FirebaseMessaging.onBackgroundMessage(
        firebaseMessagingBackgroundHandler,
      );
    } catch (error) {
      debugPrint('Push: Firebase could not be initialised: $error');
    }
  }

  /// Called when the user is signed in or the session is restored.
  Future<void> onSignedIn({required String? role}) async {
    if (!_isSupported) {
      return;
    }

    _role = role?.toUpperCase();
    if (Firebase.apps.isEmpty) {
      return;
    }

    try {
      await _ensureInitialised();
      if (!_permissionGranted) {
        debugPrint('Push: notification permission not granted');
        return;
      }

      await _syncToken();
      await _attachMessageListeners();
    } catch (error) {
      debugPrint('Push: setup failed: $error');
    }
  }

  /// Called BEFORE logout clears the tokens, so the unregister request can
  /// still authenticate.
  Future<void> onSigningOut() async {
    if (!_isSupported) {
      _role = null;
      _token = null;
      return;
    }

    String? token = _token;
    if (token == null && Firebase.apps.isNotEmpty) {
      try {
        // The backend sends to FCM registration tokens, so stay on this API
        // instead of opting into the manifest-gated FID registration.
        // ignore: deprecated_member_use
        token = await _fcm.getToken();
      } catch (_) {
        token = null;
      }
    }

    _role = null;
    _token = null;

    if (token != null && token.isNotEmpty) {
      try {
        await _notifications.unregisterDeviceToken(token);
      } catch (error) {
        debugPrint('Push: could not unregister device token: $error');
      }
    }
  }

  /// Called after the local session has been cleared (logout or expiry).
  void onSignedOut() {
    _role = null;
    _token = null;
    if (_isSupported) {
      unawaited(_local.cancelAll());
    }
  }

  Future<void> _ensureInitialised() async {
    if (_initialised) {
      return;
    }

    final settings = await _fcm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    _permissionGranted =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus ==
                AuthorizationStatus.provisional;

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    await _local.initialize(
      settings: const InitializationSettings(
        android: androidSettings,
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) {
          return;
        }
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map<String, dynamic>) {
            unawaited(_openTarget(decoded));
          }
        } catch (_) {
          // Ignore malformed payloads.
        }
      },
    );

    const channel = AndroidNotificationChannel(
      pushChannelId,
      pushChannelName,
      description: pushChannelDescription,
      importance: Importance.high,
    );
    await _local
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);

    _initialised = true;
  }

  Future<void> _syncToken() async {
    // The backend sends to FCM registration tokens; the FID-based register()
    // API is manifest-gated and incompatible with token sending.
    // ignore: deprecated_member_use
    final token = await _fcm.getToken();
    if (token == null || token.isEmpty) {
      return;
    }

    _token = token;
    await _registerToken(token);
  }

  Future<void> _registerToken(String token) async {
    if (_role == null) {
      return;
    }

    try {
      await _notifications.registerDeviceToken(
        token: token,
        platform: 'ANDROID',
      );
    } catch (error) {
      debugPrint('Push: could not register device token: $error');
    }
  }

  Future<void> _attachMessageListeners() async {
    _tokenRefreshSubscription ??=
        // ignore: deprecated_member_use
        _fcm.onTokenRefresh.listen((token) async {
      _token = token;
      await _registerToken(token);
    });

    _foregroundSubscription ??=
        FirebaseMessaging.onMessage.listen((message) {
      unawaited(_showForegroundNotification(message));
    });

    _openedSubscription ??=
        FirebaseMessaging.onMessageOpenedApp.listen((message) {
      unawaited(_openTarget(message.data));
    });

    if (!_handledInitialMessage) {
      _handledInitialMessage = true;
      final initial = await _fcm.getInitialMessage();
      if (initial != null) {
        await _openTarget(initial.data);
      }
    }
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    if (_role == null) {
      return;
    }

    final notification = message.notification;
    final title =
        notification?.title ?? message.data['title']?.toString() ?? '';
    final body =
        notification?.body ?? message.data['body']?.toString() ?? '';

    if (title.isEmpty && body.isEmpty) {
      return;
    }

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        pushChannelId,
        pushChannelName,
        channelDescription: pushChannelDescription,
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      ),
    );

    final payload = <String, dynamic>{};
    message.data.forEach((key, value) {
      payload[key] = value.toString();
    });

    await _local.show(
      id: DateTime.now().millisecondsSinceEpoch.remainder(1 << 31),
      title: title.isEmpty ? 'Food Rescue' : title,
      body: body,
      notificationDetails: details,
      payload: jsonEncode(payload),
    );
  }

  Future<void> _openTarget(Map<String, dynamic> data) async {
    final router = _router;
    final role = _role;
    if (router == null || role == null || _opening) {
      return;
    }

    _opening = true;
    try {
      final target = resolvePushTarget(data, role: role);

      if (target.claimId != null) {
        try {
          final claim = await _claims.getClaim(target.claimId!);
          router.push(target.route, extra: claim);
          return;
        } catch (error) {
          debugPrint('Push: could not open claim ${target.claimId}: $error');
        }
      }

      router.go(target.route);
    } finally {
      _opening = false;
    }
  }
}
