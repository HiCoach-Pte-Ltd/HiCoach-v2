# Handover: slice 2 (the four coach journeys), 6 Dec 2026

For Joshua, and for the next Claude Code session taking over HiCoach v2. Read this file first, then
`CLAUDE.md`, then the plan `docs/superpowers/plans/2026-12-06-slice-2-coach-journeys.md` if you need the
detail. Everything below was true at about 3:00 am Singapore time on Mon 7 Dec 2026.

## 0. Start here

**Update, later on 7 Dec 2026:** slice 2 is merged into `main` (pull requests #30 and #29), Joshua
answered the open questions in section 6.1, and those answers are built on the branch
`feature/slice-2-7dec-answers`. Read section 11 for what changed; where it disagrees with an earlier
section, section 11 is right. Steps 1 and 4 below are done.

1. `git fetch && git checkout feature/slice-2-coach-journeys`. Slice 1 (pull request #28) is merged
   into `main`; slice 2 is draft pull request #29 (final review done and fixed). Joshua merges.
2. Set up the tools (section 4) and check both gates are green before changing anything.
3. The Android emulator walk is still owed (section 3.3). Nobody has tapped through slice 2 on a phone.
4. Then Joshua's questions (section 6), and the next slice (section 9).
5. Still open from slice 1 and carried forward: item 6 of the slice 1 hand-over's section 7.3 (before the
   first public deploy: limits on sign-in attempts, checks at start-up that the required settings are
   present, time limits on Apple and Google key lookups, clearing out old sign-in tokens). Item 8
   (no "forgot password") is no longer a question: password reset is decided in the spec (6 Dec) and
   built on the branch `claude/affectionate-lovelace-kwxnkb` (3 commits), which is not merged yet.

## 1. Where things stand

Slice 2 is built: all 22 tasks of the plan (plus 4b and 4c) are done. Each task was built test-first,
reviewed by a separate reviewer, fixed until the review was clean, and recorded in the plan's
Progress section.

| # | Task | Commits |
|---|---|---|
| 1 | Data for the journeys; overlap, coach lock, notifications | 0329b50 |
| 2 | Cancellation rules and outcome wording | 4726c4a, 20f0530, 0c559c3 |
| 3 | Lesson details API | 1d9e63a, d736c5c |
| 4 | Series occurrences, held time and skipped weeks | 9dfb512, d43bc41, e9f5f35 |
| 4b | Weather instead of rain; credit in hours and minutes | bdc428a |
| 4c | The coach skips a future series week | 640e265, 3ab2736 |
| 5 | Accept and decline bookings and reschedule requests | d032265, 9e7d36e |
| 6 | Accept and decline series | 471861f, e3883e2, 17fd759 |
| 7 | Requests lapse at their answer deadline | 1d4d11b, 6fb3dde |
| 8 | The coach reschedules one lesson | e0a2296, 1373a8c, 9b73ce8 |
| 9 | Suggested other times | 5cf045b |
| 10 | Change a series for a period or for good | 2adc2b1, 49a2f96, b36321c |
| 11 | The coach cancels a lesson | 31e49bb, 1e394d4, 39fbf06 |
| 12 | The coach reports weather | 5f870e9 |
| 13 | Full, partial and changeable waivers | a3778ec, 21a5927 |
| 14 | Coach holiday | c2d7633, 7e2feba, 4a26508 |
| 15 | Lesson details on the app | 834ad4b, 7b51f6f |
| 16 | Accept and decline on Requests (app) | afaa283 |
| 17 | Reschedule one lesson (app) | caba435 |
| 18 | Change a series; skip a week (app, plus a small backend addition) | 4d442d1, 3cef29f, b89aa2c |
| 19 | Cancel and waive (app) | 39707dc, 68f8fa7 |
| 20 | Report weather (app) | 30cb9a2 |
| 21 | Set a holiday (app) | c5864be, d158a0d |
| 22 | End-to-end check (API walk) and this hand-over | the commit that adds this file |

**Verified 7 Dec, before the Task 22 commit** (branch tip 4a56b2a): backend `bin/ci` green, 931 runs,
2,683 assertions, 0 failures (rubocop, brakeman, bundler-audit, importmap audit, seeds); mobile
`dart format` clean, `dart analyze --fatal-infos` no issues, `flutter test` 318 passed. The gates were run
again after the Task 22 changes (seed fix and its test): backend `bin/ci` green, 931 runs, 0 failures; the
app was not changed.

## 2. What was built, by journey

Every rule lives in the backend (`backend/app/services/`). The backend also writes the sentences the
screens show ("Priya isn't charged. The S$80 hold on the card is released."), so the rules and their
words stay in one place. The app shows what the API sends.

What this slice **records but does not carry out**: card holds, charges and refunds; credit going back
or being used; notifications (recorded as rows, never sent); Google Calendar changes. Later slices carry
them out (section 8).

### Journey 1: answering requests

- The coach accepts or declines a booking, a weekly series, or a student's request to move a lesson.
- Accepting declines every other request for the same time (at least one minute of overlap), and those
  students are told the time is taken. Accepting James Wu declines Priya Lim.
- Accepting is refused only by a booked lesson, a holiday, or a time another series holds. A Google
  Calendar busy block does not stop the coach.
- An accepted series holds its weekly time in every future week. Only the next 4 weeks exist as
  lessons; a daily job creates the next week as time goes on. A week already taken by a one-off lesson
  booked before the series is skipped (not charged, the student is told). So is a week in a coach holiday
  set before the series was accepted, or one the daily job reaches later: the student is told it is
  skipped (the final review found they were not; fixed). Only setting a holiday itself tells each student
  once, in its own message.
- Requests nobody answers lapse at their deadline (1 hour before the start, or the start for a late
  booking), checked every minute.
- App: Accept and Decline on the Requests tab are live, with a short message after each.

### Journey 2: opening and rescheduling a lesson

- Lesson details: time, place, who pays and how, notes, series line, reschedule state, cancellation,
  weather, and which actions are allowed.
- The coach proposes a new time for one lesson from a picker (7 days, pageable to about 4 weeks; only
  free on-the-hour slots inside the coach's hours). The lesson stays put until the student accepts.
- For a series: "This lesson only", "From this lesson until…" (then back to the usual time) or "This
  and all later lessons". Weeks taken at the new time are listed; each is skipped, or given another time
  from suggestions (nearest free times that day, then the same time on other days of that week).
- The coach can skip one future week of a series, including weeks not created yet ("Skip a week").
- The student side does not exist yet, so a development command plays the student's answer
  (`bin/rails "dev:answer_reschedule[LESSON_ID,accept]"`).

### Journey 3: cancelling and waiving

- Reasons: Weather, The student asked, Other. For a series: this lesson only, or this and all later
  (which ends the series).
- The cancel sheet previews what happens: what the payer is charged or gets back, any penalty point,
  and the calendar line.
- Penalty point: "Other" less than 24 hours before the lesson. Never for weather or "the student asked".
- Waivers: in 5-minute steps, given back as credit with the coach, up to the lesson's length in total.
  The coach can give more, or change the amount, until 2 weeks after the lesson.

### Journey 4: weather and holidays

- Report weather during a lesson: the coach picks when play stopped (5-minute times). Time played rounds
  up to 15 minutes; the card is charged in full and the rest comes back as credit. The coach can then
  give back more, up to the time played. Before the start, the coach is pointed to "Cancel for weather".
- Set a holiday: whole days from today. The review shows each lesson cancelled (including series weeks
  more than 4 weeks ahead), penalty points for lessons less than 24 hours away, requests declined, and when
  each student's lessons resume. Editing or removing a holiday is not built.

## 3. How it was verified

### 3.1 Gates

See section 1. The backend tests include exact checks of every example file in `docs/api/examples/`;
the app tests parse the same files.

### 3.2 API walk (7 Dec, Task 22)

There is no Android emulator in the cloud container, so the journeys were walked against the real
backend instead: the sample week loaded with `bin/rails db:seed`, the development server running, and
each step sent as the same API call the app makes (signed in as Daniel). The server ran on the real
clock: Mon 7 Dec, about 2:50 am. That is the sample week itself, but 5 days earlier than the designs'
"now" (Sat 12 Dec, 8:45 am), so three answers differ from the boards for that reason only (marked below).
No call answered 500.

| Journey step | Result |
|---|---|
| Accept James Wu | Pass. Priya Lim's request is gone from Requests (4 waiting became 2, with Sarah Koh's series and Alex Tan's reschedule left), `declined_names` is Priya Lim, her lesson is declined with reason `another_booking_accepted`, and she has a `time_taken` notification. Accepting again: `409 not_waiting`. |
| Accept Sarah Koh's series | Pass, with a difference from real time: three Wednesdays appear (16, 23, 30 Dec), not four. Lessons are created for 4 weeks from today; from a Monday that is three Wednesdays. From Saturday 12 Dec it would be four. No skipped dates. |
| Reschedule Chloe to Sun 13 Dec 9:00 am | Pass. The picker shows 7:00 and 9:00 free, Priya Lim and Alex Tan as lessons, and the pending line "Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson stays at Sat 12 Dec, 11:00 am." Sending gives the Reschedule-sent lines. After `dev:answer_reschedule[…,accept]` ("Lisa Moh accepted Sun 13 Dec, 9:00 am."), the lesson is at Sun 9:00 am, moved from Sat 12 Dec 11:00 am, with the request accepted: the data the app needs for the "Lisa accepted. Chloe's lesson has moved." banner. |
| Change Ravi's series until a date with taken weeks, skip one, move one, accept with the command | Pass. Mon 14 Dec 7:00 pm to Thu 10 Dec 6:00 pm until Mon 4 Jan: three weeks are taken (Thu 17 Dec, Sarah Chen; Thu 24 Dec, holiday; Thu 31 Dec, Sarah Chen). Suggestions for each were right and in the right order. Sent with 21 Dec skipped and 28 Dec moved to Wed 23 Dec 6:00 pm; 4 Jan was left out and so skipped by default. Accepted with the command: lessons on Thu 10 Dec and Wed 23 Dec, the 21 Dec lesson cancelled (`week_skipped`), 4 Jan skipped before it was created, two `week_skipped` notifications. See finding W3 for the wording. |
| Cancel Priya (Other) and see the point | Pass, with a difference from real time: no point, because the lesson was 6 days away, and "Nothing is taken from the card." because the card is held only 6 days before. Run at the board's time (Sat 8:45 am, inside a transaction that was undone), the preview read exactly as the board ("The S$80 hold on the card is released.", "You get 1 penalty point, because the lesson is less than 24 hours away.") and one point was recorded. The real cancel then worked; a second one: `409 not_cancellable`. |
| Waive 35 min of James Wong's charge, then change to 50 min | Pass. "James gets 35 min of credit back with you." / "Your earnings for this lesson don't change.", then "Waived Mon 7 Dec: James gets 35 min of credit back.", then 50 min the same way; every other amount reads "Change to …". Sending 50 again changes nothing and tells no one. Two `cancellation_waived` notifications (35, then 50 with 35 before it). |
| Report weather on a lesson in progress, waive part of the time played | Pass. A lesson starting 2:25 am was made with `bin/rails runner` (the snippet is now in `docs/api/running-locally.md`). Stop times every 5 minutes to now, with the right rounding (2:30 am: 15 min played; 2:45 am: 30 min). Reported at 2:45 am: "Weather stopped play at 2:45 am: 30 min played. Marcus gets 30 min of credit back.", the lesson stays booked, the waiver offers up to 30 min. Waived 15 min. A second report: `409 not_reportable`; 35 min: `422 invalid_amount`. |
| Holiday on dates with lessons and series weeks beyond 4 weeks | Pass. Wed 30 Dec to Sun 10 Jan: three lessons cancelled (Sarah Koh, Sarah Chen, Chloe) and three weeks not created yet listed as "Skipped. Nothing is charged." (6, 7 and 9 Jan); Ravi's 4 Jan week, already skipped, is not listed twice; resume dates right; no points (all more than 24 hours away). One `coach_holiday` notification per payer. The same dates again: `409 holiday_overlaps`. See finding W1 for the wording. |
| Also tried | Accepting Alex Tan's reschedule (moved to Sun 13 Dec 7:00 am, Requests empty); skipping Sarah Chen's Thu 17 Dec week (and again: `409 not_skippable`). Both pass. |

**Fixed during the walk:** loading the sample week again after reporting weather failed, because the
seed did not clear weather reports (a table new in this slice). The seed now clears them, with a test.

**Findings from the walk** (not fixed: each needs a wording decision; listed again in section 6):

- **W1. Two payers with the same first name merge.** The holiday Done line said "Sarah isn't charged;
  Lisa's credit is back in the package." for Sarah Koh and Sarah Chen together. The line groups payers by
  first name. Recommended: use full names when two payers share a first name.
- **W2. Lists of three or more** use a comma before "and" in some lines ("Sarah Koh, Sarah Chen, and
  Lisa Moh have been told") but not in others ("Wed 23 Dec and Wed 30 Dec"). Pick one style.
- **W3. Series change lines.** The picker names a taken week by its date at the new time ("Thu 17 Dec is
  taken"), but the sent lines name it by its usual date ("Skipped: Mon 21 Dec, Mon 4 Jan."). A week given
  another time is not mentioned in the sent lines at all.
- **W4. A self-paying student is named twice** when a week is skipped: "Sarah Chen's Thu 17 Dec lesson is
  skipped. Sarah Chen is told and can pick another time for that week."

### 3.3 Still owed: the emulator walk

Joshua (or a later session on a machine with an emulator) should walk the same steps in the app, with
`docs/api/running-locally.md`. Best on a Saturday morning, so the sample matches the designs. Also check:

- A series lesson can show 5 actions (Reschedule, Message, Report weather, Skip a week, Cancel). Check
  they fit at phone width.
- Each screen against its board in `design/canvas/project/`, and the undrawn screens against the plan's
  "Undrawn copy" table.

## 4. How to run it

- On your own machine: `docs/api/running-locally.md` (start the backend with the sample week, run the
  app on an Android emulator, play the student's answer, make a lesson in progress for weather, try the
  journeys with curl). The endpoints are in `docs/api/README.md`.
- Cloud container: as in the slice 1 hand-over, section 3 (Ruby 3.4.13 in `/opt/rbenv/versions/3.4.13`,
  Flutter in `/opt/flutter`, PostgreSQL 16 with `PGHOST=localhost PGUSER=postgres PGPASSWORD=postgres`;
  `service postgresql start` if it refuses connections).
- Gates: `cd backend && bin/ci`; `cd mobile && dart format --output=none --set-exit-if-changed . &&
  dart analyze --fatal-infos && flutter test`.
- The work was run with superpowers `subagent-driven-development`: one implementer per task, a separate
  reviewer, fix rounds until clean. The task ledger was scratch and is not in the repository; this file
  carries what it recorded.

## 5. Rulings made while building (binding until Joshua says otherwise)

The slice 1 rulings (slice 1 hand-over, section 4) still hold. The plan's "Calls made in this plan" are
the bigger design calls, open to Joshua's correction. These are the smaller rulings made during the
build, in order. "Cost if wrong" is the work to change it.

1. **The Task 22 walk used the API, not an emulator.** Why: no emulator in the cloud container. Cost:
   the emulator walk is still owed (section 3.3).
2. **Open questions 2, 5, 6, 7 and 8 did not block Tasks 12 to 22.** They are about rules and wording
   already built in the backend; the app only shows the API's text. A weather report on a S$0 lesson
   follows the rules as written (credit for time not played; see question 2). Cost: one rules change in
   `Cancellations::Rules` / `Weather` when Joshua answers.
3. **Weather, nothing played:** "Weather stopped play at 9:00 am: nothing played. Marcus gets 1 h of
   credit back." Why: mirrors the sheet's approved "Nothing played." Cost: a copy change.
4. **Weather, part credit and part card:** "The lesson's credit is used and Marcus's card is charged in
   full." Why: joins the two approved lines. Cost: a copy change.
5. **Giving back the whole weather amount:** the button reads "Give back 30 min". Why: "Waive late
   cancellation" is only for a late cancellation. Cost: a copy change.
6. **"Report weather" is offered before the start** too, where it explains and offers "Cancel for
   weather". Why: as the plan says. Cost: small app change.
7. **After a weather waiver, the waived line names only the extra** ("Waived Sat 12 Dec: Marcus gets 30
   min of credit back."), under the weather line that already says 30 min back. The total is 60. Why: the
   weather line states the rules' credit. Cost: a copy change (asked in section 6).
8. **After any waiver every other amount reads "Change to X".** Why: the plan's "Changing a waiver" row.
   Cost: a copy change.
9. **Requests inside a new holiday:** a student's waiting request to move a lesson into the holiday is
   declined and named on the review; the coach's own waiting proposal into it lapses quietly; a request
   on a lesson the holiday cancels lapses with it; waiting series changes are left alone (their holiday
   weeks are already skipped). Why: the spec says requests inside a new holiday are declined. Cost: one
   rule in `Holidays::Set`.
10. **Holiday wording not drawn:** a self-paying student who lost only one-off lessons gets "Sarah's
    lessons carry on Mon 4 Jan."; a holiday that cancels nothing is titled "No lessons cancelled". Cost:
    a copy change.
11. **Until the later app tasks landed,** Reschedule, Cancel and waive opened a "coming in a later update"
    screen. Superseded: all are built now.
12. **Series request cards are not tappable,** because no lesson exists until the series is accepted.
    Cost: small app change.
13. **The Reschedule-accepted board's lines "Moved in both Google Calendars", "Moved with the lesson" and
    "Series carries on Sat 19 Dec" are left out,** because the API sends no such lines. Cost: backend lines
    to add, or the board to change.
14. **Snackbar wording after answering requests (not drawn):** several names "Priya Lim and Marcus Tan were
    told the time is taken."; several skipped weeks "Every Wed confirmed. Wed 23 Dec and Wed 30 Dec are
    skipped: you already have lessons then."; none skipped "Every Wed confirmed."; accepting a reschedule
    "Lesson moved."; declining one "Declined. Alex Tan is told the lesson stays as booked." A student's
    series change uses the reschedule wording. Cost: copy changes.
15. **The reschedule picker (not drawn):** the main button reads "Pick a time" (disabled) until a time is
    chosen; a row with arrows and the week's dates sits above the day strip to page weeks. Cost: small app
    changes.
16. **"Skip a week" lives on the lesson screen.** The plan put it on a series screen no task builds. Lesson
    details now carry the series' id and up to 12 weeks that can be skipped (this lesson's week first); the
    coach picks one, taps "Skip Sat 19 Dec", and sees the API's line. Cost: the action moves elsewhere if a
    series screen is drawn.
17. **"Until which lesson?" rows answer on tap,** with no Continue button. Why: avoids inventing copy.
    Cost: small app change.
18. **The cancel sheet offers every reason the backend allows,** for both "this lesson" and "all later".
    Why: questions 5 and 7 are open and their recommendations are not built. Cost: hide reasons when
    answered.
19. **The waiver button at the amount already given reads "Change to 35 min", disabled.** Why: the plan's
    wording; no new copy. Cost: a copy change.
20. **The "What happens" lines on the cancel sheet share one icon,** because the API does not say which
    line is which. Cost: the API adds line kinds, the app picks icons.
21. **The weather waiver sits on the lesson screen itself,** and the duplicate "Give credit back" button is
    hidden. Why: the plan's undrawn copy. Cost: small app change.
22. **Weather sheet:** the main button reads "Report weather" (disabled) until a time is chosen; "Cancel
    for weather" cancels this lesson only (weather stops one lesson; question 7). Cost: small app changes.
23. **Holiday screens:** an existing holiday more than 4 weeks ahead is caught by the preview's
    "You already have a holiday in those dates."; the Done board's calendar row is left out (the API sends
    no text for it); a holiday with only skipped weeks shows "Weeks skipped · 3" and "Set holiday".
    Cost: small app or backend changes.
24. **The seed clears weather reports** (Task 22 fix). Why: reloading the sample week failed after a
    weather report. Cost: none.

## 6. Questions waiting for Joshua

### 6.1 Open questions carried from the plan (none blocks anything built)

**All answered by Joshua on 7 Dec 2026 and built (section 11).** Question 3's recommendation was not
taken: the request is accepted with the clashing weeks skipped. Question 6's answer is "credits". The
questions are kept below as they were asked.

2. **A lesson whose price is S$0, cancelled for weather or by the student before the window.** As built,
   the student gets the lesson's length back as credit and a waiver is possible ("Priya isn't charged and
   gets 1 h of credit to book with you again."). Recommended: a free lesson stays free, with no credit back
   and nothing to waive. A rules change, not only words. Weather reports on S$0 lessons follow the same
   rule today.
3. **A series request that clashes with another series for only a few weeks** (the other series was moved
   for a period onto this time). Today the whole request is refused. Recommended: keep it.
4. **A reschedule request nobody answers in time** lapses and the lesson stays where it is, but nobody is
   told. Recommended: tell the side that asked, so "If Lisa declines or doesn't answer in time, the lesson
   goes ahead as booked." is followed by a message saying it did.
5. **The coach cancels a lesson link the student hasn't accepted yet.** As built it follows the booked
   lesson rules (a point under 24 hours for Other; a charge recorded for Weather or The student asked).
   Recommended: treat it as withdrawing the link: no reason, no charge, no point.
6. **"Package" or "credits"** in the cancel sheet ("goes back to Lisa's credits" for one lesson, "goes back
   to Lisa's package" for all later). Recommended: "package" everywhere.
7. **Weather with "This and all later lessons"** charges every later week now and gives the credit back.
   Recommended: offer only Other and The student asked for all later.
8. **One notification for "all later".** Cancelling 3 lessons records 3 notifications. Recommended: one
   notification listing the dates.

### 6.2 Wording and screens to check (each was a provisional choice; each is cheap to change)

- The whole "Undrawn copy" table in the plan is proposed wording; please read it once.
- Lesson details' series line uses the first name ("Ravi's lesson repeats every Mon at 7:00 pm.") while
  other lines use the full name ("Ravi Nair's series"). First name or full name?
- Series change sent: "If Ravi accepts, the reserved credit and the card hold move with it." ("card hold"
  also covers card lessons more than 6 days away, which have no hold yet.)
- Weather: rulings 3, 4, 5 and 7 above (nothing played; part credit and part card; "Give back 30 min";
  the waived line naming only the extra, so the screen shows 30 min twice for a total of 60).
- Answered 7 Dec and built: the weather and decline snackbars name the payer (for a child, the parent).
- Holiday: answered 7 Dec and built: no maximum, and a warning for anything over one month. Ruling 10's
  "carry on" line and "No lessons cancelled". The dates screen counts every row ("6 lessons fall…") while
  the review counts lessons it cancels ("Lessons to cancel · 4"). The Done "told" line always says "…when
  their lessons resume", even when one-off lessons carry on. "Weeks skipped · 3" / "Set holiday" for a
  holiday with only skipped weeks. Should the Done screen have the calendar row (the API would send it)?
- Answered 7 Dec and built: a lesson that overlaps a holiday at all is inside it.
- Requests snackbars (ruling 14). Reschedule picker: "Pick a time", the week-paging row, "Couldn't load
  times.", and "Day off" for a day without hours.
- Skip a week: "Skip a week", "Pick a week", "Skip Sat 19 Dec".
- The Reschedule-accepted board's three lines the API doesn't send (ruling 13): add them, or redraw?
- The cancel sheet's "What happens" icons (ruling 20).
- Walk findings W2 to W4 (section 3.2; W1, two payers with the same first name, is fixed): the comma before "and";
  series change lines naming usual dates and leaving out moved weeks; a self-paying student named twice.
- From slice 1, still open: the look of the Declined status chip (the app uses the Cancelled look with a
  block icon). The slice 1 hand-over's section 7.3, item 9 asked three things on 6 Dec. The spec now answers
  two of them (`docs/requirements.md`, "Coach prices", decided 6 Dec): a lesson priced under S$1.04 can be
  booked and the minimum charge applies when it is paid, and the minimum stays S$1.04. Still open from it:
  the data retention schedule, and the plan's follow-ups 6, 9 and 11.

## 7. Deferred findings (minor; fix when the area is next touched)

Backend:
- `Weather.check_open!` does not check that the lesson has started (`Weather::Report` checks it
  separately); student weather reports must add it.
- Lesson details picks whole-amount waiver wording with `is_a?(WeatherReport)`; let the waivable say it.
- Tests to add: a weather stop time in another offset; a report exactly at the stop time.
- From Task 1: inverse `has_many` associations for the new foreign keys; `PenaltyPoint` should check its
  coach matches the lesson's coach; `CoachLock` could use the two-integer advisory lock with a fixed
  namespace and a test that it is released on commit.
- `requested_by` and `cancelled_by` read "coach" when the coach is also the payer on the same login.
- Holidays: per-payer queries in the preview (fine now, slow at scale).
- The `held_by_series` refusal reuses the picker's line though the clash may be in a later week; the
  student side should name the week. A student's one-off reschedule on a week a waiting coach series
  change covers can still be answered. The requests list builds occurrences per waiting series change
  (preload if it grows). A change refused at accept stays waiting until it lapses.
- No `week_options` example file (`docs/api/examples/coach_week_options.json`): the one endpoint outside
  the example contract, so the app's parser for the 7-day picker is looser than it should be. Add it next
  and tighten the parser.
- Final review, minor items (none blocks merge):
  - Weather with "all later lessons" charges every later week (open question 7); drop weather from that
    choice once Joshua answers.
  - A lesson crossing midnight into a holiday's first day is judged by its start in the holiday review but
    by overlap for waiting bookings (section 6.2); pick one rule, overlap is the likely one.
  - Accepting a series confirms any lessons that come with the request without the holiday or taken-week
    checks. No series request has lessons today, so nothing happens; the booking slice must run those
    checks when it creates them.
  - The app hard-codes the reschedule picker's 33-day reach; the API should send the last date and the app
    page from it.
  - The decline snackbar names the learner but the payer is told (section 6.2); fix with the weather wording.
  - A holiday has no maximum length, and the review looks at every active series across it; cap it at one
    year with `invalid_date` once Joshua agrees (section 6.2).
- For the calendar slice: leave HiCoach's own lesson events out of busy blocks. For the availability
  slice: weekly hour blocks aren't checked for overlap, and a lesson must fit inside one block.
- Everything in the slice 1 hand-over's section 5 not touched by this slice still applies.

App:
- Lesson details: `cancelled_by` and `reason` are plain strings, not strict values; the proposal card's
  screen-reader label says "waiting for <student>" on a student's own request; its line styles depend on
  line position; `_NoteRow` repeats `HcListRow`; first-name and JSON helpers are duplicated; the request
  card lacks `button: true` for screen readers.
- Tests to add: taps from the Completed and Cancelled lists; an active series with no skip choices; a
  "skipped or cancelled week" test checks only two cases; a malformed preview answer; a credits-case
  weather line; near Singapore midnight for holidays.
- "Try again" may show an old error while reloading; `lessonLater` hard-codes the tab index; a failed
  answer on Requests doesn't refresh the tab badge; `ScheduleController` is exposed as `requestsProvider`;
  series decline copy untested.
- Reschedule: a waiting reschedule found on opening the picker makes "Try again" loop (Close works); fixed
  paddings in the day strip and slot chip; `SeriesScope` duplicates `RescheduleScope`; the week picker opens
  on Monday and has no 401 handling; the picker parsers accept a missing `next_free`/`button` for the 7-day
  picker too; a taken week's name is read from the API's line (the API should send the date); the payer's
  first name is worked out in the app; no test for the Reschedule-sent series lines.
- Skip a week: rows go grey while sending; `series!` would fail if the API sent `skip_week` with no series.
- Cancel and waive: a failure closes the sheet; a waive action with no waiver opens an empty screen (hide
  it instead); other providers keep Riverpod 3's automatic retry (decide app-wide).
- Weather: a 401 leaves the sheet "sending"; one test has a one-element loop.
- Holiday: the destructive button style is duplicated with the cancel sheet; fixed spacings; `_NoDates`
  uses `go`; the review briefly shows a spinner while it reads the preview again; import order.

## 8. What later slices must carry out

This slice decides and records; these slices make it real:

- **Payments and credits:** charge, release or refund, and give or use credit, exactly as each
  `Cancellation` records it (`charged?`, `credit_returned?`, `reserved_credit_minutes`, the hold decision).
  Give back waived credit (`waived_minutes` on `Cancellation` and `WeatherReport`) as credit with that
  coach. Lowering a waiver can never go below credit the student has already used. Weather credit comes
  from `WeatherReport` (`unplayed_minutes` plus any waiver). Coach earnings for charged student and
  weather cancellations are created then too (Home's "Month to date" doesn't change before that).
- **Notifications:** deliver every `Notification` row whose `sent_at` is empty, by push, email or in the
  app, and set `sent_at`. The kinds are listed in `docs/api/README.md`, "Notifications recorded".
- **Google Calendar:** sync the coach's and students' calendars from lesson state (moved, cancelled,
  skipped), not from the journeys' events.
- **Search:** hide a coach from search at 5 penalty points, worked out from `PenaltyPoint` rows, with the
  14-day reset.
- **Lesson links and the booking page:** refuse a time an active series holds, using `Series::Holds`
  (and its message).
- **Student side:** let a student pick another time for a skipped week, and show "your other open times"
  after a decline, a time taken or a skipped week, from `Suggestions::OtherTimes` (the notifications
  record the time wanted). Student weather reports and the coach's approval.
- **Insights:** count weather stops from `WeatherReport`.
- **Coach settings:** the weather step (15, 20, 30 or 60 minutes) goes behind
  `Weather.step_minutes_for(coach)`, the one place that changes.

## 9. What's next

1. Done: draft pull request #29 is open, and the final whole-branch review and its one fix wave are done.
   Joshua marks it ready and merges; never merge yourself.
2. The emulator walk (section 3.3).
3. Done for section 6.1 (section 11). Section 6.2's wording waits for Joshua to see it on a phone.
4. Design follow-ups: the Declined chip; the Reschedule-accepted lines; the undrawn screens listed in
   section 6.2.
5. The next slice. Its plan is written with superpowers `writing-plans`, and Joshua reviews it before
   building.

## 10. Key files

- Spec: `docs/requirements.md`, especially "Coach journeys: rules decided 6 Dec 2026" and "Weather".
- Plan: `docs/superpowers/plans/2026-12-06-slice-2-coach-journeys.md` ("Calls made in this plan",
  "Undrawn copy", Progress).
- API: `docs/api/README.md`, `docs/api/examples/*.json`, `docs/api/running-locally.md`.
- Backend services: `backend/app/services/{requests,reschedules,series,lessons,cancellations,waivers,
  weather,holidays,suggestions,coach}/`, the wording in `backend/app/services/copy.rb`; the development
  command `backend/lib/tasks/dev.rake`; the sample week `backend/db/seeds/sample_world.rb`.
- App: `mobile/lib/features/lesson/` (lesson screen, reschedule, series change, skip a week, cancel,
  waive, weather), `mobile/lib/features/schedule/` (Requests), `mobile/lib/features/holiday/`, and shared
  widgets in `mobile/lib/core/widgets/`.

## 11. The 7 Dec answers, built (branch `feature/slice-2-7dec-answers`)

Joshua answered section 6.1 on 7 Dec 2026 (recorded in `docs/requirements.md`, "Slice 2's open
questions" and "Early cancellation is free"). This section says what was built for each answer.

**How it was checked, honestly.** The work was done on Joshua's Windows PC, which cannot run the backend
tests (no database there). The app's gate was run on the PC: `dart format` clean, `dart analyze
--fatal-infos` no issues, `flutter test` 325 passed. The backend's tests and security scans were run only by GitHub Actions on
pull request #32 (965 runs, 2,818 assertions, 0 failures; code style and security scans passed; the app's
gate passed there too). Code style (rubocop) was also run on the PC. It was built in one session: no separate reviewer
read the code, unlike slice 2's tasks, and nobody has tapped through it on a phone.

### 11.1 What changed, by answer

| Answer (7 Dec) | What the code does now |
|---|---|
| Early cancellation is free | A student's cancellation before the window closes, or the coach cancelling for "The student asked" before it, charges nothing: the hold is released, reserved credit goes back, no new credit is given, and there is nothing to waive. Inside the window it is charged as before and can be waived. `Cancellations::Rules` holds the rule in one place |
| A free (S$0) lesson stays free | Cancelled or stopped for weather, it gives no credit back and offers no waiver. Weather lines say "The lesson is free, so no credit comes back." |
| A series request that clashes for a few weeks | Accepting it skips the weeks another series holds only for a while (a move the other side accepted) and lists their dates in `skipped_dates`. It is still refused (`held_by_series`) when the other series holds the time for good. A move still waiting for an answer holds nothing |
| A reschedule request nobody answers | When it lapses, the side that asked gets a `reschedule_lapsed` notification saying the lesson stays as booked |
| Cancelling a lesson link not accepted yet | It is withdrawn: no reason asked, no charge, no penalty point. The lesson details say `cancel.withdraw`, and the sheet reads "Cancel this lesson link?" |
| Weather is for one lesson, within 2 hours | "Weather" is offered only for this lesson, and only from 2 hours before its start. Lesson details send the reasons allowed (`cancel.reasons`), and the sheet shows only those. The weather report screen has no cancel button before then |
| "Other" needs a typed reason | The coach types it (up to 300 characters). It is stored on the cancellation (`note`), sent in the student's notification and shown on lesson details. The admin panel will read the same field when it is built |
| One message for "all later" | Ending a series records one `lesson_cancelled_by_coach` notification listing the cancelled lessons, not one each |
| Holiday length | No maximum. A holiday longer than one month shows a warning with its length on the review screen before the coach confirms |
| A lesson overlapping a holiday | Any overlap counts, including a lesson that runs past midnight into the first day. Booking checks, the holiday review and the weekly creation of series lessons all use the same check |
| Who a "told" line names | The payer (for a child's lesson, the parent) in the weather and decline snackbars and the decline list. When two people in one line share a first name, full names are used ("Sarah Koh and Sarah Chen aren't charged"). This fixes walk finding W1 |
| "Credits", not "package" | The cancel sheet says "goes back to Lisa's credits" for one lesson and for all later lessons |

The API reference (`docs/api/README.md`) and its examples describe every change. One database change:
cancellations gain a `note` column (migration `20261207000001`).

### 11.2 Left as it was (each is a small follow-up, none decided otherwise)

- "Package" is still the word on the lesson details payment lines and the holiday lines ("Lisa's credit is
  back in the package"). Only the cancel sheet was asked about.
- A request's "also asked for this time" line still names learners (`also_requested_by`), with "is told"
  in the app. It follows the payer rule when that screen is next touched.
- The coach's list of free times still treats a holiday by date, not by overlap. A lesson suggested for
  late on the evening before a holiday could run past midnight into it; booking it is refused correctly.
- The weather report's notification is unchanged.
- Walk findings W2 to W4 (section 3.2).
- Not built, though decided the same day: editing or removing a coach holiday, and a reschedule request
  that offers several times. Payments are a later slice: nothing here charges a card or moves a credit;
  the decisions are recorded, as in the rest of slice 2.

### 11.3 New wording to check on a phone (each provisional, each cheap to change)

- Cancel sheet, "Other": the field "What is the reason?" with "Your student and HiCoach see this." under
  it. Lesson details then show "Your reason: Court closed".
- Cancel sheet, a link not accepted yet: "Cancel this lesson link?", "Lisa hasn't accepted this lesson
  yet, so you can take it back.", and the buttons "Cancel lesson link" and "Keep the link".
- Cancel sheet, "all later" when only some lessons are inside the window: the charged lessons are named
  by date, then "The other 2 lessons aren't charged; 2 h of credit goes back to Lisa's credits."
- Refusals: "Weather cancels one lesson, not a series. Pick another reason, or cancel this lesson only.";
  "A lesson can be cancelled for weather from 2 hours before it starts."; "Type the reason, so your student
  and HiCoach know why."; "Keep the reason to 300 characters."
- Weather report, too early: "The lesson hasn't started. You can cancel it for weather from 2 hours before
  it starts."
- Weather report, a free lesson: "30 min played. The lesson is free, so no credit comes back." and "Marcus
  isn't charged."
- Holiday warning: "This holiday is 3 months long. Is that right?" or, when it is not a whole number of
  months, "This holiday is more than 1 month long (41 days). Is that right?"

### 11.4 Still open for Joshua

- Joshua's "confirmed" on 7 Dec covered two readings: weather only within 2 hours of the lesson, and "no
  card charge" including the distance surcharge. It did not confirm Airwallex's price of 2.9% + S$0.50:
  Joshua said the same day that this is not confirmed yet, so it stays open (`docs/requirements.md`, Open
  decisions, item 2). It matters only when payments are built.
