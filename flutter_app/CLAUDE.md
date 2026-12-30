# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

```bash
# Install dependencies
flutter pub get

# Lint / type-check
flutter analyze

# Run all tests
flutter test

# Run a single test file
flutter test test/college_email_validator_test.dart

# Run app on device (demo mode — no backend or Firebase required)
flutter run --dart-define=DEMO_MODE=true

# Run app on physical Android device (production — requires backend + Firebase)
flutter run --dart-define=DEMO_MODE=false \
  --dart-define=API_BASE_URL=http://<YOUR_PC_LAN_IP>:3000 \
  --dart-define=FIREBASE_API_KEY=<key> \
  --dart-define=FIREBASE_APP_ID=<id> \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=<id> \
  --dart-define=FIREBASE_PROJECT_ID=<project>

# Build release APK
# Gradle refuses demo mode, a non-https API URL and a missing google-services.json
flutter build apk --release --dart-define-from-file=render.json

# Build web (admin portal)
flutter build web --release --dart-define-from-file=render.json
```

All `--dart-define` values can also be supplied via a file: `flutter run --dart-define-from-file=.env` (see `.env.example`).

```bash
# Backend (sibling dir ../backend, Node >=20, Express + firebase-admin)
cd ../backend && npm start      # node src/server.js
cd ../backend && npm test       # node --test test/*.test.js

# Deploy default-deny Firestore rules (from flutter_app/)
firebase deploy --only firestore:rules --project voltare-app
```

## Repository Context

This Flutter app lives in `flutter_app/` inside a monorepo. Siblings: `../backend/` (Node privilege proxy for Wix CMS, Teable, Firebase Admin), and a separate React/Vite/Capacitor web prototype at the repo root (`../src`, `../server.ts`) that is not part of the Flutter build.

CI (`../.github/workflows/flutter-build.yml`, Flutter 3.44.4, Java 17) runs `flutter pub get` → `flutter analyze` → `flutter test` → `flutter build apk --debug --dart-define=DEMO_MODE=true` on pushes/PRs to `main`. It first hydrates missing native scaffolding via `flutter create` and forces Android `minSdk 23` (Firebase requirement), so keep committed `android/` changes compatible with that step. Analyzer excludes `android/ios/web/build`; lint rules enforce `prefer_const_constructors` and `avoid_print`.

Client company names must never reach candidates or colleges. Account deletion is off until `ACCOUNT_DELETION_ENABLED=true` on the backend and retention consent until `RETENTION_APPROVED=true` (both approved on 28 December 2026; set in Render).

Further docs: `docs/admin-dashboard.md` (admin portal + Firebase setup), `docs/account-deletion.md`, `docs/fcm-integration.md`.

## Architecture

### Demo vs. Production

`lib/core/config/app_config.dart` reads all configuration at compile time. `DEMO_MODE` defaults to true in debug builds and to false in release builds; true swaps every service adapter for a local implementation backed by `DemoDatabase` — a `SharedPreferences` store keyed `voltare_demo_database_v1`. No network calls are made in demo mode.

Demo credentials (blocked in production):

| Role          | Email                     | Password         |
|---------------|---------------------------|------------------|
| Candidate     | candidate@voltare.example | Voltare@Demo2026 |
| College Admin | college@voltare.example   | Voltare@Demo2026 |
| Recruiter     | recruiter@voltare.example | Voltare@Demo2026 |
| Super Admin   | admin@voltare.example     | Voltare@Demo2026 |

Demo OTP: `123456`

### Adapter Pattern

All backend integration is behind interfaces defined in `lib/services/adapters/service_interfaces.dart`. Two concrete sets exist:

- `lib/services/adapters/demo_adapters.dart` — local `DemoDatabase` implementations
- `lib/services/adapters/production_adapters.dart` — Firebase Auth, Dio HTTP (files go through the backend)

Riverpod providers in `lib/providers/voltare_providers.dart` inject the correct set based on `AppConfig.demoMode`. Never call Firebase or backend APIs directly — always go through the adapter.

### State Management (Riverpod)

Data flow: notifiers → `VoltareRepository` (`lib/services/voltare_repository.dart`, built in `voltareRepositoryProvider` from the adapters) → adapters. The production admin portal is the exception: `AdminService` (`lib/services/admin_service.dart`) talks to the backend directly over the shared Dio client, because all admin authorization happens server-side. The client never grants roles or touches Firestore profiles itself; `firestore.rules` denies everything by default.

