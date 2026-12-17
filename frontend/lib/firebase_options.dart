import 'package:firebase_core/firebase_core.dart'
    show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

/// Firebase configuration for the Food Rescue mobile app.
///
/// Only the Android app is registered in Firebase for now. When the iOS app is
/// registered at deployment time, run `flutterfire configure` (or add the iOS
/// options by hand) and add `ios` to [currentPlatform].
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return android;
    }

    throw UnsupportedError(
      'Firebase is only configured for Android. Register the iOS app in '
      'Firebase and run `flutterfire configure` before building for iOS.',
    );
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAiWCURUcNoC1MhJJ1O6j-4SNu4V-7nTE0',
    appId: '1:350092874671:android:c565377382784c917a555a',
    messagingSenderId: '350092874671',
    projectId: 'food-rescue-eb0e0',
    storageBucket: 'food-rescue-eb0e0.firebasestorage.app',
  );
}
