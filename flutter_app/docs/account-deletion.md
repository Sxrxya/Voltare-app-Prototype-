# Account deletion and data handling

> **Release blocker: retention period not decided.** VOLTARE has not decided how
> long applications and assessment reports are kept. Until then deletion in the
> app stays off. Do not state a period, or say these records are deleted, in the
> app, the Privacy Policy, the Play Console or on the website.

## The switch

`ACCOUNT_DELETION_ENABLED` on the backend is off unless it is exactly `true`.
While it is off, the server refuses every deletion request and the app offers
**Contact Administrator** instead. Turning it on needs no new app version.

Before turning it on:

1. Decide the retention period, and who removes the records when it ends.
2. Put the same answer in the Privacy Policy, `web/account-deletion.html`, the
   deletion dialog in the app and the Play Console data safety form.
3. Check whether the Teable token may delete App Accounts rows.

## What happens to each record

Nothing below marked **kept** has an end date, and nothing removes it
automatically.

| Where | Record | On deletion |
|---|---|---|
| Firebase Authentication | Sign-in | Deleted |
| Firestore | Profile, session, notifications, device tokens, application receipts, VCI requests and releases, feedback, ID reservations | Deleted |
| Teable, App Accounts | Row with photo and the resume saved in the app | Deleted; listed for the administrator if the token may not delete |
| Teable, Candidate | Personal and education details, candidate ID | **Kept** |
| Teable, Applications | Applications, their stages and results, and the resume sent with each | **Kept** |
| Teable, VCI_Report | Assessment scores and reports | **Kept** |
| Firestore, `confirmedPlacements` and `voltareReapplications` | Decisions linked to Teable record IDs | **Kept** |
| Firestore, `accountDeletions` | Account ID, role, candidate ID, Teable record IDs, dates | **Kept** |
| Firestore, `adminActivityLogs` and `securityAuditLogs` | Who did what. Entries from before the deletion can contain the person's name | **Kept** |

Teable's own trash, record history and backups, and the Render logs, are outside
the app and were not checked.

## How it works when it is on

- Candidates, colleges and recruiters delete their own account under **Profile →
  Delete Account**, or on the status page of a college that is not approved. It
  needs a sign-in from the last ten minutes. The Super Admin cannot use it.
- A deleted candidate with a Teable record appears under **Needs Your Action →
  Deleted accounts with records left**. The administrator records what was done
  with the rows; the app never deletes them.
- When a college officer leaves, open rosters move to a colleague at the same
  college. If there is none, the students are unassigned.
- An interrupted deletion can be repeated: the sign-in is removed last.
