# varkala_park

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Firebase Security Rules (Transition to Firebase Auth)

Hardened production rule templates live in `database.rules.auth.json` and `storage.rules.auth`:
- Requires `auth != null` across RTDB and Storage.
- Disables client access to `/passwords`.
- Restricts `/settings`, `/staff`, and `/pos_store_profile` writes to `admin` / `superadmin` custom claims.
- Enforces append-only `/audit_logs/$logId` and 10 MB image/PDF limits under `/scans/{allPaths=**}`.

Once Firebase Authentication users and role claims are configured, update `firebase.json` (`database.rules` -> `"database.rules.auth.json"`, `storage.rules` -> `"storage.rules.auth"`) and deploy rules via `firebase deploy --only database,storage`.
