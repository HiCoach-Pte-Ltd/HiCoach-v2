# HiCoach mobile (Flutter)

Run and test from this folder: `flutter run`, `flutter test`.

The pull request check runs the same tests several files to a process, which is faster:
`flutter test --concurrency=4 $(dart tool/bundle_tests.dart)`. If a test fails there and passes with
`flutter test`, a file before it left something behind: undo it in that file's `tearDown`, or, when it can't
be undone (a loaded font), add it to the list of files that run alone in `tool/bundle_tests.dart`.
Project rules are in `CLAUDE.md`.

## The coach app in a browser (built first)

The coach app is built for the browser first, then Android and iOS (decided 7 Dec 2026).
Build it with `flutter build web --dart-define=API_BASE_URL=https://...`; the result is
the `build/web` folder, a set of static files any web host can serve (Recommended:
Firebase Hosting at `coach.hicoach.app`). The backend must list the page's address in
`CORS_ORIGINS`, or the browser blocks every call. Try it locally with
`flutter run -d chrome --web-port 8080 --dart-define=API_BASE_URL=http://localhost:3000`
and `CORS_ORIGINS=http://localhost:8080` on the backend.

- On a screen wider than a phone, the app keeps its phone layout, centred (`PhoneFrame`).
- Google and Apple each show on the sign-in screen once `GOOGLE_CLIENT_ID` or `APPLE_SERVICE_ID`
  is in the build. Google's web client must list the page's address under "Authorized JavaScript
  origins", and Apple's Services ID must have its domain and, as a return URL, the address with
  its last `/` (`docs/deploy/joshua-steps.md`, U). `APPLE_REDIRECT_URI` isn't used there.
- The sign-in token is kept in the browser's storage (`flutter_secure_storage` on the web).

## Build settings (nothing secret is committed)

Pass these with `--dart-define=NAME=value`. In Codemagic, set them as environment
variables (group `hicoach_app_config`) and add each to the build command
(`--dart-define=NAME=$NAME`); `codemagic.yaml` already does this for those below,
and stops the build if `API_BASE_URL` is empty.

| Name | Used for | If missing |
|---|---|---|
| `API_BASE_URL` | The backend address, e.g. `https://api.hicoach.app` | The app cannot reach the API |
| `STUDENTS_ON_WEBSITE` | Browser build only, for the live coach.hicoach.app: `true` sends someone who is only a student or parent to hicoach.app/home (`docs/deploy/cutover.md`, step 10). The phone apps ignore it, and Codemagic doesn't need it | Off: the browser build shows the student side, as the test site does |
| `GOOGLE_CLIENT_ID` | Google sign-in, all platforms. The **web** OAuth client id from Google Cloud (the "server" client). The same id must be in the backend's `GOOGLE_CLIENT_IDS` | The Google button says "Google sign-in isn't set up in this build yet." Browser: no Google button |
| `APPLE_SERVICE_ID` | Apple sign-in. The Services ID from Apple Developer (used by Android's web sign-in; iOS needs it set too). The backend's `APPLE_CLIENT_IDS` must list both audiences Apple signs for: the bundle id `com.app.hiCoach` (iOS) and this Services ID (Android) | iOS: the Apple button says "Apple sign-in isn't set up in this build yet." Android and browser: no Apple button |
| `APPLE_REDIRECT_URI` | Android only. The backend callback registered as the Services ID's return URL: `https://<api host>/api/v1/sessions/apple/callback` | Android: no Apple button |
| `FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID`, `FIREBASE_ANDROID_API_KEY`, `FIREBASE_ANDROID_APP_ID`, `FIREBASE_IOS_API_KEY`, `FIREBASE_IOS_APP_ID` | Push notifications on the phone (slice 8). From the Firebase console of the live app's project (where to find each is in the header of `codemagic.yaml`). The app builds its Firebase options from them, so `google-services.json` and `GoogleService-Info.plist` are never in the repo. The browser build never gets them | Any one missing: the app never starts Firebase, asks nothing about notifications and sends no phone to the server |
| `SENTRY_DSN` | Crash reports (`lib/core/crash_reports.dart`): Sentry's address for the project `hicoach-app` (`docs/deploy/joshua-steps.md`, section N, says when to set it) | Nothing is reported and nothing of Sentry's starts |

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
