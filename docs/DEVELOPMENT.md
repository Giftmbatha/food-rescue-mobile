# Food Rescue — Development Guide

Developer, CI and release documentation for the Food Rescue platform. For the project overview, screenshots and download links, see the [main README](../README.md).

> Commands in this guide assume you are in the repository root unless a section says otherwise.

---

## Overview

Food waste is a significant social and environmental problem. Restaurants, supermarkets, farms, bakeries, hotels, and other food-related organisations can have surplus food that is still suitable for consumption but no efficient way to redistribute it.

At the same time, NGOs and community organisations often need access to food donations but may struggle to discover available donations, coordinate collections, and manage the donation process.

Food Rescue addresses this by providing a centralised system where donors publish available food, NGOs discover and claim it, and both sides track the donation from listing through pickup.

---

## Key Features

### Authentication and Onboarding

* Email/password registration and login for `DONOR` and `NGO` roles.
* JWT access tokens and refresh tokens (refresh tokens are invalidated on password reset); tokens are stored in the platform secure store (Android Keystore / iOS Keychain).
* Password reset with a short-lived 6-digit code delivered by email (Resend) or printed to the backend console in local development.
* Rate limiting on login, registration, and password-reset attempts.
* Step-by-step organisation onboarding after registration, with role-based routing between the donor and NGO experiences.

### Donor Features

* Dashboard with donation activity and impact statistics.
* Create donation listings with photos, category, quantity, expiry date, pickup address/coordinates, pickup window, and partial-claim support.
* Edit and delete listings, and manage listing status (`AVAILABLE`, `CLAIMED`, `COMPLETED`, `EXPIRED`).
* Review incoming claims and approve, reject, or complete them (with an optional response message).
* Profile editing and donor statistics.
* Notification centre and sync queue.

### NGO Features

* Discover food donations with search, category filters, and a nearby view.
* Map of nearby listings, with a cached-list fallback when map tiles cannot be loaded.
* View listing details and claim available food with a proposed pickup time and message.
* Manage claims: cancel a pending claim, view approved/completed claims, and rate the other party after a completed pickup.
* Profile editing and NGO statistics.
* Notification centre and sync queue.

### Claims and Ratings

Claims move through a defined lifecycle:

```text
PENDING ──▶ APPROVED ──▶ COMPLETED
   │            └──────▶ EXPIRED
   ├──▶ REJECTED
   └──▶ CANCELLED
```

* Only the donor can approve or reject a pending claim.
* Only the NGO can cancel a pending claim; once approved, a claim is binding.
* After a completed pickup, each participant can rate the other organisation once.

### Notifications and Push

* In-app notification centre with unread counts and mark-as-read / mark-all-read.
* Device registration for Firebase Cloud Messaging push notifications on Android.
* Push delivery is optional: the backend still starts with push disabled, and in-app notifications keep working when Firebase credentials are absent.

### Offline-First Mobile Experience

The Flutter app is designed to remain usable without a connection:

* **Encrypted read cache** — a per-user Drift (SQLite) database encrypted with SQLCipher. Each user gets a separate encrypted database and a 256-bit key held in secure storage.
* **Snapshot sync** — `GET /api/v1/sync/snapshot` refreshes listings, claims, notifications, profiles, and statistics on launch, sign-in, resume, and reconnect.
* **Durable outbox** — offline writes are applied optimistically and queued: listing create/update/delete, claim create/cancel/approve/reject/complete, rating create, donor/NGO profile updates, and notification read/read-all.
* **Photo staging** — selected images are copied into app-private storage so queued listing uploads survive OS cleanup of temporary camera/gallery files.
* **Dependency handling** — offline-created listings and claims receive temporary IDs that are remapped into dependent queued actions (for example a claim on a listing created offline).
* **Idempotent sync** — queued writes carry idempotency keys and drain in FIFO order through a single-flight coordinator.
* **Conflict handling** — a `409 STALE_WRITE` keeps the server version and marks the queued action failed for user review in the sync queue UI (retry or discard).
* **Sync queue UI** — donor and NGO screens show pending, failed, and offline states with retry/discard controls.
* **Offline session** — a minimal session snapshot in secure storage keeps a signed-in user signed in across cold starts with no connectivity. The session is refreshed when connectivity returns or the app resumes, and tokens are only cleared on a definitive server rejection.
* **Local data hygiene** — explicit logout wipes every cache database/key, staged outbox photo, and the session snapshot. Session expiry keeps encrypted cache/outbox data for same-user re-login; signing in as a different account purges the previous user's cache files, keys, and orphaned staged media. Corrupt or unreadable cache files are discarded and recreated with a fresh key on next open.

