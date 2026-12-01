# Setup

Both projects are generated and committed. This file records how they were made and
what a machine needs to work on them.

## How the projects were generated

- `mobile/`: Flutter 3.50.1, `flutter create --org com.app --project-name hi_coach
  --platforms android,ios .`, then the Android `applicationId` changed to
  `com.app.hiCoach` to match the live store listing (the iOS bundle ID was already
  `com.app.hiCoach`). App version 2.0.0; the build number is set on Codemagic.
- `backend/`: Rails 8.1.4.1, `rails new backend --database=postgresql --skip-git
  --skip-kamal`, then: app renamed `Hicoach` (databases `hicoach_*`), time zone set to
  Asia/Singapore, Ruby set to 3.4.13 (`.ruby-version` and `Dockerfile`; the generated
  3.3.6 has a security flaw), and Rails encrypted credentials removed (secrets come from
  environment variables / Google Secret Manager).

## What a machine needs

- Mobile (Windows): Flutter SDK (stable) and Android Studio for the Android emulator.
  iPhone builds run on Codemagic.
- Backend (WSL / Linux): Ruby 3.4.13, PostgreSQL, then in `backend/`:
  `bundle install`, `bin/rails db:prepare`, `bin/rails test`.

## Still to do

- Codemagic one-time setup (keystore, App Store Connect key, Google Play service
  account, TestFlight group): see the header of `codemagic.yaml`.
- Move the CI workflow Rails generated in `backend/.github/` to the repo root
  `.github/workflows/` (GitHub only reads it there), and add the Cloud Run deploy.
