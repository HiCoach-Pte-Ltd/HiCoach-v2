# Handover: slice 1 (foundations, sign-in, Home, Schedule), 5 Dec 2026

For the next Claude Code session taking over HiCoach v2 development. Read this file first, then
`CLAUDE.md`, then the plan. Everything below was true at 12:45 am SGT on Sun 6 Dec 2026.

## 0. Start here

1. `git fetch && git checkout feature/slice-1-foundations` (draft pull request #28).
2. Set up the tools (section 3) and check both gates are green before changing anything.
3. Section 7.1 (the Home money figure) was answered on 6 Dec and built in task 0a:
   the backend Home figure is done; the Home screen (task 9) and the design (section 6) follow it.
4. Then work through section 2 in order, with the process in section 3.

## 1. Where things stand

**Update 6 Dec (cloud session): slice 1 is complete — tasks 0a, 0b, 9, 10, 11 done, final whole-branch review done and its fix wave applied; the pull request is marked ready for Joshua to merge.** (On 5 Dec it was 8 of 11 tasks done.) Branch `feature/slice-1-foundations` (pushed; draft pull request
"Slice 1: foundations, sign-in, Home and Schedule"). Every finished task was built test-first by a
fresh subagent, reviewed by a separate reviewer (spec + quality), fixed and re-reviewed until clean.

| # | Task (plan `docs/superpowers/plans/2026-12-05-slice-1-foundations.md`) | State | Commits |
|---|---|---|---|
| 1 | Accounts and coach setup tables | ✅ done, reviewed | 91b9e99..6d45501 |
| 2 | Sign-in API (email, Google, Apple, `/me`) | ✅ done, reviewed, 1 fix round | 6d45501..ce5d68e |
| 3 | Lesson tables | ✅ done, reviewed | ce5d68e..be3c45d |
| 4 | Coach Home API | ✅ done, reviewed, 1 fix round | be3c45d..6ed3cc3 |
| 5 | Coach Schedule, Requests, lesson lists API | ✅ done, reviewed, 1 fix round | 6ed3cc3..c8e16c8 |
| 6 | Sample week as development data | ✅ done, reviewed, 1 fix round | c8e16c8..bc1207c |
| 7 | App foundations (API client, formats, widgets, router) | ✅ done, reviewed, 1 fix round | bc1207c..7850831 |
| 8 | Sign in on the app | ✅ done, reviewed, 1 fix round | 7850831..19b0619 |
| 0a | Home money after HiCoach's fee (backend) | ✅ done, reviewed, 1 fix round | 3f65452..7e6fa2e |
| 0b | Sign in with Apple on Android | ✅ done, reviewed | 289e839..a7e42dc |
| 9 | Home on the app (reused parts of `wip/task-9-home`) | ✅ done, reviewed | a7e42dc..d736351 |
| 10 | Schedule on the app | ✅ done, reviewed, 1 fix round | d736351..58a044c |
| 11 | End-to-end check and hand-over (`docs/api/running-locally.md`) | ✅ done, reviewed | 58a044c..daa35c5 |
| — | Final whole-branch review fix wave (Android INTERNET permission, Codemagic dart-defines, CI paths, Dio timeouts) | ✅ done, re-reviewed | daa35c5..0f23fd2 |
| F1 | Joshua's 6 Dec feedback: `Fees` S$1.04 minimum and S$0 rule; Home `today.next_lesson` (backend) | ✅ done, reviewed | 751025a..41018bc |
| F2 | Joshua's 6 Dec feedback: Home money wording; next steps instead of empty states (app) | ✅ done, reviewed | 41018bc..0367fa9 |

**Verified 6 Dec** at 0f23fd2: backend `bin/ci` green — 232 runs, 0 failures; mobile format and analyze clean, `flutter test` 159/159.
After F1/F2 (0367fa9): backend `bin/ci` green — 243 runs; mobile format and analyze clean, `flutter test` 166/166.
Plan for F1/F2: `docs/superpowers/plans/2026-12-06-slice-1-feedback.md`.

**Verified at the 5 Dec hand-over** (on `feature/slice-1-foundations` at 19b0619):
- Backend: `bin/ci` green — 215 runs, 655 assertions, 0 failures; rubocop, brakeman, bundler-audit, importmap audit, seeds.
- Mobile: `flutter test` 89/89 passing; `dart analyze --fatal-infos` no issues; `dart format` clean.

**Everything else from 5 Dec is merged into `main`**: PR #23 (area 1 designs), #24, #26, #27 (website
fixes), #25 (spec decisions + this plan).