### Location Support

* Geographic coordinates for organisation profiles and donation listings.
* Nearby listing search and a map view (OpenStreetMap tiles via `flutter_map`).
* Device location support for locating the user during organisation setup or map browsing.

---

## Technology Stack

### Backend

* Java 21
* Spring Boot 4.1 (Spring MVC, Spring Data JPA / Hibernate with `ddl-auto: validate`, Actuator)
* Spring Security (JWT + method security); login, registration and password-reset rate limits are in-memory per instance (no Redis)
* PostgreSQL 16 with PostGIS for nearby search
* Liquibase migrations
* Spring events with async listeners for notification and password-reset email work (no message broker)
* RustFS (S3-compatible object storage via the MinIO Java client) for listing images
* Firebase Admin SDK for Firebase Cloud Messaging HTTP v1 push
* Resend HTTP API for password-reset email
* Maven wrapper (`mvnw` / `mvnw.cmd`)

### Frontend

* Flutter / Dart (Android-first; iOS planned)
* Riverpod (`flutter_riverpod`) with generated providers
* GoRouter
* Drift (SQLite) with SQLCipher encryption
* `flutter_secure_storage`
* `connectivity_plus`, `http`
* `flutter_map` + `latlong2` + `geolocator`
* `image_picker`, `cached_network_image` / `flutter_cache_manager`
* Firebase Messaging + `flutter_local_notifications`

### Development and Operations

* Git and GitHub (public repository; APKs are published through GitHub Releases)
* Docker / Docker Compose
* Maven, Flutter SDK
* PostgreSQL + PostGIS container and RustFS container for local development
* GitHub Actions workflows in [`.github/workflows/`](../.github/workflows/) and a multi-arch GHCR backend image
* Caddy 2 (TLS + reverse proxy) on the Oracle Cloud Always Free VM via [`deploy/`](../deploy/README.md) — deployment pending

---

## Architecture

The project follows a client-server architecture built for offline-first mobile use.

![architecture.png](../frontend/assets/images/architecture.png)

### High-Level Flow

```text
Flutter screens
   │
Riverpod providers + GoRouter
   │
Repositories ──▶ LocalCacheService (encrypted Drift + SQLCipher DB)
   │                    ▲
   ▼                    │
ApiService ◀── SyncCoordinator ──▶ OutboxService (queued writes + staged photos)
   │
   ▼  HTTPS · JSON · bearer JWT (/api/v1)
Caddy 2 — TLS termination + reverse proxy        ── Oracle Cloud VM
   │  HTTP :8080 · private Docker network
   ▼
Spring Boot 4.1 REST API (Java 21)
   ├──▶ PostgreSQL 16 + PostGIS (Liquibase-managed schema)
   ├──▶ RustFS (listing images via MinIO client)
   ├──▶ Spring events ──▶ Firebase Cloud Messaging (push)
   │                  └──▶ Resend (password-reset email)
   └── in-memory rate limiting (no Redis)
```

* **Auth state controls routing:** signed-out users see onboarding/login; signed-in users without an organisation profile are sent to organisation setup; users with a profile land in the donor or NGO shell.
* **Reads are cache-first when offline:** repositories return cached data when a request fails with a transient/offline error, while network failures never silently discard an active session.
* **Writes are optimistic:** offline-capable actions update the local cache immediately and enqueue an outbox row. The sync coordinator drains queued rows when connectivity returns, on resume, on sign-in, or when the user triggers a manual sync.
* **Self-hosted runtime:** on the Oracle Cloud Always Free VM, Docker Compose runs Caddy, the backend, PostgreSQL + PostGIS and RustFS on a private bridge network; only Caddy publishes ports 80/443.
* **No message broker or Redis:** push notifications and password-reset emails are dispatched by Spring events with async listeners, and auth rate limits are kept in memory per backend instance. Listing images are stored in RustFS (S3-compatible) rather than AWS S3.
* **External services:** Firebase Cloud Messaging (HTTP v1) delivers push notifications, Resend sends password-reset emails, and the Flutter app loads OpenStreetMap tiles directly via `flutter_map` (falling back to the cached listing list if tiles fail).
* **Deployment status:** the production VM, domain/TLS and Resend sender verification are still pending; see [`deploy/README.md`](../deploy/README.md).

