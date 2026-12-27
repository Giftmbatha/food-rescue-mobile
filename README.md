<p align="center">
  <img src="docs/readme/logo.png" width="150" alt="Food Rescue logo" />
</p>

<h1 align="center">Food Rescue</h1>

<p align="center">
  <strong>Share surplus. Feed communities.</strong><br />
  A mobile platform that connects food donors with NGOs to rescue surplus food and get it to people who need it.
</p>

<p align="center">
  <a href="https://github.com/Giftmbatha/food-rescue-mobile/actions/workflows/frontend.yml"><img src="https://github.com/Giftmbatha/food-rescue-mobile/actions/workflows/frontend.yml/badge.svg?branch=main" alt="Frontend CI" /></a>
  <a href="https://github.com/Giftmbatha/food-rescue-mobile/actions/workflows/backend-tests.yml"><img src="https://github.com/Giftmbatha/food-rescue-mobile/actions/workflows/backend-tests.yml/badge.svg?branch=main" alt="Backend tests" /></a>
  <a href="https://github.com/Giftmbatha/food-rescue-mobile/releases/latest"><img src="https://img.shields.io/github/v/release/Giftmbatha/food-rescue-mobile?display_name=tag&sort=semver" alt="Latest release" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache%202.0-blue.svg" alt="Apache 2.0 license" /></a>
  <img src="https://img.shields.io/badge/Android-3DDC84?logo=android&logoColor=white" alt="Android" />
  <img src="https://img.shields.io/badge/iOS-planned-lightgrey?logo=apple&logoColor=white" alt="iOS planned" />
</p>

<p align="center">
  <a href="https://github.com/Giftmbatha/food-rescue-mobile/releases/latest">
    <img src="https://img.shields.io/badge/Download%20APK-Releases-2ea44f?style=for-the-badge&logo=android&logoColor=white" alt="Download APK" />
  </a>
</p>

Signed Android APK releases are published on [GitHub Releases](https://github.com/Giftmbatha/food-rescue-mobile/releases) as `food-rescue.apk`, with a SHA-256 checksum and the matching AAB. The first public release, **v1.0.0**, ships once the production API is live. When installing the APK manually, allow your browser or file manager to install unknown apps.

---

## Why Food Rescue

Good food is thrown away every day while people nearby go hungry. Restaurants, bakeries, supermarkets and other donors often have surplus food that is still safe to eat, but no simple way to reach the NGOs that could distribute it. NGOs, in turn, need to know what is available, where it is, and when it can be collected.

Food Rescue closes that gap in one Android app:

- **Donors** snap a photo, add a quantity, expiry and pickup window, and publish the listing.
- **NGOs** discover nearby listings on a list or map, claim what they can collect and coordinate the pickup.
- **Both sides** approve, complete and rate rescues — and everything keeps working when the signal drops.

## A look inside

<table align="center">
  <tr>
    <td align="center" width="50%"><img src="docs/readme/card-donors.jpg" width="290" alt="Snap it. Post it. Rescue it. — donor listing flow" /></td>
    <td align="center" width="50%"><img src="docs/readme/card-ngos.jpg" width="290" alt="See what's nearby. Claim it in a tap. — NGO claim flow" /></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/readme/card-claims.jpg" width="290" alt="Approve. Pick up. Share the joy. — completed pickup and rating" /></td>
    <td align="center" width="50%"><img src="docs/readme/card-offline.jpg" width="290" alt="No signal? No problem. — offline sync queue" /></td>
  </tr>
</table>

<p align="center"><em>Promo artwork: UI mockups from the Food Rescue launch video.</em></p>

## Features

### For donors

- Post surplus food with a photo, category, quantity, expiry time and pickup window.
- Review incoming claims, approve or reject them, and mark pickups complete.
- Track donation activity, impact stats and notifications.

### For NGOs

- Find nearby donations with search, category filters, expiry countdowns and distances.
- Claim food with a proposed pickup time and message, then manage the claim through pickup.
- Rate the handover after a completed pickup.

### Offline-first by design

- Encrypted per-user cache (SQLCipher) with an optimistic, durable outbox for listings, claims, ratings and profile updates.
- Automatic sync when connectivity returns, with photo staging and temporary-ID remapping for actions created offline.
- Conflicts are kept for review in the sync queue — nothing is overwritten silently.
- Push notifications (FCM) and an in-app notification centre keep both sides informed.

## Project status

**Current stage: release candidate** — the core product is complete, and production deployment and launch preparation are in progress.

| Area | Status |
| --- | --- |
| Android app | ✅ Feature-complete — donor and NGO flows, offline sync, ratings, push notifications, password reset |
| Backend API | ✅ Feature-complete — auth, listings, claims, ratings, notifications, sync, image storage, FCM |
| CI | ✅ Backend tests, frontend analyze/test/release build, multi-arch GHCR image |
| Production API | 🚧 Oracle Cloud VM, domain/TLS and Resend sender verification pending |
| Android release | 🚧 `v1.0.0` APK will be published after the production API is live |
| iOS | ⏳ Deferred — requires a paid Apple Developer account and signing/CI |
| Before store release | ⏳ Account deletion flow, on-device QA and Play closed testing |

## Tech stack

| Mobile | Backend | Infrastructure |
| --- | --- | --- |
| Flutter · Dart · Riverpod · GoRouter · Drift + SQLCipher · flutter_map · Firebase Messaging | Java 21 · Spring Boot 4.1 · Spring Security (JWT) · Spring Data JPA · PostgreSQL 16 + PostGIS · Liquibase · RustFS · FCM · Resend | Docker Compose · Caddy · Oracle Cloud VM · GitHub Actions · GHCR |

## Architecture

![Food Rescue architecture](frontend/assets/images/architecture.png)

The Flutter app is offline-first: repositories read from and write to an encrypted Drift/SQLCipher database and a durable outbox, while a sync coordinator keeps it in step with the Spring Boot API. HTTPS from the app terminates at Caddy, the only container exposed on the Oracle Cloud VM. The Spring Boot 4.1 API handles auth, listings, claims, ratings, notifications and snapshot sync against PostgreSQL 16 + PostGIS (schema managed by Liquibase), stores listing images in RustFS via the MinIO client, and uses Spring events to send FCM push notifications and Resend password-reset emails. There is no RabbitMQ or Redis — notifications and email run through Spring events, and rate limiting is in-memory per instance.

The full request lifecycle, API reference and data model notes live in the [development guide](docs/DEVELOPMENT.md).

## Development

Setup instructions, environment configuration, Android signing, tests, CI workflows and the APK release process are in [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md). Production deployment on Oracle Cloud is covered in [`deploy/README.md`](deploy/README.md).

## Author

**Gift Mbatha** — Software Developer, ICT: Application Development.

## License

Licensed under the Apache License, Version 2.0. See [`LICENSE`](LICENSE) for details.
