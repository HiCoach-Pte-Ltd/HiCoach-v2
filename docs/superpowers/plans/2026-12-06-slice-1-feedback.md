# Slice 1 follow-up: Joshua's 6 Dec feedback — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task.

**Goal:** Apply Joshua's review feedback on pull request #28 before it merges: the S$0 and S$1.04 fee rules, Home's money wording, and screens that give the coach a next step instead of an empty state.

**Branch:** `feature/slice-1-foundations` (pull request #28, not merged yet).

**Spec:** `docs/requirements.md` — "Fees and payments" (Minimum charge, Nothing to pay) and Wallet → "Home's money figure" (wording, Decided 6 Dec); `docs/brand.md` → "Voice and UI copy" → "No dead ends" (Decided 6 Dec); designs `design/canvas/project/Home-new-coach.dc.html` (the day-one Home: each empty spot is an action), `Home.dc.html`, `Schedule-week.dc.html`, `Schedule-day.dc.html`, `Requests.dc.html`.

## Global Constraints

- All times are Singapore time; all money integer cents, SGD; shown as `S$80`, `S$1,486`, `S$96.50`.
- Business rules and figures live only in `backend/app/services/`; the app formats what the API sends.
- Screens follow `docs/brand.md` tokens (never hex in widgets); one primary button per screen; nothing under the 12px caption; copy says "lesson"; sentence case; no exclamation marks.
- Every change comes with tests; `bin/ci` and the mobile gate (`dart format --output=none --set-exit-if-changed .`, `dart analyze --fatal-infos`, `flutter test`) pass.
- The example files in `docs/api/examples/` are the contract: the backend asserts them exactly; the app parses them.

---

### Task F1: Fee rules for S$0 and small payments, and the next lesson on Home (backend)

**Files:** `backend/app/services/fees.rb` and its test; `backend/app/services/coach/home_summary.rb` and its test; `backend/test/integration/api/v1/coach/home_test.rb`; `docs/api/README.md`; `docs/api/examples/coach_home.json`.

1. **Fees** (spec "Minimum charge" and "Nothing to pay", both Decided 5 Dec). Every method takes the amount due in cents (≥ 0):
   - `Fees.charge_cents(amount)`: 0 → 0 (no payment goes through); 1–103 → 104 (raised to the S$1.04 minimum); otherwise the amount.
   - `Fees.fee_cents(amount)`: 0 when the charge is 0; otherwise `floor(charge × 3.4%) + 100` on the charge.
   - `Fees.coach_receives_cents(amount)`: charge − fee.
   - Tests: 0 → 0/0/0; 1 → 104/103/1; 103 → 104/103/1; 104 → 104/103/1; 105 → 105/103/2; 9750 → 9750/431/9319; and the spec table 10000→440, 5000→270, 13000→542, 100000→3500. A negative amount raises `ArgumentError`.
   - `HomeSummary#booked_cents` keeps calling `Fees.coach_receives_cents`; add a test that a confirmed S$0 lesson later this month adds 0 (never a negative "more booked").
2. **Next lesson** for the "no lessons today" state. `today.next_lesson`: the coach's first lesson with status `confirmed` or `waiting_for_student` that starts on a later Singapore day than today, as a lesson card (`Coach::LessonCard`, same shape as `today.lessons` items), or `null` when there is none. Always sent, whether or not today has lessons (the API sends facts; the app decides what to show).
   - Tests: the sample's value (Daniel at Sat 12 Dec 2026, 8:45 am: the first such lesson after Saturday — read the fixtures for which one); a lesson later today is not "next" (it is in `today.lessons`); `waiting_for_coach`, cancelled, declined and completed lessons are skipped; a new coach gets `null`.
   - `docs/api/README.md` (GET /api/v1/coach/home) and `docs/api/examples/coach_home.json` updated with the real sample value; the exact example tests (fixtures and seed) stay green.
3. Commit: "Backend: fee minimum and S$0 rule; Home's next lesson".

### Task F2: Home money wording and action-led empty states (app)

**Files:** `mobile/lib/features/home/*`, `mobile/lib/features/schedule/*`, `mobile/lib/core/widgets/*` (empty-state card, coming-later screen), `mobile/lib/app/router.dart`, the matching tests, `mobile/test/support/parse_example.dart` if the model changes.

Consumes Task F1's `today.next_lesson` (`HomeSummary.fromJson` strict: key required, value a lesson card or null).

1. **Money card wording** (spec, Decided 6 Dec): the first stat's label "Earned so far" becomes **"Month to date"** (value `S$1,601.88`); the caption under it becomes **"S$762.80 expected from booked lessons"** (hidden when `booked_cents` is 0); Wallet unchanged. Milestone title **"December to date"** (`month.name` + " to date"), sub unchanged: "S$1,601.88 of your best month, S$4,689.84".
2. **No dead ends** (`docs/brand.md`, Decided 6 Dec). Replace each empty state:

   | Where | Now | Becomes |
   |---|---|---|
   | Home, Today, no lessons today, a next lesson exists | "No lessons today" / "A quiet day. New lessons show here." | Header count line "Free today"; under the TODAY eyebrow a caption "Next lesson · Mon 14 Dec" (SgFormat day of the next lesson) and that lesson's card (HcLessonCard) |
   | Home, Today, no lessons today and no next lesson | same | Empty-state card with action: title "Fill your week", body "Send a lesson link on WhatsApp. Your student confirms and pays in HiCoach.", action "Send a lesson link" |
   | Home, money, coach has never earned (`earned_cents` null) | money section hidden (or Wallet only) | As `Home-new-coach.dc.html` draws it: title "Invite a student", line "Money from lessons shows here.", action "Invite" (match the board's layout; the Wallet cell still shows when `wallet_cents` > 0) |
   | Schedule week list, a week with no lessons | "No lessons this week" | "Free week" with a text button "Send a lesson link" |
   | Schedule day view, a day with no lessons | "No lessons this day" | "Free day" with a text button "Send a lesson link" ("No more lessons today", which is designed, stays) |
   | Requests, none waiting | "No requests waiting" / "New lesson and reschedule requests show here." | Title "All caught up", body "Share your booking page so students can ask for times.", action "Share your booking page" |
   | Completed, none | "No completed lessons yet" / "Lessons you have given show here." | Title "Lessons you teach show here", body "Each one keeps its notes and payment.", action "Send a lesson link" |
   | Cancelled, none | "No cancellations" / "Cancelled and declined lessons show here." | "No cancellations." only (good news, no action) |
   | Errors | "Couldn't load …" + "Try again" | unchanged |

   Actions are secondary or text buttons, never a second primary. Until their journeys are built, "Send a lesson link" opens a coming-later screen "Lesson links are coming in a later update." and "Invite" / "Share your booking page" open "Inviting students is coming in a later update." (reuse `ComingLaterScreen` with a message parameter; keep the tab bar). These routes are the only thing that changes when the journeys land.
3. Tests: the money strings; each row of the table (including both Home "today" variants and the never-earned money state); each action opens its coming-later screen; no text "No lessons this week", "No lessons this day", "No requests waiting", "No completed lessons yet" remains anywhere in `lib/`.
4. Commit: "App: Home money wording; next steps instead of empty states".