## 2. What to do next, in order

0. **New backend and app work from Joshua's 6 Dec answers** (do these before Task 9; each is its own
   small, reviewed task on this branch, test-first):
   - **0a. ✅ done (45b183f, 7e6fa2e). Home money figure becomes this month's earnings after HiCoach's fee** (section 4,
     "Superseded"; needs the answers to section 7.1 first). Change `Coach::HomeSummary` and its
     tests, `docs/api/README.md` and `docs/api/examples/coach_home.json`, the seed's asserted figures,
     and the fixtures if needed. The fee is 3.4% + S$1 per payment (`docs/requirements.md`, Fees).
   - **0b. Sign in with Apple on Android** (Decided 6 Dec): a backend callback route for Apple's web
     sign-in that redirects back into the app (see the `sign_in_with_apple` package README for the
     Android flow and its `intent://callback` redirect), the Android callback activity in
     `android/app/src/main/AndroidManifest.xml`, an `APPLE_REDIRECT_URI` define, the Apple button
     on Android, and tests. This supersedes R17.
   - The HiCoach-paid promo code rule (Decided 6 Dec, section 4) is recorded in the spec; it is
     built with payments, not in slice 1.
1. **Task 9 – Home on the app.** Either resume from `wip/task-9-home` (it has a HomeSummary model,
   home controller/screen, EmptyStateCard and MilestoneRow widgets, a "coming later" placeholder
   screen, tab bar and router edits, and tests — none of it reviewed or known to pass) or restart
   Task 9 from the plan on `feature/slice-1-foundations`. Read the WIP diff first; keep what passes
   review. The decisions in section 4 ("Task 9") are binding.
2. **Task 10 – Schedule on the app.** Decisions in section 4 ("Task 10").
3. **Task 11 – End-to-end check.** As the plan says, plus section 4 ("Task 11").
4. **Final whole-branch review** on the most capable model (superpowers
   `subagent-driven-development` → `references/final-review.md`), one fix wave, then mark the draft
   pull request ready. Joshua merges; never merge yourself.
5. **Design follow-ups** (section 6) and **Joshua's open questions** (section 7).
6. Then the next slice: the four coach journeys (accept/decline requests, reschedule, cancel incl.
   late-cancel waiver, coach holiday), whose designs are in `design/canvas/project` and
   `design/README.md`. Write its plan with superpowers `writing-plans`; Joshua reviews the plan
   before building.

## 3. How the work is being run

- Process: superpowers `subagent-driven-development`: per task a fresh implementer subagent
  (sonnet) with a brief extracted from the plan (`scripts/task-brief`), a report file, then a task
  reviewer (sonnet; opus for auth, money and shared UI) on a review package
  (`scripts/review-package PLAN BASE HEAD`), a fix loop (resume the same implementer), and a scoped
  re-review. Record BASE before each dispatch. Never run two implementers at once.
- The ledger and briefs lived in `.superpowers/sdd/2026-12-05-slice-1-foundations/` (git-ignored,
  not in the repo). **This file replaces that ledger.** Start a new ledger for the remaining tasks:
  `bash <skill>/scripts/sdd-workspace docs/superpowers/plans/2026-12-05-slice-1-foundations.md`,
  and copy sections 4–5 of this file into it as rulings.
- Joshua's standing rule (and `CLAUDE.md`): if the spec doesn't cover something or contradicts
  itself, stop and ask; don't guess. Within a running plan, small plan defects were settled as
  recorded rulings (section 4) and reported to Joshua; product decisions were asked.
- Commits end with the attribution lines the harness gives. One feature per branch. Push finished
  commits (a stop hook asks for it).

### Workspace setup that worked (cloud container)

- Ruby 3.4.13 (`backend/.ruby-version`) is not on the usual download hosts here; it was built
  from `git clone --depth 1 --branch v3_4_13 https://github.com/ruby/ruby.git` with
  `./autogen.sh && ./configure --prefix=/opt/rbenv/versions/3.4.13 --disable-install-doc
  --with-baseruby=<an existing 3.3 ruby> && make -j && make install` (about 10 minutes).
