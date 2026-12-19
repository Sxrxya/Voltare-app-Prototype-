# VOLTARE recruitment integration

## Identity and storage

| Store | Base | Table |
|---|---|---|
| App accounts | `bse38Z4EtJctTvvPQcl` | `tbljkkKvmd3BdKTuXA0` |
| Roles | `bseZEIZ4gbevEr6Y4sH` | `tblbZoYPRJX9a974Ksn` |
| Master Candidates | `bseZEIZ4gbevEr6Y4sH` | `tblbUWLPd10UbY025q0` |
| Applications | `bsesUY9Q271AsPSQxd9` | `tblOQzfqKH2JZ30Tbpy` |
| VCI | `bsesUY9Q271AsPSQxd9` | `tblLTbFYqs8BVfQNwtJ` |
| Assessment Test | `bsesUY9Q271AsPSQxd9` | `tblFDlZVwq3TMGQexU8` |
| Interview Assessment | `bsesUY9Q271AsPSQxd9` | `tblLC31YFuMcP3QkbD9` |

Firebase UID belongs to the authentication account. It is stored in the app account text field and is separate from every Teable record ID. Candidate ownership is bound in Firestore using a verified Firebase email that matches exactly one Master Candidate, with a reverse claim preventing a second UID from claiming that record. Applications are read through the Master Candidate's reverse link and checked against the application’s own Candidate link. The computed Candidate Unique ID is used for VCI; the backend requires exactly one matching Candidate and one matching report.

The Wix item ID identifies the clicked listing. Wix `job_id` matches the exact Teable text Job ID after trimming. The role link receives the Teable Roles record ID. The Teable Roles formula `Role_ID` is separate from all three IDs.

## Field mapping

R = read; W = write, subject to server authorization. IDs and field types were confirmed through Teable metadata. Attachments are separate from profile text updates.

| Screen / field | API property | Store / exact field ID | Type / access | Source and validation |
|---|---|---|---|---|
| Profile identity | `id` | App accounts `fldX7y32q8dr4HPAAfo` | Text / R,W server | Firebase UID; app never supplies it |
| Profile email | `email` | App accounts `fldov2TcVudVnoFQM49` | Text / R,W server | Firebase token |
| Profile role | `role` | App accounts `fldmg4aRYhgGGaUWNCO` | Select / R,W server | Teable has candidate, college, recruiter, superAdmin; backend trusts server authorization |
| Profile name | `fullName` | App accounts `fldfZScWlBkwVCyDqLr` | Text / R,W | Nonempty, up to 120 |
| Profile phone | `phone` | App accounts `fldvBpjc7mJ7PD6QXYp` | Text / R,W | Up to 40; preserves formatting |
| Profile college | `collegeName` | App accounts `fldf3Wh3FPvKUrzg5dd` | Text / R,W | Optional, up to 180 |
| Profile department | `department` | App accounts `fldEoZ2DZiwoXNKChGr` | Text / R,W | Optional, up to 120 |
| Profile graduation | `graduationYear` | App accounts `fldZLwNxIYXvjHjxn3N` | Number / R,W | Optional integer, 1980–2040 for profile edits |
| Profile LinkedIn | `linkedinUrl` | App accounts `fldgcsTJaRHcQyWV5Jp` | Text / R,W | Optional, up to 300 |
| Profile skills | `skills` | App accounts `fldcOKbkWFSZ2Jt3P2u` | Long text / R,W | Optional, up to 2,000 in the API |
| Profile avatar | `profilePicUrl` | App accounts `fldWu789uNoSREKR6lw` | Attachment / R,W | Upload or replace via profile API |
| Profile resume | `resumeId`, `resumeName` | App accounts `fldbwY9bQ8eNpnpI6yE` | Attachment / R,W | PDF up to 5 MB. Saved resume ID must belong to the UID |
| VCI release | `released` / `hasCompletedVci` | App accounts `fldiOU0MSQDmCRdSTNO` | Checkbox / R,W admin | Release requires a uniquely matched report |
| Application name | `name` | Master Candidates `fld4fN9oqdDwI0zkRl1` | Text / R,W | Required, trimmed, up to 120 |
| Registration | `registrationNumber` | Master Candidates `fldh0jMSwso4mdpimm8` | Text / R,W | Required. Existing conflicting roll numbers require review |
| Email | Firebase token | Master Candidates `fldYJcE9XsUcYV5nyJQ` | Text / R,W server | Verified, normalized; client cannot write it |
| Application phone | `phone` | Master Candidates `fldDbBOnKYVJRzVeIoC` | Number / R,W | 7–15 digits, strips formatting and loses leading zeroes in this numeric field |
| Application college | `collegeName` | Master Candidates `fldb5RhYbiWnE06XtKd` | Text / R,W | Required, up to 180 |
| Degree | `degree` | Master Candidates `fldRvutafUEBAaPEzaP` | Text / R,W | Required, up to 100; distinct from Department. Existing conflicts require review |
| Master resume | `resume` | Master Candidates `fld7E5bV6im7nC1Iu8i` | Attachment / R,W | Main PDF, or copy an owned app account resume |
| Candidate report key | Internal | Master Candidates `fldw9AAsR5vj14fJJDq` | Formula / R | Computed by Teable from candidate fields |
| Reverse applications | Internal | Master Candidates `fldqfXp36f90lZjpj3y` | Link / R | Teable populates from Applications.Candidate |
| Role title and company | `title`, `company` | Roles `fldnhByP5CIsVJ1Vfoj`, `fldqNjVnafDdl7xcPUp` | Text / R | Require nonblank title; company distinguishes similar roles |
| Role Job ID | `jobId` | Roles `fldJpB3GAcNfJxA2KIK` | Text / R | Compare to Wix `job_id`. Unmatched open roles stay selectable |
| Status | `status` | Roles `fldXhx1a5kyySX0vPwF` | Select / R,W admin | Open or Closed. View `viwQtj42QZMwjHWNWgc` filters Open |
| Other role fields | Internal | Roles availability `fldksYSeJ1PwmSaRMzd`, department `fldRM6tfLbiW5SXSeij`, flag `fldpErg5Ey1nLWicDlZ` | Select, text, checkbox / R | No additional eligibility rules confirmed |
| Preferred Roles 1–3 | `roles.first/second/third` | Applications `fldTHGnf7WgoimKznDD` | Many-to-one link / R,W | One record per accepted choice. Each is written as a single `{id}` object |
| Application owner | Internal | Applications `fldl9TO1q70bMSV2o8k` | Many-to-one link / R,W | Server resolves the Master Candidate and writes a single `{id}` |
| Application ID | `applicationNumber` | Applications `fldmK1cj5kNZN0XuzaE` | Auto number / R | Separate from the Applications record ID |
| Application stage | `stage` | Applications `fldA1oorJmXejYa10gK` | Select / R,W | Screening, Round 1, Round 2. Native submissions start at Screening |
| Decisions | `decision` | Applications `fld6pZElN5DgoTIWAM6`, `fldGyNBNbOqC7ZIts9c`, `fldBj2gdroUrvYLrAza` | Select / R | Use latest available round outcome, then screening decision |
| Legacy Fillout reference | `submissionSource` | Applications `fldIGbv3FHzl7JDFeAY` | Text / R | Native submission never sets a Fillout identifier |
| Application name, email, resume | Display only | Applications `fldL93o9Us7adQ6stsX`, `fldw3QYV88RTG7Ddl3k`, `fldgso6B4Bau7OkCgV0` | Computed lookups / R | Populated through the Candidate relationship |
| VCI join | Internal | VCI `fldUhMjn5z6Qv7M1sLW` | Text / R | Match computed Candidate Unique ID uniquely |
| VCI status and totals | `report` | VCI Report Status `fldmwvfmVngTuxucnz8`, Final `flduxwliRpGPKcKF6qX`, Overall `flddOURWxyRwKCQpY5j`, interview `fldnw9ODhTxsATfZMXY`, screening `fldxf7tOnAjHh2L1tfi`, assessment `fldYyXKBZpSMCccD29i` | Text or number / R | Display actual values. Missing values remain absent |

