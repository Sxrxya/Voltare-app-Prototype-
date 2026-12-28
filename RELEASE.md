# VOLTARE release checklist

The release branch starts from 87c4cdf. The original working directory, local .env, and Android configuration remain separate. Review changes before merging. Do not copy credentials into the repository.

## Runtime and hosting

1. Use the existing Render web service with root backend, npm ci --omit=dev and node src/server.js. Use Node 24.12+ on the 24.x line. Render provides PORT. The health path is /health.
2. In Render configure NODE_ENV=production, FIREBASE_PROJECT_ID=voltare-app, GOOGLE_APPLICATION_CREDENTIALS=/etc/secrets/firebase-admin.json and mount the service identity as a Render secret file. Confirm access to Auth and Firestore. See backend/.env.example for exact environment names. Use the provisioned ADMIN_UIDS and ADMIN_EMAILS. Only include localhost in ALLOWED_ORIGINS during local QA. The production browser origins are https://voltare-app.web.app and https://voltare-app.firebaseapp.com. Verify privileged MFA end to end before relying on the admin portal. The admin sign-in screen supports an enrolled TOTP authenticator. Verify it using a test admin. The web login path is /#/admin/login. The two Firebase Hosting origins are included for voltare-app. Any email address can register a college; verification and Super Admin approval are always required. COLLEGE_ALLOWED_DOMAINS only marks domains as academic for the reviewer.
3. Check Wix Jobswebsite read, insert, update and delete rights plus Teable read and write scope for app_accounts, Candidate, Applications, Roles and VCI_Report (completing an assessment creates a VCI_Report row). Existing server defaults specify the Roles view. Confirm that direct client Firestore writes are denied. New Firestore documents are written only by the backend.
4. Deploy the reviewed backend first. From flutter_app run flutter build web --release --dart-define-from-file=render.json. Publish build/web with Firebase Hosting for voltare-app using hosting-only deployment. For Android provide the ignored Android Firebase file and production signing setup separately. Do not publish debug credentials.
5. Verify the deployed frontend and backend use the same revision. A 200 health response confirms the process is up. Test authenticated requests separately. Keep the prior web bundle and Render deploy available for rollback. A rollback will not undo data changes.

## Blockers

- **Management approval** of the 12-month retention period, the consent wording
  and the box ticked in advance (needs a legal opinion). Until then leave
  `ACCOUNT_DELETION_ENABLED` and `RETENTION_APPROVED` off in Render. See
  [account deletion](flutter_app/docs/account-deletion.md).
- **Policy pages.** The three `https://www.voltare.in` pages must be approved and
  online. Drafts: `flutter_app/docs/drafts/`. Then set `POLICY_PAGES_PUBLISHED` to `"true"` in `render.json`.
- **Teable token** that may delete rows in all three bases.
- **Play Console account and upload key.** Neither exists yet. See
  [Play Store preparation](flutter_app/docs/play-store.md).

## Android release (Play Store)

1. Put `google-services.json` in `flutter_app/android/app/` (ignored by Git).
2. Agree on the upload key and who keeps it. If the app already exists in the Play
   Console, use the key registered there; a new one is rejected. Create
   `flutter_app/android/key.properties` with `storeFile`, `storePassword`,
   `keyAlias` and `keyPassword`. Never commit either file.
3. Add the SHA-1 and SHA-256 of the upload key **and** of the Play App Signing key
   to the Android app in Firebase, or Google sign-in fails in the Play version.
4. Set `POLICY_PAGES_PUBLISHED` to `"true"` in `render.json` once the pages are
   online. The addresses are in the same file. The build warns while it is off.
5. Raise the number after `+` in `pubspec.yaml` for every upload.
6. `flutter build appbundle --release --dart-define-from-file=render.json`
   → `build/app/outputs/bundle/release/app-release.aab`.
7. In the Play Console: privacy policy, data safety form, account deletion address
   (`https://www.voltare.in/account-deletion`), content rating, test
   sign-ins for reviewers, screenshots, and a closed test if the account needs one.

To check that the bundle builds before the key exists, set
`VOLTARE_VERIFY_ONLY=true` in the environment. That file is debug-signed and the
Play Store refuses it.

## Acceptance checks

- Sign in as the designated candidate. Verify profile persistence, resume replacement and download, application history and ID after relogin. Use the designated test job 2026_BD_0007 only after confirming it remains open. Confirm duplicate protection and the shared resume lookup.
- Verified existing candidates are resolved by email, then bound to a Firebase UID and Teable record ID. The visible ID is pinned in userProfiles. For a new record the Super Admin enters recruitment year, Teable candidate type code, cycle, degree, optional specialization and roll number in Recruitment > VCI. The service reserves the predicted ID, rechecks the formula value, and refuses ambiguous IDs. A verified primary email can own multiple rows. The existing binding wins, otherwise a complete ID on the earliest record wins. History includes linked rows sharing that email. The API never deletes or merges the source rows. Incomplete IDs, conflicting UID ownership and cross-email collisions require data-owner review. Test first with a designated identity. Formula changes outside the app can require manual review.
- Verify an unreleased VCI stays hidden. Check released scores and the review action three calendar months from vciReleasedAt. For older reports the fallback uses the evaluation date or Teable createdTime. Admin can supply a missing date. Completing a review starts another three-month interval. Withdrawing and releasing again creates a new release.
- Check a pending college cannot see protected data. Approve the college and assign a test candidate through the college detail panel. Confirm a second college cannot see the student. Membership is based on approved Firestore institutionId. Published VCI averages show sample sizes. Test roster latency with a representative cohort before rollout. The implementation reads linked records per student and may time out for large rosters.
- Confirm placement only for an application whose Round 2 Result is Selected. Selection alone is not placement. The college filter includes confirmed placements. Admin can withdraw a placement.
- In APP, blogs table tblaMUYwqZsneaXslMn and view viw3a5UAbOysWb4gMeB use Label (single line title), Body (long text), URL (optional single line Voltare Substack article), Published (checkbox), Published At (ISO date stored as single line text). Keep field creation disabled. Firestore stores posts until the fields are available. Check for seven or more external articles if the public feed is available. New Substack posts appear by themselves; check that the newest one shows in Career Reads. Check admin rejection requires a reason. Use a disposable Wix listing and corresponding open Teable role to verify create, edit, delete and the Firestore backup. Removing a Wix listing leaves the Teable role and application history intact. Close the role separately if it should stop accepting applications.
- Reconcile Wix job IDs 2026_DM_0002, 2026_MR_0003 and 2026_HR_0001 with missing Teable matches. Check ineligible 2026_DM_0001 and 2026_IT_0051. Recheck current status before any edits.

## Score mapping

Use the full precision stored in Teable. Core is the sum of Professionalism, Communication, Reasoning, Aptitude and Leadership. Assessment converts the stored mark out of 40 to 50. Aggregate sums core and converted assessment. Profile composite doubles the sum of Skills, Academic, Projects, Experience and Role Fit. The November 2026 mark allocation defines Final Score as raw assessment out of 40 plus 0.6 times the sum of the ten dimensions. Use Teable Final Score when inputs are missing. The display aggregate is a separate PDF metric. The web admin can review internal application notes and explicitly publish feedback for the linked report. Never include internal notes or recruiter identity in the candidate response.
