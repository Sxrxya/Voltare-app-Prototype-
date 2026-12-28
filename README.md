# VOLTARE — Talent, Elevated

Recruitment app for candidates, colleges, recruiters and administrators.
Candidates and colleges use the Android app; administrators use the website.

| | |
|---|---|
| Admin website | <https://voltare-app.web.app/#/admin/login> |
| Backend | <https://voltare-app-prototype.onrender.com> (health: `/health`) |
| Repository | <https://github.com/Sxrxya/Voltare-app-Prototype-> |

## How it fits together

```text
Flutter app (Android / web)
        │  Firebase ID token on every request
        ▼
Express backend (Render) ──► Teable     candidates, roles, applications, VCI reports
        │                ──► Wix CMS    job listings
        │                ──► Firestore  profiles, approvals, notifications, audit log
        └────────────────►  Firebase    sign-in and push notifications
```

The app never talks to Teable, Wix or Firestore directly. All keys stay on the
backend, and it checks the person's role again on every request.

| Folder | Contents |
|---|---|
| `flutter_app/` | The app and admin website (Flutter, Riverpod, GoRouter, Dio) |
| `backend/` | The API (Node 20+, Express, firebase-admin) |
| `.github/workflows/flutter-build.yml` | Checks and demo APK on each push to `main` |
| `src/`, `server.ts` | Older React preview; not part of the app |

## Pages

| Route | Who | Page |
|---|---|---|
| `/auth` | Everyone | Sign in and register |
| `/candidate` | Candidate | Home, Jobs, VCI report |
| `/candidate/applications` | Candidate | My Applications |
| `/candidate/profile`, `/candidate/edit-profile` | Candidate | Profile and resume |
| `/candidate/career-reads`, `/candidate/career-reads/:id` | Candidate | Articles |
| `/jobs/:id` | Signed-in users (colleges once approved) | Job details |
| `/college` | College | Review status, then Home, Students, Jobs, Analytics, Profile |
| `/recruiter` | Recruiter | Assigned applications |
| `/admin/login`, `/admin` | Administrator, website only | Admin portal |

Asking for a page that belongs to another role opens your own home page. Direct
links and browser refreshes are kept while the session is restored. The rules
are in `flutter_app/lib/router/app_router.dart`.

## Application status

One row in Teable's Applications table is one candidate applying for one role.

1. The signed-in account is matched to its Teable candidate by verified email
   and then bound to that **candidate record ID**.
2. Only application **record IDs** linked to that candidate are read, and each
   row's own Candidate link is checked again. Names are never used to match.
3. An administrator can set a decision on the website or directly in Teable.
   Both change the same row, so the candidate sees the same result.

| In Teable | Candidate sees |
|---|---|
| The latest round with a result is Rejected | Rejected |
| Round 2 is Selected | Selected |
| Screening or Round 1 is Selected, or the stage is Round 1 / Round 2 | Shortlisted |
| BackUp, or stage Screening without a decision | Under Review |
| No stage or decision yet | Submitted |

"BackUp" itself is never shown to candidates. The status refreshes when My
Applications opens, on pull-down, when the app returns to the front, and every
minute while the page is open. Decisions set on the website also send a
notification that opens My Applications; changes typed into Teable appear on
the next refresh but do not send one.

## College approval

Register with any email → **Awaiting email verification** → verify → **Review
pending** → decision by the Super Admin under **College Approvals**: approve, ask
for information, reject or suspend. The college sees the reason and can answer or
resubmit. Nothing is approved because of an email domain. The backend checks the
status on every request. See [the admin guide](flutter_app/docs/admin-dashboard.md).

## Run it locally

Demo mode needs no backend or accounts:

```bash
cd flutter_app
flutter pub get
flutter run --dart-define=DEMO_MODE=true
```

Demo sign-ins (demo builds only; the live backend rejects them), password `Voltare@Demo2026`, phone code `123456`:
`candidate@voltare.example`, `college@voltare.example`,
`recruiter@voltare.example`, `admin@voltare.example`.

With the real services, copy `backend/.env.example` to `backend/.env`, fill it
in, and then:

```bash
cd backend && npm ci && npm start            # http://localhost:3000
cd flutter_app && flutter run --dart-define=DEMO_MODE=false --dart-define=API_BASE_URL=http://<your-pc-ip>:3000
```

A local backend with real keys changes real records. Never commit `.env`,
service-account files or signing keys.

## Test

```bash
cd backend && npm test             # unit tests
cd backend && npm run test:e2e     # full journeys; needs Java and the Firebase CLI
cd flutter_app && flutter analyze && flutter test
cd flutter_app && flutter test --dart-define=DEMO_MODE=false test/college_approval_access_test.dart test/my_applications_test.dart test/loading_states_test.dart test/native_application_sheet_test.dart
```

The journeys use Firebase emulators and in-memory Teable and Wix, so they never
touch production. They cover decisions made in the app and in Teable, two
candidates with the same name, and pending, rejected and approved colleges.

## Build and release

```bash
cd flutter_app
flutter build apk --release --dart-define-from-file=render.json   # build/app/outputs/flutter-apk/app-release.apk
flutter build web --release --dart-define-from-file=render.json   # build/web
firebase deploy --only hosting --project voltare-app              # admin website
```

- **Pushing to `main` redeploys the live backend on Render.** Deploy the website
  after it, so new pages find their API.
- Phones get app changes only from a new APK.
- Android release builds refuse demo mode, a missing `https` API address and a
  missing `google-services.json`.
- Without a signing key the release APK is debug-signed: fine for testing, not
  for the Play Store. The Play Store bundle (AAB) does not build without the key.
- The APK attached to GitHub Actions runs is a **demo** build.

See [RELEASE.md](RELEASE.md) for the full checklist.

## Troubleshooting

| Problem | Cause |
|---|---|
| First request is slow or returns 502 | The Render service was asleep; try again after a few seconds |
| Admin login is refused | The account needs the admin role and an authenticator app (MFA) |
| A Teable change is not visible | Pull down on My Applications, and check the row's Candidate and Roles links |
| "Link needs review" on an application | The Teable row has no single candidate or role, or the role has no job ID |

## More documentation

- [App details](flutter_app/README.md)
- [Admin portal and Firebase setup](flutter_app/docs/admin-dashboard.md)
- [Account deletion and data handling](flutter_app/docs/account-deletion.md)
- [Play Store preparation](flutter_app/docs/play-store.md)
- [Push notifications](flutter_app/docs/fcm-integration.md)
- [Teable field mapping](backend/docs/recruitment-mapping.md)
