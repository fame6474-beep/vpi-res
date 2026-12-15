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

## Firebase Security Rules (Eliminating Firebase Vulnerability Emails)

`database.rules.json` and `storage.rules` now enforce authenticated rules matching `database.rules.auth.json` and `storage.rules.auth`:
- Root wildcard reads/writes are disabled (`".read": false`, `".write": false`).
- All active collections require `auth != null` (stopping Firebase automated insecure-rules alerts).
- Client reads/writes on `/passwords` are locked to `false`.
- `/audit_logs/$logId` enforces append-only writes (`!data.exists() && newData.exists()`).
- Storage `/scans/{allPaths=**}` enforces `request.auth != null` and 10 MB image/PDF-only uploads.

### Deploying Rules Safely Without Locking Out Users
1. In Firebase Console (`hotel-varkala-park-pms`), add a Web App (to obtain your `FIREBASE_WEB_API_KEY`) and enable **Authentication -> Sign-in method** (**Email/Password** and/or **Anonymous**).
2. Build with `--dart-define=FIREBASE_WEB_API_KEY=<YOUR_WEB_API_KEY>` so `ApiService` attaches `?auth=<idToken>` on all RTDB requests and `Authorization: Bearer <idToken>` on Storage uploads.
3. Deploy rules via `firebase deploy --only database,storage`.
