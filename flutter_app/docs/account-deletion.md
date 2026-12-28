# Account deletion and data handling

> **Approved, not switched on yet.** The owner reported approval of deletion and
> 12-month retention on 28 December 2026. It starts when the settings below are
> set in Render. The three policy pages are not online yet.

## Switches (backend)

| Setting | Default | Meaning |
|---|---|---|
| `ACCOUNT_DELETION_ENABLED` | `false` | People can delete their account in the app. While off, the server refuses and the app offers **Contact Administrator** |
| `RETENTION_APPROVED` | `false` | People with recruitment records are asked whether these may be kept |
| `RETENTION_MONTHS` | `12` | The approved period |
| `RETENTION_CONSENT_PRESELECTED` | `true` | Whether the box is ticked in advance |
| `RETENTION_POLICY_VERSION` | `draft` | Name of the approved text, stored with each consent. Change it whenever the text or period changes |

None of them needs a new app version. With deletion on and retention not
approved, nobody is asked and the records of everyone who leaves are due for
erasure.

**For management and a lawyer:** a box ticked in advance may not count as valid
consent. India's DPDP Act asks for a "clear affirmative action", and the GDPR does
not accept pre-ticked boxes. If it is not valid, the records kept because of it
should not have been kept. Setting `RETENTION_CONSENT_PRESELECTED=false` leaves
the box empty. Each consent records whether its box was ticked in advance.

## What the person sees

**Profile → Delete Account**, or the status page of a college that is not
approved. It needs a sign-in from the last ten minutes. The account is deleted
whatever they choose about retention. The Super Admin account cannot be deleted.

- **Box ticked:** recruitment records are kept until the date shown. They withdraw
  by writing to connect@voltare.in.
- **Box empty, or not asked:** an administrator is asked to erase the records.

## What happens to each record

| Where | Record | When the account is deleted | When the records are erased |
|---|---|---|---|
| Firebase Authentication | Sign-in | Deleted | |
| Firestore | Profile, session, notifications, device tokens, application receipts, VCI requests and releases, feedback, ID reservations | Deleted | |
| Teable, app_accounts | Row with photo and saved resume | Deleted (goes to the trash) | |
| Teable, Master Candidate Table | Personal details, resume and ROE attachments | Follows the choice | Deleted |
| Teable, Applications | Applications, stages, remarks | Follows the choice | Deleted |
| Teable, VCI_Report, Assessment Test, Interview Assessment | Scores, matched by candidate ID | Follows the choice | Deleted. Left for a person when two candidates share the ID or the ID is incomplete |
| Teable, AI Screening Tests | Rows that name the candidate or application record | Follows the choice | Deleted |
| Teable, ROE Inbox | Signed documents with the person's email | Stay | Listed; a person decides, because they may have to be kept by law |
| Teable, AI Audit Log | AI output, with a free-text candidate reference | Stays | **Not found by the app.** Look for the person by hand |
| Firestore, `confirmedPlacements`, `voltareReapplications` | Decisions about the applications | Follow the choice | Deleted |
| Firestore, `adminActivityLogs` | Who did what | Stays, without the person's name | Stays, without names |
| Firestore, `securityAuditLogs` | Account ID, action, time | Stays | Stays |
| Firestore, `accountDeletions` | Consent, dates, record IDs | Kept | Record IDs and candidate ID removed; the consent and dates stay as proof |
| Firebase Storage | The app no longer writes to it | Not checked | Look once in the console for an old `resumes/` folder |

Candidate records are found through the account's link or its verified primary
email address. A record that only has the address as secondary email is not found.

Outside the app and not covered: Teable's record history, backups and attachment
files after the trash is emptied (ask Teable), the server's own log files on
Render, email, exports and copies people made.

## For the Super Admin: Data Retention

Only the Super Admin sees this page. Nothing is erased automatically: when a
period ends, consent is withdrawn or was refused, the account appears under
**Needs Your Action**.

1. **Withdrawal.** Search for the person's email address and choose **Record
   withdrawal of consent**. The records are then due at once.
2. **Erase.** The page shows the person and how many rows will go. Until the
   consent ends the server refuses. If the person has an account again, their
   records are left alone.
3. **Postpone** for 30 days with a legal reason. It comes back by itself.
4. **Finish by hand.** Empty the listed rows from the Teable trash, decide about
   the listed rows, look in the AI Audit Log, and confirm.

Every step is written to the Activity Log and the security log. If the Teable
token may not delete, the rows are listed and the request stays open.

## Before switching it on

1. Management approves the period, the wording and the ticked box.
2. The Privacy Policy, Terms and account deletion pages are online and say the
   same. Drafts and open questions: `docs/drafts/README.md`.
3. The Teable token used in Render may delete rows in all three bases. The local
   token could on 28 December 2026; check that Render uses the same one.
4. Set `RETENTION_POLICY_VERSION` and `RETENTION_APPROVED=true`, then
   `ACCOUNT_DELETION_ENABLED=true`, and delete a test account from start to end.
