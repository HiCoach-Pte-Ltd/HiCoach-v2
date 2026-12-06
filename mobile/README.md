# HiCoach mobile (Flutter)

Run and test from this folder: `flutter run`, `flutter test`.
Project rules are in `CLAUDE.md`.

## Build settings (nothing secret is committed)

Pass these with `--dart-define=NAME=value`. In Codemagic, set them as environment
variables (group `hicoach_app_config`) and add each to the build command
(`--dart-define=NAME=$NAME`); `codemagic.yaml` already does this for the four below, and
stops the build if `API_BASE_URL` is empty.

| Name | Used for | If missing |
|---|---|---|
| `API_BASE_URL` | The backend address, e.g. `https://api.hicoach.app` | The app cannot reach the API |
| `GOOGLE_CLIENT_ID` | Google sign-in, all platforms. The **web** OAuth client id from Google Cloud (the "server" client). The same id must be in the backend's `GOOGLE_CLIENT_IDS` | The Google button says "Google sign-in isn't set up in this build yet." |
| `APPLE_SERVICE_ID` | Apple sign-in. The Services ID from Apple Developer (used by Android's web sign-in; iOS needs it set too). The backend's `APPLE_CLIENT_IDS` must list both audiences Apple signs for: the bundle id `com.app.hiCoach` (iOS) and this Services ID (Android) | iOS: the Apple button says "Apple sign-in isn't set up in this build yet." Android: no Apple button |
| `APPLE_REDIRECT_URI` | Android only. The backend callback registered as the Services ID's return URL: `https://<api host>/api/v1/sessions/apple/callback` | Android: no Apple button |

### iOS build settings for Google sign-in (Info.plist placeholders)

`ios/Runner/Info.plist` reads three Xcode build settings. Joshua must supply them
(Codemagic: environment variables of the same names in `hicoach_app_config`; the step
"Write iOS Google sign-in settings" in `codemagic.yaml` appends them to
`ios/Flutter/Release.xcconfig` on the build machine, so no real value is committed):

| Build setting | Where to find it |
|---|---|
| `GOOGLE_IOS_CLIENT_ID` | Google Cloud, Credentials, the **iOS** OAuth client for bundle id `com.app.hiCoach` (the `CLIENT_ID` in its `GoogleService-Info.plist`) |
| `GOOGLE_REVERSED_CLIENT_ID` | The same client's reversed id, `com.googleusercontent.apps.<number>-<hash>` (`REVERSED_CLIENT_ID`). It becomes the URL scheme Google returns to |
| `GOOGLE_CLIENT_ID` | The web client id, the same value as the dart-define above (`GIDServerClientID`) |

Do not commit `GoogleService-Info.plist` or `google-services.json`; they are not needed.

### Apple sign-in

- `ios/Runner/Runner.entitlements` turns on the Sign in with Apple capability. The App ID
  `com.app.hiCoach` must have "Sign In with Apple" enabled in Apple Developer, and the
  provisioning profile Codemagic uses must be regenerated after that.
- Android uses Apple's web sign-in (a Chrome Custom Tab). In Apple Developer, the Services ID
  `APPLE_SERVICE_ID` needs "Sign In with Apple" configured with the app's primary App ID, the
  API's domain, and `APPLE_REDIRECT_URI` as a return URL. Apple POSTs the result to the backend
  callback, which redirects into the app (`AndroidManifest.xml` declares the
  `SignInWithAppleCallback` activity for the `signinwithapple://callback` link). The Android
  button only shows when both dart-defines are set.

### Android Google sign-in

No manifest change is needed. Google Cloud needs an **Android** OAuth client for
`com.app.hiCoach` with the SHA-1 of the Play App Signing key and of the upload key,
alongside the web client whose id is `GOOGLE_CLIENT_ID`.