---

## Backend API Structure

All API routes are prefixed with `/api/v1`.

```text
/api/v1/auth
/api/v1/donors
/api/v1/ngos
/api/v1/listings
/api/v1/claims
/api/v1/ratings
/api/v1/notifications
/api/v1/images
/api/v1/sync
```

### Highlights by Resource

**Auth**

```http
POST /api/v1/auth/register
POST /api/v1/auth/login
POST /api/v1/auth/refresh
GET  /api/v1/auth/me
POST /api/v1/auth/password-reset/request
POST /api/v1/auth/password-reset/confirm
GET  /api/v1/auth/health
```

**Donors and NGOs**

```http
POST /api/v1/donors
GET  /api/v1/donors/me
GET  /api/v1/donors/{id}
PUT  /api/v1/donors/{id}
GET  /api/v1/donors/me/stats
GET  /api/v1/donors/{id}/stats
-- and the matching /api/v1/ngos endpoints
```

**Listings**

```http
POST   /api/v1/listings
GET    /api/v1/listings
GET    /api/v1/listings/active
GET    /api/v1/listings/mine
GET    /api/v1/listings/nearby
GET    /api/v1/listings/{id}
PUT    /api/v1/listings/{id}
PUT    /api/v1/listings/{id}/status
DELETE /api/v1/listings/{id}
POST   /api/v1/listings/{id}/claim
```

**Claims and Ratings**

```http
POST /api/v1/claims
GET  /api/v1/claims
GET  /api/v1/claims/{id}
PUT  /api/v1/claims/{id}/approve
PUT  /api/v1/claims/{id}/reject
PUT  /api/v1/claims/{id}/complete
POST /api/v1/claims/{id}/cancel

POST /api/v1/ratings
GET  /api/v1/ratings/user/{userId}
```

**Notifications**

```http
POST /api/v1/notifications/devices
DELETE /api/v1/notifications/devices
GET /api/v1/notifications
GET /api/v1/notifications/unread-count
PUT /api/v1/notifications/{id}/read
PUT /api/v1/notifications/read-all
```

**Images and Sync**

```http
POST   /api/v1/images/upload
GET    /api/v1/images/view/{objectKey}
GET    /api/v1/images/url
DELETE /api/v1/images/{objectKey}

GET /api/v1/sync/snapshot
```

Idempotency is supported through the `Idempotency-Key` request header on write endpoints, which the mobile outbox uses to safely retry queued actions.

---

## Database and Data Migration

Backend schema changes are managed with **Liquibase** changelogs in `Backend/src/main/resources/db/changes/`:

```text
000-enable-postgis.yaml
001-create-users.yaml
002-create-donors-ngos.yaml
003-create-listings.yaml
004-create-claims.yaml
005-create-notifications.yaml
006-create-listing-images.yaml
007-create-ratings.yaml
008-rating-constraints.yaml
009-password-reset.yaml
010-device-tokens.yaml
011-sync.yaml
```

Applied changelogs are never edited; new schema changes are added as new changelogs. Liquibase creates/updates the schema on startup and Hibernate validates it with `ddl-auto: validate`.

On the mobile side, cache schema changes are managed through Drift migrations in `frontend/lib/data/cache/local_cache.dart`.

---

## Security

