# Production admin dashboard

The admin portal is available at `/admin/login` on Flutter Web only. It uses
Firebase Authentication for sign-in and the Voltare backend for all
administrator authorization and account-management operations. The Flutter
client cannot grant itself an admin role or read/write Firestore profiles
directly.

## Firebase setup

1. In Firebase project `voltare-app`, enable the Authentication providers used
   by the admin accounts. Admin sign-in currently uses Email/Password; the
   email must be verified when authorization is based on `ADMIN_EMAILS`.
2. Enable Cloud Firestore.
3. From `flutter_app`, deploy the default-deny rules:

   ```powershell
   firebase deploy --only firestore:rules --project voltare-app
   ```

   The backend uses the Firebase Admin SDK, which accesses Firestore regardless
   of client security rules. Do not loosen the rules to enable dashboard access.

## Backend configuration

Copy `backend/.env.example` to `backend/.env` for local development and set:

- `WIX_API_KEY` and `WIX_SITE_ID`, which the existing backend startup validation
  still requires for its read-only jobs endpoint.
- `FIREBASE_PROJECT_ID=voltare-app`
- `ADMIN_EMAILS` to a comma-separated list of administrator email addresses.
  Allowlisted email addresses must be verified in Firebase Authentication.
- `ALLOWED_ORIGINS` to the exact deployed web origin(s), including scheme and
  port when applicable, with no trailing path. Include the local Flutter web
  origin only for local development.
- `FIREBASE_PROFILE_COLLECTION=userProfiles` and
  `ADMIN_ACTIVITY_COLLECTION=adminActivityLogs`, unless using other collection
  names consistently across deployments.
- Firebase Admin credentials using Application Default Credentials or the
  server-only `GOOGLE_APPLICATION_CREDENTIALS`, or `FIREBASE_CLIENT_EMAIL` and
  `FIREBASE_PRIVATE_KEY`.

Grant the backend service identity only the Firebase Authentication
administration and Firestore permissions it needs. Never put a service-account
key in Flutter assets, web builds, `.env` files shipped to clients, or source
control. The API checks Firebase ID-token revocation and requires an approved
browser origin for admin routes. CORS configuration alone is not authorization.

## Web build and deployment

Build Flutter Web with production mode and the deployed backend URL:

```powershell
flutter build web --release --dart-define=DEMO_MODE=false --dart-define=API_BASE_URL=https://YOUR_BACKEND_HOST
```

Set Firebase web options through the project's existing Firebase configuration
before deployment, and add the deployed web hostname to Firebase Authentication
authorized domains. Deploy the backend with the environment variables above.
Do not expose backend service credentials in `--dart-define` values.

## Roles and existing accounts

- There is no admin self-registration. Create admin users through Firebase
  Authentication, verify their email, then add their address to the backend's
  `ADMIN_EMAILS`; alternatively, set trusted Firebase custom admin claims using
  a protected server-side process.
- Never accept or set admin claims from a Flutter client. The backend derives
  roles from verified Firebase identity, trusted custom claims, and its
  server-side allowlists.
- Existing Firebase Auth users without a `userProfiles/{uid}` document are
  displayed as candidates by default. Recruiters can be recognized by a
  trusted recruiter claim, `RECRUITER_EMAILS`, or an existing recruiter
  profile. College accounts need a `role: "college"` profile and an explicit
  `collegeApprovalStatus` value.
- Before enabling the portal for existing users, back up and migrate legacy
  profile data into `userProfiles/{uid}`. Preserve each Firebase UID and map
  only verified fields such as `fullName`, `phone`, `collegeName`,
  `department`, `graduationYear`, `companyName`, and
  `representativeDesignation`. Set college approval deliberately; missing
  approval defaults to `pending`.
- Account deletion removes the Firebase Authentication account and its
  `userProfiles` document only. It does not cascade to other databases or
  external services.

## College approval

A registered college is `pending` and sees "Review pending"; it appears under
College Approvals. Only `PATCH /api/admin/colleges/:uid/approval` changes the
status, on the college's Firestore profile. Rejection needs a reason, which the
college sees with a form to correct its details and return to `pending`
(`POST /api/profile/college-resubmit`). College data routes check the saved
status on every request, so approval or withdrawal applies without a new sign-in.

## Current scope

Candidate and recruiter account management and college approvals are backed by
Firebase Authentication and Firestore. Wix job management remains read-only:
create, edit, delete, and active-status changes are disabled until the actual
`Jobswebsite` CMS schema and server-side write requirements are confirmed.
