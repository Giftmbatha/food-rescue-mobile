# Food Rescue — Flutter App

Android-first Flutter client for the Food Rescue platform. The permanent Android application ID is `za.co.foodrescue.app` (Firebase project `food-rescue-eb0e0`). iOS is planned but deferred.

The app talks to the Spring Boot 4.1 backend under `/api/v1`. For the project overview, architecture, backend API reference, signing and release process, see the [main README](../README.md) and the [development guide](../docs/DEVELOPMENT.md).

## What is in the app

- **Auth and onboarding** — email/password registration and login for donors and NGOs, JWT access/refresh tokens, password reset, and organisation setup with auth-driven routing.
- **Donor experience** — create, edit and manage listings with photos, expiry and pickup windows; approve, reject or complete claims; track impact stats and notifications.
- **NGO experience** — browse and filter nearby listings, view them on an OpenStreetMap map (`flutter_map`), claim food with a pickup time and message, manage claims, and rate completed pickups.
- **Offline-first engine** — a per-user Drift database encrypted with SQLCipher, a durable outbox with photo staging and idempotency keys, a single-flight `SyncCoordinator`, and conflict review in the sync queue UI.
- **Notifications** — Firebase Messaging push registration plus local notifications and an in-app notification centre.

## Tech stack

- Flutter / Dart, Riverpod (`flutter_riverpod` + generated providers), GoRouter
- Drift + SQLCipher, `flutter_secure_storage`, `connectivity_plus`, `http`
- `flutter_map` + `latlong2` + `geolocator`, `image_picker`, `cached_network_image`
- `firebase_messaging` + `flutter_local_notifications`

The backend is a separate Spring Boot module in [`../Backend`](../Backend); its stack (Spring Boot 4.1, PostgreSQL 16 + PostGIS, RustFS, FCM, Resend) is documented in the [development guide](../docs/DEVELOPMENT.md#technology-stack).

## Project layout

```text
lib/
├── core/            # Config, errors, storage, theme, utils
├── data/cache/      # Drift database and encrypted local cache
├── models/          # API and domain models
├── providers/       # Riverpod providers
├── repositories/    # Cache-backed repositories
├── screens/         # Auth, donor, NGO, notifications, splash
├── services/        # API, outbox, sync, push, location
├── widgets/         # Shared UI components
└── main.dart
```

## Running locally

Start the backend dependencies (and the backend itself) from the repository root as described in [Getting Started](../docs/DEVELOPMENT.md#getting-started), then:

```bash
cd frontend
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080/api/v1
```

`10.0.2.2` is the Android emulator's alias for the host machine. For a physical device on the same network, pass `--dart-define=API_BASE_URL=http://<your-machine-lan-ip>:8080/api/v1` instead.

### Build-time configuration

The API base URL is chosen in `lib/core/config/app_config.dart` from two `--dart-define` values:

| Define | Purpose |
| --- | --- |
| `APP_ENV` | `dev` (default for debug builds), `staging` or `prod`. Profile and release builds default to `prod`. |
| `API_BASE_URL` | Optional absolute URL including `/api/v1`; overrides the environment default. Release builds require HTTPS on a public host. |

Production defaults to `https://api.foodrescue.co.za/api/v1` and staging to `https://api.staging.foodrescue.co.za/api/v1`; both are placeholders until those deployments exist. Set `API_BASE_URL` explicitly if the deployed host differs.

## Checks and builds

```bash
flutter analyze
flutter test

# Debug and release builds (release signing requires android/key.properties)
flutter build apk --release
flutter build appbundle --release
```

- **Tests:** widget, repository, cache, outbox and sync tests live in [`test/`](test/). The suite runs on every pull request in the `Frontend` GitHub Actions workflow.
- **Android signing:** release builds use the upload key configured in `frontend/android/key.properties` (never committed). See [Android release signing](../docs/DEVELOPMENT.md#android-release-signing) for setup.
- **Downloads and releases:** signed APKs and AABs are built by CI and published on [GitHub Releases](https://github.com/Giftmbatha/food-rescue-mobile/releases) when a `v*` tag is pushed. See [Releasing the Android APK](../docs/DEVELOPMENT.md#releasing-the-android-apk).
