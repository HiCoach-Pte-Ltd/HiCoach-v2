# HiCoach v2

HiCoach is a Singapore tennis coaching marketplace: students find coaches, book lessons,
buy lesson packages (credits) and pay; coaches manage lessons, students and payouts.
This repo is v2, a full rebuild of the live app (v1 lives in the old `hicoach-app` and
`hicoach-mobile` repos, which are reference only and must not be copied wholesale).

## Current work

- Slice 2 (the four coach journeys) is built on `feature/slice-2-coach-journeys`. Read
  `docs/handover/2026-12-06-slice-2-handover.md` before continuing: what is done, how it was checked, the
  rulings, Joshua's open questions and what later slices must carry out. Slice 1 is merged; its hand-over
  is `docs/handover/2026-12-05-slice-1-handover.md`.

## Source of truth

- `docs/requirements.md` is the product and technical spec. Read the relevant section
  before building any feature.
- If something is not covered by `docs/requirements.md`, or the spec is ambiguous or
  contradicts itself, STOP and ask. Do not guess, and do not fill gaps with assumptions.
- Items marked "Recommended" in the spec are not decided yet; ask before building them
  as if they were.

## Repo layout

- `mobile/` – Flutter app for iOS and Android (students, parents, coaches). See `mobile/CLAUDE.md`.
- `backend/` – Ruby on Rails app: the API the mobile app calls, the student web app
  (Hotwire pages at hicoach.app/explore: browse, book, pay, payment links) and the admin panel.
  See `backend/CLAUDE.md`.
- `website/` – the hicoach.app website (static, Firebase Hosting). See `website/README.md`.
- `docs/` – `requirements.md` (product spec) and `brand.md` (colours, fonts, logo, components, copy rules).
- `SETUP.md` – how the projects were generated and what a machine needs to run them.
- `codemagic.yaml` – iOS and Android release builds on Codemagic, run from `mobile/` (setup steps are in its header).
- `.github/workflows/` – automatic checks on every pull request (`backend.yml`, `mobile.yml`, `website.yml`); the Cloud Run deploy is still to be added. `.github/dependabot.yml` opens weekly library-update pull requests.

## Rules that apply everywhere

- All times are Singapore time (Asia/Singapore). All money is SGD.
- Store money as integer cents, never floats.
- The business rules (fees, credits, holds, charges, cancellations, refunds, payouts)
  live in the backend only (`backend/app/services/`). The mobile app and the web app
  display results from the API; they never recalculate money or credit rules themselves.
- Payments are Airwallex. There is no Stripe in v2.
- Every change comes with tests. Do not mark work done until the tests pass.
- One feature per branch. Keep changes small enough to review in one sitting.
- Never commit secrets: keystores (.jks, .keystore), key.properties, .env files,
  API keys, service-account JSON, Rails master keys, Apple .p8/.p12 files,
  google-services.json or GoogleService-Info.plist. Ask the user where a secret
  should be stored instead (Codemagic environment variables, Google Secret Manager).
- Every screen and page follows `docs/brand.md`: use its tokens (never hex in widgets or
  views), primary buttons are Ink text on Emerald 500, and a booked hour is always a
  "lesson" in UI copy (coach, student, lesson, package, booking).
- App identity must match the live store listings exactly (case-sensitive):
  Android applicationId `com.app.hiCoach`, iOS bundle ID `com.app.hiCoach`.