* **JWT sessions** — short-lived access tokens (15 minutes by default) and longer refresh tokens (7 days by default); refresh is single-flight on the client and rejected refresh tokens clear the stored session.
* **Token storage** — tokens and the offline session snapshot are stored with `flutter_secure_storage`, never in `SharedPreferences`. Legacy plain-text tokens are migrated once and removed.
* **Encrypted offline cache** — each user has a separate SQLCipher-encrypted database; the 256-bit key lives only in secure storage and the build refuses to create an unencrypted database if SQLCipher is unavailable.
* **Local data cleanup** — explicit logout removes all cached databases, keys, staged media, and the session snapshot; account switches remove the previous user's cache files and keys.
* **Password reset** — short-lived codes with attempt limits, rate-limited requests, and email delivery through Resend in production (console output only in local development).
* **Push registration** — device tokens are tied to the authenticated user and unregistered on sign-out (best-effort).
* **Secrets** — environment variables are loaded from `Backend/.env` (never committed); Firebase service-account keys live outside the repository and are mounted read-only for deployment.
* **Role-based authorisation** — endpoints are protected according to the authenticated user's role.

---

## Project Structure

```text
food-rescue-mobile/
├── Backend/
│   ├── src/main/java/com/foodrescue/Backend/
│   │   ├── config/          # Security, JWT, storage, Firebase, mail configuration
│   │   ├── controller/      # REST controllers
│   │   ├── dto/             # Request/response DTOs
│   │   ├── entity/          # JPA entities and enums
│   │   ├── repository/      # Spring Data repositories
│   │   ├── security/        # JWT filters/services and rate limiting
│   │   ├── service/         # Business logic, sync, idempotency, storage
│   │   └── listener/        # Async email/notification listeners
│   ├── src/main/resources/
│   │   ├── application.yml
│   │   ├── application-prod.yml
│   │   └── db/              # Liquibase changelogs and changes
│   ├── docker-compose.yml   # PostgreSQL (PostGIS) + RustFS for local dev
│   ├── Dockerfile
│   └── pom.xml
│
├── frontend/
│   ├── lib/
│   │   ├── core/            # Config, errors, storage, theme, utils
│   │   ├── data/cache/      # Drift database and local cache
│   │   ├── models/          # API and domain models
│   │   ├── providers/       # Riverpod providers
│   │   ├── repositories/    # API + cache-backed repositories
│   │   ├── screens/         # Auth, donor, NGO, notifications, splash
│   │   ├── services/        # API, cache, outbox, sync, push, location
│   │   ├── widgets/         # Shared UI components
│   │   ├── main.dart
│   │   └── router.dart
│   ├── test/                # Unit, repository, and widget tests
│   └── pubspec.yaml
│
├── .github/workflows/       # CI workflows (backend tests, frontend build/release, GHCR image)
├── deploy/                  # Oracle Cloud VM Docker Compose + Caddy config
├── docs/                    # Development guide and README assets
└── README.md
```

---

## Getting Started

### Prerequisites

* Java 21 (or use the Maven wrapper)
* Docker Desktop / Docker Engine with Compose
* Flutter SDK (Dart `>=3.5.0 <4.0.0`)
* Android Studio / Android SDK (for running on an Android device or emulator)

### Backend

Start the local infrastructure (PostgreSQL with PostGIS and RustFS for images):

```bash
cd Backend
docker compose up -d
```

Create `Backend/.env` from `Backend/.env.example` and fill in the required values:

```text
DB_URL=jdbc:postgresql://localhost:5432/foodrescue
DB_USERNAME=dev
DB_PASSWORD=dev
JWT_SECRET=<base64-encoded secret of at least 32 bytes>
```

Generate a secret with `openssl rand -base64 48`. The backend reads these as environment variables — load `Backend/.env` in IntelliJ (for example with the EnvFile plugin) or export them in your shell before running:

```bash
./mvnw spring-boot:run
```

On Windows:

```bash
mvnw.cmd spring-boot:run
```

The API starts on `http://localhost:8080/api/v1`. Liquibase creates the schema on startup and Hibernate validates it (`ddl-auto: validate`). If you previously ran an older schema, reset the local database with:

```bash
docker compose down -v && docker compose up -d
```

Optional features:

* **Password reset email** — leave `RESEND_API_KEY` blank locally and the 6-digit code is printed to the backend console. Set `RESEND_API_KEY` and `EMAIL_FROM` to send real email.
* **Push notifications** — set `GOOGLE_APPLICATION_CREDENTIALS` to a local Firebase service-account JSON path. If unset, push is disabled and in-app notifications still work.

