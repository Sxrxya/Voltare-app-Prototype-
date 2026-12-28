# Policy page drafts

Drafts for www.voltare.in. **Not approved, not legal advice, not to be published
as they are.** They describe what the app did on 28 December 2026. Everything
highlighted in yellow must be filled in, confirmed or removed.

| File | Page |
|---|---|
| `privacy-policy.html` | https://www.voltare.in/privacy-policy |
| `terms-of-service.html` | https://www.voltare.in/terms-of-service |
| `account-deletion.html` | https://www.voltare.in/account-deletion |

## For management

- Registered company name, address, Grievance Officer, effective date
- What hiring companies receive, and which AI and email providers are used
- Whether a person always reviews an AI result
- Whether candidates are ever charged
- Minimum age: the app does not check it
- How long to keep applications made without an account, signed documents and logs
- Whether date of birth, gender, marks and arrears are all needed

## For the lawyer

- The app hides client names from candidates. Candidates may have a right to know
  who received their data; the draft promises to tell them on request.
- The retention box is ticked in advance; consent may need a clear action.
- After deletion, consent can only be withdrawn by email. Withdrawing should be as
  easy as agreeing.
- The box when applying covers "use for Voltare recruitment". It does not mention
  hiring companies, colleges or AI screening.
- Colleges supply students' email addresses before the students have agreed.
- Transfers outside India, the liability clause and the court.

## Publishing

Put the approved text on public web pages, not in a PDF, and check that they open
without signing in. Then set `POLICY_PAGES_PUBLISHED` to `"true"` in `render.json`
and `RETENTION_POLICY_VERSION` on the server to the version in the Privacy Policy.
