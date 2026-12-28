# Account deletion and data handling

Candidates, colleges and recruiters delete their own account in the app
(**Profile → Delete Account**, or on the status page of a college that is not
approved). It needs a sign-in from the last ten minutes, so the app asks for the
password or Google again. The Super Admin account cannot be deleted this way.

The public page for the Play Console is `web/account-deletion.html`. It is live
at `https://voltare-app.web.app/account-deletion.html` after the next Hosting
deploy.

| Where | Deleted | Kept |
|---|---|---|
| Firebase Authentication | The sign-in | |
| Firestore | Profile, session, notifications, device tokens, application receipts, VCI requests and releases, feedback, ID reservations | `accountDeletions/{uid}` (role, candidate ID, record IDs, dates), activity and security logs |
| Teable, App Accounts | The row, with photo and saved resume | |
| Teable, Candidate, Applications, VCI_Report | | Everything: shared business records |

- A deleted candidate with a Teable record appears under **Needs Your Action →
  Deleted accounts with records left**. The administrator records whether those
  rows were kept or removed. The app never deletes them by itself.
- If the Teable token may not delete records, the App Accounts row is listed
  there too and has to be deleted by hand.
- When a college officer leaves, open rosters move to a colleague at the same
  college. If there is none, the students are unassigned.
- An interrupted deletion can be repeated: the sign-in is removed last.

**To decide:** how long recruitment records are kept after a deletion. The
Privacy Policy and the Play Console data safety form must say the same.
