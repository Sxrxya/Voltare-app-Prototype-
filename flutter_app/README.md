# VOLTARE Mobile App (`flutter_app/`)

> Start with the [main README](../README.md) for setup, routes, testing and release steps. This page covers the app itself.

Genuine native **Flutter & Dart** implementation of **VOLTARE — Talent, Elevated** targeting Android first (`VOLTARE_Demo_v1.0.0.apk`), with manual workflow support for iOS and Flutter Web.

---

## Architecture & Tech Stack
- **Framework**: Flutter & Dart (`>=3.4.0`)
- **State Management**: Riverpod (`flutter_riverpod`)
- **Navigation**: GoRouter (`go_router`) with role isolation guards & Android `PopScope` back handling
- **Networking**: Dio (`dio`) with Bearer token injection
- **Local Demo Persistence**: Shared on-device persistent storage (`SharedPreferences`) shared across Candidate, College, Recruiter, and Super Admin portals
- **Production Integration Adapters**: Dedicated service contracts for Firebase Authentication, Firebase Storage, Wix CMS (`Jobswebsite`), Teable backup sync, Fillout HTTPS forms, and FCM Push Notifications

---

## Demo Mode Credentials (`DEMO_MODE=true`)

The demo build works **100% offline** with persistent local storage. Jobs, applications, hiring stages, college verifications, and student records created in one role immediately reflect across all other roles and survive app restarts.

| Role | Email | Password | Portal Scope |
|---|---|---|---|
| **Super Admin** | `admin@voltare.example` | `Voltare@Demo2026` | Jobs CMS, applications pipeline, college approvals, backup logs |
| **Recruiter** | `recruiter@voltare.example` | `Voltare@Demo2026` | Requisitions, candidate stage progression, campus drives |
| **Candidate** | `candidate@voltare.example` | `Voltare@Demo2026` | Job feed, Voltare Vitae resume vault, VCI report, application tracker |
| **College Admin** | `college@voltare.example` | `Voltare@Demo2026` | Student roster CRUD, department placement reports, CSV export |

- **Demo Phone OTP**: **`123456`** (available exclusively when `DEMO_MODE=true`; blocked in production builds).
- **1-Tap Demo Access**: Available directly on the login screen for management walkthroughs.

---

## Building & Downloading `VOLTARE_Demo_v1.0.0.apk`

GitHub Actions (`.github/workflows/flutter-build.yml`) builds and verifies the Android APK automatically on every push to `main`/`master`:

1. Push / sync the project from Google AI Studio to your GitHub repository (`main` branch).
2. Open the **Actions** tab on GitHub and select the **VOLTARE Android APK Build** workflow run.
3. The workflow runs:
   - `flutter pub get`
   - `flutter analyze`
   - `flutter test`
   - `flutter build apk --debug --dart-define=DEMO_MODE=true`
4. Download **`VOLTARE_Demo_v1.0.0.apk`** from the run's **Artifacts** section, transfer/open on an Android smartphone, and install.

> **Note on iOS & Web**: Both targets remain supported in the workflow via manual **Run workflow (`workflow_dispatch`)** toggles (`build_ios`, `build_web`) so routine pushes stay focused on Android delivery.

---

## Android Quality & Security Hardening Checklist
- **Minimal Permissions**: `android/app/src/main/AndroidManifest.xml` declares only `android.permission.INTERNET` with `android:usesCleartextTraffic="false"` and Android 11+ `<queries>` for HTTPS Fillout links.
- **Android Back Navigation (`PopScope`)**: Back presses on secondary portal tabs return to tab `0`, back presses on Auth sub-screens (Sign Up, Partner Onboarding, Forgot Password, OTP) return to Login, and back presses on the Application Submitted screen return cleanly to Candidate Applications.
- **Responsive Narrow-Screen Safety**: Verified via widget tests at `360×740` across Candidate, College, and Admin dashboards with expanded dropdowns, wrapping action buttons, and bounded KPI grid heights.

---

## Connecting Real Production APIs (`DEMO_MODE=false`)

Production builds strictly disable `@voltare.example` demo logins, fixed OTP `123456`, and simulated adapters.

1. Copy `flutter_app/.env.example` and configure your secure backend server (`API_BASE_URL`) holding Wix CMS, Teable API keys, and Firebase Admin credentials:
   - `WIX_JOBS_COLLECTION=Jobswebsite`
   - `TEABLE_BASE_URL=https://app.teable.io`
   - `FILLOUT_ALLOWED_DOMAINS=forms.fillout.com,voltare.in,www.voltare.in`
2. Place native Firebase configs:
   - Android: `flutter_app/android/app/google-services.json`
   - iOS: `flutter_app/ios/Runner/GoogleService-Info.plist`
3. Configure GitHub Repository Secrets for signed release App Bundles:
   - `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_ALIAS`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD`, `VOLTARE_API_BASE_URL`
4. Run a local production release build:
   ```bash
   cd flutter_app
   flutter pub get
   flutter analyze
   flutter test
   flutter build appbundle --release \
     --dart-define=DEMO_MODE=false \
     --dart-define=API_BASE_URL=https://api.yourdomain.com
   ```
