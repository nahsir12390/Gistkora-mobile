# Google authentication

Configure Laravel's existing GOOGLE_CLIENT_IDS with the Web OAuth client ID. Set GOOGLE_PRESENTER_CLIENT_IDS to the Android OAuth client ID. The client secret is unnecessary because Laravel verifies a Google ID token using Google's public signing keys. Keep local configuration out of source control.

On Android, register com.gistkora.gistkora with the signing certificate for each build variant. The local debug SHA-1 is 99:CE:DD:59:54:39:DC:84:78:CF:08:07:D5:34:47:25:10:49:0D:55. Android uses the Web client as GOOGLE_SERVER_CLIENT_ID. The Android registration identifies the package and certificate and is never a substitute for the Web audience. The Flutter plugin initializes once and shows the account picker on explicit sign-in.

For a USB-connected Android device, run the existing local Laravel server on port 8000, then:

```powershell
adb reverse tcp:8000 tcp:8000
flutter run --dart-define-from-file=.env.mobile.local.json
```

Create the ignored .env.mobile.local.json with API_BASE_URL set to http://127.0.0.1:8000/api/v1 and GOOGLE_SERVER_CLIENT_ID set to the Web client ID. The Android emulator can use the debug default http://10.0.2.2:8000/api/v1. Non-debug builds require an HTTPS API URL. Keep MariaDB bound to the local host.

Flutter sends only id_token to POST /api/v1/auth/google. Laravel verifies RS256, issuer, audience, presenter when present, expiry, subject and verified email. It looks up the Google subject and rejects an email-only account collision. The app stores only the returned Sanctum token with Flutter Secure Storage. Restoration checks safety, account and eligibility status. A rejected 401 clears the saved token. A temporary failure leaves it available for retry.

Logout revokes the current server token when reachable, removes the local token, invalidates the local account state and signs out the Google plugin for account switching. If revocation cannot be confirmed, the app reports it. The server token still has its original expiration.

If the account picker closes unexpectedly or Google reports a configuration error, verify the Web server client ID, Android package and SHA-1, the OAuth consent screen and test-user settings, and Google Play Services. For Laravel token rejection, verify the approved audience and presenter and that the server can fetch Google's JWKS.

Production Android signing must replace debug signing before distribution. Register the production and applicable Play App Signing certificates in Google Cloud. iOS requires an iOS OAuth client matching the bundle ID, its reversed client ID URL scheme, and GOOGLE_IOS_CLIENT_ID alongside the Web server client ID. Verify that flow on macOS and an iOS device.

[Official Flutter Google sign-in package](https://pub.dev/packages/google_sign_in)

For a local server that rejects a freshly issued token, compare its UTC clock with the device and a trusted time source. Synchronize Windows Time if there is significant skew. A valid time zone setting alone does not correct an out-of-sync UTC clock.

## Galaxy S21 smoke test

After synchronizing the Windows UTC clock with the device, Google account selection completed and Laravel accepted the ID token over USB ADB reverse. The development database showed one linked Google identity, one user profile, and one Sanctum mobile session. The app opened age confirmation. The submitted declaration created one eligibility event and left the account in review_required, with adult features gated.

The session remained active when the app was reopened. Saving a display name and username completed basic onboarding and opened the eligibility review screen. Signing out removed the server-side Sanctum token. Signing back in with the same Google account restored the eligibility review screen with a new session, while the counts stayed at one user, one Google identity, one profile, and one declaration event.