- Flutter 3.50.1 from
  `https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.1-stable.tar.xz`
  (sha256 `4ad17fc8462fbcef2ba19ff4a78c0a16b7147fde1add8578e267ea62cdb92678`) into `/opt/flutter`.
- PostgreSQL 16 local: `service postgresql start`; set `PGHOST=localhost PGUSER=postgres
  PGPASSWORD=postgres` (password set with `ALTER USER postgres PASSWORD 'postgres'`). Postgres stops
  when the container sleeps; restart it if `bin/ci` fails with "connection refused".
- Backend gate: `cd backend && bin/ci`. Mobile gate: `cd mobile && dart format --output=none
  --set-exit-if-changed . && dart analyze --fatal-infos && flutter test`.
- On a developer's own machine, `SETUP.md` covers the tools.

## 4. Rulings and decisions made during slice 1 (binding until Joshua says otherwise)

Backend:
- **R1** `GET /api/v1/me` → `{"user":{id,name,roles}}`, 401 without a valid token. The app uses it
  to restore a session on launch.
- **R2** Test fixtures (YAML) and the development seed (`SampleWorld`) both encode the sample week;
  the seed's tests assert the same figures so drift is caught.
- **R3** Coach slug fallback for names with no Latin letters, and the slug uniqueness race, are
  handled when the coach setup path is built.
- **R4** Extra API error codes accepted: `bad_request` 400, `invalid_token` 401,
  `provider_unavailable` 503 (documented in `docs/api/README.md`).
- Auth hardening from review: one bcrypt compare on every login attempt (no timing leak); sign-out
  revokes the token in the action; API routes `format: false`; API authenticates the bearer token
  only (never a browser session cookie); Google/Apple tokens refused when the email is unverified
  or the client-id list is empty.
- **R5** `RecurringSeries.status`: `waiting_for_coach` (default), `active`, `declined`, `cancelled`.
- **Superseded on 6 Dec by Joshua: Home's money figure is the coach's earnings for the current
  month, after HiCoach's fee (what the coach receives)**; see `docs/requirements.md`, "Home's money
  figure". Late-cancellation charges count, waived or not. The section 7.1 questions were answered
  on 6 Dec and task 0a built them (commits 45b183f, 7e6fa2e): `month` = `{name, earned_cents,
  booked_cents, best_month_cents}`. Earned so far = the coach's `CoachEarning` rows earned this
  Singapore calendar month (null only for a coach who has never earned); more booked = confirmed
  lessons starting this month that have not ended, each at price minus the fee (0 when none); best
  month = highest earlier Singapore month of earnings (null when none). No weekly figure
  (`money.this_week_cents` removed). The fee is `Fees.fee_cents` in `backend/app/services/fees.rb`:
  3.4% rounded up to the cent (6 Dec; was down), plus S$1. R6/R8 below are history.
- **R6/R8 (as built on 5 Dec, replaced by task 0a) "This week" and "December so far"** (`Coach::HomeSummary`): computed from lessons at full
  lesson price (gross) — lessons in the window with status confirmed or completed, plus lessons
  whose `Cancellation#charged?` is true (waived or not). Week = Mon–Sun containing now (Singapore);
  month = the whole calendar month (lessons booked later in the month count); best month = highest
  earlier calendar month on the same basis. `this_week_cents` is null for a coach who has never had
  a counted lesson (never S$0). Wallet = coach earnings − withdrawals (real money after fees).
  Joshua has since answered: after the fee, and for the month (see "Superseded" above).
- **R7** A coach login without a coach profile → 404 `not_found`.
- **R9** `Lesson#price_cents` = hourly `rate_cents` × minutes ÷ 60, rounded half up; every money
  sum uses it.
- **R10** `Cancellation#charged?` = reason `student` (late or early), or `student_holiday` inside the
  window. `credit_returned?` = charged? and (cancelled before the window or waived). Coach holiday
  cancellations are never charged.
- **R11** Priya Lim's competing request (Tue 15 Dec 6 pm) is a real waiting request: the sample has
  **4** requests waiting (the designs still show 3 — section 6).
- **R12** A series request has no Lesson yet; its request card is the series' first occurrence,
  built by `Coach::LessonCard`.
- **R13** Columns added: `recurring_series.starts_on` (required), `location_name`,
  `student_note_for_coach`; `reschedule_requests.student_note_for_coach`; `learners.photo_url`.
- **R14** `also_requested_by` compares a series request's first occurrence only; full matching
  comes with the accept/decline journey (which auto-declines the other requests).