Production deployment (Oracle Cloud Always Free VM + Docker Compose + Caddy + RustFS) is documented in [`deploy/README.md`](../deploy/README.md).

### Flutter App

```bash
cd frontend
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080/api/v1
```

The backend is selected at build time in `lib/core/config/app_config.dart` with two `--dart-define` values:

| Define | Values | Behaviour |
| --- | --- | --- |
| `APP_ENV` | `dev`, `staging`, `prod` | Debug builds default to `dev`; profile and release builds default to `prod`. Release builds reject `dev`. |
| `API_BASE_URL` | absolute `http(s)://` URL including `/api/v1` | Overrides the environment default. Release builds require HTTPS on a public host and reject plain HTTP, loopback, LAN and `.local` addresses. |

Default base URLs per environment:

* `dev`: `http://10.0.2.2:8080/api/v1` (Android emulator -> host loopback; debug only).
* `staging`: `https://api.staging.foodrescue.co.za/api/v1` (placeholder until staging is deployed; override with `API_BASE_URL` if it differs).
* `prod`: `https://api.foodrescue.co.za/api/v1` (placeholder until the domain is live; override with `API_BASE_URL` if it differs).

Typical builds:

```bash
# Debug against the local backend
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080/api/v1

# Debug against a physical device on the same network
flutter run --dart-define=API_BASE_URL=http://<your-machine-lan-ip>:8080/api/v1

# Debug or release against staging / production
flutter run --dart-define=APP_ENV=staging
flutter build apk --release
flutter build appbundle --release --dart-define=APP_ENV=prod
```

Cleartext HTTP is allowed only by the debug manifest (`android/app/src/debug/AndroidManifest.xml`). The main manifest sets `android:usesCleartextTraffic="false"`, so release builds are HTTPS-only at the platform level as well.

#### Android release signing

Release builds are signed with a local upload key. The keystore and passwords are never committed: `frontend/android/.gitignore` ignores `key.properties`, `*.jks` and `*.keystore`.

One-time setup, from `frontend/android/`:

