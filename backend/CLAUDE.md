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
- `app/services/fees.rb` and `app/models/fee.rb` – the fee can change (spec, "Changing the fee"); the figures
  above are the first fee. Each lesson, group class and package purchase keeps the fee of the day it was made
  (`fee_id`, read-only, `HasFee`). Code with one of them in hand asks `record.fee` for every sum; only talk
  about a booking still to be made asks `Fees.now`. `Fees` itself answers no sum, and a fee figure is never
  typed (`test/services/fees/typed_figures_test.rb` fails on one, also in `mobile/lib`). A row written with
  `insert_all` must say its `fee_id`.
- `app/jobs/` – timed work run by Solid Queue: holds 6 days before a lesson, charges at
  lesson end time, the end-of-day 3-D Secure cutoff, reminders, weekly Sunday payouts.
- `app/services/import/v1/` – the one-time import from v1 (`bin/rails v1:import`; plan in
  `docs/superpowers/plans/2026-12-12-v1-import.md`). It reads a copy of v1 over a read-only
  connection, writes with `insert_all` only, and runs under `Import::V1::Quiet`, which stops it if it
  tries to reach a person or save a record with callbacks. After a written import, `bin/rails v1:fill_forward`
  (`Import::V1::FillForward`) has v2's own code book the moved weekly lessons 4 weeks ahead under
  `Quiet.muted`: records save normally, jobs, emails and live messages are dropped, a web request stops it. Then `bin/rails v1:check`
  (`Import::V1::Checks`) prints the go or no-go numbers and writes nothing; the night's order is `docs/deploy/cutover.md`. Its tests read a made-up v1
  (`test/support/v1/`); no real v1 data ever goes into this repo. On the rehearsal site, and only
  there, the same run replaces every email address and blanks every phone number as its last step
  (`Import::V1::ContactScrub`; `docs/deploy/rehearsal.md`). A new column that could hold an email, a
  phone number, a token or an id at an outside service must be added to its `RULES` (replaced on a
  rehearsal) or its `LEFT` (with the reason): `test/services/import/v1/contact_columns_test.rb` fails
  until it is. Never give the scrub a command of its own or a way to run without the import.
- `app/services/identity/access.rb` – the one rule for an account that is switched off
  (`users.switched_off_at`; spec, "Accounts that are switched off"). Every way of signing in asks it,
  and so does every request of a sign-in the person already has. A new way in, or a new long-lived
  token or link that acts for a person, must ask it too. "Closed" (`users.closed_at`, a person who
  closed their own account with nothing outstanding) is the second name in its
  `SHUT_BY` list, so every check that refuses a switched-off account refuses a closed one.
  `Identity::CloseAccount` is the one place that closes an account, for the whole login, also for one nobody
  has used for 3 years (`Identity::Inactive`, daily); it asks
  `Coach::CloseAccount` and `Student::CloseAccount` what is outstanding on each side, what closing
  does to it and what it holds outside the database. A new thing a coach or a student can be left
  holding must be counted in that side's `outstanding`, or closed in its `settle`. A refusal
  is worded by `Identity::Access.sentence(user)`, never by a constant: a closed account doesn't read
  "switched off". Only a closed account's chats stay for the other person to read (`chats_hidden`,
  `chat_kept?`), and only its reviews stay, as "A former student" (`reviews_hidden`; an anonymous
  one stays "A student"). A closed coach's
  photo and video are shown to nobody (`CoachProfile#photo_link`,
  `video_link`), and `Identity::CloseAccount.sweep` (hourly, in `PackageCreditsJob`) deletes what
  closing couldn't delete in the bucket, at Google or at Airwallex (a student's saved card), and asks
  for the payout of money that reached a closed coach's wallet later. What the sweep can't settle (a
  student left holding credit, money with no bank account to pay it to, a card Airwallex hasn't removed)
  is listed for staff at the top of the admin Payouts page
  (`Coach::CloseAccount.for_staff`, `Student::CloseAccount.for_staff`), since an error report only goes to the server's log until crash reporting is set up; a new file or outside access an account holds must be deleted in
  that side's `delete_outside`, and found by `Identity::CloseAccount.left_outside`. Shutting an account either way ends every sign-in for good (`Identity::Access.shut!`
  deletes the tokens and sets `users.sign_ins_ended_at`): a new kind of session must keep
  `Identity::Access.stamp` when it starts and compare it at each request, as the web and admin
  sessions do. A service that makes something new for two people (a booking, a message, a link)
  asks `check_people!`, `check_coach!` or `check_chat!` there.
