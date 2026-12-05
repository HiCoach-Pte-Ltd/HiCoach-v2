# Handover: slice 1 (foundations, sign-in, Home, Schedule), 5 Dec 2026

For the next Claude Code session taking over HiCoach v2 development. Read this file first, then
`CLAUDE.md`, then the plan. Everything below was true at 11:30 pm SGT on Sat 5 Dec 2026.

## 1. Where things stand

**Slice 1 is 8 of 11 tasks done.** Branch `feature/slice-1-foundations` (pushed; draft pull request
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
| 9 | Home on the app | ⏸ **stopped mid-task** (usage limit). Partial, unreviewed work saved on branch `wip/task-9-home` (commit b525cbf) | — |
| 10 | Schedule on the app | ⬜ not started | — |
| 11 | End-to-end check and hand-over | ⬜ not started | — |

**Verified at hand-over** (on `feature/slice-1-foundations` at 19b0619):
- Backend: `bin/ci` green — 215 runs, 655 assertions, 0 failures; rubocop, brakeman, bundler-audit, importmap audit, seeds.
- Mobile: `flutter test` 89/89 passing; `dart analyze --fatal-infos` no issues; `dart format` clean.

**Everything else from 5 Dec is merged into `main`**: PR #23 (area 1 designs), #24, #26, #27 (website
fixes), #25 (spec decisions + this plan).

## 2. What to do next, in order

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
- **R6/R8 "This week" and "December so far"** (`Coach::HomeSummary`): computed from lessons at full
  lesson price (gross) — lessons in the window with status confirmed or completed, plus lessons
  whose `Cancellation#charged?` is true (waived or not). Week = Mon–Sun containing now (Singapore);
  month = the whole calendar month (lessons booked later in the month count); best month = highest
  earlier calendar month on the same basis. `this_week_cents` is null for a coach who has never had
  a counted lesson (never S$0). Wallet = coach earnings − withdrawals (real money after fees).
  **Joshua has not yet answered whether these should be gross or after HiCoach's fee** (section 7).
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
- **R17** Apple sign-in is off on Android in this slice (needs an Android callback activity, a
  backend callback route and a spec entry). iOS has it.
- Session: a 401 only signs out if it came from the token that is still stored (no stale 401s);
  offline at launch keeps the token and offers retry; unreadable secure storage clears and shows
  Sign in.

**Task 9 (Home) decisions** — give these to the implementer:
1. Requests badge on the Schedule tab shows 4 ("Schedule, 4 requests waiting"); no Messages badge
   (the API has no unread count yet).
2. Inject a clock (Riverpod provider) so tests pin Sat 12 Dec 2026 8:45 am SGT; greeting "Morning"
   before 12:00, "Afternoon" before 18:00, else "Evening", + ", Daniel".
3. Header date "Saturday 12 December"; "2 lessons" / "1 lesson"; none → EmptyStateCard.
4. Money: `S$400` This week, `S$1,486` Wallet; null this_week or best month → no figure (never
   S$0). "Withdraw by 11:59 pm tonight to be paid Sun 13 Dec" ("tonight" when the cutoff is today;
   otherwise "Withdraw by 11:59 pm Sat 19 Dec to be paid Sun 20 Dec"). Withdraw is a small text
   button that does nothing yet.
5. Milestone "December so far" / "S$2,480 of your best month, S$3,240", progress capped at 100%.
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

## 6. Design follow-ups (canvas: claude.ai artifact Y3sxKFgBNy7ApATXUyVBPU; files in `design/`)

- Home and Requests boards show **3** requests; the data has **4** (R11). Update the Home tab badge,
  the Requests tab count and add Priya Lim's request card ("James Wu also asked for this time…").
  Update `design/test_canvas.py` and republish the canvas (publish with `file_path`
  `design/canvas/project/canvas.json`, `root` `design/canvas`, read published files first).
- A "Declined" status chip isn't designed; the app uses the Cancelled look with a block icon.
- On Android, the Sign in line "New to HiCoach? Start with Google or Apple." mentions Apple, which is
  hidden there; proposed Android copy: "New to HiCoach? Start with Google."

## 7. Questions waiting for Joshua

1. **"This week" and "December so far": full lesson prices, or what the coach receives after the
   3.4% + $1 fee?** Built as full prices (as the design shows S$400); one-line change in
   `Coach::HomeSummary` if he wants after-fee.
2. **Apple sign-in on Android** — wanted now? Needs a callback route on the backend, an Android
   activity and a spec line.
3. The Android Sign in copy and the Declined chip (section 6).
4. **HiCoach-paid promo codes**: does the coach still receive the full price, and is the fee on the
   full or discounted price? (Recorded as open in `docs/requirements.md`, Promo codes.)

## 8. What Joshua must supply (never commit these)

- Backend (Secret Manager / Cloud Run): `DEVISE_JWT_SECRET_KEY`; `GOOGLE_CLIENT_IDS` and
  `APPLE_CLIENT_IDS` (comma-separated); `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`,
  `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY`, `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT`
  (`bin/rails db:encryption:init`); `SAMPLE_COACH_PASSWORD` for development only.
- App (Codemagic): `--dart-define` `API_BASE_URL`, `GOOGLE_CLIENT_ID` (web client, also in the
  backend's `GOOGLE_CLIENT_IDS`), `APPLE_SERVICE_ID`; iOS build settings `GOOGLE_IOS_CLIENT_ID` and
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
