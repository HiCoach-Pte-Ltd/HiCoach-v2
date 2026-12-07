# HiCoach v2 – mobile app (Flutter)

Read the root `CLAUDE.md` first; its rules apply here too.

## Identity (must not change)

- Android applicationId: `com.app.hiCoach` (exact case). Play App Signing is on; the
  upload keystore is held by HiCoach and configured in Codemagic, never in this repo.
- iOS bundle ID: `com.app.hiCoach` (exact case). App Store app ID 6743620828.
- v2 ships as an update to the existing store listings, so these identifiers and the
  signing setup must match v1.

## Structure

- `lib/app/` – app startup, navigation/routing, theme. Brand tokens live in
  `lib/app/theme/` (`context.colors`, `HiCoachText`, `HiCoachShape`); the logo is
  `HiCoachMark` / `HiCoachLockup` in `lib/core/widgets/`. Fonts are bundled in `assets/fonts/`.
- `lib/core/` – shared building blocks: API client for the backend, sign-in
  (Google, Apple, and email/password for existing users), push notifications,
  deep links, shared widgets.
- `lib/features/<feature>/` – one folder per feature, holding its screens, widgets and
  state: `auth`, `home`, `schedule`, `coaches`, `booking`, `payments`, `credits`, `chat`, `calendar`,
  `insights`, `parents`, `lesson`, `holiday`.
- `test/` – tests mirror the `lib/` structure.

## Rules

- Screens show what the backend returns. Do not recalculate fees, credits, holds,
  cancellation or refund rules in the app.
- Show all times in Singapore time and all prices in SGD.
- Builds run on Codemagic (individual plan: 500 macOS minutes a month, one build at a
  time), so avoid triggering builds unnecessarily.
- During development, test in a browser first (the coach app is built for the web first,
  decided 7 Dec 2026); later on an Android phone or emulator, and iPhone testing is through
  TestFlight builds from Codemagic.
