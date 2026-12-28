# Play Store preparation

What can be prepared without a Play Console account. Check each answer against the
approved Privacy Policy before submitting it.

## App

| | |
|---|---|
| Package name | `com.voltare.app` (cannot change after the first upload) |
| Contact | connect@voltare.in |
| Privacy Policy | https://www.voltare.in/privacy-policy (pending) |
| Terms | https://www.voltare.in/terms-of-service (pending) |
| Account deletion | https://www.voltare.in/account-deletion (pending) |
| Permissions | Internet, notifications |
| Ads, purchases | None |

## Account

Register as an **organization** if VOLTARE is a registered company. New personal
accounts must first run a closed test with at least 12 testers for 14 days.

## Data safety form: draft answers

All data is sent over HTTPS. Deletion can be requested in the app and on the web.

| Data | Collected | Why | Required |
|---|---|---|---|
| Name, email address | Yes | Account, applications | Yes |
| Phone number | Yes | Applications | Check in the form |
| User ID | Yes | Account | Yes |
| Photo | Yes | Profile | No |
| Files (resume) | Yes | Applications | To apply |
| Education, applications, assessment results | Yes, as other user content | Recruitment | To apply |
| Device token | Yes | Notifications | No |
| Location, contacts, payments, analytics | No | | |

**Decide with a lawyer:** whether passing candidates to client companies counts
as sharing in this form. It must match the Privacy Policy.

## Upload key

Run this yourself when the account exists, and choose the passwords. Nobody but
VOLTARE should hold them.

```
keytool -genkeypair -v -keystore voltare-upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
keytool -list -v -keystore voltare-upload.jks -alias upload
```

The second command shows the SHA-1 and SHA-256 for Firebase. Keep two copies of
the file and the passwords, outside the repository. Then create
`android/key.properties` (ignored by Git):

```
storeFile=<full path to voltare-upload.jks, with forward slashes>
storePassword=...
keyAlias=upload
keyPassword=...
```

To build on GitHub instead, add the secrets `ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEY_ALIAS`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_PASSWORD` and
`GOOGLE_SERVICES_JSON_BASE64`.

## Also needed

- 512 × 512 icon, 1024 × 500 banner, at least two phone screenshots, short and
  full description.
- Test sign-ins for the reviewers: a candidate and an approved college.
- Content rating and target audience.
