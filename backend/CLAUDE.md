# HiCoach v2 – backend (Ruby on Rails)

Read the root `CLAUDE.md` first; its rules apply here too.

## What this app serves

- `app/controllers/api/` – JSON API used by the Flutter app.
- `app/controllers/web/` – the student web app at hicoach.app/explore, built as Rails
  pages with Hotwire, in the style of Mindbody's explore page: browse and search
  coaches without signing in (the search box lists sports; coach tags filter the
  results), coach profile pages that deep links open, booking and paying for
  lessons and packages, and payment links (which open straight onto the booking
  confirmation page, one click from paying). Students sign in with Google or Apple
  when they book or pay.
- Multiple sports: coaches can teach several sports (tennis at launch; coaches can
  add new ones), each with its own hourly rate and packages. Credits are held per
  coach and per sport.
- `app/controllers/admin/` – admin panel for HiCoach staff (includes dispute log and
  chat viewing).
- `app/services/` – all business rules: booking and acceptance, reschedules,
  cancellations and penalty points, credits (1 credit = 1 hour, reserved at booking,
  deducted at lesson end), fees (3.6% + S$1 per money transaction, and 3.6% + S$0.50 + S$0.50 an hour on a
  package, taken from the coach payout), card checks, holds, charges, 3-D Secure handling, refunds as credits,
  weather reports, contests, payouts. Controllers and jobs call services; they do not
  hold business logic themselves.
- `app/jobs/` – timed work run by Solid Queue: holds 6 days before a lesson, charges at
  lesson end time, the end-of-day 3-D Secure cutoff, reminders, weekly Sunday payouts.

## Stack

- Rails 8 with PostgreSQL. Solid Queue, Solid Cache and Solid Cable (no Redis).
- Hosting: Google Cloud Run (web service plus a worker for jobs), Cloud SQL for
  PostgreSQL, Cloud Storage for files, Secret Manager for keys. Deployed by
  GitHub Actions using the Dockerfile Rails generates.
- Payments: Airwallex (cards, Apple Pay, Google Pay; PayNow for package purchases only).
- Sign-in: Google and Apple for new users; existing users keep email and password
  (Devise). Use Airwallex's sandbox and test cards in development; never real cards.

## Rules

- Use `Time.zone = "Asia/Singapore"` behaviour everywhere; never use server-local time.
- Money is integer cents in SGD.
- Every service has tests covering the rules in `docs/requirements.md`, including the
  edge cases listed there (rain, no-shows, short-notice bookings, failed holds).
- Keys and passwords come from environment variables / Secret Manager, never from
  files committed to the repo. Rails encrypted credentials (credentials.yml.enc and
  master.key) are not used; production reads SECRET_KEY_BASE from Secret Manager.
