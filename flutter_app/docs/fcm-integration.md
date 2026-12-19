# Firebase Cloud Messaging

The Android FCM client is enabled only in production mode. Demo mode continues
to use the simulated push adapter.

## Android setup

The Android Firebase file must describe project `voltare-app` and package
`com.voltare.app`. Enable Firebase Cloud Messaging in the Firebase Console and
install an Android build created with `DEMO_MODE=false`. Android 13 and later
will prompt for notification permission once; after a denial, Voltare directs
the user to Android app notification settings rather than repeatedly prompting.
Firebase Cloud Messaging is available on the Spark plan; no Cloud Functions or
paid notification provider is used by this client.

Send a Firebase Console test message to the device's FCM token. Notification
messages are displayed by Android while Voltare is backgrounded; in the
foreground, Voltare displays them through its local notification channel.
Data-only messages need `title` and/or `body` fields to display, and should use
high priority if immediate background delivery is required.

## Notification payload

Use the FCM notification title/body for display, and include string-valued data
fields for routing:

```json
{
  "type": "NEW_JOB",
  "recordId": "job-record-id",
  "route": "/jobs/job-record-id"
}
```

Supported `type` defaults are `NEW_JOB`/`JOB_OPPORTUNITY`,
`APPLICATION_STATUS`, `INTERVIEW_SCHEDULED`, `INTERVIEW_REMINDER`,
`PLACEMENT_ANNOUNCEMENT`, and `ADMIN_ANNOUNCEMENT`. Explicit routes are
restricted to known in-app routes and checked against the signed-in user's
role. Unknown, external, malformed, or unauthorized routes are ignored.

## Backend token registration is not wired

No token-registration endpoint exists in this workspace. The Android client
obtains the FCM token and exposes token refresh events through
`PushNotificationAdapter.onTokenRefresh`, but it does not send tokens to an
invented route. The backend must implement authenticated registration and
removal before server-targeted notifications can be sent.

The Dart-side interface is `FcmTokenRegistrationClient`. A possible backend
contract (proposal only; no client calls it) is:

- `PUT /api/device-tokens` with `{ "token": "...", "platform": "android" }`
- Return `200 { "ok": true }` only after successful storage; use `401` for an
  unauthenticated request and `400` for invalid input.
- `DELETE /api/device-tokens` with `{ "token": "..." }` when the user signs out
  or removes a device; return `204` after successful removal.
- Require the existing authenticated bearer token and associate tokens with
  the authenticated user; make registration idempotent and handle token
  rotation.
- Return a success response only after the token is stored. Send notifications
  from the backend using Firebase Admin SDK. Keep service-account credentials
  out of the Flutter app.

The exact paths and payload should be aligned with the Python backend before
implementing a concrete `FcmTokenRegistrationClient`.

## Manual Android test

1. Enable Cloud Messaging for `voltare-app` in Firebase Console.
2. Connect an Android device, then run:

   ```powershell
   flutter run -d DEVICE_ID --dart-define=DEMO_MODE=false
   ```

3. Allow notifications when prompted. In a debug build, copy the FCM
   registration token from the debug console; do not share it.
4. Send a test notification from Firebase Console while the app is foregrounded,
   backgrounded, and terminated. Verify display and tap routing for a candidate
   route. Also deny permission once and verify the settings guidance in the
   in-app Notifications sheet.
5. Authentication still uses the existing Firebase Auth and Google Sign-In
   paths; verify those separately on the device.

Web Push is intentionally not enabled; it requires a VAPID public key and
separate browser permission setup.
