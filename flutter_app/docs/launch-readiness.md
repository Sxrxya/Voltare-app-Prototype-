# Launch readiness, 30 December 2026

**PASS** checked, with evidence. **PENDING** ready, but needs a check or decision.
**BLOCKED** needs something only the owner can provide. **FAIL** known defect.
"Tests" run against emulators and fake services, never against live records.

| # | Item | State | Evidence or what is missing |
|---|---|---|---|
| 1 | VCI fields in Teable | PASS | `E-mail` and `VCI Release to Production` found by field ID. 1,109 emails filled and compared: 0 wrong, 0 other values changed, 0 boxes ticked. Backup taken first. |
| 2 | Verified email and Unique ID match | PASS | End-to-end tests: other email, unverified email, shared ID, incomplete ID and missing candidate are all kept back. |
| 3 | Report after sign-up | PASS | End-to-end test: ticked first, account created later, report appears after verification. |
| 4 | Release from Teable | PASS in tests, PENDING live | Repeated and simultaneous checks give one release and one notification. Not deployed; first real release needs an approved test candidate. |
| 5 | Withdrawal and history | PASS in tests, PENDING live | Clearing the box hides the report and is written to the activity log. |
| 6 | Reports that need correction | PENDING | 1,103 reports cannot be released until Teable is corrected: 1,057 have no candidate with that ID (317 have a suggestion), 35 no email, 8 invalid email, 1 shared, 1 incomplete, 1 blank ID. |
| 7 | Scoring information dialogs | PASS | All ten opened at 360 and 1200 px; band limits tested with decimals. |
| 8 | HR dashboard numbers | PASS | Live read: 4,609 assigned + 758 unassigned = 5,367; selected + rejected + backup = 3,101 completed. |
| 9 | Screener pages | PASS, limited data | Grouped by Teable user ID. Teable has the person and date for only 432 of 3,101 decisions (since 22 December 2026). It has no column for a rejection reason or an assignment date. |
| 10 | Admin access and privacy | PASS | End-to-end tests: module and View Only limits; candidates, colleges and recruiters refused. Live: admin addresses answer 401 without sign-in. |
| 11 | Sign-in and session | PASS in tests, PENDING live | Session tests pass. Nobody has signed in to the live site as part of this check. |
| 12 | Candidate and College regression | PASS | Backend 98 unit and 61 end-to-end; app 140 (demo) and 81 (live mode). `flutter analyze`: no issues. |
| 13 | Android release build | PASS for the test APK, BLOCKED for the store | `flutter build apk --release` succeeds with the live backend address, signed with the debug key. The Play Store bundle (`.aab`) stops on purpose because `android/key.properties` is missing; see 20. |
| 14 | Physical Android phone | PENDING | Not tested on a device: push notification, Google sign-in, resume upload, PDF download. |
| 15 | iOS configuration | BLOCKED | No Xcode project in the repository. The GitHub workflow creates one with bundle ID `com.voltare.voltareApp`, but Firebase expects `com.voltare.app`. Push capability and Google sign-in address are not set. Needs a Mac and an Apple Developer account. |
| 16 | iOS on a device | BLOCKED | Same as 15. |
| 17 | Backend and Hosting health | PASS | `/health` 200, website 200 with `no-cache`. Render's free plan sleeps: a ticked report can then wait until someone opens the app. |
| 18 | Privacy Policy and Terms | PENDING | Drafts in `docs/drafts`. Need approval and a public address. |
| 19 | Account deletion | PENDING | Built and tested, switched off until approved. Google Play and Apple both require it. |
| 20 | Play Store signing | BLOCKED | No upload key and no Play Console account. See [play-store.md](play-store.md). |
| 21 | App Store | BLOCKED | No Apple Developer account. Because the app offers Google sign-in, Apple also asks for an equal private sign-in such as Sign in with Apple; it is not built. |

## Order

1. Approve and deploy this version (backend first, then the website).
2. Release one test candidate's report in Teable, check the notification and the
   VCI tab, clear the box again.
3. Sign in as each role on the live site and on an Android phone.
4. Approve and publish the policies, then switch account deletion on.
5. Create the Play Console account and the upload key.
6. Correct the 1,103 reports in Teable, starting with the 317 suggestions.
