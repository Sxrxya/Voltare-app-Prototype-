# VOLTARE — Talent, Elevated (Flutter Cross-Platform & Web Preview)

Repository: `https://github.com/Sxrxya/APP`

This workspace contains:
- **`flutter_app/`** — The full **Flutter & Dart** cross-platform mobile and web application (`Riverpod`, `GoRouter`, `Dio`, Firebase/Wix/Teable/Fillout service adapters, persistent Demo Mode database, and unit/widget tests).
- **`.github/workflows/build-mobile-apps.yml`** — Automated Flutter CI/CD pipeline (`flutter pub get`, `flutter analyze`, `flutter test`, Debug Android APK, Release Android AAB when signed, Flutter Web, and macOS iOS build).
- **`src/` & `server.ts`** — Companion browser preview for Google AI Studio.

## Download the Android APK & iOS Build via GitHub Actions

1. Click **Save to GitHub** in AI Studio and push to `https://github.com/Sxrxya/APP`.
2. Open **Actions** in your GitHub repository and select the latest **Build Cross-Platform Flutter Apps (Android, iOS, Web)** workflow run.
3. Download from **Artifacts**:
   - **`VOLTARE-Demo-Android-APK`** → install **`VOLTARE-Demo.apk`** directly on Android.
   - **`VOLTARE-Demo-iOS-IPA`** → unsigned iOS package built on macOS runner (or **`VOLTARE-Release-iOS-IPA`** when Apple signing secrets are configured).
   - **`VOLTARE-Demo-Web`** → compiled Flutter Web bundle.

## Demo Accounts (`DEMO_MODE=true`)

| Role | Email | Password |
|---|---|---|
| Super Admin | `admin@voltare.example` | `Voltare@Demo2026` |
| Recruiter | `recruiter@voltare.example` | `Voltare@Demo2026` |
| Candidate | `candidate@voltare.example` | `Voltare@Demo2026` |
| College Admin | `college@voltare.example` | `Voltare@Demo2026` |

Demo Phone OTP: **`123456`** (automatically disabled when `DEMO_MODE=false`).