Application disclaimer acceptance is required in the request and tied to the submission fingerprint. Preference rank is recorded in the backend submission receipt and returned per role. The production Teable schema is unchanged. A replacement Master Candidate PDF is reflected in historical Applications that look up that Candidate’s current resume. Per-role alternate files and immutable snapshots are deferred.

## Verification and rollout

- Local emulator build uses `http://10.0.2.2:3000`. The existing Android debug manifest permits HTTP. The physical-device build requires the deployed HTTPS URL.
- Admin setup accepts `ADMIN_UIDS` or verified `ADMIN_EMAILS`. The Admin web app uses the existing approved-origin guard. For local Chrome use a fixed web port such as 8080 and add its origin to backend `ALLOWED_ORIGINS`.
- Firebase Admin service identity is required for Firestore bindings, cross-instance write guards, privileged APIs and FCM sending. Keep credentials on the server. The backend and Flutter templates already show the applicable settings.
- If Teable does not confirm a create, review the linked Candidate and Applications rows before clearing a stranded `voltarePendingCreates` or `voltareApplicationLocks` document. No automatic retry can safely assume the earlier create failed. Native guards do not coordinate with independent Teable or website writers.
- Native writes do not call the external Fillout POST action. Verify the downstream screening trigger with the owner of that workflow before enabling it for app submissions. No external Fillout API credential is required for native submission.
- Assessment and interview tables link by text Unique ID. No verified assignment or interview schedule fields, transitions or candidate-facing next-action rules were established. Complete those workflows after confirming the external identifiers, scheduling owner and invitation rules.
- Application stage, VCI release and targeted announcements can publish an inbox entry and attempt FCM delivery. External Wix/Teable changes, assessment/interview events, and automatic resume-builder PDF return require separate integrations. Inbox deduplication does not guarantee exactly-once device delivery.
- Confirm the designated test candidate has verified Firebase email. Use only the approved open role for a live test unless an additional test role is authorized. Verify write-token scope against only the designated records.
