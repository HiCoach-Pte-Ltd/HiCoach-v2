# Slice 2: the four coach journeys — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A coach can answer requests (accept or decline bookings, series and reschedules), open a lesson, reschedule it, cancel it (with the late-cancel waiver), and set a holiday, with every rule decided in the Rails services and the Flutter app showing what the API returns.

**Architecture:** Each journey is one or two services in `backend/app/services/` that run inside a per-coach database lock, change lesson records, and record what follows from the change (penalty points, notifications to send, the charge and credit decision on the `Cancellation`). Read endpoints return previews whose outcome sentences are written by the backend, so the rules and their wording live in one place. The app adds a lesson details screen, the reschedule, cancel and holiday flows, and live Accept / Decline on Requests. Payments, credit ledgers, push and email delivery and Google Calendar writes stay out; what each journey decides about them is recorded so the later slices can carry it out.

**Tech Stack:** as slice 1: Rails 8.1, Ruby 3.4.13, PostgreSQL 16, Solid Queue, minitest; Flutter 3.50.1, go_router, flutter_riverpod, dio, intl.

**Spec:** `docs/requirements.md` — Logic flows: "Booking a lesson" (unanswered and short-notice bookings, notifications), "Charging and credits" (the held-amount table), "Recurring lessons" (series, holidays, series pop-up, 4 weeks ahead), "Coach holidays", "Waiving a late cancellation", "Series cancellations and holidays", "Rescheduling", "Cancellations", "Weather", "Google Calendar sync". Data model: Claude Doc "HiCoach v2 — Data model" (https://claude.ai/artifact/RUbmb1adv1ybDR2UMemRxU). Screens: `design/README.md` and `design/canvas/project/{Requests,Lesson-details,Series-edit-sheet,Reschedule-pick,Reschedule-sent,Reschedule-accepted,Cancel-reason-sheet,Late-cancel-waive,Holiday-dates,Holiday-review,Holiday-review-short-notice,Holiday-done}.dc.html`. Rulings: `docs/handover/2026-12-05-slice-1-handover.md` §4 (binding) and §5 (deferred findings this slice picks up). Copy: `docs/brand.md`, including "No dead ends".

**Branch:** `feature/slice-2-coach-journeys`, from `main` after pull request #28 is merged **with** the slice 1 feedback plan (`docs/superpowers/plans/2026-12-06-slice-1-feedback.md`, tasks F1 and F2: `today.next_lesson`, the fee minimum, the "No dead ends" empty states). This plan assumes both are on `main`.

## Questions for Joshua (answer before building)

**Answered 6 Dec 2026:** 1, 2, 3, 4, 5, 7, 8 and 10 as recommended; 6 as recommended; 11 as recommended
(rules recorded in `docs/requirements.md`, "Coach journeys: rules decided 6 Dec 2026"). Joshua widened three:

- **6, follow-up (open):** a series is booked, and in a later week someone else wants a one-off at that time.
- **9, widened (open):** a student changes the regular time for a period only (a school holiday) and goes
  back afterwards; and a week that is taken at the new time must not stop the series: that week is missed or
  moved on its own.
- **11, widened (open):** waiving can be partial: the coach chooses how much of the charge stands (e.g. 0.6
  of a credit), for a late cancellation, weather, or rain near the end of a lesson.

Tasks 7, 8 and 9 wait for these answers; the other tasks can start.

Each changes what gets built. My recommendation is first; a "yes" is enough.

1. **How a lesson is paid, before payments and credits exist.** The screens say "1 credit reserved from Lisa's package", "S$80 hold on the card", "1 credit goes back". No credit, package or payment records exist yet (the data model's credit batch, credit reservation and payment come with packages and Airwallex). Options: **(a, recommended)** add one snapshot column `lessons.reserved_credit_minutes` (and the same on series) so each lesson knows its credit part; the card part is the rest of the price; whether a hold exists is worked out from the hold rule (placed 6 days before the lesson). Cancellations record the decision (charged, reserved credits returned, lesson back as credit) and the packages/payments slices carry it out; (b) build the credit batch / reservation / entry tables now, with no purchase or use, so returns are real ledger entries; (c) record nothing and show no payment lines until payments exist. (a) is the smallest that lets every designed sentence be true to the rules; (b) builds half a ledger that the packages slice would rework.
2. **He / she in the copy.** The boards use pronouns ("She pays by card", "His lessons resume", "as if he had cancelled", "Until she does", "back in her package"). We store no pronouns. **Recommended:** reword with names or none, as listed in "Wording changes" below; or (b) ask users for pronouns (a profile field, not designed).
3. **Notifications.** The spec has push, in-app and email, with reminder schedules and the coach's alarm pop-up; there is no device-token, push or email set-up yet, and students have no app. **Recommended:** each journey records a `Notification` row (who, kind, lesson) and nothing is delivered; a later notifications slice adds delivery, reminders and the alarm pop-up. The designed copy ("Sarah Chen and Lisa Moh have been told") stays, on the understanding that v2 is not released before delivery exists. Or (b) build push delivery (Firebase Cloud Messaging) to coaches now; students still could not receive anything.
4. **Google Calendar writes.** Nothing holds a usable Google token yet (the connect screen is not built; Google's app verification is pending). **Recommended:** no calendar writes and no outbox in this slice; the calendar slice syncs from lesson state (confirmed lessons have an event, cancelled ones don't), which catches up every change made before it. The screens' calendar lines are worked out from which people have a calendar connection, as decided on 5 Dec. Or (b) record a pending-change row per write now.
5. **Requests inside a new holiday.** The spec cancels "every lesson" in a coach holiday; it does not say what happens to requests waiting in those dates (bookings, a series request whose lessons fall in them, a student's reschedule to a time in them). The short-notice board's dates (Mon 14 – Wed 16 Dec) cover James Wu's, Priya Lim's and Sarah Koh's waiting requests, which the board does not show. **Recommended:** decline them automatically when the holiday is set (no penalty point, the student is told), and add a line to the review screen: "2 requests in these dates are declined: James Wu and Priya Lim." For a series request only its lessons inside the holiday are skipped, not the whole series. Or (b) leave them for the coach to answer (accepting one would then fail with "you're on holiday").
6. **A booking and a series request for the same time.** Accepting one request declines "every other pending request for that time". When a one-off booking clashes with one week of a waiting series request (or the reverse), which goes? **Recommended:** the literal rule, checked within the 4 weeks lessons are created ahead: accepting either declines the other whole, and both cards say so beforehand ("Sarah Koh also asked for this time…"). Or (b) accepting a booking leaves the series request waiting and that week is skipped if the series is accepted later.
7. **Penalty point for a coach cancelling within 24 hours for weather or at the student's request.** The spec gives a point for "less than 24 hours before" under "Coach cancels", and separately makes weather and student-asked cancellations charged. **Recommended:** no point for either (weather is not the coach's fault; "the student asked" can be contested by the student within 48 hours, which is the guard against abuse). Or (b) a point whatever the reason.
8. **Coach cancels "This and all later lessons" of a series.** The spec covers the student cancelling a series and the series pop-up for "cancellation"; the boards draw the pop-up only for Reschedule. **Recommended:** the Cancel button on a series lesson opens the same sheet ("Cancel which lessons?"); "This and all later lessons" ends the series: every created lesson from this one on is cancelled with the chosen reason, a penalty point for each one less than 24 hours away (reason Other), and no more are created. Or (b) a coach can cancel only one lesson at a time; ending a series is for the student or a later slice.
9. **Rescheduling "This and all later lessons" when some later weeks are not free.** The design draws only "This lesson only". **Recommended:** build "This and all later lessons" now: the series moves to the new weekday and time from that lesson on; the time is offered only if it is free in every created week (4 weeks ahead); otherwise the picker shows it as taken and says which date clashes. Or (b) only "This lesson only" in this slice (the sheet shows one option).
10. **The credit a weather cancellation gives.** The spec says "1 credit to book with that coach again". For a 90-minute or 2-hour lesson, is it 1 credit or the lesson's length? **Recommended:** the lesson's length (the lesson back as credit, matching "credit for the time not played" for rain during the lesson). Or (b) always 1 credit.
11. **How long a coach can waive a late cancellation.** The spec sets no limit. **Recommended:** until 2 weeks after the lesson's end time, the same limit as a coach-issued credit refund. Or (b) no limit.

### Wording changes (needed by question 2, recommended)

| Board | Drawn | Becomes |
|---|---|---|
| Cancel-reason-sheet | Priya isn't charged. The S$80 hold on her card is released. | Priya isn't charged. The S$80 hold on the card is released. |
| Holiday-review | Sarah isn't charged. She pays by card. | Sarah isn't charged. Nothing is taken from the card. |
| Holiday-review (students) | Her lessons resume Thu 31 Dec. / His lessons resume Mon 21 Dec. | Lessons resume Thu 31 Dec. / Lessons resume Mon 21 Dec. (the row title is the name) |
| Holiday-done | Sarah isn't charged; Lisa's credit is back in her package. | Sarah isn't charged; Lisa's credit is back in the package. |
| Late-cancel-waive | …as if he had cancelled in time. | …as if James had cancelled in time. |
| Reschedule-pick | Lisa gets the new time to accept. Until she does, Chloe's lesson stays at Sat 12 Dec, 11:00 am. | Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson stays at Sat 12 Dec, 11:00 am. |
| Reschedule-sent | If she declines or doesn't answer in time, … | If Lisa declines or doesn't answer in time, … |

## Calls made in this plan (open to Joshua's correction)

- **Outcome sentences come from the backend** as ready text (`outcome: [String]`), built in one copy module and tested against the boards' words. The app shows them as given. Dates inside them are written "Thu 31 Dec"; relative words ("today", "tomorrow") stay the app's, from Singapore time. (`design/README.md` left this open "when the API is designed".)
- **What each journey records but does not carry out:** charges and card holds (payments slice), credits returned or added (packages/credits slice), notification delivery (question 3), calendar writes (question 4). No `CoachEarning` is created in this slice: the spec charges a student cancellation "at the moment of cancellation", which needs the card or credit charge to exist first. So Home's "Month to date" does not change when a coach cancels "at the student's request" or for weather until the payments slice.
- **Penalty points are recorded** (`PenaltyPoint`: coach, lesson, reason, given at). Hiding the profile from search at 5 points and the 14-day reset are worked out from them in the search slice (search is not built).
- **"The student asked"** is stored as a `Cancellation` with reason `student` and `cancelled_by` the coach: it follows the student cancellation rules (charged; the lesson back as credit before the window; waivable inside it) and stays contestable. **Weather** is reason `weather`. **Other** is reason `coach`.
- **Coach-cancelled, auto-declined and lapsed lessons:** a decline by the coach sets the lesson to `declined` with no `Cancellation`; a request declined because the coach accepted another is `declined` plus a `Cancellation` with reason `another_booking_accepted`; a request with no answer in time is `cancelled` with reason `no_answer_from_coach` (both reasons already exist).
- **Answer deadline** (`answer_by`): a booking made at least 1 hour before its start must be answered by 1 hour before the start; one made later, by the start. A reschedule request uses the same rule on its new time, and is never answerable after the lesson's original start. A job every minute lapses what is past its deadline.
- **Competing requests** are matched at minute precision: two times compete when they overlap by at least one whole minute (fixes the handover's "sub-minute overlaps" finding). Waiting bookings, waiting series requests (their lessons within 4 weeks), waiting reschedule requests (their new time) and lesson links waiting for the student all compete; a declined reschedule request leaves its lesson as booked.
- **Accepting is refused only by a confirmed lesson or a holiday** at that time (`409 time_taken` / `409 on_holiday`). A Google Calendar busy block does not stop the coach accepting: it is the coach's own calendar and the coach is choosing.
- **One write at a time per coach:** every service that changes a coach's lessons runs inside `CoachLock.with(coach)` (a PostgreSQL transaction-level advisory lock on the coach id). This also covers `Lesson#move_to!` (handover §5: "lock when services move lessons").
- **Series lessons are created 4 weeks ahead:** every lesson starting before 00:00 Singapore time on today + 28 days exists; a daily job extends each active series and skips coach holidays and the learner's student holidays. Series get the booking-time snapshots lessons need (`rate_cents`, `cancellation_window_hours`, `court_booker`, `title`, `reserved_credit_minutes`) and `lessons_created_until` (data model: "how far ahead lessons have been created").
- **Reschedule picker:** 7 days from today, pageable to 4 weeks; slots start on the hour inside the coach's weekly hours, are as long as the lesson, and must fit inside one block of hours. A slot is taken by a confirmed lesson, a lesson waiting for the student, a holiday or a busy block; a waiting request does not take it. Times already started are not offered. Travel time and minimum notice are not applied: the coach settings for them do not exist yet and their defaults are 0 minutes and none. The designed day strip starts on Sun 13 Dec (tomorrow); this plan starts it today, because a same-day move is allowed by the spec; the example uses `from=2026-12-13` to match the board.
- **Only times the picker offers can be sent** (`422 slot_not_offered` otherwise). A coach cannot propose a reschedule while one is waiting on that lesson (`409 reschedule_waiting`); the lesson screen then shows the waiting request.
- **Holidays:** whole Singapore days, starting today or later, not overlapping another holiday of the coach's (`409 holiday_overlaps`). A lesson that has already started is not cancelled. Editing or removing a holiday is not designed and not built.
- **"Resume" and "carry on"** on the holiday screens: a student whose series lost a lesson gets "Lessons resume <the series' first date after the holiday>"; a student who lost only one-off lessons gets "<Learner>'s lessons carry on <their next lesson after the holiday>"; with neither, the line is "Gets your holiday dates." (not drawn).
- **The "Lisa accepted" banner** (Reschedule-accepted) shows on the lesson screen while the latest reschedule request was the coach's, the student accepted it, and the lesson has not started. "Moved from Sat 12 Dec, 11:00 am" shows whenever the lesson has moved.
- **A development-only command plays the student's answer** to a coach's reschedule request (`bin/rails "dev:answer_reschedule[LESSON_ID,accept]"`), so the waiting and accepted screens can be seen locally. It refuses to run outside development.
- **Calendar sample data:** the design draws Daniel and the sample students as connected (`design/README.md`, Decided 5 Dec item 5), so the fixtures and the seed add calendar connections for Priya Lim, Lisa Moh, Sarah Chen and Ravi Nair. Board-specific states that would change the sample's figures (Sarah Chen's and Chloe's lessons inside the holiday, Chloe's one-off Wed 16 Dec lesson for the short-notice board) are built inside the tests that need them, not in the fixtures, so Home's figures and `coach_schedule.json` do not change.
- **Undrawn copy**, proposed (please check):

  | Where | Copy |
  |---|---|
  | Cancel sheet, Weather (Priya, Sun 13 Dec 8:00 am) | "Priya is charged S$80 and gets 1 credit hour to book with you again." / "No penalty point: weather cancellations don't count." / calendar line |
  | Cancel sheet, The student asked, before the window | "Priya is charged S$80 and gets the lesson back as 1 credit hour with you." / calendar line |
  | Cancel sheet, The student asked, inside the window | "Priya is charged S$80: the lesson is inside your 24-hour cancellation window. You can waive this afterwards." / calendar line |
  | Cancel sheet, a lesson paid with credits, Other | "Priya isn't charged. 1 credit goes back to Priya's credits." |
  | Cancel sheet, title for a series lesson | "Cancel which lessons?" with "This lesson only" / "This and all later lessons" (question 8) |
  | Lesson screen after a waiver | "Waived Sat 12 Dec. James got this lesson back as 1 credit hour." |
  | Requests, after Accept | "Lesson confirmed." — or, when others were declined, "Lesson confirmed. Priya Lim was told the time is taken." |
  | Requests, after Decline | "Declined. James Wu is told and shown your other open times." |
  | Reschedule picker, a day with no free time | "No free times on Sun 13 Dec." with a text button "Next free day: Mon 14 Dec" (No dead ends) |
  | Holiday entry point | Schedule, Week view, under the four-week grid: text button "Set a holiday" (no board shows where the journey starts) |
  | Holiday review, requests line | question 5 |
  | Errors from an action | the API's `message` in a snackbar, then the screen reloads |
- **Declined chip:** the app keeps the slice 1 look (Cancelled style with a block icon) until the design for handover §7.2 is drawn.

## Scope

In: answering every kind of request (accept, decline, auto-decline of competing requests, the answer deadline and its timer); accepting a series and creating its lessons 4 weeks ahead on a rolling basis; the lesson details screen; the coach proposing a reschedule (this lesson, or this and all later); accepting or declining a student's reschedule; the coach cancelling (Weather, The student asked, Other; this lesson or this and all later); waiving a late cancellation; setting a coach holiday (with the short-notice rules); penalty points recorded; notifications recorded (question 3).

Out, and left to later slices: card checks, holds, charges and refunds (Airwallex); credit batches, reservations and package money (question 1); notification delivery, reminders, the alarm pop-up and the daily briefing (question 3); Google Calendar reads and writes (question 4); rain reports ("Report rain" opens the coming-later screen), coach no-show, contests; Message (chat; coming-later screen); editing notes, title or place; a holiday for one student; removing or editing a holiday; search hiding at 5 points; the student side of every journey (app and web).

### How the journeys end while the student side does not exist

- **Coach reschedules (journey 3):** ends at "Request sent to Lisa" (Reschedule-sent). The lesson keeps its time and shows "Reschedule requested" until the student answers, which only the development command above can do. When the request lapses (the original start time arrives), the lesson goes ahead as booked.
- **Coach answers a student's reschedule** (Alex Tan) and **accepts or declines bookings and series:** complete in this slice; the student is "told" by a recorded notification only.
- **Coach cancels and sets a holiday:** complete; the money and credit effects are recorded decisions.

Untestable end to end until later slices: a student accepting or declining a coach's reschedule (service-tested and playable through the development command only); anyone receiving a notification; calendar events moving or disappearing; any hold released, card charged or credit returned for real; the alarm pop-up for requests.

## Global Constraints

- All times are Singapore time (Asia/Singapore, UTC+8, no daylight saving); stored in UTC; "day", "today", "within 24 hours" and holiday dates are worked out in Singapore time.
- All money is SGD in integer cents, shown `S$80`, `S$1,486`, `S$96.50`. Credits are stored as minutes (data model: 1 credit = 60 minutes) and shown `1 credit`, `0.75 credit`, `1.5 credits`.
- Business rules (who is charged, what goes back, penalty points, what is free, what competes) live only in `backend/app/services/`; controllers call services; the app never works them out.
- The spec's numbers: coach answers at least 1 hour before the lesson (short-notice bookings: by the start); coach cancellation penalty when less than 24 hours before; 1 point per lesson; student cancellation window from the lesson's `cancellation_window_hours` snapshot (default 24); series created 4 weeks ahead; holds placed 6 days before the lesson.
- Screens follow `docs/brand.md` and `design/system/project/tokens.json`: tokens only, never hex in widgets; primary buttons are Ink text on Emerald 500; one primary button per screen; nothing under the 12px caption; copy says "lesson"; sentence case; no exclamation marks; No dead ends.
- A screen names Google Calendar only for the people who have connected one.
- The example files in `docs/api/examples/` are the contract: the backend asserts each one exactly against the sample data; the app parses each with its real model classes.
- Every new error uses the one shape `{"error": {"code", "message"}}` and is listed in `docs/api/README.md`. A lesson, series or request that is not the signed-in coach's answers `404 not_found`, never 403 (no hint that it exists).
- Every change comes with tests; `cd backend && bin/ci` and `cd mobile && dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos && flutter test` pass before a task is done.
- No secrets in the repo. Commits end with the attribution lines the harness gives.

## Review Focus

1. **A request answered at or after its deadline** (1 hour before; the start for a booking made inside the hour) is refused and later lapsed by the timer, never confirmed — Task 4 `test_too_late_to_accept`, Task 6 `test_lapses_exactly_at_answer_by`.
2. **Competing times that only touch or overlap by seconds** (6–7 pm and 7–8 pm; 6:00–7:00:30 and 7:00–8:00) do not decline each other; a partial overlap (6:30–7:30 vs 6–7) does — Task 1 `Overlap` tests and Task 4 `test_touching_requests_do_not_compete`.
3. **The 24-hour line, exactly:** a lesson exactly 24 hours away gives no point, 23 hours 59 minutes gives one, for a coach cancel and for a holiday (set time, not the holiday's first day) — Task 2 `test_penalty_boundary`, Task 10 `test_short_notice_counts_from_set_time`.
4. **Holiday edges in Singapore time:** a lesson at 11:30 pm on the last holiday day is cancelled, one at 12:15 am the next day is not, a lesson already started is not, and the series' next lesson after the holiday is still created by the daily job — Task 10 `test_holiday_edges_in_singapore_time`, Task 5 `test_extend_skips_coach_holiday`.
5. **A double tap or a retry** (Accept, Cancel, Waive, Set holiday sent twice) changes nothing the second time: one cancellation, one penalty point, one holiday, and a `409` — Task 4, 8, 9, 10 `test_second_call_changes_nothing`; the app disables each action button while its call is in flight — Tasks 12–15 `button disabled while sending`.

---

### Task 1: Data for the journeys, and the shared building blocks

**Files:**
- Create: migrations; `backend/app/models/penalty_point.rb`, `backend/app/models/notification.rb`; `backend/app/services/overlap.rb`, `backend/app/services/coach_lock.rb`, `backend/app/services/notify.rb`
- Modify: `backend/app/models/{lesson,recurring_series,reschedule_request,coach_profile}.rb`; `backend/app/services/coach/requests.rb` (use `Overlap`); fixtures `lessons.yml`, `recurring_series.yml`, `calendar_connections.yml`, `users.yml` if needed; `backend/db/seeds/sample_world.rb`
- Test: `backend/test/models/{penalty_point,notification,lesson,recurring_series}_test.rb`, `backend/test/services/{overlap,coach_lock,notify}_test.rb`, `backend/test/lib/sample_world_test.rb`

**Interfaces:**
- Produces:
  - Columns: `lessons.reserved_credit_minutes` int, not null, default 0 (question 1); `recurring_series.rate_cents` int not null, `cancellation_window_hours` int not null default 24, `court_booker` string, `title` string, `reserved_credit_minutes` int not null default 0, `lessons_created_until` date; `reschedule_requests.answered_at` datetime, `answered_by_id` uuid (FK users).
  - `PenaltyPoint` (`coach_profile`, `lesson`, `reason` in `cancelled_within_24_hours holiday_within_24_hours`, `given_at`); `CoachProfile has_many :penalty_points`. Unique on `lesson_id` (one point per lesson).
  - `Notification` (`user`, `kind`, `lesson` optional, `recurring_series` optional, `coach_holiday` optional, `data` jsonb default `{}`, `channel` default `in_app`, `sent_at`, `read_at`). `Notification::KINDS = %w[booking_accepted booking_declined time_taken request_expired series_accepted series_declined reschedule_proposed reschedule_accepted reschedule_declined lesson_cancelled_by_coach coach_holiday late_cancellation_waived]`.
  - `Overlap.overlaps?(a_starts_at, a_ends_at, b_starts_at, b_ends_at) -> Boolean` (true when the shared time is 60 seconds or more).
  - `CoachLock.with(coach_profile) { ... }` — opens a transaction and takes `pg_advisory_xact_lock` on the coach id; yields; returns the block's value.
  - `Notify.record(user:, kind:, lesson: nil, series: nil, holiday: nil, data: {}) -> Notification`.
  - `Lesson#move_to!` takes the row lock (`lock!`) before reading `starts_at`.
  - `Lesson#credit_minutes_reserved` reads the column; `Lesson.taking_time` scope: statuses `confirmed waiting_for_student` (what blocks a slot).

- [ ] **Step 1: Write the failing tests**

```ruby
# test/services/overlap_test.rb
test "touching times do not overlap" do
  refute Overlap.overlaps?(t("2026-12-15 18:00"), t("2026-12-15 19:00"), t("2026-12-15 19:00"), t("2026-12-15 20:00"))
end
test "an overlap under a minute does not count" do
  refute Overlap.overlaps?(t("2026-12-15 18:00"), t("2026-12-15 19:00") + 30, t("2026-12-15 19:00"), t("2026-12-15 20:00"))
end
test "a partial overlap counts" do
  assert Overlap.overlaps?(t("2026-12-15 18:30"), t("2026-12-15 19:30"), t("2026-12-15 18:00"), t("2026-12-15 19:00"))
end
# test/models/penalty_point_test.rb
test "one point per lesson" do
  PenaltyPoint.create!(coach_profile: coach_profiles(:daniel), lesson: lessons(:priya_next_sunday), reason: "cancelled_within_24_hours", given_at: now)
  assert_raises(ActiveRecord::RecordInvalid) { PenaltyPoint.create!(coach_profile: coach_profiles(:daniel), lesson: lessons(:priya_next_sunday), reason: "cancelled_within_24_hours", given_at: now) }
end
# test/services/notify_test.rb
test "records an in-app notification that has not been sent" do
  n = Notify.record(user: users(:priya), kind: "time_taken", lesson: lessons(:priya_request))
  assert_equal "in_app", n.channel; assert_nil n.sent_at
end
test "an unknown kind is refused" do
  assert_raises(ActiveRecord::RecordInvalid) { Notify.record(user: users(:priya), kind: "hello") }
end
# test/models/lesson_test.rb
test "Chloe's lessons are paid from Lisa's package: 60 credit minutes; Priya's are on card" do
  assert_equal 60, lessons(:chloe_today).reserved_credit_minutes
  assert_equal 60, lessons(:ravi_nair_dec_14).reserved_credit_minutes
  assert_equal 0, lessons(:priya_next_sunday).reserved_credit_minutes
end
# test/lib/sample_world_test.rb — the seed matches the fixtures (R2)
test "the seed carries the same payment facts, series snapshots and calendar connections" do
  SampleWorld.load!(anchor_saturday: Date.new(2026, 12, 12))
  assert_equal 60, Lesson.joins(:learner).where(learners: { name: "Chloe" }).first.reserved_credit_minutes
  assert_equal 8000, RecurringSeries.joins(:learner).find_by!(learners: { name: "Sarah Koh" }).rate_cents
  assert CalendarConnection.joins(:user).exists?(users: { name: "Priya Lim" })
end
```

Plus: the existing Requests tests stay green with `Overlap` in place of the private `overlap?`; the existing example tests (`coach_home.json`, `coach_schedule.json`, `coach_requests.json`, `coach_lessons.json`) stay byte-for-byte the same.

- [ ] **Step 2: Run them and see them fail.** Run: `cd backend && bin/rails test test/services/overlap_test.rb test/models test/services/notify_test.rb test/lib/sample_world_test.rb`. Expected: errors (classes and columns missing).
- [ ] **Step 3: Implement** the migrations, models, `Overlap`, `CoachLock`, `Notify`, and the fixture and seed values: `reserved_credit_minutes: 60` on every `chloe_*` and `ravi_nair_*` lesson and on the `chloe_saturdays` and `ravi_mondays` series; `rate_cents: 8000` on every series; calendar connections for `priya`, `lisa`, `sarah_chen`, `ravi_nair`. `Overlap` compares `[a_end, b_end].min - [a_start, b_start].max >= 60`.
- [ ] **Step 4: Run the tests.** Expected: PASS. Run `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: data for the coach journeys; overlap, coach lock, notifications"`

### Task 2: Cancellation rules and outcome wording

**Files:**
- Create: `backend/app/services/lessons/payment.rb`, `backend/app/services/cancellations/rules.rb`, `backend/app/services/copy.rb`, `backend/app/services/cancellations/outcome_lines.rb`
- Modify: `backend/app/models/cancellation.rb`
- Test: `backend/test/services/lessons/payment_test.rb`, `backend/test/services/cancellations/rules_test.rb`, `backend/test/services/copy_test.rb`, `backend/test/services/cancellations/outcome_lines_test.rb`, `backend/test/models/cancellation_test.rb`

**Interfaces:**
- Consumes: Task 1 columns.
- Produces:
  - `Lessons::Payment.new(lesson, now:)` → `#credit_minutes -> Integer`, `#card_cents -> Integer` (`Lesson.price_cents_for(rate_cents, minutes - credit_minutes)`, never below 0), `#hold_placed? -> Boolean` (card_cents > 0 and the lesson starts within 6 days of `now`; a projection of the hold rule until payments exist), `#payer_first_name -> String`.
  - `Cancellations::Rules.decide(lesson:, kind:, now:, set_at: now) -> Decision`. `kind` is one of `coach_other coach_weather coach_student_asked coach_holiday another_booking_accepted no_answer_from_coach`. `Decision` (Struct, keyword_init): `reason` (the `Cancellation` reason), `inside_window` (lesson starts less than `cancellation_window_hours` after `now`), `within_24_hours` (starts less than 24 hours after `set_at`), `charged`, `reserved_credits_returned`, `credit_back_minutes`, `penalty_reason` (nil or a `PenaltyPoint` reason).

    | kind | reason | charged | reserved credits returned | credit back | penalty |
    |---|---|---|---|---|---|
    | coach_other | coach | no | yes | 0 | `cancelled_within_24_hours` when within 24 h |
    | coach_weather | weather | yes | no | lesson length (question 10) | none (question 7) |
    | coach_student_asked | student | yes | no | lesson length before the window, 0 inside | none (question 7) |
    | coach_holiday | coach_holiday | no | yes | 0 | `holiday_within_24_hours` when within 24 h of `set_at` |
    | another_booking_accepted, no_answer_from_coach | same | no | yes | 0 | none |

  - `Cancellation#charged?` true for reasons `student` and `weather`, and `student_holiday` inside the window (R10 extended for weather). `#credit_returned?` unchanged for `student`; true for `weather`. `Cancellation#waivable?(now:)`: charged, inside the window, reason `student` or `student_holiday`, not waived, and `now` within 2 weeks of the lesson's end (question 11).
  - `Copy.money(cents)` (`S$80`, `S$96.50`, `S$1,486`), `Copy.credits(minutes)` (`1 credit`, `0.75 credit`, `1.5 credits`), `Copy.credit_hours(minutes)` (`1 credit hour`, `1.5 credit hours`), `Copy.day(date_or_time)` (`Thu 31 Dec`), `Copy.day_time(time)` (`Sat 12 Dec, 11:00 am`), `Copy.first_name(name)`, `Copy.calendar_line(coach_connected:, students:, plural: false)` where `students` is the first names of connected students: both → "The lesson leaves your Google Calendar and Priya's."; coach only → "The lesson leaves your Google Calendar."; student only → "The lesson leaves Priya's Google Calendar."; neither → nil; `plural: true` → "The lessons leave your Google Calendar and your students'." (coach and at least one student), "The lessons leave your Google Calendar." (coach only), "The lessons leave your students' Google Calendars." (students only).
  - `Cancellations::OutcomeLines.for(lesson:, decision:, payment:, coach_connected:, student_connected:) -> [String]` — the "What happens" lines of the cancel sheet.

- [ ] **Step 1: Write the failing tests**

```ruby
# now = Sat 12 Dec 2026 8:45 am; Priya's lesson is Sun 13 Dec 8:00 am (23 h 15 min away), S$80 on card
test "Other, less than 24 hours away: not charged, hold released, a penalty point" do
  d = Cancellations::Rules.decide(lesson: lessons(:priya_next_sunday), kind: "coach_other", now: now)
  assert_equal ["coach", false, true, "cancelled_within_24_hours"], [d.reason, d.charged, d.reserved_credits_returned, d.penalty_reason]
end
test "test_penalty_boundary" do
  l = lessons(:priya_next_sunday)
  assert_nil Cancellations::Rules.decide(lesson: l, kind: "coach_other", now: l.starts_at - 24.hours).penalty_reason
  assert_equal "cancelled_within_24_hours", Cancellations::Rules.decide(lesson: l, kind: "coach_other", now: l.starts_at - 24.hours + 60).penalty_reason
end
test "weather is charged, gives the lesson's length back as credit, and no point" do
  d = Cancellations::Rules.decide(lesson: lessons(:priya_next_sunday), kind: "coach_weather", now: now)
  assert d.charged; assert_equal 60, d.credit_back_minutes; assert_nil d.penalty_reason
end
test "the student asked, inside the window: charged, nothing back, waivable" do
  d = Cancellations::Rules.decide(lesson: lessons(:priya_next_sunday), kind: "coach_student_asked", now: now)
  assert_equal ["student", true, true, 0], [d.reason, d.inside_window, d.charged, d.credit_back_minutes]
end
test "the student asked, before the window: the lesson back as credit" do
  d = Cancellations::Rules.decide(lesson: lessons(:sarah_chen_dec_17), kind: "coach_student_asked", now: now)
  assert_equal [false, 60], [d.inside_window, d.credit_back_minutes]
end
test "a holiday counts 24 hours from when it is set" do
  ravi = lessons(:ravi_nair_dec_14)   # Mon 14 Dec 7:00 pm
  assert_equal "holiday_within_24_hours", Cancellations::Rules.decide(lesson: ravi, kind: "coach_holiday", now: t("2026-12-13 20:00")).penalty_reason
end
test "payment: Chloe's lesson is 1 credit and no card; Priya's is S$80 on a card already held" do
  assert_equal [60, 0], [Lessons::Payment.new(lessons(:chloe_today), now: now).credit_minutes, Lessons::Payment.new(lessons(:chloe_today), now: now).card_cents]
  p = Lessons::Payment.new(lessons(:priya_next_sunday), now: now)
  assert_equal 8000, p.card_cents; assert p.hold_placed?
  refute Lessons::Payment.new(lessons(:sarah_chen_dec_31), now: now).hold_placed?   # 19 days away
end
test "the cancel sheet's lines for Priya, Other (Cancel-reason-sheet board, question 2 wording)" do
  lines = outcome_lines(:priya_next_sunday, "coach_other")
  assert_equal ["Priya isn't charged. The S$80 hold on the card is released.",
                "You get 1 penalty point, because the lesson is less than 24 hours away.",
                "The lesson leaves your Google Calendar and Priya's."], lines
end
test "no calendar line when neither has connected one" do
  CalendarConnection.delete_all
  assert_equal 2, outcome_lines(:priya_next_sunday, "coach_other").size
end
test "copy formats" do
  assert_equal ["S$80", "S$96.50", "S$1,486"], [Copy.money(8000), Copy.money(9650), Copy.money(148_600)]
  assert_equal ["1 credit", "0.75 credit", "1.5 credits"], [Copy.credits(60), Copy.credits(45), Copy.credits(90)]
  assert_equal "Thu 31 Dec", Copy.day(Date.new(2026, 12, 31))
end
test "a waived late cancellation stays charged; a weather cancellation is charged" do
  assert Cancellation.new(reason: "weather", inside_window: true).charged?
end
test "waivable until 2 weeks after the lesson ends" do
  c = cancellations(:james_wong_late)
  assert c.waivable?(now: now)
  refute c.waivable?(now: lessons(:james_wong_cancelled).ends_at + 14.days + 60)
end
```

Plus a test for each "Undrawn copy" row of the cancel sheet in "Calls made" (Weather; The student asked before and inside the window; a credit-paid lesson with Other), each asserting the exact lines.

- [ ] **Step 2: Run them and see them fail.** Run: `bin/rails test test/services/lessons test/services/cancellations test/services/copy_test.rb test/models/cancellation_test.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** the four modules and the `Cancellation` changes. Wording lives only in `Copy` and the `*Lines` classes. "Within 24 hours" is `lesson.starts_at - set_at < 24.hours`; "inside the window" is `lesson.starts_at - now < cancellation_window_hours.hours`.
- [ ] **Step 4: Run the tests.** Expected: PASS. Run `bin/ci` (the Home tests stay green: nothing here creates earnings).
- [ ] **Step 5: Commit.** `git commit -m "Backend: cancellation rules and outcome wording"`

### Task 3: Lesson details API

**Files:**
- Create: `backend/app/services/coach/lesson_details.rb`; `docs/api/examples/coach_lesson.json`, `docs/api/examples/coach_lesson_cancelled_late.json`
- Modify: `backend/app/controllers/api/v1/coach/lessons_controller.rb` (`show`), `backend/config/routes.rb`, `docs/api/README.md`
- Test: `backend/test/services/coach/lesson_details_test.rb`, `backend/test/integration/api/v1/coach/lesson_test.rb`

**Interfaces:**
- Consumes: Task 2 (`Lessons::Payment`, `Cancellation#waivable?`, `Copy`), `Coach::LessonCard`.
- Produces: `Coach::LessonDetails.new(coach_profile, lesson, now:).call -> Hash`; `GET /api/v1/coach/lessons/:id` → `200`, `404 not_found` for another coach's lesson or an unknown id. Shape (values for `chloe_today` at Sat 12 Dec 8:45 am):

```json
{
  "lesson": "LESSON_CARD (chloe_today)",
  "title": "Chloe's backhand",
  "sport_name": "Tennis",
  "court_booker": "student",
  "payment": { "credit_minutes": 60, "card_cents": 0, "line": "1 credit reserved from Lisa's package" },
  "notes": { "private": "Unit #12-04, tell the guard it's the tennis coach",
             "for_student": "Two-handed backhand today. Bring water.",
             "from_student": "Chloe has school team trials in January." },
  "original_starts_at": null,
  "series": { "weekday": 6, "start_time": "11:00" },
  "reschedule": null,
  "cancellation": null,
  "actions": ["reschedule", "message", "report_rain", "cancel"]
}
```

  - `reschedule` (latest request, any status, null when none): `{"id", "requested_by": "coach"|"student", "new_starts_at", "new_ends_at", "scope": "this_lesson"|"all_later", "status": "waiting"|"accepted"|"declined"|"lapsed", "answered_at"}`.
  - `cancellation`: `{"reason", "cancelled_at", "cancelled_by": "student"|"coach"|null, "inside_window", "window_hours", "charged_line", "waived_at", "waivable", "waive_lines"}`. For `james_wong_cancelled`: `charged_line` "S$80 charged to James's card", `waivable` true, `waive_lines` ["James gets this lesson back as 1 credit hour with you, as if James had cancelled in time.", "Your earnings for this lesson don't change."]; after a waiver `waive_lines` is ["Waived Sat 12 Dec. James got this lesson back as 1 credit hour."].
  - `payment.line`: credits only → "1 credit reserved from Lisa's package" (payer's first name); card only, held or not → "S$80 on James's card" while open, "S$80 charged to James's card" when the cancellation is charged; both → "1 credit reserved, S$30 on Ravi's card".
  - `actions` (the backend decides what is allowed): `reschedule` (confirmed, not started, no waiting reschedule), `cancel` (confirmed or waiting_for_student, not started), `waive` (`waivable`), `message` and `report_rain` (confirmed; the app opens coming-later screens). Fixtures for the three notes on `chloe_today` and its title are added if missing (from the Lesson-details board), in the seed too.

- [ ] **Step 1: Write the failing tests**

```ruby
test "Chloe's lesson, as the Lesson-details board" do
  d = Coach::LessonDetails.new(coach, lessons(:chloe_today), now: now).call
  assert_equal "Chloe's backhand", d[:title]
  assert_equal "1 credit reserved from Lisa's package", d.dig(:payment, :line)
  assert_equal %w[reschedule message report_rain cancel], d[:actions]
end
test "James Wong's late cancellation can be waived" do
  d = Coach::LessonDetails.new(coach, lessons(:james_wong_cancelled), now: now).call
  assert_equal "S$80 charged to James's card", d.dig(:cancellation, :charged_line)
  assert_equal %w[waive], d[:actions]
end
test "a lesson with a waiting reschedule cannot be rescheduled again" do
  d = Coach::LessonDetails.new(coach, lessons(:alex_next_sunday), now: now).call
  assert_equal "student", d.dig(:reschedule, :requested_by)
  refute_includes d[:actions], "reschedule"
end
test "another coach's lesson is not found" do
  get "/api/v1/coach/lessons/#{lessons(:mei_nina_confirmed).id}", headers: auth(:daniel)
  assert_response :not_found
end
test "both example files are exactly what the endpoint returns" do
  get "/api/v1/coach/lessons/#{lessons(:chloe_today).id}", headers: auth(:daniel)
  assert_equal JSON.parse(File.read(example("coach_lesson.json"))), response.parsed_body
  # and coach_lesson_cancelled_late.json for james_wong_cancelled
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL (route missing).
- [ ] **Step 3: Implement** the service, the `show` action, the route, the two example files (generated from the endpoint, then checked by eye against the boards), and the README section, including the new error behaviour.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: lesson details API"`

### Task 4: Answering bookings and reschedule requests

**Files:**
- Create: `backend/app/services/requests/accept_booking.rb`, `requests/decline_booking.rb`, `requests/decline_competing.rb`, `backend/app/services/reschedules/answer.rb`; controllers `api/v1/coach/bookings_controller.rb`, `api/v1/coach/reschedule_requests_controller.rb`
- Modify: `backend/app/models/{lesson,reschedule_request}.rb` (`answer_by`), `backend/app/services/coach/requests.rb` (each entry gets `id`), `backend/config/routes.rb`, `docs/api/examples/coach_requests.json`, `docs/api/README.md`
- Test: `backend/test/services/requests/*_test.rb`, `backend/test/services/reschedules/answer_test.rb`, `backend/test/integration/api/v1/coach/answers_test.rb`, `backend/test/integration/api/v1/coach/requests_test.rb`

**Interfaces:**
- Consumes: Tasks 1–2 (`CoachLock`, `Overlap`, `Notify`, `Cancellations::Rules`).
- Produces:
  - `Lesson#answer_by -> Time` (`starts_at - 1.hour`, or `starts_at` when `created_at > starts_at - 1.hour`); `RescheduleRequest#answer_by -> Time` (the same rule on `new_starts_at` and `created_at`, capped at the lesson's current `starts_at`).
  - `Requests::DeclineCompeting.call(coach_profile, starts_at:, ends_at:, except:, now:) -> [String]` (learner names told). Declines every waiting booking (`declined` + `Cancellation` `another_booking_accepted`), waiting series request with a lesson within 4 weeks overlapping (question 6: `declined`), waiting reschedule request whose new time overlaps (`declined`), and `waiting_for_student` lesson (`cancelled`, reason `another_booking_accepted`), each with `Notify` kind `time_taken` to its payer.
  - `Requests::AcceptBooking.new(coach_profile, lesson, now:).call -> Result(lesson:, declined_names:)`; `Requests::DeclineBooking.new(coach_profile, lesson, now:).call -> lesson`.
  - `Reschedules::Answer.new(request, by:, accept:, now:).call -> lesson`. Accepting moves the lesson (`move_to!`), and for `scope: "all_later"` also moves every later created lesson of the series to the new weekday and time and updates the series' `weekday` and `start_minute` (question 9); then `DeclineCompeting` on the new time(s). Works for either side answering (the coach here; the student and the development command later). Sets `answered_at`, `answered_by`.
  - Errors (raised as `Requests::Refused(code)` — the one refusal error every journey service in this plan raises, defined in `backend/app/services/requests/refused.rb` with `#code` — rendered by the controllers): `409 not_waiting` (already answered, lapsed or declined), `409 too_late` (`now >= answer_by`), `409 time_taken` (a confirmed or waiting-for-student lesson overlaps), `409 on_holiday` (a coach holiday covers the day).
  - Endpoints: `POST /api/v1/coach/bookings/:id/accept`, `POST /api/v1/coach/bookings/:id/decline`, `POST /api/v1/coach/reschedule_requests/:id/accept`, `.../decline` → `200 {"requests": [...the refreshed Requests list...], "requests_waiting": 2, "declined_names": ["Priya Lim"]}`.
  - `GET /coach/requests` entries gain `"id"`: the lesson id (booking), series id (series) or reschedule request id (reschedule); `coach_requests.json` updated.

- [ ] **Step 1: Write the failing tests**

```ruby
test "accepting James Wu confirms him and declines Priya Lim's request for the same time" do
  r = Requests::AcceptBooking.new(coach, lessons(:james_wu_request), now: now).call
  assert_equal "confirmed", lessons(:james_wu_request).reload.status
  assert_equal "declined", lessons(:priya_request).reload.status
  assert_equal "another_booking_accepted", lessons(:priya_request).cancellation.reason
  assert_equal ["Priya Lim"], r.declined_names
  assert Notification.exists?(user: users(:priya), kind: "time_taken")
  assert Notification.exists?(user: users(:james_wu), kind: "booking_accepted")
  assert_equal 2, Coach::Requests.waiting_count(coach)
end
test "test_touching_requests_do_not_compete" do
  other = create_request(learner: :marcus, starts_at: t("2026-12-15 19:00"), ends_at: t("2026-12-15 20:00"))
  Requests::AcceptBooking.new(coach, lessons(:james_wu_request), now: now).call
  assert_equal "waiting_for_coach", other.reload.status
end
test "test_too_late_to_accept" do
  l = lessons(:james_wu_request)   # Tue 15 Dec 6:00 pm, asked Wed 9 Dec
  e = assert_raises(Requests::Refused) { Requests::AcceptBooking.new(coach, l, now: t("2026-12-15 17:00")).call }
  assert_equal "too_late", e.code
end
test "a booking made inside the hour can be accepted until its start" do
  l = create_request(learner: :marcus, starts_at: t("2026-12-12 17:00"), ends_at: t("2026-12-12 18:00"), created_at: t("2026-12-12 16:30"))
  assert_equal t("2026-12-12 17:00"), l.answer_by
end
test "a confirmed lesson at that time refuses the accept" do
  create_confirmed(learner: :marcus, starts_at: t("2026-12-15 18:30"), ends_at: t("2026-12-15 19:30"))
  assert_equal "time_taken", assert_raises(Requests::Refused) { accept(:james_wu_request) }.code
end
test "accepting Alex Tan's reschedule moves his lesson to Sun 13 Dec 7:00 am" do
  Reschedules::Answer.new(reschedule_requests(:alex_moves_sunday), by: users(:daniel), accept: true, now: now).call
  l = lessons(:alex_next_sunday).reload
  assert_equal [t("2026-12-13 07:00"), t("2026-12-13 10:00"), 1], [l.starts_at, l.original_starts_at, l.times_rescheduled]
  assert_equal "accepted", reschedule_requests(:alex_moves_sunday).reload.status
end
test "declining Alex's reschedule leaves the lesson at 10:00 am" do
  Reschedules::Answer.new(reschedule_requests(:alex_moves_sunday), by: users(:daniel), accept: false, now: now).call
  assert_equal t("2026-12-13 10:00"), lessons(:alex_next_sunday).reload.starts_at
end
test "all later: Chloe's series moves to Sundays 9:00 am from Sun 13 Dec" do
  req = RescheduleRequest.create!(lesson: lessons(:chloe_today), requested_by: users(:lisa), scope: "all_later",
                                  new_starts_at: t("2026-12-13 09:00"), new_ends_at: t("2026-12-13 10:00"))
  Reschedules::Answer.new(req, by: users(:daniel), accept: true, now: now).call
  assert_equal [7, 540], [recurring_series(:chloe_saturdays).reload.weekday, recurring_series(:chloe_saturdays).start_minute]
  assert_equal t("2026-12-20 09:00"), lessons(:chloe_dec_19).reload.starts_at
end
test "test_second_call_changes_nothing" do
  accept(:james_wu_request)
  assert_equal "not_waiting", assert_raises(Requests::Refused) { accept(:james_wu_request) }.code
  assert_equal 1, Cancellation.where(reason: "another_booking_accepted").count
end
# integration
test "POST accept returns the refreshed requests and who was told" do
  post "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/accept", headers: auth(:daniel)
  assert_response :ok
  assert_equal ["Priya Lim"], response.parsed_body["declined_names"]
  assert_equal 2, response.parsed_body["requests_waiting"]
end
test "another coach's booking is not found" do
  post "/api/v1/coach/bookings/#{lessons(:mei_nina_request).id}/accept", headers: auth(:daniel)
  assert_response :not_found
end
test "a too-late accept is a 409 with code too_late" do
  travel_to(t("2026-12-15 17:30")) { post "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/accept", headers: auth(:daniel) }
  assert_response :conflict; assert_equal "too_late", response.parsed_body.dig("error", "code")
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the services (each inside `CoachLock.with`), the controllers (`render_error :conflict, e.code, e.message` on `Requests::Refused`), routes, the `id` on request entries, the example file and README (new endpoints, the `409` codes).
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: accept and decline bookings and reschedule requests"`

### Task 5: Series requests and lessons created 4 weeks ahead

**Files:**
- Create: `backend/app/services/recurring_series/extend.rb`, `backend/app/services/requests/accept_series.rb`, `requests/decline_series.rb`, `backend/app/jobs/extend_series_job.rb`, controller `api/v1/coach/series_controller.rb`
- Modify: `backend/app/services/requests/decline_competing.rb` (series lessons compete), `backend/config/recurring.yml` (development and production), `backend/config/routes.rb`, `docs/api/README.md`
- Test: `backend/test/services/recurring_series/extend_test.rb`, `backend/test/services/requests/accept_series_test.rb`, `backend/test/jobs/extend_series_job_test.rb`, `backend/test/integration/api/v1/coach/series_test.rb`

**Interfaces:**
- Consumes: Tasks 1, 4.
- Produces:
  - `RecurringSeries::Extend.new(series, now:).call -> [Lesson]` — creates the missing lessons of an `active` series that start before 00:00 Singapore time on (today + 28 days), from `starts_on` or the day after `lessons_created_until`, with the series' snapshots (`rate_cents`, `cancellation_window_hours`, `location_name`, `court_booker`, `title`, `reserved_credit_minutes`), `status: "confirmed"`, `created_via: "series"`; skips days inside the coach's holidays and the learner's student holidays (all coaches when set by the student, this coach when set by this coach); never creates a second lesson for a date that already has one of this series in any status (so a cancelled lesson is not recreated); sets `lessons_created_until`. Idempotent.
  - `Requests::AcceptSeries.new(coach_profile, series, now:).call -> Result(series:, lessons:, declined_names:)` — `active`, `Extend`, `DeclineCompeting` for each created lesson; refused (`409 time_taken`) when a confirmed lesson overlaps any lesson it would create, `409 too_late` after the first lesson's `answer_by`.
  - `Requests::DeclineSeries.new(coach_profile, series, now:).call -> series` (`declined`).
  - `ExtendSeriesJob` — `Extend` for every active series; daily at 3:17 am Singapore time.
  - `POST /api/v1/coach/series/:id/accept|decline` → the same `200` body as Task 4.

- [ ] **Step 1: Write the failing tests**

```ruby
test "accepting Sarah Koh's Wednesdays creates Wed 16, 23, 30 Dec and Wed 6 Jan at 7:00 pm" do
  r = Requests::AcceptSeries.new(coach, recurring_series(:sarah_koh_wednesdays), now: now).call
  assert_equal %w[2026-12-16 2026-12-23 2026-12-30 2027-01-06], r.lessons.map { _1.starts_at.in_time_zone.to_date.iso8601 }
  assert r.lessons.all? { _1.status == "confirmed" && _1.rate_cents == 8000 }
  assert_equal "active", recurring_series(:sarah_koh_wednesdays).reload.status
end
test "test_extend_skips_coach_holiday" do
  # Sarah Chen's Thursdays: Thu 24 Dec is in Daniel's holiday, Thu 31 Dec is not
  made = RecurringSeries::Extend.new(recurring_series(:sarah_chen_thursdays), now: t("2026-12-20 03:17")).call
  refute made.any? { _1.starts_at.in_time_zone.to_date == Date.new(2026, 12, 24) }
end
test "extend is idempotent" do
  s = recurring_series(:ravi_mondays)
  RecurringSeries::Extend.new(s, now: now).call
  assert_no_difference("Lesson.count") { RecurringSeries::Extend.new(s, now: now).call }
end
test "a one-off booking that clashes with a series week is declined when the series is accepted (question 6)" do
  clash = create_request(learner: :marcus, starts_at: t("2026-12-23 19:00"), ends_at: t("2026-12-23 20:00"))
  Requests::AcceptSeries.new(coach, recurring_series(:sarah_koh_wednesdays), now: now).call
  assert_equal "declined", clash.reload.status
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the services, job, recurring schedule, controller, routes and README.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: accept and decline series; lessons created 4 weeks ahead"`

### Task 6: The answer deadline timer

**Files:**
- Create: `backend/app/services/requests/lapse.rb`, `backend/app/jobs/lapse_requests_job.rb`
- Modify: `backend/config/recurring.yml`
- Test: `backend/test/services/requests/lapse_test.rb`, `backend/test/jobs/lapse_requests_job_test.rb`

**Interfaces:**
- Consumes: `answer_by` (Task 4), `Cancellations::Rules` kind `no_answer_from_coach`.
- Produces: `Requests::Lapse.new(now:).call -> Hash(lessons:, series:, reschedules:)` — waiting bookings past `answer_by` → `cancelled` with reason `no_answer_from_coach` (no penalty point; `Notify` `request_expired`); waiting series requests past their first lesson's `answer_by` → `cancelled`; waiting reschedule requests past `answer_by` → `lapsed` (the lesson stays). `LapseRequestsJob` every minute.

- [ ] **Step 1: Write the failing tests**

```ruby
test "test_lapses_exactly_at_answer_by" do
  Requests::Lapse.new(now: t("2026-12-15 16:59")).call
  assert_equal "waiting_for_coach", lessons(:james_wu_request).reload.status
  Requests::Lapse.new(now: t("2026-12-15 17:00")).call
  assert_equal "cancelled", lessons(:james_wu_request).reload.status
  assert_equal "no_answer_from_coach", lessons(:james_wu_request).cancellation.reason
  assert_equal 0, PenaltyPoint.count
end
test "Alex's reschedule lapses at 6:00 am Sun 13 Dec and his lesson stays at 10:00 am" do
  Requests::Lapse.new(now: t("2026-12-13 06:00")).call
  assert_equal "lapsed", reschedule_requests(:alex_moves_sunday).reload.status
  assert_equal t("2026-12-13 10:00"), lessons(:alex_next_sunday).reload.starts_at
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the service and job (each coach's changes inside `CoachLock.with`).
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: requests lapse at their answer deadline"`

### Task 7: The coach reschedules a lesson

**Files:**
- Create: `backend/app/services/coach/free_slots.rb`, `backend/app/services/coach/reschedule_options.rb`, `backend/app/services/reschedules/propose.rb`, `backend/lib/tasks/dev.rake`, `docs/api/examples/coach_reschedule_options.json`
- Modify: `backend/app/controllers/api/v1/coach/lessons_controller.rb` (or a new `lesson_reschedules_controller.rb`), `backend/config/routes.rb`, `docs/api/README.md`, `docs/api/running-locally.md` (the development command)
- Test: `backend/test/services/coach/free_slots_test.rb`, `backend/test/services/coach/reschedule_options_test.rb`, `backend/test/services/reschedules/propose_test.rb`, `backend/test/integration/api/v1/coach/reschedule_test.rb`, `backend/test/lib/dev_tasks_test.rb`

**Interfaces:**
- Consumes: Tasks 1–4 (`Reschedules::Answer` for the development command).
- Produces:
  - `Coach::FreeSlots.new(coach_profile, date:, length_minutes:, now:, ignore_lesson: nil).call -> Hash(hours:, slots:)` — `hours` the weekly blocks for that weekday; `slots` `[{starts_at:, ends_at:, state: "free"|"lesson"|"busy"|"holiday"|"current", learner_name:}]` on the hour, of the given length, fitting in one block, not started; `current` marks the lesson being moved; `lesson` names the learner of a confirmed or waiting-for-student lesson; waiting requests do not take a slot.
  - `Coach::RescheduleOptions.new(coach_profile, lesson, from:, scope:, now:).call` → `GET /api/v1/coach/lessons/:id/reschedule_options?from=YYYY-MM-DD&scope=this_lesson|all_later` (`from` defaults to today; up to 27 days ahead, else `422 invalid_date`):

```json
{
  "lesson": "LESSON_CARD (chloe_today)",
  "scope": "this_lesson",
  "scope_line": "The series stays on Saturdays at 11:00 am.",
  "days": [
    { "date": "2026-12-13", "day_off": false,
      "hours": [{ "starts_at": "2026-12-13T07:00:00+08:00", "ends_at": "2026-12-13T11:00:00+08:00" }],
      "slots": [
        { "starts_at": "2026-12-13T07:00:00+08:00", "ends_at": "2026-12-13T08:00:00+08:00", "state": "free", "learner_name": null },
        { "starts_at": "2026-12-13T08:00:00+08:00", "ends_at": "2026-12-13T09:00:00+08:00", "state": "lesson", "learner_name": "Priya Lim" },
        { "starts_at": "2026-12-13T09:00:00+08:00", "ends_at": "2026-12-13T10:00:00+08:00", "state": "free", "learner_name": null },
        { "starts_at": "2026-12-13T10:00:00+08:00", "ends_at": "2026-12-13T11:00:00+08:00", "state": "lesson", "learner_name": "Alex Tan" }
      ] }
  ],
  "next_free_date": null
}
```

  Seven days per answer; Fri 18 Dec is `day_off: true` with no slots. For `all_later` a slot is `free` only if free in every created later week; otherwise `state: "lesson"` with `clash_date` (question 9). `next_free_date` is the first later day with a free slot when the answer has none (No dead ends).
  - `Reschedules::Propose.new(coach_profile, lesson, starts_at:, scope:, now:).call -> RescheduleRequest` — `requested_by` the coach user, `waiting`; `Notify` `reschedule_proposed` to the payer. `POST /api/v1/coach/lessons/:id/reschedule_requests` `{starts_at, scope}` → `201` with the lesson details (Task 3 shape, `reschedule.requested_by: "coach"`, `reschedule.status: "waiting"`). Errors: `422 slot_not_offered`, `409 reschedule_waiting`, `409 not_reschedulable` (not confirmed, or started).
  - `bin/rails "dev:answer_reschedule[LESSON_ID,accept|decline]"` — development only; answers the lesson's waiting coach request as the payer through `Reschedules::Answer`.

- [ ] **Step 1: Write the failing tests**

```ruby
test "Sun 13 Dec for Chloe's lesson, as the Reschedule-pick board" do
  day = Coach::RescheduleOptions.new(coach, lessons(:chloe_today), from: Date.new(2026, 12, 13), scope: "this_lesson", now: now).call[:days].first
  assert_equal [["free", nil], ["lesson", "Priya Lim"], ["free", nil], ["lesson", "Alex Tan"]], day[:slots].map { [_1[:state], _1[:learner_name]] }
end
test "Friday is a day off" do
  days = Coach::RescheduleOptions.new(coach, lessons(:chloe_today), from: Date.new(2026, 12, 13), scope: "this_lesson", now: now).call[:days]
  assert days.find { _1[:date] == "2026-12-18" }[:day_off]
end
test "a busy block takes the slot; a waiting request does not" do
  slots = Coach::FreeSlots.new(coach, date: Date.new(2026, 12, 15), length_minutes: 60, now: now).call[:slots]
  assert_equal "busy", slots.find { _1[:starts_at] == "2026-12-15T19:00:00+08:00" }[:state]
  assert_equal "free", slots.find { _1[:starts_at] == "2026-12-15T18:00:00+08:00" }[:state]   # James Wu and Priya Lim only asked
end
test "a 90-minute lesson only gets slots where 90 minutes fit in the hours" do
  slots = Coach::FreeSlots.new(coach, date: Date.new(2026, 12, 13), length_minutes: 90, now: now).call[:slots]
  refute slots.any? { _1[:starts_at] == "2026-12-13T10:00:00+08:00" }   # Sunday hours end at 11:00 am
end
test "the holiday's days have no free slot" do
  slots = Coach::FreeSlots.new(coach, date: Date.new(2026, 12, 26), length_minutes: 60, now: now).call[:slots]
  assert slots.all? { _1[:state] == "holiday" }
end
test "sending Sun 13 Dec 9:00 am to Lisa makes a waiting request; the lesson stays at Sat 12 Dec 11:00 am" do
  r = Reschedules::Propose.new(coach, lessons(:chloe_today), starts_at: t("2026-12-13 09:00"), scope: "this_lesson", now: now).call
  assert_equal ["waiting", users(:daniel)], [r.status, r.requested_by]
  assert_equal t("2026-12-12 11:00"), lessons(:chloe_today).reload.starts_at
  assert Notification.exists?(user: users(:lisa), kind: "reschedule_proposed")
end
test "a time the picker does not offer is refused" do
  e = assert_raises(Requests::Refused) { Reschedules::Propose.new(coach, lessons(:chloe_today), starts_at: t("2026-12-13 08:00"), scope: "this_lesson", now: now).call }
  assert_equal "slot_not_offered", e.code
end
test "the development command refuses outside development" do
  Rails.env.stub(:development?, false) { assert_raises(RuntimeError) { Rake::Task["dev:answer_reschedule"].invoke(lessons(:chloe_today).id, "accept") } }
end
```

Plus the example test (exact equality with `coach_reschedule_options.json` for `chloe_today`, `from=2026-12-13`).

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the services, endpoints, rake task, example file, README and the running-locally note.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: coach reschedules a lesson"`

### Task 8: The coach cancels a lesson

**Files:**
- Create: `backend/app/services/coach/cancellation_preview.rb`, `backend/app/services/lessons/cancel_by_coach.rb`, `docs/api/examples/coach_cancellation_preview.json`
- Modify: controllers and routes, `docs/api/README.md`
- Test: `backend/test/services/coach/cancellation_preview_test.rb`, `backend/test/services/lessons/cancel_by_coach_test.rb`, `backend/test/integration/api/v1/coach/cancellation_test.rb`

**Interfaces:**
- Consumes: Task 2 (`Cancellations::Rules`, `OutcomeLines`), Tasks 1, 3.
- Produces:
  - Reasons in the API: `weather`, `student_asked`, `other` (→ kinds `coach_weather`, `coach_student_asked`, `coach_other`). Scope `this_lesson` or `all_later` (series lessons only; question 8).
  - `Coach::CancellationPreview.new(coach_profile, lesson, reason:, scope:, now:).call` → `GET /api/v1/coach/lessons/:id/cancellation_preview?reason=other&scope=this_lesson` → `{"reason": "other", "scope": "this_lesson", "lessons_count": 1, "outcome": [lines]}`; for `all_later` the lines are summed ("3 lessons are cancelled. Lisa isn't charged; 3 credits go back to Lisa's package." and "You get 1 penalty point, for the lesson less than 24 hours away." when any).
  - `Lessons::CancelByCoach.new(coach_profile, lesson, reason:, scope:, now:).call -> [Lesson]` — per lesson: `Cancellation` (reason, `cancelled_by` the coach, `inside_window`), status `cancelled`, a `PenaltyPoint` when the decision says, a waiting reschedule request → `lapsed`, `Notify` `lesson_cancelled_by_coach` to the payer; `all_later` also sets the series `cancelled` (no more lessons are created). `POST /api/v1/coach/lessons/:id/cancellation` `{reason, scope}` → `200` lesson details. Errors: `422 invalid_reason`, `422 invalid_scope`, `409 not_cancellable` (not confirmed or waiting for the student, or started; a waiting-for-coach lesson is declined, not cancelled).

- [ ] **Step 1: Write the failing tests**

```ruby
test "cancelling Priya's Sun 13 Dec lesson, Other: a penalty point and the board's lines" do
  Lessons::CancelByCoach.new(coach, lessons(:priya_next_sunday), reason: "other", scope: "this_lesson", now: now).call
  l = lessons(:priya_next_sunday).reload
  assert_equal ["cancelled", "coach", false], [l.status, l.cancellation.reason, l.cancellation.charged?]
  assert_equal 1, coach.penalty_points.count
  assert Notification.exists?(user: users(:priya), kind: "lesson_cancelled_by_coach")
end
test "the preview example is exactly what the endpoint returns" do
  get "/api/v1/coach/lessons/#{lessons(:priya_next_sunday).id}/cancellation_preview", params: { reason: "other", scope: "this_lesson" }, headers: auth(:daniel)
  assert_equal JSON.parse(File.read(example("coach_cancellation_preview.json"))), response.parsed_body
end
test "weather: charged, no penalty point" do
  Lessons::CancelByCoach.new(coach, lessons(:priya_next_sunday), reason: "weather", scope: "this_lesson", now: now).call
  assert lessons(:priya_next_sunday).reload.cancellation.charged?; assert_equal 0, coach.penalty_points.count
end
test "all later on Chloe's series cancels Sat 12, 19 Dec and 2 Jan, one point for today, and ends the series" do
  Lessons::CancelByCoach.new(coach, lessons(:chloe_today), reason: "other", scope: "all_later", now: now).call
  assert_equal %w[cancelled cancelled cancelled], [lessons(:chloe_today), lessons(:chloe_dec_19), lessons(:chloe_jan_2)].map { _1.reload.status }
  assert_equal 1, coach.penalty_points.count
  assert_equal "cancelled", recurring_series(:chloe_saturdays).reload.status
end
test "cancelling Alex's lesson closes his waiting reschedule request" do
  Lessons::CancelByCoach.new(coach, lessons(:alex_next_sunday), reason: "other", scope: "this_lesson", now: now).call
  assert_equal "lapsed", reschedule_requests(:alex_moves_sunday).reload.status
end
test "test_second_call_changes_nothing" do
  2.times { post "/api/v1/coach/lessons/#{lessons(:priya_next_sunday).id}/cancellation", params: { reason: "other", scope: "this_lesson" }, headers: auth(:daniel), as: :json }
  assert_response :conflict
  assert_equal [1, 1], [Cancellation.where(lesson: lessons(:priya_next_sunday)).count, coach.penalty_points.count]
end
test "a lesson that has started cannot be cancelled" do
  e = assert_raises(Requests::Refused) { Lessons::CancelByCoach.new(coach, lessons(:marcus_today), reason: "other", scope: "this_lesson", now: t("2026-12-12 09:05")).call }
  assert_equal "not_cancellable", e.code
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the services (inside `CoachLock.with`), endpoints, example and README.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci` (Home's figures unchanged: no earnings are created).
- [ ] **Step 5: Commit.** `git commit -m "Backend: the coach cancels a lesson"`

### Task 9: Waiving a late cancellation

**Files:**
- Create: `backend/app/services/cancellations/waive.rb`
- Modify: controllers and routes, `docs/api/README.md`
- Test: `backend/test/services/cancellations/waive_test.rb`, `backend/test/integration/api/v1/coach/waiver_test.rb`

**Interfaces:**
- Consumes: `Cancellation#waivable?` (Task 2), lesson details (Task 3).
- Produces: `Cancellations::Waive.new(coach_profile, lesson, now:).call -> Cancellation` — sets `waived_at`, `waived_by`; `Notify` `late_cancellation_waived` to the payer. `POST /api/v1/coach/lessons/:id/waiver` → `200` lesson details. `409 not_waivable` otherwise (already waived, early, not a student cancellation, past 2 weeks).

- [ ] **Step 1: Write the failing tests**

```ruby
test "waiving James Wong's late cancellation gives him the credit back and leaves Daniel's earnings alone" do
  before = Coach::HomeSummary.new(coach, now: now).call.dig(:month, :earned_cents)
  Cancellations::Waive.new(coach, lessons(:james_wong_cancelled), now: now).call
  c = cancellations(:james_wong_late).reload
  assert c.credit_returned?; assert c.charged?
  assert_equal before, Coach::HomeSummary.new(coach, now: now).call.dig(:month, :earned_cents)
end
test "test_second_call_changes_nothing" do
  Cancellations::Waive.new(coach, lessons(:james_wong_cancelled), now: now).call
  assert_equal "not_waivable", assert_raises(Requests::Refused) { Cancellations::Waive.new(coach, lessons(:james_wong_cancelled), now: now).call }.code
end
test "the details after a waiver" do
  post "/api/v1/coach/lessons/#{lessons(:james_wong_cancelled).id}/waiver", headers: auth(:daniel)
  assert_equal ["Waived Sat 12 Dec. James got this lesson back as 1 credit hour."], response.parsed_body.dig("cancellation", "waive_lines")
  assert_equal [], response.parsed_body["actions"]
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: waive a late cancellation"`

### Task 10: Coach holiday

**Files:**
- Create: `backend/app/services/coach/holiday_preview.rb`, `backend/app/services/holidays/set.rb`, controller `api/v1/coach/holidays_controller.rb`, `docs/api/examples/coach_holiday_preview.json`
- Modify: `backend/config/routes.rb`, `docs/api/README.md`
- Test: `backend/test/services/coach/holiday_preview_test.rb`, `backend/test/services/holidays/set_test.rb`, `backend/test/integration/api/v1/coach/holidays_test.rb`

**Interfaces:**
- Consumes: Tasks 1, 2, 4 (declining requests, question 5), 5 (`Extend` already skips holidays).
- Produces:
  - `Coach::HolidayPreview.new(coach_profile, starts_on:, ends_on:, now:).call` → `GET /api/v1/coach/holidays/preview?starts_on=2026-12-24&ends_on=2026-12-27`:

```json
{
  "starts_on": "2026-12-24", "ends_on": "2026-12-27", "days": 4,
  "set_at": "2026-12-12T08:45:00+08:00",
  "lessons": [
    { "lesson": "LESSON_CARD (Sarah Chen, Thu 24 Dec 6:00 pm)", "within_24_hours": false,
      "outcome": ["Sarah isn't charged. Nothing is taken from the card."] },
    { "lesson": "LESSON_CARD (Chloe, Sat 26 Dec 11:00 am)", "within_24_hours": false,
      "outcome": ["1 credit goes back to Lisa's package."] }
  ],
  "requests": { "count": 0, "line": null },
  "students": [
    { "name": "Sarah Chen", "line": "Lessons resume Thu 31 Dec." },
    { "name": "Lisa Moh, for Chloe", "line": "Chloe's lessons resume Sat 2 Jan." }
  ],
  "what_happens": [
    "No penalty: every lesson is more than 24 hours away.",
    "The lessons leave your Google Calendar and your students'.",
    "Your hours are blocked Thu 24 – Sun 27 Dec, so no one can book them."
  ],
  "done": null
}
```

  Within 24 hours: the lesson's lines are "Ravi gets the lesson back as 1 credit hour." and "You get 1 penalty point." (a card-paid one: "Sarah isn't charged. Nothing is taken from the card." and "You get 1 penalty point."); outside: "No penalty: more than 24 hours away." is added to each lesson when the holiday has lessons on both sides of the line, and `what_happens` then has no penalty line (Holiday-review-short-notice). `requests` counts and names the requests declined (question 5).
  - `Holidays::Set.new(coach_profile, starts_on:, ends_on:, now:).call -> Hash` — creates `CoachHoliday` (`set_at` now); cancels every `confirmed` and `waiting_for_student` lesson starting in those Singapore days and not yet started, with kind `coach_holiday`, `coach_holiday` on the `Cancellation`, a `PenaltyPoint` for each within 24 hours; declines requests (question 5); `Notify` `coach_holiday` once per payer with `data: {starts_on, ends_on, resume_on}`. `POST /api/v1/coach/holidays` `{starts_on, ends_on}` → `201` the preview shape with `done` filled: `{"title": "2 lessons cancelled", "lines": ["Sarah Chen on Thu 24 Dec and Chloe on Sat 26 Dec. Sarah isn't charged; Lisa's credit is back in the package."], "told": "Sarah Chen and Lisa Moh have been told", "resume": "Sarah Chen on Thu 31 Dec. Chloe on Sat 2 Jan."}` (Holiday-done).
  - Errors: `422 invalid_date` (bad date, end before start, start before today), `409 holiday_overlaps`.

- [ ] **Step 1: Write the failing tests** (the 24–27 Dec state: destroy `coach_holidays(:daniel_christmas)`, then `RecurringSeries::Extend` for Sarah Chen's and Chloe's series creates Thu 24 and Sat 26 Dec)

```ruby
test "the Holiday-review board, Thu 24 - Sun 27 Dec" do
  p = Coach::HolidayPreview.new(coach, starts_on: Date.new(2026, 12, 24), ends_on: Date.new(2026, 12, 27), now: now).call
  assert_equal ["Sarah Chen", "Chloe"], p[:lessons].map { _1.dig(:lesson, :learner_name) }
  assert_equal ["Lessons resume Thu 31 Dec.", "Chloe's lessons resume Sat 2 Jan."], p[:students].map { _1[:line] }
  assert_equal "No penalty: every lesson is more than 24 hours away.", p[:what_happens].first
end
test "the short-notice board: set Sun 13 Dec 8:00 pm for Mon 14 - Wed 16 Dec" do
  chloe_wed = create_confirmed(learner: :chloe, payer: :lisa, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"), reserved_credit_minutes: 60)
  p = Coach::HolidayPreview.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 16), now: t("2026-12-13 20:00")).call
  ravi = p[:lessons].first
  assert ravi[:within_24_hours]
  assert_equal ["Ravi gets the lesson back as 1 credit hour.", "You get 1 penalty point."], ravi[:outcome]
  assert_equal ["1 credit goes back to Lisa's package.", "No penalty: more than 24 hours away."], p[:lessons].last[:outcome]
  assert_equal ["Lessons resume Mon 21 Dec.", "Chloe's lessons carry on Sat 19 Dec."], p[:students].map { _1[:line] }
end
test "test_short_notice_counts_from_set_time" do
  Holidays::Set.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 14), now: t("2026-12-13 19:00")).call
  assert_equal 0, coach.penalty_points.count   # Ravi's 7:00 pm lesson is exactly 24 hours away
end
test "test_holiday_edges_in_singapore_time" do
  late = create_confirmed(learner: :marcus, starts_at: t("2026-12-16 23:30"), ends_at: t("2026-12-17 00:30"))
  after = create_confirmed(learner: :marcus, starts_at: t("2026-12-17 00:15"), ends_at: t("2026-12-17 01:15"))
  Holidays::Set.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 16), now: now).call
  assert_equal ["cancelled", "confirmed"], [late.reload.status, after.reload.status]
end
test "setting it cancels, records points and tells each payer once" do
  r = Holidays::Set.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 16), now: t("2026-12-13 20:00")).call
  assert_equal "cancelled", lessons(:ravi_nair_dec_14).reload.status
  assert_equal 1, coach.penalty_points.count
  assert_equal 1, Notification.where(user: users(:ravi_nair), kind: "coach_holiday").count
end
test "waiting requests in the dates are declined (question 5)" do
  Holidays::Set.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 16), now: t("2026-12-13 20:00")).call
  assert_equal %w[declined declined], [lessons(:james_wu_request), lessons(:priya_request)].map { _1.reload.status }
end
test "test_second_call_changes_nothing" do
  2.times { post "/api/v1/coach/holidays", params: { starts_on: "2027-01-11", ends_on: "2027-01-12" }, headers: auth(:daniel), as: :json }
  assert_response :conflict; assert_equal "holiday_overlaps", response.parsed_body.dig("error", "code")
end
test "a holiday starting before today is refused" do
  post "/api/v1/coach/holidays", params: { starts_on: "2026-12-11", ends_on: "2026-12-14" }, headers: auth(:daniel), as: :json
  assert_response :unprocessable_entity
end
```

Plus the example test (`coach_holiday_preview.json`, the 24–27 Dec state above).

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the preview, `Holidays::Set` (inside `CoachLock.with`), controller, routes, example and README.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: coach holiday"`

### Task 11: Lesson details on the app

**Files:**
- Create: `mobile/lib/features/lesson/lesson_details.dart` (model), `lesson_controller.dart`, `lesson_screen.dart`, `mobile/lib/core/widgets/{lesson_action_bar,bottom_sheet,button}.dart` (if the slice 1 widgets don't already cover them)
- Modify: `mobile/lib/app/router.dart` (`Routes.lesson(id) -> '/lessons/$id'`), the lesson card taps on Home, Schedule (Day, Week, lists) and Requests, `mobile/test/support/parse_example.dart`, `mobile/CLAUDE.md` (add `lesson` and `holiday` to the feature folders)
- Test: `mobile/test/features/lesson/lesson_screen_test.dart`, `mobile/test/features/lesson/lesson_details_test.dart`

**Interfaces:**
- Consumes: `GET /api/v1/coach/lessons/:id` (Task 3), `ApiClient`, `HcLessonCard`, `HcStatusChip`, `ComingLaterScreen`.
- Produces: `LessonDetails.fromJson(Map) -> LessonDetails` (strict) with `card`, `title`, `sportName`, `courtBooker`, `paymentLine`, `notes`, `originalStartsAt`, `series`, `reschedule` (`RescheduleInfo`: `id`, `requestedBy`, `newStartsAt`, `newEndsAt`, `scope`, `status`), `cancellation` (`CancellationInfo`), `actions` (`Set<LessonAction>`: reschedule, message, reportRain, cancel, waive). `lessonDetailsProvider.family(String id)`. `LessonScreen(id:)`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Chloe\'s lesson, as the Lesson-details board', (t) async {
  await pumpLesson(t, example: 'coach_lesson');
  expect(find.text("Chloe's backhand"), findsOneWidget);
  expect(find.text('Sat 12 Dec, 11:00 am to 12:00 pm'), findsOneWidget);
  expect(find.text('Chloe (Lisa Moh)'), findsOneWidget);
  expect(find.text('Lisa books the court'), findsOneWidget);
  expect(find.text("1 credit reserved from Lisa's package"), findsOneWidget);
  expect(find.text('Only you see this'), findsOneWidget);
  for (final a in ['Reschedule', 'Message', 'Report rain', 'Cancel']) { expect(find.text(a), findsOneWidget); }
});
testWidgets('no custom title shows "Tennis lesson"', (t) async { /* title null -> '${sportName} lesson' */ });
testWidgets('only the actions the API allows are shown', (t) async { /* actions: [waive] -> no Reschedule / Cancel */ });
testWidgets('Message and Report rain open coming-later screens', (t) async {
  // "Messages are coming in a later update." / "Rain reports are coming in a later update."
});
testWidgets('a coach request waiting shows "Request sent to Lisa" and the new time (Reschedule-sent)', (t) async {});
testWidgets('accepted: "Lisa accepted. Chloe\'s lesson has moved." and "Moved from Sat 12 Dec, 11:00 am"', (t) async {});
testWidgets('tapping a lesson card on Schedule opens its details', (t) async {});
testWidgets('load error: "Couldn\'t load this lesson." and Try again', (t) async {});
test('both lesson examples parse', () {
  parseExample('coach_lesson', readExample('coach_lesson'));
  parseExample('coach_lesson_cancelled_late', readExample('coach_lesson_cancelled_late'));
});
```

- [ ] **Step 2: Run and see them fail.** Run: `cd mobile && flutter test test/features/lesson`. Expected: FAIL.
- [ ] **Step 3: Implement** the model, provider, screen (layout and words from `Lesson-details.dc.html`, `Reschedule-sent.dc.html`, `Reschedule-accepted.dc.html`; components from `design/system/project/components/{LessonActionBar,StatusChip,ListRow,Button}/README.md`), the route and the card taps.
- [ ] **Step 4: Run the mobile gate.** Expected: format, analyze, tests pass.
- [ ] **Step 5: Commit.** `git commit -m "App: lesson details"`

### Task 12: Accept and decline on Requests

**Files:**
- Modify: `mobile/lib/features/schedule/{requests_view,schedule_controller,schedule_models}.dart`
- Test: `mobile/test/features/schedule/requests_view_test.dart`

**Interfaces:**
- Consumes: Tasks 4–5 endpoints; each request's `id` and `kind`.
- Produces: `RequestItem.id`; `ScheduleController.answer(RequestItem, {required bool accept}) -> Future<AnswerResult>` (POST to `bookings`, `series` or `reschedule_requests` by kind; replaces the requests list with the response; refreshes the Schedule tab badge).

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Accept is live and posts to the booking', (t) async {
  // tap "Accept" on James Wu -> POST /api/v1/coach/bookings/<id>/accept
  // snackbar "Lesson confirmed. Priya Lim was told the time is taken."; Priya's card gone; badge 2
});
testWidgets('the series card says "Accept every Wed" and posts to the series', (t) async {});
testWidgets('Decline on Alex Tan\'s reschedule posts to reschedule_requests', (t) async {
  // snackbar "Declined. Alex Tan is told and shown your other open times."
});
testWidgets('button disabled while sending', (t) async { /* second tap during the call sends nothing */ });
testWidgets('a 409 shows the API message and reloads the list', (t) async {});
testWidgets('screen readers no longer hear "Coming soon"', (t) async {});
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement.** Accept stays a secondary button (design call: one primary per screen).
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: accept and decline requests"`

### Task 13: Reschedule on the app

**Files:**
- Create: `mobile/lib/features/lesson/series_scope_sheet.dart`, `reschedule_options.dart` (model), `reschedule_screen.dart`, `mobile/lib/core/widgets/{day_strip,slot_chip}.dart`
- Modify: `mobile/lib/features/lesson/lesson_screen.dart`, `mobile/lib/app/router.dart` (`/lessons/:id/reschedule?scope=`), `mobile/test/support/parse_example.dart`
- Test: `mobile/test/features/lesson/series_scope_sheet_test.dart`, `reschedule_screen_test.dart`

**Interfaces:**
- Consumes: Task 7 endpoints; `LessonDetails` (Task 11).
- Produces: `showSeriesScopeSheet(context, {required String verb, required LessonDetails details}) -> Future<SeriesScope?>` (used by Reschedule and Cancel); `RescheduleOptions.fromJson`; `RescheduleScreen(lessonId:, scope:)`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Reschedule on a series lesson asks which lessons (Series-edit-sheet)', (t) async {
  // "Reschedule which lessons?", "Chloe's lesson repeats every Sat at 11:00 am. This one is Sat 12 Dec.",
  // "This lesson only", "This and all later lessons", "Go back"
});
testWidgets('a one-off lesson goes straight to the picker', (t) async {});
testWidgets('Sun 13 Dec, as the Reschedule-pick board', (t) async {
  // "Pick a new time", "Booked Sat 12 Dec, 11:00 am · Condo court, East Coast", "This lesson only.",
  // "The series stays on Saturdays at 11:00 am.", "Your Sunday hours: 7:00 am – 11:00 am",
  // 8:00 am "Priya Lim" and 10:00 am "Alex Tan" not tappable; Fri "Day off" not tappable
});
testWidgets('choosing 9:00 am makes the primary button "Send Sun 13 Dec, 9:00 am to Lisa"', (t) async {
  // and the line "Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson stays at Sat 12 Dec, 11:00 am."
});
testWidgets('sending posts and returns to the lesson showing "Request sent to Lisa"', (t) async {});
testWidgets('a day with no free time says so and offers the next free day', (t) async {
  // "No free times on Sun 13 Dec." + "Next free day: Mon 14 Dec"
});
testWidgets('button disabled while sending', (t) async {});
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** from `Series-edit-sheet.dc.html`, `Reschedule-pick.dc.html` and the DayStrip, SlotChip, BottomSheet and RadioRow READMEs.
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: reschedule a lesson"`

### Task 14: Cancel and waive on the app

**Files:**
- Create: `mobile/lib/features/lesson/cancel_sheet.dart`, `cancellation_preview.dart` (model), `mobile/lib/features/lesson/waive_section.dart`
- Modify: `mobile/lib/features/lesson/lesson_screen.dart`, `mobile/test/support/parse_example.dart`
- Test: `mobile/test/features/lesson/cancel_sheet_test.dart`, `waive_section_test.dart`

**Interfaces:**
- Consumes: Tasks 8–9 endpoints, `showSeriesScopeSheet` (Task 13).
- Produces: `showCancelSheet(context, LessonDetails, SeriesScope) -> Future<LessonDetails?>`; `CancellationPreview.fromJson`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('the Cancel-reason-sheet board for Priya', (t) async {
  // "Why are you cancelling?", "Priya Lim · Sun 13 Dec, 8:00 am", reasons "Weather", "The student asked", "Other",
  // "What happens" lines exactly as coach_cancellation_preview.json, buttons "Cancel lesson" (destructive) and "Keep the lesson"
});
testWidgets('changing the reason fetches that reason\'s lines', (t) async {});
testWidgets('Cancel lesson posts and the lesson shows Cancelled', (t) async {});
testWidgets('the Late-cancel-waive board for James Wong', (t) async {
  // "Cancelled late", "James cancelled at 8:30 am today", "Inside your 24-hour cancellation window",
  // "S$80 charged to James's card", "Make an exception for James", "If you waive it:", the two waive lines,
  // primary "Waive late cancellation"
});
testWidgets('after waiving, the section shows the waived line and no button', (t) async {});
testWidgets('button disabled while sending', (t) async {});
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** from `Cancel-reason-sheet.dc.html` and `Late-cancel-waive.dc.html` (Button destructive variant, RadioRow, BottomSheet READMEs).
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: cancel a lesson and waive a late cancellation"`

### Task 15: Holiday on the app

**Files:**
- Create: `mobile/lib/features/holiday/{holiday_preview,holiday_controller,holiday_dates_screen,holiday_review_screen,holiday_done_screen,date_range_grid}.dart`
- Modify: `mobile/lib/features/schedule/week_view.dart` ("Set a holiday" text button), `mobile/lib/app/router.dart` (`/holiday`, `/holiday/review`, `/holiday/done`), `mobile/test/support/parse_example.dart`
- Test: `mobile/test/features/holiday/*_test.dart`

**Interfaces:**
- Consumes: Task 10 endpoints.
- Produces: `HolidayPreview.fromJson`; `HolidayController` (`pick(DateTime day)` first then last tap; `preview()`; `set() -> Future<HolidayPreview>`).

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Week view offers "Set a holiday", which opens the dates screen', (t) async {});
testWidgets('the Holiday-dates board: tap 24 then 27', (t) async {
  // "Set a holiday", "Tap your first day away, then your last.", "Thu 24 – Sun 27 Dec", "· 4 days",
  // "December 2026", "2 lessons fall in these dates", "You see each one before anything is cancelled.", primary "Continue";
  // days before today and days of an existing holiday can't be picked
});
testWidgets('the Holiday-review board', (t) async {
  // "Review your holiday", "Lessons to cancel · 2", each lesson with its outcome line, "Students who will be told",
  // "Sarah Chen" / "Lessons resume Thu 31 Dec.", "Lisa Moh, for Chloe" / "Chloe's lessons resume Sat 2 Jan.",
  // "They get your holiday dates and when their lessons resume.", the three "What happens" lines,
  // primary "Set holiday and cancel 2 lessons"
});
testWidgets('the short-notice review shows "If you set it now, Sun 13 Dec, 8:00 pm" and "Within 24 hours" on Ravi', (t) async {});
testWidgets('setting it shows the Holiday-done board; "Back to schedule" returns to Week view', (t) async {});
testWidgets('no lessons in the dates: Continue still works and the review says "No lessons fall in these dates."', (t) async {});
testWidgets('button disabled while sending', (t) async {});
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** from the four Holiday boards; the date-range grid is composed on its screen (design call: it joins the design system when a second screen needs it).
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: set a holiday"`

### Task 16: End-to-end check and hand-over

**Files:**
- Modify: `docs/api/README.md` (check every new endpoint and error code is listed), `docs/api/running-locally.md` (the four journeys against the sample week, the development command), `backend/db/seeds/sample_world.rb` if the run finds drift, the handover file for slice 2 (`docs/handover/<date>-slice-2-handover.md`)
- Test: the full backend and mobile gates

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1: Run both gates.** `cd backend && bin/ci`; `cd mobile && dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos && flutter test`. Expected: all green.
- [ ] **Step 2: Walk the four journeys** against `bin/rails db:seed` data on an Android emulator: accept James Wu (Priya's card disappears), accept Sarah Koh's series (four Wednesdays appear), reschedule Chloe to Sun 13 Dec 9:00 am, then `bin/rails "dev:answer_reschedule[<id>,accept]"` and see the accepted banner; cancel Priya (Other) and see the point recorded (`PenaltyPoint.count` in the console); waive James Wong; set a holiday on dates with lessons. Note anything that does not match the boards.
- [ ] **Step 3: Write the slice 2 handover:** what was built, the rulings made while building, deferred findings, and what the later slices must carry out from the recorded decisions (charges and credits per `Cancellation`, notifications with `sent_at` null, calendar sync from lesson state, search hiding from `PenaltyPoint`).
- [ ] **Step 4: Commit.** `git commit -m "Slice 2: end-to-end check and hand-over"`