`lib/providers/voltare_providers.dart` (~945 lines) contains all providers:

- **`authProvider`** (`StateNotifier<AuthSessionState>`): full auth lifecycle — sign-in, OTP, registration, session restore, FCM token sync. Owns the `splashCompleted` flag which the router uses as a navigation gate.
- **`voltareDataProvider`** (`StateNotifier<VoltareDataState>`): jobs, applications, colleges, students, campus drives, notifications. Refreshes automatically when auth changes.
- Service adapter providers: `authAdapterProvider`, `jobsAdapterProvider`, `resumeAdapterProvider`, `backupAdapterProvider`, `filloutAdapterProvider`, `pushAdapterProvider`.

### Candidate ID and VCI

Teable builds the Unique ID with a formula: `Year-Type-Cycle-Degree-Department-last four of the registration number` (department since 28 December 2026, earlier specialization; if the formula changes again, update `../backend/src/services/identity.js` and `../backend/test/e2e/teable-schema.fixture.json`). App sign-ups use type `IND` and need every answer in `lib/widgets/candidate_details_form.dart`. Accounts without them, including Google sign-ins, have `detailsRequired` and the router keeps them on `/candidate/details`. The ID is issued after the email is verified; if it is taken, a free number replaces the last four. An ID that changes on the same Teable record is followed (`candidateIdHistory`), never treated as a conflict. VCI reports match by Unique ID only, never by email; the report's E-mail must also equal the candidate's. The Teable box "VCI Release to Production" releases and withdraws reports (`../backend/src/services/vciRelease.js`, `docs/admin-dashboard.md`).

`GET /api/vci` statuses: `verify_email`, `details_required`, `id_review`, `pending`, `unavailable`, `available`. All but the last are shown by `lib/screens/vci_progress.dart`.

Admin routes need an entry in `../backend/src/services/adminAccess.js` (module and action per level); buttons use `adminCan(ref, module, action)`.

One session per account: a sign-in elsewhere ends this one (`SESSION_REPLACED`). Every new Firebase sign-in must go through `_newSignIn`, which clears the old session ID.

Admin actions are logged with `writeActivity` (`../backend/src/services/adminStore.js`); pass `facts` and `changes` so the Activity Log can show what happened.

### Navigation (GoRouter)

`lib/router/app_router.dart` — declarative routing with role-based redirect guards. The router has a `refreshListenable` on `authProvider` so redirects re-run on every auth state change.

Guards enforce:
- Unauthenticated → `/auth`
- Splash not complete or session restoring → `/splash`
- Mobile user at `/admin` → `/admin-unavailable`
- Role isolation across `/candidate`, `/college`, `/recruiter`, `/admin`

### HTTP Client

`lib/services/dio_client.dart` — base URL from `API_BASE_URL` dart-define, falls back to `http://localhost:3000`. A Dio interceptor calls `FirebaseAuth.instance.currentUser?.getIdToken()` on every request, injecting a fresh Bearer token automatically.

### Theme

`lib/core/theme/voltare_theme.dart`:
- **`VoltareTheme.brandSerif()`** — Cormorant Garamond (serif branding)
- **`VoltareTheme.bodySans()`** — Plus Jakarta Sans (body / UI)
- Use `GoogleFonts.cormorantSc()` directly when Cormorant SC (small caps) is needed

Primary colour: maroon `#74182A`. Background: cream `#F8F4F0`.

### Connecting a Physical Android Phone to the Local Backend

1. Run the backend: `cd backend && node src/server.js` (binds `0.0.0.0:3000`)
2. Find your PC's LAN IP: run `ipconfig` on Windows, look for IPv4 Address
3. Allow port 3000 through Windows Firewall (run as Administrator):
   ```cmd
   netsh advfirewall firewall add rule name="Voltare Dev" dir=in action=allow protocol=TCP localport=3000
   ```
4. Phone and PC must be on the same Wi-Fi network
5. Pass the LAN IP as `API_BASE_URL` in the `flutter run` command above
6. If the Android manifest has `usesCleartextTraffic="false"`, use `ngrok http 3000` instead and pass the HTTPS URL

### Testing Conventions

Standard test setup:

```dart
setUpAll(() {
  GoogleFonts.config.allowRuntimeFetching = false;
  VoltareTheme.useSystemFontsForTest = true;
});
setUp(() async {
  SharedPreferences.setMockInitialValues({});
  await DemoDatabase.instance.resetToSeed();
});
```

Widget tests are sized to 360×740 to verify narrow-phone layout.