Mobile:
- **R15** Theme radius-md stays 13 (brand.md allows 13–14). `onUnauthorized` is not fired for
  `invalid_login` / `invalid_token`.
- **R16** Google and Apple buttons are text-only until Joshua supplies the official logo artwork
  from Google's and Apple's brand kits (don't redraw logos).
- **R17 (superseded 6 Dec)** Apple sign-in was switched off on Android in slice 1. Joshua wants it:
  build it as task 0b (section 2). Until then the Android Sign in screen hides the Apple button.
- **HiCoach-paid promo codes (Decided 6 Dec, for the payments slice):** the coach receives the full
  price minus HiCoach's fee on the full price; HiCoach pays the discount. Example: S$10 lesson, 50%
  HiCoach code: student pays S$5, coach receives S$10 − 3.4% − S$1 = S$8.66.
- Session: a 401 only signs out if it came from the token that is still stored (no stale 401s);
  offline at launch keeps the token and offers retry; unreadable secure storage clears and shows
  Sign in.

**Task 9 (Home) decisions** — give these to the implementer:
1. Requests badge on the Schedule tab shows 4 ("Schedule, 4 requests waiting"); no Messages badge
   (the API has no unread count yet).
2. Inject a clock (Riverpod provider) so tests pin Sat 12 Dec 2026 8:45 am SGT; greeting "Morning"
   before 12:00, "Afternoon" before 18:00, else "Evening", + ", Daniel".
3. Header date "Saturday 12 December"; "2 lessons" / "1 lesson"; none → EmptyStateCard.
4. Money: no "This week". Show "earned so far" (`month.earned_cents`, S$1,601.88 in the sample) and
   "more booked" (`month.booked_cents`, S$762.80; the line is hidden at 0); `S$1,486` Wallet; a null
   figure shows no figure (never S$0). "Withdraw by 11:59 pm tonight to be paid Sun 13 Dec" ("tonight" when the cutoff is today;
   otherwise "Withdraw by 11:59 pm Sat 19 Dec to be paid Sun 20 Dec"). Withdraw is a small text
   button that does nothing yet.
5. Milestone "December so far" / "… of your best month, …", progress capped at 100%: kept (6 Dec).
   It compares earned so far with `month.best_month_cents` (S$4,689.84 in the sample, November),
   both after the fee; no milestone when best month is null.
6. Tabs Home, Schedule, Students, Messages, Wallet; Home and Schedule navigate; the other three open
   a placeholder "<Name> is coming in a later update." (no dead taps). Invite pill shown, inert.
7. Loading state; error "Couldn't load your day." + "Try again"; pull to refresh; 401 handled by the
   session.
8. `HomeSummary.fromJson` strict; `test/support/parse_example.dart` parses `coach_home.json` with it.

**Task 10 (Schedule) decisions:**
- Requests shows **4** cards: James Wu (with "Priya Lim also asked for this time. If you accept
  James, Priya is told and shown your other open times."), Sarah Koh's series ("Accept every Wed"),
  Priya Lim (naming James Wu), Alex Tan's reschedule (booked Sun 13 Dec 10:00 am struck through →
  Sun 13 Dec 7:00 am).
- Accept / Decline are drawn but disabled until the journeys slice (screen readers hear "Coming
  soon").
- "Google Calendar connected" line and busy blocks only when `calendar_connected` is true.
- Week view: four weeks from this week's Monday, holiday line "Holiday · Thu 24 – Sun 27 Dec",
  "Busy · Google Calendar"; Day view and the Upcoming / Completed / Cancelled lists with paging.

**Task 11 decisions:** the backend example tests already assert exact equality for schedule,
requests and lessons; make `coach_home.json`'s test exact too (it checks shape only), then write
`docs/api/running-locally.md` (start the backend with the sample week —
`SAMPLE_COACH_PASSWORD=… bin/rails db:seed` in development — and run the app against it with
`--dart-define=API_BASE_URL=…`).

## 5. Deferred review findings (minor; fix when the area is next touched)

Backend:
- Apple key fetch uses default 60 s timeouts; `jwks(force: true)` drops good keys before refetching;
  Google network errors give 500 instead of 503; simultaneous first social sign-ins can hit a
  unique-index race; Apple throttle untested; Apple email-linking and "email belongs to another
  account" untested.
- Production should fail fast at boot when `DEVISE_JWT_SECRET_KEY` or the three
  `ACTIVE_RECORD_ENCRYPTION_*` variables are missing (do it with the Cloud Run deploy task).
- At the v1 import: match the dummy bcrypt cost to v1's (or rehash on login); a non-bcrypt legacy
  password hash raises 500.
- `.json` API paths return Rails' HTML 404, not the JSON error shape.
- `Coach::HomeSummary` loads the whole lesson history per request — move to SQL aggregates before
  v1 data arrives.
- Tests: holiday-schedule test passes vacuously (add a cancelled lesson on 24 Dec); restore the test
  name `test_groups_by_singapore_day`; lesson end-after-start test not isolated; first slug
  generation not exercised; misleading test name in `home_summary_test.rb`; `waiting_for_student`
  in today untested; blank `location_name` not turned into null.
- Bad or huge `page` params give 500 (use `Integer(page, exception: false)` and clamp); sub-minute
  overlaps count as overlapping; `move_to!` is read-modify-write (lock when services move lessons).
- Seed: README should say `db:prepare` / `bin/setup` seed in development and need
  `SAMPLE_COACH_PASSWORD`; production-refusal follow-up assertion is weak; `Sport` find-or-create
  race.

Mobile:
- `API_BASE_URL` empty default should fail fast; Dio has no timeouts; `tokens.read()` outside the
  try in `ApiClient`.
- Two-digit tab badge padding/position; dashed chips 2px smaller than solid; segmented label-to-count
  gap 4 vs 6; tab bar uses button semantics, not the tab role; chip text 12px vs the CSS 13px
  (accepted — no 13 on the app scale).
- Sign-in: narrow check-then-clear window in `expire()` (compare an in-memory current token);
  "Try again" and "Sign out" have no in-flight guard; no test for "disabled while submitting";
  email screen back button throws if opened directly; holding screen `signOut()` error unhandled;
  the decorative sample lesson card on the Sign in board is left out (add when convenient).
- From F1/F2 (6 Dec): no committed test pins `today.next_lesson` at the Singapore-midnight boundary;
  the row empty card uses 20 padding vs the board's 16; the Cancelled empty card passes `text ''` as a
  sentinel; actions that open coming-later screens use `context.go`, which drops the Schedule sub-tab
  (use `push` when the journeys land).

## 6. Design follow-ups (canvas: claude.ai artifact Y3sxKFgBNy7ApATXUyVBPU; files in `design/`)

- Home's money card shows "This week S$400" and a "December so far" milestone. Redraw it for the
  6 Dec decision with the sample's after-fee figures from task 0a (Daniel at Sat 12 Dec 2026
  8:45 am): earned so far S$1,601.88 (21 lesson and cancellation charges at S$76.28), more booked
  S$762.80 (10 confirmed lessons), best month S$4,689.84 (November: the S$1,600 package and 40
  lessons), Wallet S$1,486 unchanged (the 5 Dec withdrawal is now S$5,034.56). No "This week".
  Update `design/test_canvas.py` (its This week test) to match.

- Home and Requests boards show **3** requests; the data has **4** (R11). Update the Home tab badge,
  the Requests tab count and add Priya Lim's request card ("James Wu also asked for this time…").
  Update `design/test_canvas.py` and republish the canvas (publish with `file_path`
  `design/canvas/project/canvas.json`, `root` `design/canvas`, read published files first).
- A "Declined" status chip isn't designed; the app uses the Cancelled look with a block icon.
- On Android the Sign in line "New to HiCoach? Start with Google or Apple." becomes right again once
  task 0b brings the Apple button to Android.

## 7. Questions waiting for Joshua

Answered on 6 Dec and recorded in the spec: the Home money figure is this month's earnings after
HiCoach's fee; Apple sign-in on Android is wanted; HiCoach-paid promo codes pay the coach the full
price minus the fee on the full price.

**7.1 The Home money figure: answered 6 Dec** (spec, Wallet section, "Home's money figure"; built
in task 0a): Home shows "earned so far" (charged money, after the fee) and "more booked" (confirmed
lessons later this month at expected payout); no weekly figure; the best-month milestone stays and
compares earned so far, after the fee; the fee is rounded up to the cent per payment (changed 6 Dec).

**7.2** The look of the Declined status chip (section 6).

**7.3 Raised during the 6 Dec build (provisional choices made so work could go on; each is cheap to change):**
1. **Answered 6 Dec, built in F2.** Home's money card: "Month to date" S$1,601.88, caption
   "S$762.80 expected from booked lessons" (hidden at 0), Wallet unchanged; milestone "December to date" /
   "S$1,601.88 of your best month, S$4,689.84". ("Payout" is kept for the Sunday bank transfer.) The design
   still needs redrawing (section 6).
2. **Empty states answered 6 Dec ("No dead ends", `docs/brand.md`), built in F2**: each empty spot offers a
   next step (Home "Free today" + the next lesson, or "Fill your week" / "Send a lesson link"; "Free week",
   "Free day", "All caught up" / "Share your booking page", Completed "Send a lesson link", Cancelled
   "No cancellations."). Until the Invite and Lesson-link journeys exist, those actions open "coming in a
   later update" screens. Still provisional: "Show more lessons",
   "Couldn't load more lessons.", "Couldn't load your schedule." (and requests / lessons), and the
   same-time note when two or more others asked ("… they are told and shown your other open times.").
3. Schedule behaviour not in the designs: "Upcoming" is the Day/Week calendar (only Completed and
   Cancelled are paged lists); Week is the default; tapping Day/Week returns to Upcoming; tapping a day in
   the four-week grid opens Day view; a holiday spanning two weeks is listed once, in its first week; Day
   view also shows that day's holiday and busy rows.
4. **Answered 6 Dec, built in F4.** Google links to an existing login automatically only for
   gmail.com/googlemail.com or a Workspace account (`hd`); otherwise it asks for that login's password once
   (`409 password_needed`); a login with no password (Apple) is not linked (`409 sign_in_another_way`).
5. **Built in F1**: `Fees` raises 1–103 cents to the S$1.04 minimum and charges nothing (no fee) at S$0;
   a confirmed S$0 lesson adds S$0 to "expected". **Answered 6 Dec:** a coach cannot set a S$0 price or one
   under S$1.04. Built for hourly rates (`CoachSport` validates the S$1.04 minimum); lesson and package
   prices still to be checked when lesson and package creation are built (`Lesson#rate_cents` still allows 0).
6. For the Cloud Run deploy task (before any public deploy): rate limiting on the sign-in endpoints,
   boot-time checks for the required environment variables, timeouts on Apple and Google key fetches,
   and pruning of expired sign-in tokens. The rate limit must cover `POST /api/v1/sessions/google` with a
   `password` (it checks the same password) as well as `POST /api/v1/sessions`.
   Password reset: **in the app already**, a per-email limit on each endpoint (Rails `rate_limit`, 5 within
   15 minutes, counted in the app cache, Solid Cache in production; `429 too_many_requests`) and at most one
   new code per account per 60 seconds. **Still needed at deploy**: per-IP limits on `POST /api/v1/passwords/code`
   and `POST /api/v1/passwords/reset` (one IP trying many emails is not caught per email). Accepted: because
   the limit is per email, anyone who knows a person's email can block that person's reset for 15 minutes.
   The app's "Send a new code" waits 60 seconds after each send (countdown "Send a new code in 0:42").
   The daily cleanup (per the data retention policy) must prune expired password reset codes
   (`PasswordResetCode.expired`) alongside the expired sign-in tokens.
   Production has no email provider yet (SMTP or other is Joshua's choice), so the reset code cannot be
   sent in production until one is set up; set `MAIL_FROM` there.
   Never run production at the debug log level: mail bodies, which hold the reset codes, would be logged.
7. Copy in no design (F4): the "Enter your HiCoach password" screen ("{email} already has a HiCoach
   account. Enter its password once to sign in with Google from now on.", password field, "Continue");
   a wrong password reuses "That email and password don't match."; `sign_in_another_way` shows the API's message.
8. **Answered 6 Dec, built in the password reset task:** a person with an email-and-password account resets
   the password by an emailed 6-digit code (15 minutes, 5 wrong tries), from Sign in and from the
   "Enter your HiCoach password" screen. A reset signs out every other device. A reset started from the
   Google-linking screen signs the person in but does not link Google: the next Google sign-in asks for the
   (new) password once. Copy in no design
   (provisional): "Forgot password?"; "Reset your password" / "Enter your email and we'll send you a code." /
   "Send code"; "Enter your code" / "We sent a 6-digit code to {email}. It works for 15 minutes." / "Code" /
   "New password" / "Save and sign in" / "Send a new code" / "We sent a new code."; the API's messages
   "Too many tries. Try again in 15 minutes.",
   "That code didn't work. Ask for a new one." and "Use a password of 6 to 128 characters." (the password
   rule is Devise's configured length, 6 to 128; v2 had no password rule of its own); the email (subject
   "Your HiCoach code", "Your HiCoach code is 123456. It works for 15 minutes. If you didn't ask for it,
   you can ignore this email.").
9. Open, for Joshua (asked 6 Dec): the S$1.04 price floor is checked on the hourly rate. A 30-minute lesson
   at S$1.04 an hour costs S$0.52 (charged S$1.04). Recommended: check the floor on each lesson's price at
   lesson creation. Also asked 6 Dec: raise the minimum charge to S$1.05 so the coach always receives at least
   1 cent (fee rounding up makes the fee the whole S$1.04); slice 2 follow-ups 6, 9 and 11 (plan); and a data
   retention schedule (5 years for money records, housekeeping pruned, chat media 1 year).

## 8. What Joshua must supply (never commit these)

- **Codemagic (new 6 Dec):** an environment group `hicoach_app_config` with `API_BASE_URL`,
  `GOOGLE_CLIENT_ID`, `APPLE_SERVICE_ID`, `APPLE_REDIRECT_URI`, `GOOGLE_IOS_CLIENT_ID`,
  `GOOGLE_REVERSED_CLIENT_ID` (see the header of `codemagic.yaml`). The build stops if `API_BASE_URL` is
  empty; the iOS Google step is untested on a real Codemagic build. Apple Developer: the Services ID's
  return URL is `https://<api host>/api/v1/sessions/apple/callback`; backend `APPLE_CLIENT_IDS` holds both
  `com.app.hiCoach` and the Services ID.

- Backend (Secret Manager / Cloud Run): `DEVISE_JWT_SECRET_KEY`; `GOOGLE_CLIENT_IDS` and
  `APPLE_CLIENT_IDS` (comma-separated); `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`,
  `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY`, `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT`
  (`bin/rails db:encryption:init`); `SAMPLE_COACH_PASSWORD` for development only.
- App (Codemagic): `--dart-define` `API_BASE_URL`, `GOOGLE_CLIENT_ID` (web client, also in the
  backend's `GOOGLE_CLIENT_IDS`), `APPLE_SERVICE_ID`, and after task 0b `APPLE_REDIRECT_URI` (with the
  Apple Services ID's return URL set to the backend callback in Apple Developer); iOS build settings `GOOGLE_IOS_CLIENT_ID` and
  `GOOGLE_REVERSED_CLIENT_ID` (Info.plist reads them; empty values ship a broken URL scheme).
- **Before the next Codemagic iOS build:** enable "Sign in with Apple" on App ID `com.app.hiCoach`
  and regenerate the provisioning profile — `ios/Runner/Runner.entitlements` now requires it, so
  signing fails until then.
- Official Google "G" and Apple logo artwork from their brand kits for the sign-in buttons.
- A staging backend on Cloud Run so the app can be tried on a phone (a separate task; the deploy
  workflow isn't written yet).

## 9. Key files

- Spec: `docs/requirements.md` (product rules; many decisions dated 5 Dec 2026). Data model:
  Claude Doc "HiCoach v2 — Data model" (claude.ai artifact RUbmb1adv1ybDR2UMemRxU), approved 5 Dec.
- Plan: `docs/superpowers/plans/2026-12-05-slice-1-foundations.md`. Design spec:
  `docs/superpowers/specs/2026-12-04-app-design-design.md`. Screens: `design/README.md`,
  `design/canvas/project/*.dc.html`, design system `design/system/project`.
- API contract: `docs/api/README.md`, exact sample responses `docs/api/examples/*.json` (the backend
  tests assert them; the app tests parse them).
- Backend: services `backend/app/services/coach/*` and `identity/*`; controllers
  `backend/app/controllers/api/v1/**`; sample week `backend/db/seeds/sample_world.rb`; fixtures
  `backend/test/fixtures/*.yml` (now = Sat 12 Dec 2026 8:45 am SGT).
- Mobile: `mobile/lib/app/{router,providers}.dart`, `core/api`, `core/auth`, `core/format/sg_format.dart`,
  `core/models/lesson_card.dart`, `core/widgets/*`, `features/auth/*`; test helpers `mobile/test/support/*`.