```bash
keytool -genkeypair -v -keystore upload-keystore.jks -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Then copy `key.properties.example` to `key.properties` and fill in `storeFile`, `storePassword`, `keyAlias` (keep `upload` to match the command above) and `keyPassword`. `storeFile` is resolved relative to `frontend/android/` unless it is absolute. Back up the keystore and passwords somewhere safe, and enrol in Play App Signing when creating the app in Play Console.

Build a signed Android App Bundle:

```bash
cd frontend
flutter build appbundle --release
```

Release builds fail with a clear error when `key.properties` is missing and never fall back to the debug key. Debug builds keep using the debug key and do not need the upload keystore.

If you change Riverpod or Drift definitions, regenerate the generated files:

```bash
dart run build_runner build --delete-conflicting-outputs
```

The Android launcher icons (legacy, round and adaptive) and the splash logo are generated from `assets/images/food-rescue-logo.PNG`. Re-run this after changing the logo, and keep `ic_launcher_background` in `android/app/src/main/res/values/colors.xml` in sync with the amber colour it prints:

```powershell
cd frontend
powershell -NoProfile -ExecutionPolicy Bypass -File tool/generate_android_icons.ps1
```

> **Firebase note:** the Android app uses the permanent application ID `za.co.foodrescue.app` with Firebase project `food-rescue-eb0e0`. `frontend/android/app/google-services.json` configures the client SDK for that package; backend push additionally needs `GOOGLE_APPLICATION_CREDENTIALS` pointing at a Firebase service-account JSON (never committed).

## Running Tests

Backend:

```bash
cd Backend
./mvnw test
```

Windows:

```bash
mvnw.cmd test
```

Frontend:

```bash
cd frontend
flutter analyze
flutter test
```

The Flutter test suite covers auth/session refresh, offline cache and encryption, outbox queueing and sync, conflict handling, repository cache fallback, notifications/push, ratings, password reset, and donor/NGO widget flows.

## Continuous Integration

GitHub Actions workflows live in [`.github/workflows/`](../.github/workflows/):

| Workflow | Trigger | What it does |
| --- | --- | --- |
| `backend-tests.yml` | PRs, pushes to `main`, manual | Starts PostGIS and RustFS from `Backend/docker-compose.yml`, then runs `mvnw -B verify`. |
| `frontend.yml` | PRs, pushes to `main`, `v*` tags, manual | Runs `flutter pub get`, `flutter analyze`, `flutter test`; builds a signed release AAB (and a signed APK on non-PR runs); on `v*` tags publishes a GitHub Release with the APK, checksum and AAB. |
| `backend-image.yml` | Pushes to `main`, `v*` tags, manual | Builds the backend image for `linux/amd64` and `linux/arm64` (Oracle Ampere) and pushes it to `ghcr.io/<owner>/food-rescue-backend`. |

**Android signing secrets (repository → Settings → Secrets and variables → Actions):**

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Base64 of `frontend/android/upload-keystore.jks`. |
| `ANDROID_KEYSTORE_PASSWORD` | `storePassword` from `frontend/android/key.properties`. |
| `ANDROID_KEY_ALIAS` | `keyAlias` from `frontend/android/key.properties` (`upload`). |
| `ANDROID_KEY_PASSWORD` | `keyPassword` from `frontend/android/key.properties`. |

Generate the keystore base64 locally (do not paste it anywhere except the GitHub secret field):

```powershell
# PowerShell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("frontend/android/upload-keystore.jks")) | Set-Clipboard
```

```bash
# bash
base64 -w0 frontend/android/upload-keystore.jks
```

When `ANDROID_KEYSTORE_BASE64` is set, the frontend workflow signs release builds with the upload key and uploads them as the `food-rescue-release-aab` artifact (PRs, `main`, tags and manual runs) and the `food-rescue-release-apk` artifact (non-PR runs), both kept for 14 days. When it is not set (for example on fork PRs), the workflow still builds with a throwaway CI keystore, skips the artifact uploads and emits a warning; that build must not be uploaded to Play. A tagged release run fails instead of publishing if the upload-key secrets are missing.

**Branch protection for `main` (Settings → Branches/Rulesets):** require pull requests and the status checks `Backend tests / Maven verify`, `Frontend / Analyze and test` and `Frontend / Android release build`. Leave "Require approvals" off while there is a single maintainer (or add yourself as a bypass actor), otherwise you cannot merge your own PRs. `Backend image / Build and push to GHCR` only runs on `main`/tags, so it is not a PR check.

The SSH deploy workflow (M6 `CI-03`) and the iOS compile workflow are intentionally not added yet: deploy waits for the Oracle VM and domain, and iOS waits for the paid Apple Developer account.

## Releasing the Android APK

Public APK downloads come from [GitHub Releases](https://github.com/Giftmbatha/food-rescue-mobile/releases); the APK is never committed to git. The release build defaults to the production API (`https://api.foodrescue.co.za/api/v1`), so only tag a release once the production API is live, otherwise the installed app cannot sign in or register.

1. Make sure `main` is green and the release signing secrets are configured.
2. Check that `version:` in `frontend/pubspec.yaml` matches the tag you are about to push (for example `version: 1.0.0+1` ↔ `v1.0.0`). Bump it before tagging a new release.
3. Create and push the tag:

   ```bash
   git switch main
   git pull --ff-only
   git tag v1.0.0
   git push origin v1.0.0
   ```

The `Frontend` workflow then:

- fails fast if the tag does not match the pubspec version or the upload-key secrets are missing;
- runs analyze and tests, builds the signed `bundleRelease` AAB and `release` APK with the upload key;
- verifies the APK checksum;
- creates a GitHub Release titled `Food Rescue v1.0.0` with generated release notes and three assets:
  - `food-rescue.apk` — signed release APK for direct installation,
  - `food-rescue.apk.sha256` — checksum,
  - `app-release.aab` — signed bundle for Play Console upload.

Stable download links:

- Latest release page: `https://github.com/Giftmbatha/food-rescue-mobile/releases/latest`
- Direct latest APK (works once the first release exists): `https://github.com/Giftmbatha/food-rescue-mobile/releases/latest/download/food-rescue.apk`

Re-running the workflow for an existing tag re-uploads the assets to the same release (`gh release upload --clobber`). Delete or edit the tag/release on GitHub if a bad build needs to be withdrawn.