- `app/services/switched_off.rb` – what switching an account off does to what it has booked
  (Joshua, 12 Dec 2026: "Charges should no longer be possible"). `SwitchedOff::Close` cancels its
  upcoming lessons free (reason `account_switched_off`), ends its weekly lessons, gives up its class
  places and stops its packages renewing. `Admin::AccountSwitches.off` switches the account off
  first, in a short transaction of its own, and runs `Close` after: the account is off even when
  something can't be closed. `Close` works one record at a time, each in its own transaction under
  its coach's lock (never two locks together), reports what failed once for each run and never
  raises. `LapseRequestsJob` runs `SwitchedOff.sweep` every minute for whatever the switched-off
  accounts still have. No card of a switched-off account is held or charged: code that places a
  hold, takes a charge or renews something with the payer absent must ask
  `Identity::Access.check_payer!` first (it raises `Payments::AccountOff`, a
  `Payments::Unavailable`, so a job leaves it for its next run). `check_payer!` reads the account
  from the database at that moment, past the query cache (`Identity::Access.refused_now?`); use
  that, not `refused?`, wherever the user in hand may have been loaded a while ago. A job that
  meets something of a switched-off account skips it (`next if refused_now?`) and leaves the
  closing to the sweep. A list that gives things out in turn (a waiting list) must pass a
  switched-off person over, not wait for them. A new kind of booking that a switched-off account
  could be left holding must be closed in `SwitchedOff::Close`, under its coach's lock, read
  again there and only if `off?` still says so, and counted in `SwitchedOff::Booked`. The student and the coach read
  `SwitchedOff::LINE` ("HiCoach cancelled this lesson. Nothing is charged."), never whose account;
  only the admin panel says "account switched off". Staff who approve payouts can have HiCoach pay the
  coach for what `SwitchedOff.not_charged` lists (`SwitchedOff.cover`): it is then owed as an
  `UnpaidCharge` with the reason `account_switched_off` (`UnpaidCharge#why` says it to the payer), and
  `Payments::Unpaid` tells nobody whose account is off.
- `app/services/credits/`: every minute of credit is reserved, used or given back by
  `Credits::Settle`, under the coach's lock (`CoachLock`). Credit that arrives after booking is
  reserved at once for the payer's lessons already booked with that coach in that sport, the
  soonest first (`Credits::TopUp`; spec, "Charging and credits", 6). Code that gives a payer credit
  without going through `Settle` (a purchase, an import, a staff action) calls `Credits::TopUp.call`
  inside its coach lock, `Credits::TopUp.attempt` where the save must not fail with it (a purchase
  whose card is already charged), or `Credits::TopUp.soon` to run it after the save. A lesson's money can
  change while nobody touches the lesson, so a screen says what `Lessons::Payment` says at that
  moment, and a line about a hold names the hold's own amount (`Lessons::Payment#held_cents`), which
  can be more than the card's part.
- `config/initializers/crash_reports.rb` – errors go to Sentry when `SENTRY_DSN` is set, and nothing is loaded when it
  isn't. A report says the kind of error and the place in the code, never its words or what it was about
  (`test/lib/crash_reports_test.rb` lists every field that may leave). Those are in the log's "Error report:" lines.
  One process sends at most 3 an hour of the same error and 20 in all (`Limit`); the next one sent says how many were
  left out (`left_out`), and the log has them all.
  Report a caught error with `Rails.error.report`, never through Sentry's library, and give the context plain names as
  keys (`credit_not_paid_back:`), because the names do leave.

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
- Tests must not mix the real clock with the sample time (`travel_to(t("2026-12-12 08:45"))`). Set-up
  that is later compared or ordered by time (records made, moved or counted) goes inside `travel_to`, and
  new records are found by their ids, not by `order(:created_at).last`, because fixtures carry the real time.
- The suite was checked at other dates by moving the clock back 3 days and forward 12 hours, 40 days and
  400 days; all of it passes at each, so a new failure that only shows on some date is a test mixing clocks.
- Keys and passwords come from environment variables / Secret Manager, never from
  files committed to the repo. Rails encrypted credentials (credentials.yml.enc and
  master.key) are not used; production reads SECRET_KEY_BASE from Secret Manager.
