# Slice 2: the four coach journeys — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A coach can answer requests (accept or decline bookings, series and reschedules), open a lesson, reschedule it (one lesson, for a period, or for good), cancel it (with a full or partial waiver that can be changed later), report weather during it, and set a holiday, with every rule decided in the Rails services and the Flutter app showing what the API returns.

**Architecture:** Each journey is one or two services in `backend/app/services/` that run inside a per-coach database lock, change lesson and series records, and record what follows from the change (penalty points, skipped weeks, notifications to send, the charge and credit decision on the `Cancellation` or `WeatherReport`). When a time can't be had, one service suggests others (the nearest free times that day, then the same time on other days). A series is worked out as a list of weekly occurrences (its usual time, shifted by any period change, with per-week skips or moves); an active series holds those times in every future week, and only the next 4 weeks exist as `Lesson` rows. Read endpoints return previews whose outcome sentences are written by the backend, so the rules and their wording live in one place. The app adds a lesson details screen, the reschedule, series change, cancel, report weather and holiday flows, and live Accept / Decline on Requests. Payments, credit ledgers, push and email delivery and Google Calendar writes stay out; what each journey decides about them is recorded so the later slices can carry it out.

**Tech Stack:** as slice 1: Rails 8.1, Ruby 3.4.13, PostgreSQL 16, Solid Queue, minitest; Flutter 3.50.1, go_router, flutter_riverpod, dio, intl.

**Spec:** `docs/requirements.md` — Logic flows: "Booking a lesson" (unanswered and short-notice bookings, notifications), "Charging and credits" (the held-amount table), "Recurring lessons" (series, holidays, series pop-up, 4 weeks ahead), "Coach holidays", "Waiving a late cancellation", "Series cancellations and holidays", "Rescheduling", "Cancellations", **"Coach journeys: rules decided 6 Dec 2026"** and **"Weather"** (both binding for this plan), "Reports and contests", "Google Calendar sync"; "Fees and payments" (minimum charge). Data model: Claude Doc "HiCoach v2 — Data model" (https://claude.ai/artifact/RUbmb1adv1ybDR2UMemRxU). Screens: `design/README.md` and `design/canvas/project/{Requests,Lesson-details,Series-edit-sheet,Reschedule-pick,Reschedule-sent,Reschedule-accepted,Cancel-reason-sheet,Late-cancel-waive,Holiday-dates,Holiday-review,Holiday-review-short-notice,Holiday-done}.dc.html`. Rulings: `docs/handover/2026-12-05-slice-1-handover.md` §4 (binding) and §5 (deferred findings this slice picks up). Copy: `docs/brand.md`, including "No dead ends".

**Branch:** `feature/slice-2-coach-journeys`, from `main` (pull request #28, with the slice 1 feedback tasks F1 and F2, is merged).

## Decided 6 Dec 2026

Joshua answered every question in the first version of this plan, and then the follow-up questions of the second (spec commit 1d268f0). The rules are in `docs/requirements.md`, "Coach journeys: rules decided 6 Dec 2026" and "Weather"; in short:

- **How a lesson is paid before payments exist:** a `reserved_credit_minutes` snapshot on lessons and series; the card part is the rest of the price; holds are projected from the 6-day rule; cancellations record the decision and the packages and payments slices carry it out.
- **Copy:** no he / she; the "Wording changes" table below is approved.
- **Notifications:** recorded as `Notification` rows, not delivered in this slice. **Google Calendar:** no writes; the calendar slice syncs from lesson state.
- **Requests inside a new holiday** are declined automatically and named on the review screen; a series request only skips its weeks inside the holiday.
- **A booking and a series request for the same time** compete like any two requests: accepting either declines the other whole.
- **An active series holds its weekly time in every future week.** Nobody else is offered it; the one exception is a one-off confirmed before the series existed, whose week of the series is **skipped**.
- **A skipped week** is not charged, uses no credit, and the student is told and can pick another time for that week. Holidays, that exception and taken weeks in a series change all use it.
- **No penalty point** for a coach cancelling within 24 hours for weather or because the student asked.
- **A coach can cancel "This and all later lessons"**: it ends the series, with a point for each lesson less than 24 hours away (reason Other).
- **Changing a series:** "This lesson only", "From this lesson until…" (then back to the usual time) and "This and all later lessons". A week taken at the new time doesn't stop the change: the picker lists it, and it is skipped unless another time is picked for it.
- **Weather** gives the lesson's length back in credit.
- **Waivers can be partial, repeated and changed**, in steps of 5 minutes of the lesson (1/12 of a credit), given back as credit with that coach. The total given back for a lesson (the credit the rules already give, plus the waiver) is never more than the lesson's length: a late cancellation, or "the student asked" inside the window, can be waived up to the whole lesson; weather, or "the student asked" before the window, has nothing left to waive; weather stopping a lesson can be waived up to the time played. The coach can waive again, or change the amount, until 2 weeks after the lesson's end.
- **During a "From this lesson until…" period** the series holds only its new time, and its usual time is free for others; after the period it holds the usual time again.
- **A week taken after a series change is sent**, but before the student accepts it, is skipped on acceptance like the weeks listed at sending; the notification names it.
- **Suggesting another time:** when someone can't have the time they wanted (a skipped week, a declined request, a time taken by another booking), HiCoach suggests the nearest free times on the same day, then the same time on other days, and the picker shows these first. For a taken week in a series change the suggestions stay in that Monday-to-Sunday week, and the coach can still pick any free time of the lesson's length in that week.
- **The coach's "Report weather" is built in this slice.** A coach's report takes effect at once: the card is charged in full and the student gets credit for the time not played, with time played rounded up to the coach's step (15, 20, 30 or 60 minutes; default 15). Student reports and the coach's approval come with the student side.
- **Weather, not rain** (decided later on 6 Dec): the app says "weather" (rain, haze and the like): "weather cancellation", "Report weather", "Weather stopped play at 9:20 am". Code names follow (`WeatherReport`, `Weather::Report`, `report_weather`, lesson details `weather`).
- **Credit is shown in hours and minutes** (decided later on 6 Dec): "1 h of credit", "45 min of credit", "1 h 30 min of credit"; never decimal credits or "credit hours". Task 4b changes what Tasks 2 and 3 built.
- **The coach can skip a future series week** (open question 1, option (b), decided later on 6 Dec), including weeks beyond the 4 created ones; it frees the held time for a lesson link. Task 4c builds it.
- **The S$1.04 minimum charge stays.** In this slice it matters only where an amount on a card is shown (Task 2: `Lessons::Payment#card_cents` uses `Fees.charge_cents`); telling the payer about the minimum is payments work.

### Wording changes (approved)

| Board | Drawn | Becomes |
|---|---|---|
| Cancel-reason-sheet | Priya isn't charged. The S$80 hold on her card is released. | Priya isn't charged. The S$80 hold on the card is released. |
| Holiday-review | Sarah isn't charged. She pays by card. | Sarah isn't charged. Nothing is taken from the card. |
| Holiday-review (students) | Her lessons resume Thu 31 Dec. / His lessons resume Mon 21 Dec. | Lessons resume Thu 31 Dec. / Lessons resume Mon 21 Dec. (the row title is the name) |
| Holiday-done | Sarah isn't charged; Lisa's credit is back in her package. | Sarah isn't charged; Lisa's credit is back in the package. |
| Late-cancel-waive | …as if he had cancelled in time. | …as if James had cancelled in time. |
| Reschedule-pick | Lisa gets the new time to accept. Until she does, Chloe's lesson stays at Sat 12 Dec, 11:00 am. | Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson stays at Sat 12 Dec, 11:00 am. |
| Reschedule-sent | If she declines or doesn't answer in time, … | If Lisa declines or doesn't answer in time, … |

## Open questions (do not block slice 2)

The six questions raised by the 6 Dec rules are answered (see "Decided 6 Dec 2026" above). The second below came up in the Task 2 review and is still open.

1. ~~Lesson links for a held time more than 4 weeks ahead.~~ Decided: option (b), the coach can skip a future series week (Task 4c).
2. **A lesson whose price is S$0** (a S$0 rate, or a 100% promo code later) **cancelled for weather, or by the student before the window.** The rules as written give the lesson's length back as credit and, inside the window, allow a waiver, so the cancel sheet says "Priya isn't charged and gets 1 h of credit to book with you again." **Recommended:** no: a free lesson stays free, with no credit back and nothing to waive. If Joshua agrees, `Cancellations::Rules` (and so `Waivable`) changes, not just the wording.
3. **A series request that clashes with another active series for only a few weeks** (the other series was moved for a period onto this time). Today the whole request is refused (`held_by_series`), as the plan says. **Recommended:** keep it; the coach can accept once the period ends, or move the other series' weeks. Or the clashing weeks could be skipped like taken weeks.
4. **A reschedule request nobody answers in time.** It lapses and the lesson stays where it is (spec), but nobody is told; accepting and declining tell the side that asked. **Recommended:** record `reschedule_lapsed` to the side that asked (the lesson, the proposed time), so the Reschedule-sent promise "If Lisa declines or doesn't answer in time, the lesson goes ahead as booked" is followed by a message saying it did.
5. **The coach cancels a lesson link the student hasn't accepted yet.** As built it follows the booked-lesson rules: "Other" under 24 hours gives a penalty point, and Weather or "The student asked" records a charge for a lesson nobody agreed to. **Recommended:** treat it as withdrawing the link: no reason to pick, no charge, no penalty point; "Priya isn't charged. Nothing is taken from the card." and the student is told the link is closed.
6. **"Package" or "credits"** in the cancel sheet ("1 h of credit goes back to Lisa's credits." for one lesson, "… goes back to Lisa's package." for all later). **Recommended:** "package" everywhere, as lesson details and the approved Holiday-done line say.
7. **Weather with "This and all later lessons"** charges every later week now and gives the credit back. **Recommended:** offer only Other and The student asked for all later.
8. **Notifications for "all later".** Cancelling 3 lessons records 3 `lesson_cancelled_by_coach` notifications. **Recommended:** one notification listing the dates, as a holiday tells each payer once.

## Calls made in this plan (open to Joshua's correction)

- **Outcome sentences come from the backend** as ready text (`outcome: [String]`), built in one copy module and tested against the boards' words. The app shows them as given. Dates inside them are written "Thu 31 Dec"; relative words ("today", "tomorrow") stay the app's, from Singapore time.
- **What each journey records but does not carry out:** charges and card holds (payments slice), credits returned or added, including waived credit (packages and credits slice), notification delivery, calendar writes. No `CoachEarning` is created in this slice: the spec charges a student cancellation "at the moment of cancellation", which needs the card or credit charge to exist first. So Home's "Month to date" does not change when a coach cancels "at the student's request" or for weather until the payments slice.
- **Penalty points are recorded** (`PenaltyPoint`: coach, lesson, reason, given at). Hiding the profile from search at 5 points and the 14-day reset are worked out from them in the search slice.
- **"The student asked"** is stored as a `Cancellation` with reason `student` and `cancelled_by` the coach: it follows the student cancellation rules and stays contestable. **Weather** is reason `weather`. **Other** is reason `coach`. A cancelled lesson whose week is skipped gets reason `week_skipped` (new; never charged, reserved credits go back), except inside a coach holiday, where it is `coach_holiday` so the 24-hour penalty applies.
- **Coach-cancelled, auto-declined and lapsed requests:** a decline by the coach sets the lesson to `declined` with no `Cancellation`; a request declined because the coach accepted another is `declined` plus a `Cancellation` with reason `another_booking_accepted`; a request with no answer in time is `cancelled` with reason `no_answer_from_coach`.
- **How a series is stored.** Occurrences are worked out, not stored: the usual weekday and time from `starts_on`; then a **period change** (`SeriesPeriod`: from date, until date or none, offset in minutes) shifts the usual dates it covers; then a **week change** (`SeriesWeek`, keyed by the usual start: `skipped`, or `moved` to its own time) overrides one week. "This and all later lessons" is a period with no end, so the series' own weekday and time never change and past weeks keep their meaning. A period's offset is the new time minus this lesson's time (Sat 11:00 am → Sun 9:00 am is +22 hours), applied to each usual date it covers.
- **Held time** = the occurrences of every `active` series from `lessons_created_until` on; up to that date each week is its `Lesson` row, so a week whose lesson was moved, cancelled or skipped is free. During a period the occurrence is the shifted one, so the series holds only its new time (decided). Holds take a slot in the coach's picker ("Ravi Nair's series") and refuse an accept (`409 held_by_series`, naming the series).
- **Skipped weeks happen** when: a coach or student holiday covers the week (`holiday`, `student_holiday`); a lesson is already confirmed at that time when the week is created or a series is accepted, which can only be a one-off confirmed before the series existed (`taken`); or a series change leaves the week skipped (`taken`). The student is told (`Notify` kind `week_skipped`, with the week's time); picking another time is the student side, not built.
- **Taken weeks in a series change** are worked out over the weeks the change covers: to the until date, or for "all later" up to the last thing already in the coach's diary (confirmed lessons, holidays, busy blocks); a time held by another student's series is not offered at all. Google Calendar busy time counts as taken.
- **Answer deadline** (`answer_by`): a booking made at least 1 hour before its start must be answered by 1 hour before the start; one made later, by the start. A reschedule request uses the same rule on its new time (for a series change, the new time of its first lesson), and is never answerable after the lesson's original start. A job every minute lapses what is past its deadline.
- **Competing requests** are matched at minute precision (an overlap of one whole minute or more; fixes the handover's "sub-minute overlaps" finding). A series request competes in every future week, not only the next 4.
- **Accepting is refused only by a confirmed lesson, a series hold or a holiday** at that time. A Google Calendar busy block does not stop the coach accepting: the coach is choosing.
- **One write at a time per coach:** every service that changes a coach's lessons or series runs inside `CoachLock.with(coach)` (a PostgreSQL transaction-level advisory lock). This also covers `Lesson#move_to!` (handover §5).
- **Series lessons are created 4 weeks ahead:** every occurrence starting before 00:00 Singapore time on today + 28 days exists as a lesson or a skipped week; a daily job extends each active series.
- **Reschedule picker:** 7 days from today, pageable to 4 weeks; slots start on the hour inside the coach's weekly hours, are as long as the lesson, and fit inside one block of hours. Taken by: a confirmed lesson, a lesson waiting for the student, a series hold, a holiday, a busy block; a waiting request does not take a slot. Travel time and minimum notice are not applied (their settings don't exist yet; defaults 0 and none). The day strip starts today (the board starts tomorrow; a same-day move is allowed); the example uses `from=2026-12-13` to match the board.
- **The period's end date** is picked from the series' own later dates (the next 26), so it is always a lesson date; it must be after this lesson.
- **Only times the picker offers can be sent** (`422 slot_not_offered`). A coach cannot propose a reschedule while one is waiting on that lesson (`409 reschedule_waiting`).
- **Holidays:** whole Singapore days, starting today or later, not overlapping another of the coach's holidays (`409 holiday_overlaps`). A lesson that has already started is not cancelled. Series weeks in the holiday become skipped weeks, including weeks not created yet, which the review lists too. Editing or removing a holiday is not built.
- **"Resume" and "carry on"** on the holiday screens: a student whose series lost a week gets "Lessons resume <the series' first date after the holiday>"; a student who lost only one-off lessons gets "<Learner>'s lessons carry on <their next lesson after the holiday>"; with neither, "Gets your holiday dates." (not drawn).
- **The "Lisa accepted" banner** shows on the lesson screen while the latest reschedule request was the coach's, the student accepted it, and the lesson has not started. "Moved from Sat 12 Dec, 11:00 am" shows whenever the lesson has moved.
- **A development-only command plays the student's answer** to a coach's reschedule request (`bin/rails "dev:answer_reschedule[LESSON_ID,accept]"`). It refuses to run outside development.
- **Calendar sample data:** the fixtures and the seed add calendar connections for Priya Lim, Lisa Moh, Sarah Chen and Ravi Nair (the design draws them as connected). Board-specific states that would change the sample's figures are built inside the tests that need them, not in the fixtures.
- **Suggested other times** (one service, `Suggestions::OtherTimes`, Task 9): up to 3 free times on the wanted day, nearest to the wanted start first (the earlier on a tie), then the wanted clock time on each other day of the allowed range where it is free, nearest day first, up to 6. Same-day candidates are the picker's on-the-hour slots; same-time candidates are at the wanted minute. The wanted time itself is never suggested. In this slice the service feeds the taken-week picker of a series change (range: that Monday-to-Sunday week). The declined, time-taken and skipped-week notifications record the wanted time, so the student side can show "your other open times" from the same service when it is built; suggestions are not stored, because they go stale.
- **Waiver steppers show time** ("5 min", "35 min", "1 h", "1 h 15 min") with "of 1 h" under them; every other amount of credit says "… of credit" (decided 6 Dec).
- **Weather reports by the coach:** offered on a confirmed lesson from its start until its end (spec: a report that changes the charge is made before the end), once per lesson. The coach picks when weather stopped play from 5-minute times between the start and now, and only times that leave some credit to give back are offered. Time played rounds up to 15 minutes: no weather-step setting is added, because nothing in this slice lets a coach change it; `Weather.step_minutes_for(coach)` returns the default and is the one place the settings slice changes. The lesson stays confirmed; no penalty point; no calendar change; the card (or the lesson's credit) is used in full and the time not played is recorded as credit with the coach on a `WeatherReport`, which the credits slice carries out. A report can't be corrected in this slice (the student's contest comes later; the coach can give more back with a waiver). Before the start, "Report weather" (drawn on the lesson screen) explains and offers "Cancel for weather", which opens the cancel sheet with Weather chosen. Weather stops for insights are counted from `WeatherReport` in a later slice.
- **The spec's Weather section still says a weather cancellation gives "1 credit"**; the decided rule (the lesson's length) is the later one and says it replaces that, so this plan follows it.
- **The cancel sheet for a series lesson** offers "This lesson only" and "This and all later lessons"; cancelling for a period is a holiday for one student, which is a later slice.
- **Undrawn copy**, proposed (please check):

  | Where | Copy |
  |---|---|
  | Cancel sheet, Weather (Priya, Sun 13 Dec 8:00 am) | "Priya is charged S$80 and gets 1 h of credit to book with you again." / "No penalty point: weather cancellations don't count." / calendar line |
  | Cancel sheet, The student asked, before the window | "Priya is charged S$80 and gets the lesson back as 1 h of credit with you." / calendar line |
  | Cancel sheet, The student asked, inside the window | "Priya is charged S$80: the lesson is inside your 24-hour cancellation window. You can waive some or all of it afterwards." / calendar line |
  | Cancel sheet, a lesson paid with credits, Other | "Priya isn't charged. 1 h of credit goes back to Priya's credits." |
  | Cancel sheet, a card lesson not held yet (more than 6 days away), Other | "Sarah isn't charged. Nothing is taken from the card." (the approved Holiday-review wording) |
  | Cancel sheet, part credit and part card, cancelled free | "Marcus isn't charged. The S$40 hold on the card is released. 1 h of credit goes back to Marcus's credits." |
  | Cancel sheet, Weather, a lesson paid with credits | "Lisa's 1 h of credit for the lesson is used, and Lisa gets 1 h of credit to book with you again." |
  | Cancel sheet, Weather, part credit and part card | "Priya's 1 h of credit for the lesson is used and the card is charged S$40. Priya gets 1 h 30 min of credit to book with you again." |
  | Cancel sheet, The student asked, credits (or part credit and part card) | before the window: "Lisa's 1 h of credit for the lesson is used, and Lisa gets the lesson back as 1 h of credit with you." / "Priya's 1 h of credit for the lesson is used and the card is charged S$40. Priya gets the lesson back as 1 h 30 min of credit with you."; inside it: "Lisa's 1 h of credit for the lesson is used: the lesson is inside your 24-hour cancellation window. You can waive some or all of it afterwards." |
  | Cancel sheet, any other charged cancellation (fallback; no journey in this slice reaches it) | "Priya is charged S$80." (credits: "Lisa's 1 h of credit for the lesson is used.") |
  | Cancel sheet, a charge that comes to S$0 (no credit, nothing on the card; see open question 2) | Weather: "Priya isn't charged and gets 1 h of credit to book with you again." / The student asked, before the window: "Priya isn't charged and gets the lesson back as 1 h of credit with you." / inside the window: "Priya isn't charged: the lesson is inside your 24-hour cancellation window. You can waive some or all of it afterwards." (just "Priya isn't charged." if nothing could be waived) / any other charged reason: "Priya isn't charged." |
  | Cancel sheet, more than 1 credit | "Marcus's 1 h 30 min of credit for the lesson is used, and Marcus gets 1 h 30 min of credit to book with you again." / "Marcus isn't charged. 1 h 30 min of credit goes back to Marcus's credits." |
  | Cancel sheet, Weather, penalty line | "No penalty point: weather cancellations don't count." only when the lesson is less than 24 hours away (no point would apply otherwise); "The student asked" has no penalty line |
  | Credit amounts | `Copy.credits`: "45 min of credit", "1 h of credit", "1 h 30 min of credit" (decided 6 Dec) |
  | Cancel sheet, title for a series lesson | "Cancel which lessons?" with "This lesson only" / "This and all later lessons" |
  | Series sheet, the period option | "From this lesson until…" |
  | Period end picker | Title "Until which lesson?"; rows "Sat 19 Dec", "Sat 26 Dec", …; caption "After it, Chloe's lessons go back to Saturdays at 11:00 am." |
  | Picker, period line | "From Sat 12 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am." |
  | Picker, all-later line | "From Sat 12 Dec, every Sun at 9:00 am." |
  | Picker, a held slot | "Ravi Nair's series" (not tappable) |
  | Taken weeks, before sending | Heading "Some weeks are taken at this time"; a row per week, named by its date at the new time: "Sun 20 Dec is taken" with the choice "Skip this week" (default) or "Pick another time"; caption "Skipped weeks aren't charged. Lisa can pick another time for them." |
  | Taken week, another time picked | "Sun 20 Dec moves to Sat 19 Dec, 5:00 pm" (same day: "Sun 20 Dec moves to 8:00 am") |
  | Picking another time for a taken week | Title "Another time for Sun 20 Dec"; section "Suggested times" with rows "Sun 20 Dec, 8:00 am", "Sun 20 Dec, 10:00 am", "Mon 14 Dec, 9:00 am", …; then "Or any free time that week" over the week's day strip (Mon 14 – Sun 20 Dec) |
  | Reschedule-sent, series change | "These weeks: Sat 12 Dec – Sat 2 Jan." or "This and all later lessons." with "Skipped: Sat 26 Dec." when there are skipped weeks |
  | Accept refused, held time | "Ravi Nair's Monday series holds this time. Move or cancel that week's lesson first." (the hold check and message are reused by the lesson-link slice) |
  | Waiver amount picker | Title "How much to give back?"; a stepper "35 min" with "of 1 h" under it, in 5-minute steps; line "James gets 35 min of credit back with you." (whole amount of a cancellation the student asked for: the board's line); "Your earnings for this lesson don't change."; primary "Give back 35 min" (whole amount of a late cancellation: "Waive late cancellation", as drawn) |
  | Changing a waiver | The same picker, starting at the amount given; primary "Change to 50 min", disabled at the amount already given |
  | Lesson screen after a waiver | "Waived Sat 12 Dec: James gets 35 min of credit back." (the date of the latest change) with a text button "Change" while the 2 weeks last |
  | Weather sheet | Title "When did weather stop play?"; "Marcus Tan · Sat 12 Dec, 9:00 am"; caption "Time played rounds up to the next 15 minutes."; a list of times "9:00 am", "9:05 am", …; for the chosen time "30 min played. Marcus gets 30 min of credit to book with you again." (nothing played: "Nothing played. Marcus gets 1 h of credit to book with you again."), "Marcus's card is charged in full." (credits: "The lesson's credit is used."), "Your earnings for this lesson don't change."; primary "Report weather at 9:20 am"; "Go back" |
  | Weather, before the lesson starts | "The lesson hasn't started. If weather stops it before then, cancel it for weather." with "Cancel for weather" |
  | Skip a week, done (Task 4c) | "Chloe's Sat 19 Dec lesson is skipped. Lisa Moh is told and can pick another time for that week." (the learner's name, then the payer's full name; the date the lesson falls on) |
  | Skip a week, refusals (Task 4c) | not_skippable: "That week can't be skipped: it has started, it's already skipped, its lesson is cancelled, or the series isn't running." / not_found: "That series isn't in your schedule." / invalid_date: "That date isn't one of the series' weeks." |
  | Answering a request, refusals (Task 5) | not_waiting: "That request isn't waiting for an answer any more." / too_late: "The time to answer that request has passed." / time_taken: "You already have a lesson at that time." / on_holiday: "You're on holiday at that time." / not_found for a request: "That request isn't yours to answer." |
  | Reschedule picker, refusals (Task 8) | not_reschedulable: "That lesson can't be rescheduled: it has started, or it isn't confirmed." / reschedule_waiting: "A reschedule is already waiting for an answer on this lesson." / slot_not_offered: "That time isn't free any more. Pick another time." / invalid_scope: "That isn't one of the ways to reschedule this lesson." / invalid_date: "Pick a date the picker shows." / day heading length: "1-hour lessons", "90-minute lessons" |
  | Reschedule picker, lines (Task 8) | the learner pays: "Priya gets the new time to accept. Until Priya accepts, the lesson stays at Sun 13 Dec, 8:00 am." / two blocks of hours: "Your Monday hours: 7:00 am – 10:00 am and 5:00 pm – 9:00 pm" / a lesson slot: the learner's full name ("Priya Lim") / an empty day: "No free times on Sun 13 Dec." with "Next free day: Mon 14 Dec" |
  | Lesson screen after a weather report | "Weather stopped play at 9:20 am: 30 min played. Marcus gets 30 min of credit back.", then the waive section headed "Make an exception for Marcus" (as the Late-cancel-waive board), up to the time played |
  | After reporting weather | snackbar "Weather reported. Marcus is told." |
  | Holiday review, a series week not created yet | Card for that date with "Skipped. Nothing is charged." |
  | Requests, after Accept | "Lesson confirmed." — or "Lesson confirmed. Priya Lim was told the time is taken." |
  | Requests, after accepting a series with a skipped week | "Every Wed confirmed. Wed 23 Dec is skipped: you already have a lesson then." |
  | Requests, after Decline | "Declined. James Wu is told and shown your other open times." |
  | Reschedule picker, a day with no free time | "No free times on Sun 13 Dec." with a text button "Next free day: Mon 14 Dec" |
  | Cancel sheet, refusals (Task 11) | not_cancellable: "That lesson can't be cancelled: it has started, or it isn't booked." / invalid_scope: "That isn't one of the ways to cancel this lesson." |
  | Cancel sheet, "This and all later lessons" (Task 11) | Summed over the lessons: "3 lessons are cancelled. Lisa isn't charged; 3 h of credit goes back to Lisa's package." (with a hold: "Lisa isn't charged; the S$80 hold on the card is released and 3 h of credit goes back to Lisa's package."); The student asked, some inside the window: "3 lessons are cancelled. Lisa's 3 h of credit for the lessons is used, and Lisa gets 2 of the lessons back as 2 h of credit with you. The Sat 12 Dec lesson is inside your 24-hour cancellation window. You can waive some or all of that lesson afterwards."; points: "You get 1 penalty point, for the lesson less than 24 hours away."; calendar: "The lessons leave your Google Calendar…" (one lesson: the single-lesson line). Note "Lisa's package" here but "Lisa's credits" in the one-lesson rows above (open question 6). |
  | Holiday entry point | Schedule, Week view, under the four-week grid: text button "Set a holiday" |
  | Errors from an action | the API's `message` in a snackbar, then the screen reloads |
  | Lesson details, a lesson that isn't the coach's (`404 not_found`) | "That lesson isn't in your schedule." |
  | Lesson details, payment line, charged (completed, or a charged cancellation) | "1 h of credit used from Lisa's package" / "S$80 charged to James's card" (drawn) / "1 h of credit used, S$40 charged to Ravi's card"; also the cancellation's `charged_line` |
  | Lesson details, payment line, not charged (a free cancellation, a declined or lapsed request) | "1 h of credit back in Lisa's package" / "Nothing charged to Priya's card" / "1 h of credit back in Ravi's package, nothing charged to the card" |
  | Lesson details, payment line, open, part credit and part card | "1 h of credit reserved, S$40 on Ravi's card" (more than 1 credit: "1 h 30 min of credit reserved from Marcus's package") |
  | Lesson details, a lesson with no title of its own | "Tennis lesson" ("<Sport> lesson"), as the Late-cancel-waive board |
  | Lesson details, the series line uses the learner's first name | "Ravi's lesson repeats every Mon at 7:00 pm. This one is Mon 14 Dec." (as the board's "Chloe's lesson…"; other lines name the full name, e.g. "Ravi Nair's series"). Joshua: first name or full name? |
  | Reschedule-sent, a card lesson (Task 10) | "If Priya accepts, the card hold moves with it." |
  | Reschedule-sent, a period or all-later change (Task 10) | "Chloe's lessons stay on Saturdays at 11:00 am until Lisa answers." |
  | Lesson details, a reschedule that skips more than one week | "Skipped: Sat 19 Dec, Sat 26 Dec." |
- **Declined chip:** the app keeps the slice 1 look (Cancelled style with a block icon) until the design for handover §7.2 is drawn.

## Progress

- Task 1 done (0329b50), reviewed and approved. Minor findings to pick up in the tasks that touch them:
  inverse `has_many` for the new foreign keys (Lesson: notifications, series_weeks; CoachHoliday:
  series_weeks, notifications; RescheduleRequest: series_periods; RecurringSeries: notifications) with a
  chosen `dependent:` (Tasks 4 and 14); `Lesson#move_to!` raises if the record has unsaved changes (note it
  in the comment); `CoachLock` could use the two-int advisory-lock form with a fixed namespace and a test
  that the lock is released on commit; `PenaltyPoint` should check its coach matches the lesson's coach;
  re-wrap the long comment at `db/seeds/sample_world.rb:3`.
- Joshua answered the follow-up questions on 6 Dec (spec commit 1d268f0), so Tasks 2 to 22 are unblocked. The one
  open question (lesson links beyond 4 weeks) belongs to the lesson-link slice and blocks nothing here.
- Task 3 done (1d9e63a, review fixes after it). Notes for later tasks:
  - **Task 10's reschedule lines:** while the request is the coach's and waiting, lesson details `reschedule.lines`
    also returns the rest of the Reschedule-sent wording: "Sat 12 Dec, 11:00 am stands until Lisa answers." and
    "If Lisa declines or doesn't answer in time, the lesson goes ahead as booked. If Lisa accepts, the reserved credit
    moves with it." (a card lesson: "If Priya accepts, the card hold moves with it."; a period or all-later change: "Chloe's
    lessons stay on Saturdays at 11:00 am until Lisa answers." in place of the "stands" line; see "Undrawn copy").
  - **"These weeks: …"** must start from the period's first usual date (`SeriesPeriod.from_on`, or before acceptance
    `lesson.original_starts_at || lesson.starts_at`), not the lesson's current date, which changes once the lesson
    moves. Task 10 or 11 fixes it.
  - Minor: `requested_by` and `cancelled_by` read "coach" when the coach is also the payer on the same login; compare
    with `lesson.payer_id` first, when convenient.
  - The waiver maximum is worked out once, `Waivers.max_minutes`, used by `Waivable` and `Cancellations::OutcomeLines`.
- Task 4 done (9dfb512; 444 backend tests). Notes for later tasks: overlapping periods, the one created last wins,
  and offsets apply to the usual time (Task 10 works out a new offset from the usual time); `Series::SkipWeek` creates
  no penalty points (changed by the review fixes below); a holiday skip sends no `week_skipped` notification (the
  holiday tells each payer once); `Extend` doesn't copy the series request's note.
- Task 4 review fixes (d43bc41; 453 tests): each series lesson carries `series_usual_starts_at` (its week), unique per
  series; **any code that creates a series lesson (Task 6 accepting a series, Task 10 moving weeks) must set it**, and
  a week's lesson is found by it only. `Series::SkipWeek` now creates the penalty point from the cancellation
  decision, so **Task 14 must not create points for series weeks it skips** (one point per lesson). `SeriesPeriod`
  offsets are under 7 days. The daily extend job carries on past a failing series and reports it.
- Tasks 4b (bdc428a) and 4c (640e265, review fixes 3ab2736; 474 tests) done and approved. Notes for later tasks:
  `Series::SkipWeek` lapses the cancelled lesson's waiting reschedule requests (with `update_all`, no notification);
  Task 11 should lapse the same way, ideally through one shared helper. **Task 10:** a waiting series change made on
  an earlier lesson, whose period covers a week skipped since, stays waiting; on acceptance
  `Reschedules::ApplySeriesChange` must leave already-skipped weeks alone (no move, no re-creation), with a test.
  Every `week_skipped` notification carries `reason` and `usual_date`. A repeat of any action is refused (409), as
  every `test_second_call_changes_nothing` expects; only the waiver repeats its success.
- Task 5 (d032265, review fixes after it). Notes for later tasks: **Task 6:** two series requests are compared only at
  each one's first time in `Coach::Requests` `also_requested_by`; compare across weeks when series competition is built.
  **Task 10:** route `until`/`all_later` reschedule requests (Task 5's answer handles `this_lesson` only and the
  controller filters to it; `Coach::Requests` still lists them, so the list and the endpoint must agree); `Series::Occurrences#periods` reads the association cache, so reload the series after
  creating a `SeriesPeriod` outside the association. **Task 7:** lapse uses the all-sides waiting-reschedules scope.
- Task 6 (471861f, review fixes after it). Accepting a series: refusals first; then taken weeks are skipped in every
  future week, not only the created 4 (the spec's one-off exception applies to all weeks), and `skipped_dates` lists
  those (usual dates; holiday skips aren't listed); lesson links at the series' weeks close before `Series::Extend`
  runs (so a closing link never skips a week), and other bookings, series and reschedules are declined after it (so
  a week Extend skips for a holiday declines nobody). Series-vs-series comparisons run week by week to the latest
  `settled_on` of the series involved plus 21 days, then rely on weekly repetition. Two series requests now compete
  across weeks (`Series::Clash`).
- Task 7 (1d4d11b) done and approved. Every minute, `Requests::Lapse` lapses waiting bookings (cancelled,
  `no_answer_from_coach`, `request_expired` to the payer), series requests (cancelled, `request_expired` with
  `series:`) and reschedules (`lapsed`, no notification yet: open question 4), each inside its coach's lock, at exactly
  the moment `Answering.refuse_if_late!` starts refusing.
- Task 8 (e0a2296, review fixes after it). Notes for later tasks: **Task 10:** `Coach::RescheduleLines` `scope_line`
  names the usual weekday and time, so during a "From this lesson until…" period it must use the period's time; the
  Reschedule-sent lines (Task 3 note) are still missing from the 201 answer and Task 10 adds them for `this_lesson`
  too. **Calendar slice:** leave HiCoach's own lesson events out of busy blocks, or a lesson's own event blocks its
  time. **Availability slice:** weekly blocks aren't checked for overlap, and a lesson must fit inside one block, so
  adjacent blocks (7–10, 10–12) don't offer 9:00 for 90 minutes. The picker treats a waiting lesson link as taken
  (the coach's own proposal can't land on it), while accepting a booking closes the link; kept as planned.
  Review fixes 1373a8c: the picker returns ready lines (`pending_line`, slot `button`/`line`, day `hours_line`,
  `no_free_line`, `next_free`); `from` runs to today+33 and following a next free day always opens it. **Task 17:**
  a `current` slot has `line: null`; if the screen shows the lesson's own slot it needs a backend line (not drawn).
- Task 9 (9b73ce8, 5cf045b) done and approved. `Suggestions::OtherTimes` gives up to 3 on-the-hour free times on
  the wanted day, then the wanted clock time on up to 6 other days, from one `FreeSlots::Diary`. **Task 10:** a
  same-time suggestion can be at :30 and is not a picker slot, so `Reschedules::Propose` must accept a time that
  `OtherTimes` (recomputed on the server) offers, not only picker slots; beyond `lessons_created_until` there is no
  lesson row for `ignore_lesson`, so the series' own week reads `series`, not `current` (neither is free).
- Task 10 (2adc2b1, 49a2f96, review fixes after them). Calls: a series can only move to a time within 6 days of a
  week's usual time (offsets under 7 days), so the picker shows only those days; a week not taken can still be given
  another time, or skipped; a move whose target became taken since sending turns into a skip; one waiting series
  change per series; a new "until" period laid over an earlier "for good" change returns to that change's time after
  it, not the original usual time (the caption says which). Wording to check with Joshua: "If Ravi accepts, the
  reserved credit and the card hold move with it." ("card hold" also covers card lessons more than 6 days away,
  which have no hold yet; the approved line says the same).
  Review fixes b36321c, approved. Later: the `held_by_series` refusal at accept reuses the picker's line, though the
  clash is in a later week and the one accepting may be the student (student-side copy should name the week); a
  student's one-off reschedule on a week a waiting coach series change covers can still be answered (that week then
  counts as moved on its own and is left alone on acceptance); the requests list builds `Occurrences.for_change` per
  waiting series change (preload if it grows); a change refused at accept stays waiting until it lapses.
- Task 11 (31e49bb, review fixes 1e394d4 and a last fix after them; 837 tests; approved). "This and all later lessons" cancels the
  later created lessons and ends the series (`cancelled`), lapsing (no notification) every waiting series change on
  the series whose weeks cover the cancelled lesson. An ended series (any status but `active`) offers no series
  change (`invalid_scope`), a waiting series change answered after it ended is lapsed and refused `not_waiting`, and
  lesson details and the schedule card return `series: null`, and "all later" on it is refused `invalid_scope`. `Lessons::Payment#hold_placed?`
  is false unless the lesson is confirmed. "All later" records one `lesson_cancelled_by_coach` per lesson (open
  question 8). The 24-hour point is measured as a duration (`starts_at - now < 24h`).
- Task 12 (5f870e9; 872 tests; approved, cloud session 2). `WeatherReport` (Waivable, maximum the time played);
  `Weather.step_minutes_for` 15, `played_minutes`, `stop_times`, `check_open!`; `Coach::WeatherOptions`;
  `Weather::Report` (`invalid_time` 422, `not_reportable` 409). Wording not in the brief, to confirm with Joshua:
  nothing played reads "Weather stopped play at 9:00 am: nothing played. Marcus gets 1 h of credit back."; part credit
  and part card reads "The lesson's credit is used and Marcus's card is charged in full."; the whole-amount weather
  waiver button is "Give back 30 min". A S$0 lesson shows the card line (open question 2). **Task 13:** the lesson
  details waiver picks whole-amount wording with `is_a?(WeatherReport)`; let the waivable say it if convenient. Later:
  `Weather.check_open!` doesn't check "started" (`Weather::Report` does), so student reports must add it.
- Task 13 (a3778ec, 21a5927; 889 tests; approved). `Waivers::Set` (`invalid_amount` 422, `not_waivable` 409; the amount
  already given repeats its success and records nothing); `POST /api/v1/coach/lessons/:id/waiver` → 200 lesson details.
  After any waiver every other option reads "Change to X". To confirm with Joshua: on a weather report the waived line
  names only the waiver ("Waived Sat 12 Dec: Marcus gets 30 min of credit back.") under the weather line, which also
  says 30 min back. **Tasks 19–20:** there is no backend label for the "Change" text button; show it when `actions`
  has `waive` and `waiver.current_minutes` is set.
- Task 14 (c2d7633, 7e2feba, 4a26508; 928 tests; approved). `Coach::HolidayPreview` and `Holidays::Set` (Set rebuilds
  the preview inside the lock and applies exactly it). Rulings: a student's waiting one-lesson reschedule request into
  the holiday is declined and named with the bookings (by learner); the coach's own waiting proposal into it lapses
  silently; a request on a lesson the holiday cancels lapses with the cancellation; waiting series changes are left
  alone; waiting bookings are matched by overlap with the dates, lessons are cancelled by start time; the preview also
  refuses `holiday_overlaps`. Undrawn wording to confirm: a self-paying student who lost only one-offs gets
  "<First>'s lessons carry on <date>."; a holiday that cancels nothing shows the done title "No lessons cancelled".
  Open: there is no limit on a holiday's length (occurrences are looked at one year ahead).
- Task 15 (834ad4b, 7b51f6f; 205 mobile tests; approved). `LessonDetails.fromJson` (strict, incl. `weather`),
  `lessonDetailsProvider`, `LessonScreen`, `Routes.lesson`; every lesson card opens it with `push`; series request cards
  (no lesson yet) aren't tappable. Until Tasks 17, 19 and 20, Reschedule, Cancel, Give credit back, Message and Report
  weather open the coming-later screen. The Reschedule-accepted board's "Moved in both Google Calendars", "Moved with
  the lesson" and "Series carries on Sat 19 Dec" lines aren't in the API, so the screen leaves them out (backend lines
  to add later, or the board to change: Joshua). **Task 16:** the request card's `Semantics` lacks `button: true`;
  `_SoonButton` swallows taps with a `GestureDetector` until the buttons go live. Minor, later: `cancelled_by` and
  `reason` aren't strict enums; the proposal card styles lines by position.
- Task 16 (afaa283; 220 mobile tests; approved). Accept and Decline are live on Requests. Undrawn snackbar copy to
  confirm with Joshua: several names "Priya Lim and Marcus Tan were told the time is taken."; several skipped weeks
  "Every Wed confirmed. Wed 23 Dec and Wed 30 Dec are skipped: you already have lessons then."; no skipped weeks
  "Every Wed confirmed."; accepting a reschedule "Lesson moved."; declining one "Declined. Alex Tan is told the
  lesson stays as booked." (a student's series change uses the same). Minor, later: a failed answer doesn't refresh the
  tab badge.
- Task 17 (caba435; 252 mobile tests; approved). `showSeriesScopeSheet` (reschedule: three options; cancel: two),
  `RescheduleOptions`, `RescheduleScreen`, `/lessons/:id/reschedule`. Until Task 18, "From this lesson until…" and
  "This and all later lessons" open the coming-later screen. Undrawn, to confirm: the primary reads "Pick a time"
  until a time is chosen; a week-paging row (arrows and the week's dates) sits above the day strip; "Couldn't load
  times.". `SeriesScope` duplicates `RescheduleScope` (merge later).
- Task 18 (4d442d1, 3cef29f, b89aa2c; 931 backend, 274 mobile tests; approved). The until picker, taken weeks (skip or
  pick another time from the week picker) and sending `scope`/`until_on`/`weeks`; `HcRadioRow`/`HcRadioList` (the
  RadioRow component; Task 19 reuses it). Ruling (plan defect: Task 4c put "Skip a week" on a series screen no task
  builds): lesson details `series` now has `id` and `skip_choices` (up to 12 weeks, this lesson's own first, by
  `Coach::SeriesWeekSkip.skippable?`), and action `skip_week`; the lesson screen's "Skip a week" opens a list of those
  weeks, then "Skip Sat 19 Dec" and the API's line. Undrawn copy to confirm: "Skip a week", "Pick a week",
  "Skip Sat 19 Dec". "Cancel" is always last in the action bar (LessonActionBar spec); a series lesson can now show 5
  actions, to check at phone width. Later: the picker parsers accept a missing `next_free`/`button` (the week picker
  needs that) for the 7-day picker too; a taken week's name is read from the API's line.
- Task 19 (39707dc, 68f8fa7; 292 mobile tests; approved). `showCancelSheet` (reasons Weather, The student asked, Other
  for both scopes, as the backend allows: open questions 5 and 7 are still open), `CancellationPreview`, `HcStepper`,
  `WaiveSection` over the API's `waiver.options` (inline on a charged cancellation, a sheet from "Give credit back"
  otherwise). The button at the amount already given reads "Change to 35 min", disabled. A preview that fails shows
  "Couldn't load what happens." (or the API's message) and "Try again"; Riverpod 3's automatic retry is off for that
  provider (other providers keep it: decide app-wide later). The "What happens" lines share one icon: the API sends
  no line kinds, the board draws one per line.
- Task 20 (30cb9a2; 300 mobile tests; approved). `showWeatherSheet` over the API's stop times; before the start,
  "Cancel for weather" opens the cancel sheet for this lesson only with Weather chosen; after a report the lesson shows
  the weather line and the inline "Make an exception for Marcus" waive section. Undrawn: the primary reads "Report
  weather" until a time is chosen. To check: the snackbar names the learner ("Marcus is told"), though the payer is
  the one told (a parent-paid lesson would name the child).
- Task 21 (c5864be, d158a0d; 318 mobile tests; approved after 1 fix round). Holiday dates, review and Done screens
  over the API's preview and set. The review reads the preview again when it opens, so a penalty point can't arrive
  unseen; Back is blocked while sending. To check with Joshua: a holiday with only skipped weeks shows "Weeks skipped ·
  M" / "Set holiday" (undrawn); the Done board's calendar row is left out (the API sends no text for it); the dates
  screen counts every row ("6 lessons fall…") while the review counts the lessons it cancels ("Lessons to cancel ·
  4"); the Done "told" line always says "…when their lessons resume", even when one-offs carry on.
- Task 22 (7ff9519; 931 backend runs, 318 mobile tests; approved). Both gates green; the journeys were walked
  against the API (dev server and sample data), all pass; the Android emulator walk is still owed. The seed now
  clears weather reports. Hand-over: `docs/handover/2026-12-06-slice-2-handover.md`.
- Final whole-branch review: with fixes (0 critical, 1 important, 6 minor). Fixed: a series accepted or extended
  over an existing coach holiday now tells the payer of each skipped week (`week_skipped`; 2f381a3, 932 backend
  runs). The minor items are deferred in the hand-over, section 7. Slice 2 is complete; Joshua merges.
- Joshua decided later on 6 Dec: "weather" instead of "rain", credit in hours and minutes, and option (b) for open
  question 1. Tasks 4b and 4c are added for them.
- Renumbered in this update: Task 9 (suggested other times), Task 12 (weather reports, backend) and Task 20 (report
  weather, app) are new; the old Tasks 9, 10, 11, 12, 13–17, 18 and 19 are now 10, 11, 13, 14, 15–19, 21 and 22.

## Scope

In: answering every kind of request (accept, decline, auto-decline of competing requests, the answer deadline and its timer); accepting a series, its time held in every future week, skipped weeks, and lessons created 4 weeks ahead; the lesson details screen; the coach proposing a reschedule (this lesson, for a period, or for good, with taken weeks skipped or moved); accepting or declining a student's reschedule; the coach cancelling (Weather, The student asked, Other; this lesson or this and all later); full or partial waivers, waived again or changed within 2 weeks; the coach reporting weather during a lesson, with the credit for time not played worked out and recorded; suggested other times for a taken week; setting a coach holiday (with the short-notice rules); penalty points recorded; notifications recorded.

Out, and left to later slices: card checks, holds, charges and refunds (Airwallex); credit batches, reservations and package money; notification delivery, reminders, the alarm pop-up and the daily briefing; Google Calendar reads and writes; student weather reports and the coach's approval, a weather-step setting, weather stops in insights, coach no-show, contests; Message (chat; coming-later screen); lesson links (journey 2) and the booking page, which will reuse this slice's series-hold check; editing notes, title or place; a holiday for one student; removing or editing a holiday; search hiding at 5 points; the student side of every journey, including picking another time for a skipped week.

### How the journeys end while the student side does not exist

- **Coach reschedules or changes a series:** ends at "Request sent to Lisa" (Reschedule-sent). The lesson keeps its time until the student answers, which only the development command can do. When the request lapses, the lesson goes ahead as booked.
- **Coach answers a student's reschedule** (Alex Tan) and **accepts or declines bookings and series:** complete in this slice; the student is "told" by a recorded notification only.
- **Coach cancels, waives, reports weather and sets a holiday:** complete; the money and credit effects are recorded decisions.

Untestable end to end until later slices: a student accepting or declining a coach's reschedule or series change (service-tested and playable through the development command only); a student picking another time for a skipped week, or seeing "your other open times"; anyone receiving a notification; calendar events moving or disappearing; any hold released, card charged or credit returned for real; the alarm pop-up for requests; lesson links refused at a held time.

## Global Constraints

- All times are Singapore time (Asia/Singapore, UTC+8, no daylight saving); stored in UTC; "day", "week" (Monday to Sunday), "today", "within 24 hours" and holiday dates are worked out in Singapore time.
- All money is SGD in integer cents, shown `S$80`, `S$1,486`, `S$96.50`. A card amount shown is what would be charged (`Fees.charge_cents`, so at least S$1.04). Credits are stored as minutes (1 credit = 60 minutes) and always shown in hours and minutes (decided 6 Dec): `1 h of credit`, `45 min of credit`, `1 h 30 min of credit`; waiver steppers show `5 min`, `35 min`, `1 h`, `1 h 15 min`.
- Business rules (who is charged, what goes back, penalty points, what is free, what is held, what competes, what is skipped) live only in `backend/app/services/`; controllers call services; the app never works them out.
- The spec's numbers: coach answers at least 1 hour before the lesson (short-notice bookings: by the start); coach cancellation penalty when less than 24 hours before; 1 point per lesson; student cancellation window from the lesson's `cancellation_window_hours` snapshot (default 24); series lessons created 4 weeks ahead and held indefinitely; holds placed 6 days before the lesson; waivers in steps of 5 minutes, never taking the total given back past the lesson's length, changeable until 2 weeks after the lesson's end; weather: time played rounded up to 15 minutes, reported before the lesson's end.
- Screens follow `docs/brand.md` and `design/system/project/tokens.json`: tokens only, never hex in widgets; primary buttons are Ink text on Emerald 500; one primary button per screen; nothing under the 12px caption; copy says "lesson"; sentence case; no exclamation marks; No dead ends; no he / she.
- A screen names Google Calendar only for the people who have connected one.
- The example files in `docs/api/examples/` are the contract: the backend asserts each one exactly against the sample data; the app parses each with its real model classes.
- Every new error uses the one shape `{"error": {"code", "message"}}` and is listed in `docs/api/README.md`. A lesson, series or request that is not the signed-in coach's answers `404 not_found`.
- Every change comes with tests; `cd backend && bin/ci` and `cd mobile && dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos && flutter test` pass before a task is done.
- No secrets in the repo. Commits end with the attribution lines the harness gives.

## Review Focus

1. **A request answered at or after its deadline** is refused and later lapsed by the timer, never confirmed — Task 5 `test_too_late_to_accept`, Task 7 `test_lapses_exactly_at_answer_by`.
2. **Competing times that only touch or overlap by seconds** do not decline each other; a partial overlap does — Task 1 `Overlap` tests, Task 5 `test_touching_requests_do_not_compete`.
3. **A series time held beyond the 4 created weeks:** Ravi Nair's Monday 7:00 pm is not free on Mon 18 Jan although no lesson exists yet, and is free in a week whose lesson was moved or cancelled — Task 4 `test_holds_beyond_created_weeks`, `test_moved_week_is_free`.
4. **Holiday edges in Singapore time:** a lesson at 11:30 pm on the last holiday day is cancelled, one at 12:15 am the next day is not, a lesson already started is not, and the series week after the holiday is still created — Task 14 `test_holiday_edges_in_singapore_time`, Task 4 `test_extend_skips_holiday_weeks`.
5. **A double tap or a retry** (Accept, Cancel, Waive, Report weather, Set holiday, Send a series change) changes nothing the second time — Tasks 5, 10, 11, 12, 13, 14 `test_second_call_changes_nothing`; the app disables each action button while its call is in flight — Tasks 16–21 `button disabled while sending`.
6. **Weather and waiver arithmetic:** time played rounds up to the step (a 1:00–3:00 pm lesson stopped at 1:20 pm counts 30 minutes played; at 1:35 pm, 45), and the total given back never passes the lesson's length — Task 12 `test_weather_rounds_up_to_the_step`, Task 13 `test_total_back_never_exceeds_lesson`.

---

### Task 1: Data for the journeys, and the shared building blocks

**Files:**
- Create: migrations; `backend/app/models/{penalty_point,notification,series_period,series_week,reschedule_request_week}.rb`; `backend/app/services/overlap.rb`, `backend/app/services/coach_lock.rb`, `backend/app/services/notify.rb`, `backend/app/services/requests/refused.rb`
- Modify: `backend/app/models/{lesson,recurring_series,reschedule_request,cancellation,coach_profile}.rb`; `backend/app/services/coach/requests.rb` (use `Overlap`); fixtures `lessons.yml`, `recurring_series.yml`, `calendar_connections.yml`; `backend/db/seeds/sample_world.rb`
- Test: `backend/test/models/*_test.rb` for the new and changed models, `backend/test/services/{overlap,coach_lock,notify}_test.rb`, `backend/test/lib/sample_world_test.rb`

**Interfaces:**
- Produces:
  - Columns: `lessons.reserved_credit_minutes` int not null default 0; `recurring_series.rate_cents` int not null, `cancellation_window_hours` int not null default 24, `court_booker`, `title`, `reserved_credit_minutes` int not null default 0, `lessons_created_until` date; `reschedule_requests.answered_at`, `answered_by_id` (FK users), `until_on` date; `RescheduleRequest::SCOPES = %w[this_lesson until all_later]`; `cancellations.waived_minutes` int; `Cancellation::REASONS` gains `week_skipped`.
  - `SeriesPeriod` (`recurring_series`, `from_on` date, `until_on` date or nil, `offset_minutes` int, `reschedule_request` optional). `SeriesWeek` (`recurring_series`, `usual_starts_at`, `status` `skipped|moved`, `starts_at`/`ends_at` (moved only), `reason` `holiday|student_holiday|taken|coach_choice`, `lesson` optional (the lesson cancelled or created for it), `coach_holiday` optional); unique on (`recurring_series_id`, `usual_starts_at`). `RescheduleRequestWeek` (`reschedule_request`, `usual_starts_at`, `choice` `skip|move`, `new_starts_at`, `new_ends_at`).
  - `PenaltyPoint` (`coach_profile`, `lesson` unique, `reason` in `cancelled_within_24_hours holiday_within_24_hours`, `given_at`).
  - `Notification` (`user`, `kind`, `lesson`, `recurring_series`, `coach_holiday` all optional, `data` jsonb, `channel` default `in_app`, `sent_at`, `read_at`). `Notification::KINDS = %w[booking_accepted booking_declined time_taken request_expired series_accepted series_declined week_skipped reschedule_proposed reschedule_accepted reschedule_declined lesson_cancelled_by_coach coach_holiday cancellation_waived]`.
  - `Overlap.overlaps?(a_starts_at, a_ends_at, b_starts_at, b_ends_at) -> Boolean` (shared time of 60 seconds or more).
  - `CoachLock.with(coach_profile) { ... }` — transaction plus `pg_advisory_xact_lock` on the coach id.
  - `Notify.record(user:, kind:, lesson: nil, series: nil, holiday: nil, data: {}) -> Notification`.
  - `Requests::Refused < StandardError` with `#code` — the one refusal every journey service raises; controllers render it as `409`, or `422` for `slot_not_offered`, `invalid_reason`, `invalid_scope`, `invalid_amount`, `invalid_date`.
  - `Lesson#move_to!` takes the row lock before reading `starts_at`.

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
# test/models/series_week_test.rb
test "one change per series week" do
  SeriesWeek.create!(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00"), status: "skipped", reason: "holiday")
  assert_raises(ActiveRecord::RecordInvalid) { SeriesWeek.create!(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00"), status: "skipped", reason: "taken") }
end
test "a moved week has its own times; a skipped one has none" do
  refute SeriesWeek.new(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00"), status: "moved", reason: "coach_choice").valid?
end
# test/models/penalty_point_test.rb
test "one point per lesson" do
  give_point(:priya_next_sunday)
  assert_raises(ActiveRecord::RecordInvalid) { give_point(:priya_next_sunday) }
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
test "Chloe's and Ravi's lessons are paid with credits; Priya's are on card" do
  assert_equal [60, 60, 0], [lessons(:chloe_today), lessons(:ravi_nair_dec_14), lessons(:priya_next_sunday)].map(&:reserved_credit_minutes)
end
# test/lib/sample_world_test.rb — the seed matches the fixtures (R2)
test "the seed carries the same payment facts, series snapshots and calendar connections" do
  SampleWorld.load!(anchor_saturday: Date.new(2026, 12, 12))
  assert_equal 60, Lesson.joins(:learner).where(learners: { name: "Chloe" }).first.reserved_credit_minutes
  assert_equal 8000, RecurringSeries.joins(:learner).find_by!(learners: { name: "Sarah Koh" }).rate_cents
  assert CalendarConnection.joins(:user).exists?(users: { name: "Priya Lim" })
end
```

Plus: the existing Requests tests stay green with `Overlap`; the four existing example files stay byte-for-byte the same.

- [ ] **Step 2: Run them and see them fail.** Run: `cd backend && bin/rails test test/services test/models test/lib/sample_world_test.rb`. Expected: errors (classes and columns missing).
- [ ] **Step 3: Implement** the migrations, models, `Overlap`, `CoachLock`, `Notify`, `Requests::Refused`, and the fixture and seed values: `reserved_credit_minutes: 60` on every `chloe_*` and `ravi_nair_*` lesson and on the `chloe_saturdays` and `ravi_mondays` series; `rate_cents: 8000` on every series, and on each active series `lessons_created_until` = the date of its last fixture lesson (Ravi 2026-12-28, Sarah Chen 2026-12-31, Chloe 2027-01-02); skipped weeks for Daniel's fixture holiday (`SeriesWeek` `skipped`, reason `holiday`: Sarah Chen Thu 24 Dec 6:00 pm, Chloe Sat 26 Dec 11:00 am); calendar connections for `priya`, `lisa`, `sarah_chen`, `ravi_nair`.
- [ ] **Step 4: Run the tests.** Expected: PASS. Run `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: data for the coach journeys; overlap, coach lock, notifications"`

### Task 2: Cancellation rules and outcome wording

**Files:**
- Create: `backend/app/services/lessons/payment.rb`, `backend/app/services/cancellations/rules.rb`, `backend/app/services/copy.rb`, `backend/app/services/cancellations/outcome_lines.rb`, `backend/app/services/waivers.rb`, `backend/app/models/concerns/waivable.rb`
- Modify: `backend/app/models/cancellation.rb`
- Test: `backend/test/services/lessons/payment_test.rb`, `backend/test/services/cancellations/rules_test.rb`, `backend/test/services/copy_test.rb`, `backend/test/services/cancellations/outcome_lines_test.rb`, `backend/test/services/waivers_test.rb`, `backend/test/models/cancellation_test.rb`

**Interfaces:**
- Consumes: Task 1 columns; `Fees.charge_cents`.
- Produces:
  - `Lessons::Payment.new(lesson, now:)` → `#credit_minutes`, `#card_cents` (`Fees.charge_cents(Lesson.price_cents_for(rate_cents, minutes - credit_minutes))`, 0 when nothing is due), `#hold_placed?` (card_cents > 0 and the lesson starts within 6 days of `now`; a projection until payments exist), `#payer_first_name`.
  - `Cancellations::Rules.decide(lesson:, kind:, now:, set_at: now) -> Decision` (`reason`, `inside_window`, `within_24_hours`, `charged`, `reserved_credits_returned`, `credit_back_minutes`, `penalty_reason`):

    | kind | reason | charged | reserved credits returned | credit back | penalty |
    |---|---|---|---|---|---|
    | coach_other | coach | no | yes | 0 | `cancelled_within_24_hours` when within 24 h |
    | coach_weather | weather | yes | no | lesson length | none |
    | coach_student_asked | student | yes | no | lesson length before the window, 0 inside | none |
    | coach_holiday | coach_holiday | no | yes | 0 | `holiday_within_24_hours` when within 24 h of `set_at` |
    | week_skipped | week_skipped | no | yes | 0 | none |
    | another_booking_accepted, no_answer_from_coach | same | no | yes | 0 | none |

  - `Waivers.steps(max_minutes) -> [Integer]` = 5, 10, … up to the maximum, with the maximum itself last when it is not a multiple of 5; `Waivers::STEP_MINUTES = 5`.
  - `Waivable` (a model concern, shared by `Cancellation` and Task 12's `WeatherReport`; needs `lesson`, `waived_minutes` and `#rules_credit_back_minutes`): `#credit_back_minutes` = the rules' credit back plus `waived_minutes`; `#waivable_max_minutes` = the lesson's length minus the rules' credit back (decided: the total back never passes the lesson's length), and it stays the same after a waiver, so the amount can be changed; `#waivable?(now:)` = `waivable_max_minutes` > 0 and `now` within 2 weeks of the lesson's end; `#waiver_steps` = `Waivers.steps(waivable_max_minutes)`.
  - `Cancellation#charged?` true for `student`, `weather`, and `student_holiday` inside the window. `Cancellation` includes `Waivable` (`#rules_credit_back_minutes` from `Cancellations::Rules`; not waivable when not charged): a late cancellation, or "the student asked" inside the window, can be waived up to the whole lesson; weather and "the student asked" before the window have nothing left to waive.
  - `Copy.money(cents)`, `Copy.credits(minutes)` (`1 h of credit`, `45 min of credit`, `1 h 30 min of credit`; decided 6 Dec: credit is always shown in hours and minutes, so `Copy.credit_hours` and `Copy.credit_verb` go in Task 4b), `Copy.duration(minutes)` (`5 min`, `35 min`, `1 h`, `1 h 15 min`), `Copy.time(time)` (`9:20 am`), `Copy.day(date_or_time)` (`Thu 31 Dec`), `Copy.day_time(time)` (`Sat 12 Dec, 11:00 am`), `Copy.weekday_plural(weekday)` (`Saturdays`), `Copy.first_name(name)`, `Copy.calendar_line(coach_connected:, students:, plural: false)` — singular: "The lesson leaves your Google Calendar and Priya's." / "The lesson leaves your Google Calendar." / "The lesson leaves Priya's Google Calendar." / nil; plural: "The lessons leave your Google Calendar and your students'." / "The lessons leave your Google Calendar." / "The lessons leave your students' Google Calendars." / nil.
  - `Cancellations::OutcomeLines.for(lesson:, decision:, payment:, coach_connected:, student_connected:) -> [String]`.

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
test "weather gives the lesson's length back: 90 minutes is 1 h 30 min of credit" do
  l = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:30"))
  d = Cancellations::Rules.decide(lesson: l, kind: "coach_weather", now: now)
  assert d.charged; assert_equal 90, d.credit_back_minutes; assert_nil d.penalty_reason
end
test "the student asked, inside the window: charged, nothing back" do
  d = Cancellations::Rules.decide(lesson: lessons(:priya_next_sunday), kind: "coach_student_asked", now: now)
  assert_equal ["student", true, true, 0], [d.reason, d.inside_window, d.charged, d.credit_back_minutes]
end
test "the student asked, before the window: the lesson back as credit" do
  assert_equal 60, Cancellations::Rules.decide(lesson: lessons(:sarah_chen_dec_17), kind: "coach_student_asked", now: now).credit_back_minutes
end
test "a skipped week is never charged and gives reserved credits back" do
  d = Cancellations::Rules.decide(lesson: lessons(:chloe_dec_19), kind: "week_skipped", now: now)
  assert_equal [false, true, nil], [d.charged, d.reserved_credits_returned, d.penalty_reason]
end
test "a holiday counts 24 hours from when it is set" do
  assert_equal "holiday_within_24_hours", Cancellations::Rules.decide(lesson: lessons(:ravi_nair_dec_14), kind: "coach_holiday", now: t("2026-12-13 20:00")).penalty_reason
end
test "payment: Chloe's lesson is 1 credit and no card; Priya's is S$80 on a card already held" do
  c = Lessons::Payment.new(lessons(:chloe_today), now: now)
  assert_equal [60, 0], [c.credit_minutes, c.card_cents]
  p = Lessons::Payment.new(lessons(:priya_next_sunday), now: now)
  assert_equal 8000, p.card_cents; assert p.hold_placed?
  refute Lessons::Payment.new(lessons(:sarah_chen_dec_31), now: now).hold_placed?
end
test "a card part under S$1.04 shows as the S$1.04 that would be charged" do
  l = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:00"), rate_cents: 100, reserved_credit_minutes: 30)
  assert_equal 104, Lessons::Payment.new(l, now: now).card_cents
end
test "the cancel sheet's lines for Priya, Other" do
  assert_equal ["Priya isn't charged. The S$80 hold on the card is released.",
                "You get 1 penalty point, because the lesson is less than 24 hours away.",
                "The lesson leaves your Google Calendar and Priya's."], outcome_lines(:priya_next_sunday, "coach_other")
end
test "no calendar line when neither has connected one" do
  CalendarConnection.delete_all
  assert_equal 2, outcome_lines(:priya_next_sunday, "coach_other").size
end
test "waiver: James Wong's late cancellation, up to the whole hour in 5-minute steps" do
  c = cancellations(:james_wong_late)
  assert_equal 60, c.waivable_max_minutes
  assert_equal (5..60).step(5).to_a, c.waiver_steps
  assert c.waivable?(now: now)
  refute c.waivable?(now: lessons(:james_wong_cancelled).ends_at + 14.days + 60)
end
test "a 45-minute lesson steps 5 … 45; a maximum that is not a multiple of 5 is the last step" do
  assert_equal 45, late_cancellation(minutes: 45).waiver_steps.last
  assert_equal [55, 60, 62], Waivers.steps(62).last(3)
end
test "weather, or the student asked before the window, has nothing left to waive" do
  assert_equal 0, Cancellation.new(lesson: lessons(:priya_next_sunday), reason: "weather", inside_window: true).waivable_max_minutes
  assert_equal 0, Cancellation.new(lesson: lessons(:sarah_chen_dec_17), reason: "student", inside_window: false).waivable_max_minutes
end
test "after a waiver the maximum stays, so the amount can be changed; the credit back adds the waiver" do
  c = cancellations(:james_wong_late); c.update!(waived_minutes: 35, waived_at: now, waived_by: users(:daniel))
  assert_equal [60, 35], [c.waivable_max_minutes, c.credit_back_minutes]
  assert c.waivable?(now: now)
end
test "an uncharged cancellation is not waivable" do
  refute Cancellation.new(lesson: lessons(:priya_next_sunday), reason: "coach", inside_window: true).waivable?(now: now)
end
test "copy formats" do
  assert_equal ["S$80", "S$96.50", "S$1,486"], [Copy.money(8000), Copy.money(9650), Copy.money(148_600)]
  assert_equal ["1 h of credit", "45 min of credit", "1 h 30 min of credit"], [Copy.credits(60), Copy.credits(45), Copy.credits(90)]
  assert_equal ["5 min", "35 min", "1 h", "1 h 15 min", "1 h 30 min"], [5, 35, 60, 75, 90].map { Copy.duration(_1) }
  assert_equal "Thu 31 Dec", Copy.day(Date.new(2026, 12, 31))
end
```

Plus a test for each cancel-sheet row of "Undrawn copy" (Weather; The student asked before and inside the window; a credit-paid lesson with Other), each asserting the exact lines.

- [ ] **Step 2: Run them and see them fail.** Run: `bin/rails test test/services/lessons test/services/cancellations test/services/copy_test.rb test/services/waivers_test.rb test/models/cancellation_test.rb`. Expected: FAIL.
- [ ] **Step 3: Implement.** Wording lives only in `Copy` and the `*Lines` classes. "Within 24 hours" is `starts_at - set_at < 24.hours`; "inside the window" is `starts_at - now < cancellation_window_hours.hours`.
- [ ] **Step 4: Run the tests.** Expected: PASS. Run `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: cancellation rules, waiver amounts and outcome wording"`

### Task 3: Lesson details API

**Files:**
- Create: `backend/app/services/coach/lesson_details.rb`; `docs/api/examples/coach_lesson.json`, `docs/api/examples/coach_lesson_cancelled_late.json`
- Modify: `backend/app/controllers/api/v1/coach/lessons_controller.rb` (`show`), `backend/config/routes.rb`, `docs/api/README.md`; fixtures and seed for `chloe_today`'s title and three notes (from the Lesson-details board) if missing
- Test: `backend/test/services/coach/lesson_details_test.rb`, `backend/test/integration/api/v1/coach/lesson_test.rb`

**Interfaces:**
- Consumes: Task 2, `Coach::LessonCard`.
- Produces: `Coach::LessonDetails.new(coach_profile, lesson, now:).call -> Hash`; `GET /api/v1/coach/lessons/:id` → `200`, `404 not_found` for another coach's lesson. Shape (`chloe_today` at Sat 12 Dec 8:45 am):

```json
{
  "lesson": "LESSON_CARD (chloe_today)",
  "title": "Chloe's backhand",
  "sport_name": "Tennis",
  "court_booker": "student",
  "payment": { "credit_minutes": 60, "card_cents": 0, "line": "1 h of credit reserved from Lisa's package" },
  "notes": { "private": "Unit #12-04, tell the guard it's the tennis coach",
             "for_student": "Two-handed backhand today. Bring water.",
             "from_student": "Chloe has school team trials in January." },
  "original_starts_at": null,
  "series": { "weekday": 6, "start_time": "11:00", "repeats_line": "Chloe's lesson repeats every Sat at 11:00 am. This one is Sat 12 Dec." },
  "reschedule": null,
  "cancellation": null,
  "weather": null,
  "actions": ["reschedule", "message", "report_weather", "cancel"]
}
```

  - `reschedule` (latest request, any status, null when none): `{"id", "requested_by": "coach"|"student", "new_starts_at", "new_ends_at", "scope": "this_lesson"|"until"|"all_later", "until_on", "skipped_dates": ["2026-12-26"], "status", "answered_at", "lines": [...]}` — `lines` carries the Reschedule-sent wording for a series change ("These weeks: …", "Skipped: …").
  - `cancellation`: `{"reason", "cancelled_at", "cancelled_by": "student"|"coach"|null, "inside_window", "window_hours", "charged_line", "waived_minutes", "waived_at", "waived_line", "waiver"}`. `waiver` is null unless waivable: `{"max_minutes": 60, "of_line": "of 1 h", "current_minutes": null, "options": [{"minutes": 5, "label": "5 min", "button": "Give back 5 min", "lines": ["James gets 5 min of credit back with you.", "Your earnings for this lesson don't change."]}, …, {"minutes": 60, "label": "1 h", "button": "Waive late cancellation", "lines": ["James gets this lesson back as 1 h of credit with you, as if James had cancelled in time.", "Your earnings for this lesson don't change."]}]}` (the whole-lesson line and button as drawn, for a cancellation with reason `student`). Once a waiver exists (Task 13), `current_minutes` is its amount, each option's `button` is "Change to 50 min", and the option at the current amount has `button: null`. For `james_wong_cancelled`: `charged_line` "S$80 charged to James's card".
  - `weather`: null until Task 12 fills it (the key is in the example from the start, so the contract does not change shape later).
  - `payment.line`: credits only → "1 h of credit reserved from Lisa's package"; card only → "S$80 on James's card" while open, "S$80 charged to James's card" when the cancellation is charged; both → "1 h of credit reserved, S$30 on Ravi's card".
  - `actions`: `reschedule` (confirmed, not started, no waiting reschedule), `cancel` (confirmed or waiting_for_student, not started), `waive` (waivable, including after a waiver, to change it), `message` (confirmed), `report_weather` (confirmed, not ended, no weather report yet; before the start Task 12's sheet offers "Cancel for weather").

- [ ] **Step 1: Write the failing tests**

```ruby
test "Chloe's lesson, as the Lesson-details board" do
  d = Coach::LessonDetails.new(coach, lessons(:chloe_today), now: now).call
  assert_equal ["Chloe's backhand", "1 h of credit reserved from Lisa's package"], [d[:title], d.dig(:payment, :line)]
  assert_equal %w[reschedule message report_weather cancel], d[:actions]
end
test "James Wong's late cancellation offers twelve 5-minute amounts, the last as drawn" do
  d = Coach::LessonDetails.new(coach, lessons(:james_wong_cancelled), now: now).call
  assert_equal "S$80 charged to James's card", d.dig(:cancellation, :charged_line)
  waiver = d.dig(:cancellation, :waiver)
  assert_equal [12, "of 1 h", nil], [waiver[:options].size, waiver[:of_line], waiver[:current_minutes]]
  assert_equal ["35 min", "Give back 35 min"], waiver[:options][6].values_at(:label, :button)
  assert_equal "Waive late cancellation", waiver[:options].last[:button]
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
- [ ] **Step 3: Implement** the service, `show`, the route, the two example files and the README section.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: lesson details API"`

### Task 4: Series occurrences, held time and skipped weeks

**Files:**
- Create: `backend/app/services/series/occurrences.rb`, `backend/app/services/series/holds.rb`, `backend/app/services/series/extend.rb`, `backend/app/services/series/skip_week.rb`, `backend/app/jobs/extend_series_job.rb`
- Modify: `backend/config/recurring.yml` (development and production)
- Test: `backend/test/services/series/{occurrences,holds,extend,skip_week}_test.rb`, `backend/test/jobs/extend_series_job_test.rb`

**Interfaces:**
- Consumes: Task 1 (`SeriesPeriod`, `SeriesWeek`, `CoachLock`, `Notify`), Task 2 (`Cancellations::Rules` kind `week_skipped`).
- Produces:
  - `Series::Occurrences.new(series)` → `#between(from_time, to_time) -> [Occurrence]` (`Occurrence` = `usual_starts_at`, `starts_at`, `ends_at`, `status` `normal|moved|skipped`), from `starts_on`, shifted by any `SeriesPeriod` covering the usual date, then overridden by a `SeriesWeek`; `#at(starts_at, ends_at) -> Occurrence | nil` (the occurrence overlapping that time, checking the usual date of that day and the day before). Works for waiting and active series; any number of weeks ahead.
  - `Series::Holds.holder(coach_profile, starts_at, ends_at, except: nil) -> RecurringSeries | nil` — an `active` series with a non-skipped occurrence overlapping the time on or after its `lessons_created_until` + 1 day (earlier weeks are their `Lesson` rows). Decided 6 Dec: during a period the occurrence is the shifted one, so the series holds only its new time and its usual time is free; after the period it holds the usual time again.
  - `Series::SkipWeek.call(series, usual_starts_at:, reason:, holiday: nil, now:) -> SeriesWeek` — records the skipped week; when that week's lesson exists, cancels it (`Cancellations::Rules` kind `week_skipped`, or `coach_holiday` when `holiday:` is given); `Notify` `week_skipped` to the payer with `data: {date, starts_at, ends_at}` (the week's time, from which the student side suggests other times); a coach holiday sends one `coach_holiday` notification instead (Task 14).
  - `Series::Extend.new(series, now:).call -> [Lesson]` — for each occurrence of an `active` series starting before 00:00 Singapore time on today + 28 days with no lesson and no `SeriesWeek` skip: a coach holiday covers it → `SkipWeek` reason `holiday`; a student holiday of the learner covers it (all coaches when the student set it, this coach when this coach did) → `student_holiday`; a confirmed or waiting-for-student lesson overlaps it → `taken`; otherwise create the lesson with the series' snapshots, `confirmed`, `created_via: "series"`. Sets `lessons_created_until`. Never creates a second lesson for an occurrence that already has one in any status. Idempotent.
  - `ExtendSeriesJob` — `Extend` for every active series, daily at 3:17 am Singapore time.

- [ ] **Step 1: Write the failing tests**

```ruby
test "test_holds_beyond_created_weeks" do
  assert_equal recurring_series(:ravi_mondays), Series::Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
  assert_nil Series::Holds.holder(coach, t("2027-01-18 18:00"), t("2027-01-18 19:00"))   # touching only
end
test "inside the created weeks the lesson row decides, not the hold" do
  assert_nil Series::Holds.holder(coach, t("2026-12-21 19:00"), t("2026-12-21 20:00"))   # ravi_nair_dec_21 exists
end
test "test_moved_week_is_free" do
  SeriesWeek.create!(recurring_series: recurring_series(:ravi_mondays), usual_starts_at: t("2027-01-18 19:00"), status: "moved",
                     starts_at: t("2027-01-19 19:00"), ends_at: t("2027-01-19 20:00"), reason: "coach_choice")
  assert_nil Series::Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
  assert_equal recurring_series(:ravi_mondays), Series::Holds.holder(coach, t("2027-01-19 19:00"), t("2027-01-19 20:00"))
end
test "a period shifts the occurrences it covers and the usual time comes back after it" do
  SeriesPeriod.create!(recurring_series: recurring_series(:chloe_saturdays), from_on: Date.new(2026, 12, 12), until_on: Date.new(2026, 12, 19), offset_minutes: 22 * 60)
  starts = Series::Occurrences.new(recurring_series(:chloe_saturdays)).between(t("2026-12-12 00:00"), t("2027-01-03 00:00")).map(&:starts_at)
  assert_equal [t("2026-12-13 09:00"), t("2026-12-20 09:00"), t("2026-12-26 11:00"), t("2027-01-02 11:00")], starts
end
test "during a period the series holds only its new time; after it, the usual time again" do
  SeriesPeriod.create!(recurring_series: recurring_series(:ravi_mondays), from_on: Date.new(2027, 1, 11), until_on: Date.new(2027, 1, 25), offset_minutes: 24 * 60)
  assert_nil Series::Holds.holder(coach, t("2027-01-18 19:00"), t("2027-01-18 20:00"))
  assert_equal recurring_series(:ravi_mondays), Series::Holds.holder(coach, t("2027-01-19 19:00"), t("2027-01-19 20:00"))
  assert_equal recurring_series(:ravi_mondays), Series::Holds.holder(coach, t("2027-02-01 19:00"), t("2027-02-01 20:00"))
end
test "a series that is not active holds nothing" do
  assert_nil Series::Holds.holder(coach, t("2027-01-20 19:00"), t("2027-01-20 20:00"))   # Sarah Koh's waiting Wednesdays
end
test "test_extend_skips_holiday_weeks" do
  SeriesWeek.delete_all   # the fixture's holiday skips, so Extend has to make them
  made = Series::Extend.new(recurring_series(:sarah_chen_thursdays), now: t("2026-12-20 03:17")).call
  refute made.any? { _1.starts_at.in_time_zone.to_date == Date.new(2026, 12, 24) }
  assert SeriesWeek.exists?(recurring_series: recurring_series(:sarah_chen_thursdays), usual_starts_at: t("2026-12-24 18:00"), status: "skipped", reason: "holiday")
  assert made.any? { _1.starts_at.in_time_zone.to_date == Date.new(2027, 1, 14) }   # the week after the holiday is still created
end
test "a one-off confirmed before the series existed makes that week skipped, and the student is told" do
  one_off = create_confirmed(learner: :marcus, starts_at: t("2027-01-11 19:00"), ends_at: t("2027-01-11 20:00"))
  Series::Extend.new(recurring_series(:ravi_mondays), now: t("2026-12-15 03:17")).call
  assert SeriesWeek.exists?(usual_starts_at: t("2027-01-11 19:00"), status: "skipped", reason: "taken")
  assert Notification.exists?(user: users(:ravi_nair), kind: "week_skipped")
  assert_equal "confirmed", one_off.reload.status
end
test "skipping a created week cancels its lesson, not charged, credits back" do
  Series::SkipWeek.call(recurring_series(:chloe_saturdays), usual_starts_at: t("2026-12-19 11:00"), reason: "taken", now: now)
  l = lessons(:chloe_dec_19).reload
  assert_equal ["cancelled", "week_skipped", false], [l.status, l.cancellation.reason, l.cancellation.charged?]
end
test "extend is idempotent" do
  Series::Extend.new(recurring_series(:ravi_mondays), now: now).call
  assert_no_difference(["Lesson.count", "SeriesWeek.count"]) { Series::Extend.new(recurring_series(:ravi_mondays), now: now).call }
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the four services and the job (each series' writes inside `CoachLock.with`).
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci` (`coach_schedule.json` unchanged: the fixtures already hold the created weeks).
- [ ] **Step 5: Commit.** `git commit -m "Backend: series occurrences, held time and skipped weeks"`

### Task 4b: Weather and credit wording in what is built (decided 6 Dec, after Tasks 2 and 3)

**Files:**
- Modify: `backend/app/services/copy.rb`, `backend/app/services/cancellations/outcome_lines.rb`, `backend/app/services/coach/lesson_detail_lines.rb`, `backend/app/services/coach/lesson_details.rb`, `backend/app/models/concerns/waivable.rb` (comment), `docs/api/README.md`, `docs/api/examples/coach_lesson*.json`
- Test: the tests of those files

- `Copy.credits(minutes)` → `"#{Copy.duration(minutes)} of credit"` ("45 min of credit", "1 h of credit", "1 h 30 min of credit"). Remove `Copy.credit_hours` and `Copy.credit_verb`: "… of credit" is singular, so verbs are always singular ("is used", "goes back").
- Every line that said "1 credit hour", "1.5 credit hours", "1 credit", "1.5 credits" or "0.75 credit" now says "1 h of credit", "1 h 30 min of credit", "45 min of credit". Examples: "Priya is charged S$80 and gets 1 h of credit to book with you again."; "Lisa's 1 h of credit for the lesson is used, and Lisa gets the lesson back as 1 h of credit with you."; "Marcus isn't charged. 1 h 30 min of credit goes back to Marcus's credits."; payment lines "1 h of credit reserved from Lisa's package", "1 h of credit used, S$40 charged to Ravi's card", "1 h of credit back in Lisa's package"; the waiver's whole-lesson line "James gets this lesson back as 1 h of credit with you, as if James had cancelled in time."
- Lesson details: key `rain` → `weather`; action `report_rain` → `report_weather`; comments say weather. Update the README rows and both example files.
- No behaviour changes; the cancellation reason value `weather` is already right.
- [ ] Change the tests' expected wording first, see them fail, change the code, `bin/ci`, commit "Backend: credit shown in hours and minutes; rain becomes weather".

### Task 4c: The coach skips a future series week (decided 6 Dec, open question 1 (b))

**Files:**
- Create: `backend/app/services/coach/series_week_skip.rb` (or a controller action calling Task 4's `Series::SkipWeek`), `docs/api/examples/coach_series_week_skipped.json`
- Modify: routes, a coach series controller, `docs/api/README.md`
- Test: service and integration tests

- `POST /api/v1/coach/series/:id/skipped_weeks` `{date}` (the week's usual date, Singapore time) → `201` `{"date", "line": "Ravi Nair's Mon 18 Jan lesson is skipped. Ravi Nair is told and can pick another time for that week."}`. Inside `CoachLock.with`; calls `Series::SkipWeek` with reason `coach` (add the reason if Task 4 lacks it). Works for any future week of an active series, created or not: a created lesson is cancelled by `Series::SkipWeek` (reason `week_skipped`), with the usual 24-hour penalty point rule (so skipping a week less than 24 hours away gives a point, as cancelling it would; Task 4's `SkipWeek` creates no points, so this service creates the `PenaltyPoint`); a week not created yet is recorded so `Series::Extend` never creates it and `Series::Holds` no longer holds it. `Notify` `week_skipped` to the payer (the same kind as every skipped week; its `data` carries `reason` and `usual_date` so the notifications slice can word each case). Refusals: `409 not_skippable` (past, already skipped, series ended), `422 invalid_date` (not a week of this series). A second call changes nothing.
- The app's series screen (Task 18) gets "Skip a week": a list of the next 12 usual dates, then a confirm sheet with the line above.
- Tests: `test_skip_beyond_created_weeks_frees_the_hold` (Mon 18 Jan is held, then free after the skip, and `Series::Extend` doesn't create it); `test_skip_created_week_cancels_lesson`; `test_skip_within_24_hours_gives_a_point`; `test_second_call_changes_nothing`.

### Task 5: Answering bookings and reschedule requests for one lesson

**Files:**
- Create: `backend/app/services/requests/accept_booking.rb`, `requests/decline_booking.rb`, `requests/decline_competing.rb`, `backend/app/services/reschedules/answer.rb`; controllers `api/v1/coach/bookings_controller.rb`, `api/v1/coach/reschedule_requests_controller.rb`
- Modify: `backend/app/models/{lesson,reschedule_request}.rb` (`answer_by`), `backend/app/services/coach/requests.rb` (each entry gets `id`; `also_requested_by` uses `Series::Occurrences#at` for series requests, every week), `backend/config/routes.rb`, `docs/api/examples/coach_requests.json`, `docs/api/README.md`
- Test: `backend/test/services/requests/*_test.rb`, `backend/test/services/reschedules/answer_test.rb`, `backend/test/integration/api/v1/coach/answers_test.rb`, `backend/test/integration/api/v1/coach/requests_test.rb`

**Interfaces:**
- Consumes: Tasks 1, 2, 4 (`Series::Occurrences`, `Series::Holds`).
- Produces:
  - `Lesson#answer_by -> Time` (`starts_at - 1.hour`, or `starts_at` when `created_at > starts_at - 1.hour`); `RescheduleRequest#answer_by -> Time` (the same rule on `new_starts_at` and `created_at`, capped at the lesson's current `starts_at`).
  - `Requests::DeclineCompeting.call(coach_profile, starts_at:, ends_at:, except:, now:) -> [String]` (learner names told): waiting bookings (`declined` + `Cancellation` `another_booking_accepted`), waiting series requests with an occurrence overlapping in any week (`declined`), waiting reschedule requests whose new time overlaps (`declined`), lessons waiting for the student (`cancelled`, `another_booking_accepted`); `Notify` `time_taken` to each payer, with `data: {starts_at, ends_at}` (the wanted time, from which the student side shows "your other open times" with Task 9's service).
  - `Requests::AcceptBooking.new(coach_profile, lesson, now:).call -> Result(lesson:, declined_names:)`; `Requests::DeclineBooking.new(coach_profile, lesson, now:).call -> lesson` (`declined`; `Notify` `booking_declined` with the wanted time, as above).
  - `Reschedules::Answer.new(request, by:, accept:, now:).call -> lesson` for scope `this_lesson` (Task 10 adds `until` and `all_later`): accepting moves the lesson (`move_to!`); when the lesson belongs to a series, a `SeriesWeek` `moved` (reason `coach_choice`) records that week's new time, so the hold follows it; then `DeclineCompeting` on the new time. Sets `answered_at`, `answered_by`. Works for either side answering.
  - Refusals: `not_waiting`, `too_late`, `time_taken` (a confirmed lesson overlaps; a lesson link waiting for the student does not refuse: it closes, per the spec), `held_by_series` (`Series::Holds.holder`; message as "Undrawn copy"), `on_holiday`.
  - Endpoints: `POST /api/v1/coach/bookings/:id/accept|decline`, `POST /api/v1/coach/reschedule_requests/:id/accept|decline` → `200 {"requests": [...], "requests_waiting": 2, "declined_names": ["Priya Lim"]}`.
  - `GET /coach/requests` entries gain `"id"` (lesson id, series id or reschedule request id).

- [ ] **Step 1: Write the failing tests**

```ruby
test "accepting James Wu confirms him and declines Priya Lim's request for the same time" do
  r = Requests::AcceptBooking.new(coach, lessons(:james_wu_request), now: now).call
  assert_equal ["confirmed", "declined"], [lessons(:james_wu_request).reload.status, lessons(:priya_request).reload.status]
  assert_equal "another_booking_accepted", lessons(:priya_request).cancellation.reason
  assert_equal ["Priya Lim"], r.declined_names
  assert Notification.exists?(user: users(:priya), kind: "time_taken")
  assert_equal 2, Coach::Requests.waiting_count(coach)
end
test "test_touching_requests_do_not_compete" do
  other = create_request(learner: :marcus, starts_at: t("2026-12-15 19:00"), ends_at: t("2026-12-15 20:00"))
  Requests::AcceptBooking.new(coach, lessons(:james_wu_request), now: now).call
  assert_equal "waiting_for_coach", other.reload.status
end
test "a booking 8 weeks out at Sarah Koh's requested Wednesday time declines her whole series request" do
  create_request(learner: :marcus, starts_at: t("2027-02-03 19:00"), ends_at: t("2027-02-03 20:00")).then { accept_booking(_1) }
  assert_equal "declined", recurring_series(:sarah_koh_wednesdays).reload.status
end
test "a booking at a time Ravi Nair's series holds is refused, naming the series" do
  l = create_request(learner: :marcus, starts_at: t("2027-01-18 19:00"), ends_at: t("2027-01-18 20:00"))
  e = assert_raises(Requests::Refused) { accept_booking(l) }
  assert_equal "held_by_series", e.code
  assert_match "Ravi Nair's Monday series", e.message
end
test "test_too_late_to_accept" do
  e = assert_raises(Requests::Refused) { Requests::AcceptBooking.new(coach, lessons(:james_wu_request), now: t("2026-12-15 17:00")).call }
  assert_equal "too_late", e.code
end
test "a booking made inside the hour can be accepted until its start" do
  l = create_request(learner: :marcus, starts_at: t("2026-12-12 17:00"), ends_at: t("2026-12-12 18:00"), created_at: t("2026-12-12 16:30"))
  assert_equal t("2026-12-12 17:00"), l.answer_by
end
test "a confirmed lesson at that time refuses the accept" do
  create_confirmed(learner: :marcus, starts_at: t("2026-12-15 18:30"), ends_at: t("2026-12-15 19:30"))
  assert_equal "time_taken", assert_raises(Requests::Refused) { accept_booking(lessons(:james_wu_request)) }.code
end
test "accepting Alex Tan's reschedule moves his lesson to Sun 13 Dec 7:00 am" do
  Reschedules::Answer.new(reschedule_requests(:alex_moves_sunday), by: users(:daniel), accept: true, now: now).call
  l = lessons(:alex_next_sunday).reload
  assert_equal [t("2026-12-13 07:00"), t("2026-12-13 10:00"), 1], [l.starts_at, l.original_starts_at, l.times_rescheduled]
end
test "declining Alex's reschedule leaves the lesson at 10:00 am" do
  Reschedules::Answer.new(reschedule_requests(:alex_moves_sunday), by: users(:daniel), accept: false, now: now).call
  assert_equal t("2026-12-13 10:00"), lessons(:alex_next_sunday).reload.starts_at
end
test "moving one series lesson records the moved week" do
  req = RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:lisa), scope: "this_lesson",
                                  new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"))
  Reschedules::Answer.new(req, by: users(:daniel), accept: true, now: now).call
  assert SeriesWeek.exists?(usual_starts_at: t("2026-12-19 11:00"), status: "moved", starts_at: t("2026-12-20 09:00"))
end
test "test_second_call_changes_nothing" do
  accept_booking(lessons(:james_wu_request))
  assert_equal "not_waiting", assert_raises(Requests::Refused) { accept_booking(lessons(:james_wu_request)) }.code
  assert_equal 1, Cancellation.where(reason: "another_booking_accepted").count
end
# integration
test "POST accept returns the refreshed requests and who was told" do
  post "/api/v1/coach/bookings/#{lessons(:james_wu_request).id}/accept", headers: auth(:daniel)
  assert_response :ok
  assert_equal [["Priya Lim"], 2], response.parsed_body.values_at("declined_names", "requests_waiting")
end
test "another coach's booking is not found" do
  post "/api/v1/coach/bookings/#{lessons(:mei_nina_request).id}/accept", headers: auth(:daniel)
  assert_response :not_found
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the services (each inside `CoachLock.with`), controllers, routes, the `id` on request entries, the example file and README.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: accept and decline bookings and reschedule requests"`

### Task 6: Answering series requests

**Files:**
- Create: `backend/app/services/requests/accept_series.rb`, `requests/decline_series.rb`, controller `api/v1/coach/series_controller.rb`
- Modify: `backend/config/routes.rb`, `docs/api/README.md`
- Test: `backend/test/services/requests/accept_series_test.rb`, `backend/test/integration/api/v1/coach/series_test.rb`

**Interfaces:**
- Consumes: Tasks 4 (`Series::Extend`, `Series::Occurrences`), 5 (`DeclineCompeting`, `answer_by`).
- Produces:
  - `Requests::AcceptSeries.new(coach_profile, series, now:).call -> Result(series:, lessons:, skipped_dates:, declined_names:)` — `active`, `Extend` (a week already taken by a confirmed lesson becomes a skipped week, not a refusal), then `DeclineCompeting` against the series in every week (each waiting request overlapping any occurrence). Refused: `not_waiting`, `too_late` (after the first lesson's `answer_by`), `held_by_series` (another active series holds the time).
  - `Requests::DeclineSeries.new(coach_profile, series, now:).call -> series` (`declined`).
  - `POST /api/v1/coach/series/:id/accept|decline` → the Task 5 body plus `"skipped_dates": ["2026-12-23"]`.

- [ ] **Step 1: Write the failing tests**

```ruby
test "accepting Sarah Koh's Wednesdays creates Wed 16, 23, 30 Dec and Wed 6 Jan at 7:00 pm" do
  r = Requests::AcceptSeries.new(coach, recurring_series(:sarah_koh_wednesdays), now: now).call
  assert_equal %w[2026-12-16 2026-12-23 2026-12-30 2027-01-06], r.lessons.map { _1.starts_at.in_time_zone.to_date.iso8601 }
  assert r.lessons.all? { _1.status == "confirmed" && _1.rate_cents == 8000 }
end
test "a one-off already confirmed on Wed 23 Dec 7:00 pm: that week is skipped and the series is accepted" do
  create_confirmed(learner: :marcus, starts_at: t("2026-12-23 19:00"), ends_at: t("2026-12-23 20:00"))
  r = Requests::AcceptSeries.new(coach, recurring_series(:sarah_koh_wednesdays), now: now).call
  assert_equal ["2026-12-23"], r.skipped_dates
  assert Notification.exists?(user: users(:sarah_koh), kind: "week_skipped")
end
test "a waiting booking 10 weeks out at the series' time is declined (every week competes)" do
  far = create_request(learner: :marcus, starts_at: t("2027-02-24 19:00"), ends_at: t("2027-02-24 20:00"))
  Requests::AcceptSeries.new(coach, recurring_series(:sarah_koh_wednesdays), now: now).call
  assert_equal "declined", far.reload.status
end
test "after accepting, the Wednesday 7:00 pm is held 10 weeks out" do
  Requests::AcceptSeries.new(coach, recurring_series(:sarah_koh_wednesdays), now: now).call
  assert_equal recurring_series(:sarah_koh_wednesdays), Series::Holds.holder(coach, t("2027-02-24 19:00"), t("2027-02-24 20:00"))
end
test "test_second_call_changes_nothing" do
  Requests::AcceptSeries.new(coach, recurring_series(:sarah_koh_wednesdays), now: now).call
  assert_no_difference("Lesson.count") do
    assert_equal "not_waiting", assert_raises(Requests::Refused) { Requests::AcceptSeries.new(coach, recurring_series(:sarah_koh_wednesdays), now: now).call }.code
  end
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the services, controller, routes and README.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: accept and decline series"`

### Task 7: The answer deadline timer

**Files:**
- Create: `backend/app/services/requests/lapse.rb`, `backend/app/jobs/lapse_requests_job.rb`
- Modify: `backend/config/recurring.yml`
- Test: `backend/test/services/requests/lapse_test.rb`, `backend/test/jobs/lapse_requests_job_test.rb`

**Interfaces:**
- Consumes: `answer_by` (Task 5), `Cancellations::Rules` kind `no_answer_from_coach`.
- Produces: `Requests::Lapse.new(now:).call -> Hash(lessons:, series:, reschedules:)` — waiting bookings past `answer_by` → `cancelled`, reason `no_answer_from_coach` (no point; `Notify` `request_expired`); waiting series requests past their first lesson's `answer_by` → `cancelled`; waiting reschedule requests past `answer_by` → `lapsed` (the lesson stays). `LapseRequestsJob` every minute.

- [ ] **Step 1: Write the failing tests**

```ruby
test "test_lapses_exactly_at_answer_by" do
  Requests::Lapse.new(now: t("2026-12-15 16:59")).call
  assert_equal "waiting_for_coach", lessons(:james_wu_request).reload.status
  Requests::Lapse.new(now: t("2026-12-15 17:00")).call
  assert_equal ["cancelled", "no_answer_from_coach"], [lessons(:james_wu_request).reload.status, lessons(:james_wu_request).cancellation.reason]
  assert_equal 0, PenaltyPoint.count
end
test "Alex's reschedule lapses at 6:00 am Sun 13 Dec and his lesson stays at 10:00 am" do
  Requests::Lapse.new(now: t("2026-12-13 06:00")).call
  assert_equal "lapsed", reschedule_requests(:alex_moves_sunday).reload.status
  assert_equal t("2026-12-13 10:00"), lessons(:alex_next_sunday).reload.starts_at
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** (each coach's changes inside `CoachLock.with`).
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: requests lapse at their answer deadline"`

### Task 8: The coach reschedules one lesson

**Files:**
- Create: `backend/app/services/coach/free_slots.rb`, `backend/app/services/coach/reschedule_options.rb`, `backend/app/services/reschedules/propose.rb`, `backend/lib/tasks/dev.rake`, `docs/api/examples/coach_reschedule_options.json`
- Modify: controllers and routes, `docs/api/README.md`, `docs/api/running-locally.md`
- Test: `backend/test/services/coach/{free_slots,reschedule_options}_test.rb`, `backend/test/services/reschedules/propose_test.rb`, `backend/test/integration/api/v1/coach/reschedule_test.rb`, `backend/test/lib/dev_tasks_test.rb`

**Interfaces:**
- Consumes: Tasks 1–5 (`Series::Holds`, `Reschedules::Answer` for the development command).
- Produces:
  - `Coach::FreeSlots.new(coach_profile, date:, length_minutes:, now:, ignore_lesson: nil).call -> Hash(hours:, slots:)` — `slots` `[{starts_at:, ends_at:, state: "free"|"lesson"|"series"|"busy"|"holiday"|"current", learner_name:}]`: on the hour, of the given length, fitting in one block of weekly hours, not started; `lesson` a confirmed or waiting-for-student lesson; `series` a time `Series::Holds` gives to someone (named); `current` the lesson being moved. Waiting requests take nothing.
  - `Coach::RescheduleOptions.new(coach_profile, lesson, from:, now:).call` → `GET /api/v1/coach/lessons/:id/reschedule_options?from=YYYY-MM-DD&scope=this_lesson` (`from` defaults to today; at most 27 days ahead, else `422 invalid_date`). Seven days per answer; `next_free_date` when none of them has a free slot:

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

  - `Reschedules::Propose.new(coach_profile, lesson, starts_at:, scope: "this_lesson", now:).call -> RescheduleRequest` — `requested_by` the coach user, `waiting`; `Notify` `reschedule_proposed`. `POST /api/v1/coach/lessons/:id/reschedule_requests` `{starts_at, scope}` → `201` lesson details. Refusals: `slot_not_offered`, `reschedule_waiting`, `not_reschedulable`.
  - `bin/rails "dev:answer_reschedule[LESSON_ID,accept|decline]"` — development only; answers the lesson's waiting coach request as the payer through `Reschedules::Answer`.

- [ ] **Step 1: Write the failing tests**

```ruby
test "Sun 13 Dec for Chloe's lesson, as the Reschedule-pick board" do
  day = options_for(:chloe_today, from: Date.new(2026, 12, 13))[:days].first
  assert_equal [["free", nil], ["lesson", "Priya Lim"], ["free", nil], ["lesson", "Alex Tan"]], day[:slots].map { _1.values_at(:state, :learner_name) }
end
test "Friday is a day off" do
  assert options_for(:chloe_today, from: Date.new(2026, 12, 13))[:days].find { _1[:date] == "2026-12-18" }[:day_off]
end
test "a busy block takes the slot; a waiting request does not" do
  slots = Coach::FreeSlots.new(coach, date: Date.new(2026, 12, 15), length_minutes: 60, now: now).call[:slots]
  assert_equal %w[free busy], [slots.find { _1[:starts_at] == "2026-12-15T18:00:00+08:00" }, slots.find { _1[:starts_at] == "2026-12-15T19:00:00+08:00" }].map { _1[:state] }
end
test "a series hold beyond the created weeks shows as that student's series" do
  slot = Coach::FreeSlots.new(coach, date: Date.new(2027, 1, 18), length_minutes: 60, now: t("2027-01-01 09:00")).call[:slots].find { _1[:starts_at] == "2027-01-18T19:00:00+08:00" }
  assert_equal ["series", "Ravi Nair"], slot.values_at(:state, :learner_name)
end
test "a 90-minute lesson only gets slots where 90 minutes fit in the hours" do
  refute Coach::FreeSlots.new(coach, date: Date.new(2026, 12, 13), length_minutes: 90, now: now).call[:slots].any? { _1[:starts_at] == "2026-12-13T10:00:00+08:00" }
end
test "the holiday's days have no free slot" do
  assert Coach::FreeSlots.new(coach, date: Date.new(2026, 12, 26), length_minutes: 60, now: now).call[:slots].all? { _1[:state] == "holiday" }
end
test "sending Sun 13 Dec 9:00 am to Lisa makes a waiting request; the lesson stays put" do
  r = Reschedules::Propose.new(coach, lessons(:chloe_today), starts_at: t("2026-12-13 09:00"), now: now).call
  assert_equal ["waiting", users(:daniel)], [r.status, r.requested_by]
  assert_equal t("2026-12-12 11:00"), lessons(:chloe_today).reload.starts_at
  assert Notification.exists?(user: users(:lisa), kind: "reschedule_proposed")
end
test "a time the picker does not offer is refused" do
  assert_equal "slot_not_offered", assert_raises(Requests::Refused) { Reschedules::Propose.new(coach, lessons(:chloe_today), starts_at: t("2026-12-13 08:00"), now: now).call }.code
end
test "the development command refuses outside development" do
  Rails.env.stub(:development?, false) { assert_raises(RuntimeError) { Rake::Task["dev:answer_reschedule"].invoke(lessons(:chloe_today).id, "accept") } }
end
```

Plus the example test (exact equality with `coach_reschedule_options.json`, `chloe_today`, `from=2026-12-13`).

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the services, endpoints, rake task, example, README and the running-locally note.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: coach reschedules one lesson"`

### Task 9: Suggested other times

**Files:**
- Create: `backend/app/services/suggestions/other_times.rb`
- Modify: `backend/app/services/coach/free_slots.rb` (`#free?`)
- Test: `backend/test/services/suggestions/other_times_test.rb`, `backend/test/services/coach/free_slots_test.rb`

**Interfaces:**
- Consumes: Task 8 (`Coach::FreeSlots`), Task 4 (`Series::Holds`, through `FreeSlots`).
- Produces:
  - `Coach::FreeSlots#free?(starts_at, ends_at) -> Boolean` — inside one block of the coach's weekly hours, not started, and nothing that takes a slot overlaps it (the same rules as `slots`, at any minute, not only on the hour).
  - `Suggestions::OtherTimes.new(coach_profile, starts_at:, ends_at:, dates:, now:, ignore_lesson: nil).call -> [Suggestion]` (`starts_at`, `ends_at`, `kind` `same_day|same_time`): first up to 3 `free` slots of `FreeSlots` on the wanted day, nearest to the wanted start first, the earlier on a tie; then the wanted clock time on each other date in `dates` where `free?`, the nearest date first, the earlier on a tie, up to 6. Never the wanted time itself. `dates` is the range the caller allows: a series change passes the Monday-to-Sunday week of the taken week (Task 10); the student side will pass its own range for "your other open times". The one place this rule lives (decided 6 Dec, "Suggesting another time").

- [ ] **Step 1: Write the failing tests**

```ruby
# now = Sat 12 Dec 2026 8:45 am; Daniel's Sunday hours are 7:00 – 11:00 am; Priya Lim has 8:00 am and Alex Tan 10:00 am on Sun 13 Dec
test "the nearest free times that day come first: 7:00 am and 9:00 am for a wanted Sun 13 Dec 8:00 am" do
  s = other_times(starts_at: t("2026-12-13 08:00"), dates: Date.new(2026, 12, 13)..Date.new(2026, 12, 13))
  assert_equal [[t("2026-12-13 07:00"), "same_day"], [t("2026-12-13 09:00"), "same_day"]], s.map { [_1.starts_at, _1.kind] }
end
test "then the same time on other days, nearest day first, never the wanted time" do
  s = other_times(starts_at: t("2026-12-15 18:00"), dates: Date.new(2026, 12, 14)..Date.new(2026, 12, 20))
  same_time = s.select { _1.kind == "same_time" }
  assert same_time.all? { _1.starts_at.in_time_zone.strftime("%H:%M") == "18:00" }
  assert_equal same_time.sort_by { [(_1.starts_at.in_time_zone.to_date - Date.new(2026, 12, 15)).abs, _1.starts_at] }, same_time
  refute s.any? { _1.starts_at == t("2026-12-15 18:00") }
end
test "at most 3 the same day and 6 on other days" do
  s = other_times(starts_at: t("2027-01-06 12:00"), dates: Date.new(2027, 1, 1)..Date.new(2027, 1, 20), now: t("2027-01-01 09:00"))
  assert_operator s.count { _1.kind == "same_day" }, :<=, 3
  assert_operator s.count { _1.kind == "same_time" }, :<=, 6
end
test "a time held by a series, a holiday or a busy block is never suggested" do
  s = other_times(starts_at: t("2027-01-19 19:00"), dates: Date.new(2027, 1, 18)..Date.new(2027, 1, 24), now: t("2027-01-01 09:00"))
  refute s.any? { _1.starts_at == t("2027-01-18 19:00") }   # Ravi Nair's Mondays, not created yet
  assert other_times(starts_at: t("2026-12-23 18:00"), dates: Date.new(2026, 12, 21)..Date.new(2026, 12, 27)).none? { (24..27).cover?(_1.starts_at.in_time_zone.day) }
end
test "free? works at any minute" do
  slots = Coach::FreeSlots.new(coach, date: Date.new(2026, 12, 13), length_minutes: 60, now: now)
  assert slots.free?(t("2026-12-13 07:00"), t("2026-12-13 07:45"))
  refute slots.free?(t("2026-12-13 09:30"), t("2026-12-13 10:30"))   # Alex Tan at 10:00
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the service and `free?`.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: suggested other times"`

### Task 10: Changing a series for a period or for good

**Files:**
- Create: `backend/app/services/coach/series_change_options.rb`, `backend/app/services/series/taken_weeks.rb`, `backend/app/services/reschedules/apply_series_change.rb`; `docs/api/examples/coach_series_change_options.json`
- Modify: `backend/app/services/reschedules/propose.rb` and `reschedules/answer.rb` (scopes `until`, `all_later`), `backend/app/services/coach/lesson_details.rb` (`series.until_choices`), controllers and routes, `docs/api/README.md`
- Test: `backend/test/services/series/taken_weeks_test.rb`, `backend/test/services/coach/series_change_options_test.rb`, `backend/test/services/reschedules/series_change_test.rb`, `backend/test/integration/api/v1/coach/series_change_test.rb`

**Interfaces:**
- Consumes: Tasks 4 (`Occurrences`, `Holds`, `SkipWeek`), 5 (`Answer`, `DeclineCompeting`), 8 (`FreeSlots`, `Propose`), 9 (`Suggestions::OtherTimes`).
- Produces:
  - Lesson details `series.until_choices`: the series' next 26 usual dates after this lesson (`["2026-12-19", …]`).
  - `Series::TakenWeeks.call(series, from_lesson:, offset_minutes:, until_on:, now:) -> [Date]` — the usual dates covered (from this lesson to `until_on`, or with `until_on` nil up to the last confirmed lesson, holiday or busy block in the coach's diary) whose shifted time is taken by a confirmed or waiting-for-student lesson, a holiday or a busy block, not counting this series' own lessons.
  - `GET /api/v1/coach/lessons/:id/reschedule_options?scope=until&until_on=2027-01-02` (or `scope=all_later`): Task 8's shape, where a slot held by another series is `series`, a slot taken in this lesson's own week is taken as before, and every other slot carries `"taken_weeks": [{"date": "2026-12-19", "line": "Sun 20 Dec is taken"}]` (`date` is the usual date the week is known by; the line names the date at the new time); `scope_line` is the period or all-later line from "Undrawn copy".
  - `GET /api/v1/coach/lessons/:id/week_options?date=2026-12-19&starts_at=2026-12-13T09:00:00%2B08:00` (`date`: the usual date of the taken week; `starts_at`: the new time chosen for this lesson, which gives the offset) → `{"date", "title": "Another time for Sun 20 Dec", "suggestions": [{"starts_at", "ends_at", "label": "Sun 20 Dec, 8:00 am"}], "days": [...]}`: `suggestions` from `Suggestions::OtherTimes` with that week's new time as the wanted time and the Monday-to-Sunday week holding it as `dates`, ignoring that week's own series lesson; `days` are that week as `FreeSlots` days, for any other free time of the lesson's length (decided 6 Dec).
  - `Reschedules::Propose` with `scope: "until"|"all_later"`, `until_on`, and `weeks: [{"date", "choice": "skip"|"move", "starts_at"}]` — one entry per taken week (missing ones are `skip`); a `move` must be a suggestion or a free slot in that week (`422 slot_not_offered`). Stores `RescheduleRequestWeek` rows.
  - `Reschedules::ApplySeriesChange.call(request, now:)` (called by `Answer` on accept): creates `SeriesPeriod` (offset = new time − this week's *usual* start, not its current time: the latest period wins and its offset applies to the usual time, so periods never add up; `until_on` nil for all later; `offset_minutes.abs` under 7 days); moves each created, still-open lesson in the period *to* its occurrence's new time (from `Series::Occurrences`), never *by* the offset, so a lesson an earlier period already shifted isn't shifted twice; a test with two stacked periods (Ravi Mon 7:00 pm, for good to Tue, then for good to Wed: lessons land on Wed); for each taken week: `move` → `SeriesWeek` `moved` (and moves the lesson if created), `skip` → `Series::SkipWeek` reason `taken`; a week taken since sending is skipped too, and named in the notification (decided 6 Dec); `DeclineCompeting` on each new time; `Notify` `reschedule_accepted` with `data: {skipped_dates}`. The request's `answer_by` uses its first lesson's new time.

- [ ] **Step 1: Write the failing tests**

```ruby
# Chloe's Saturdays 11:00 am moved to Sundays 9:00 am (+22 h)
test "from Sat 12 Dec until Sat 2 Jan: four lessons move and the series goes back to Saturdays after" do
  accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2))
  assert_equal [t("2026-12-13 09:00"), t("2026-12-20 09:00"), t("2027-01-03 09:00")], [lessons(:chloe_today), lessons(:chloe_dec_19), lessons(:chloe_jan_2)].map { _1.reload.starts_at }
  next_one = Series::Occurrences.new(recurring_series(:chloe_saturdays)).between(t("2027-01-04 00:00"), t("2027-01-11 00:00")).first
  assert_equal t("2027-01-09 11:00"), next_one.starts_at
end
test "the series holds the new time during the period and frees its usual time (decided 6 Dec)" do
  accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 2, 27))
  assert_equal recurring_series(:chloe_saturdays), Series::Holds.holder(coach, t("2027-02-14 09:00"), t("2027-02-14 10:00"))
  assert_nil Series::Holds.holder(coach, t("2027-02-13 11:00"), t("2027-02-13 12:00"))
end
test "all later is a period with no end" do
  accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
  assert_nil SeriesPeriod.last.until_on
  assert_equal recurring_series(:chloe_saturdays), Series::Holds.holder(coach, t("2027-06-13 09:00"), t("2027-06-13 10:00"))
end
test "a week taken at the new time is listed, not refused" do
  create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
  slot = change_options(:chloe_today, scope: "until", until_on: "2027-01-02")[:days].first[:slots].find { _1[:starts_at] == "2026-12-13T09:00:00+08:00" }
  assert_equal [{ date: "2026-12-19", line: "Sun 20 Dec is taken" }], slot[:taken_weeks]   # keyed by the usual date, named by the new one
end
test "a taken week left as skip is skipped; one given another time moves on its own" do
  create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
  accept_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2),
                weeks: [{ date: "2026-12-19", choice: "move", starts_at: t("2026-12-19 17:00") }])
  assert_equal t("2026-12-19 17:00"), lessons(:chloe_dec_19).reload.starts_at
end
test "another time for a taken week: that day's nearest free times first, all inside its Monday-to-Sunday week" do
  create_confirmed(learner: :marcus, starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
  w = week_options(:chloe_today, date: "2026-12-19", starts_at: "2026-12-13T09:00:00+08:00")
  assert_equal ["Another time for Sun 20 Dec", "Sun 20 Dec, 8:00 am"], [w[:title], w[:suggestions].first[:label]]
  assert w[:suggestions].all? { (Date.new(2026, 12, 14)..Date.new(2026, 12, 20)).cover?(Time.zone.parse(_1[:starts_at]).to_date) }
  assert_equal %w[2026-12-14 2026-12-20], [w[:days].first[:date], w[:days].last[:date]]
end
test "a move outside that week is refused (decided 6 Dec)" do
  e = assert_raises(Requests::Refused) { propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2), weeks: [{ date: "2026-12-19", choice: "move", starts_at: t("2026-12-21 19:00") }]) }
  assert_equal "slot_not_offered", e.code
end
test "a week taken after sending is skipped on acceptance (decided 6 Dec)" do
  req = propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "until", until_on: Date.new(2027, 1, 2))
  create_confirmed(learner: :marcus, starts_at: t("2027-01-03 09:00"), ends_at: t("2027-01-03 10:00"))
  Reschedules::Answer.new(req, by: users(:lisa), accept: true, now: now).call
  assert_equal "cancelled", lessons(:chloe_jan_2).reload.status
  assert_equal ["2027-01-02"], Notification.where(kind: "reschedule_accepted").last.data["skipped_dates"]
end
test "a time held by another series is not offered for all later" do
  slots = change_options(:chloe_today, scope: "all_later", from: "2027-01-04")[:days].first[:slots]
  assert_equal "series", slots.find { _1[:starts_at] == "2027-01-04T19:00:00+08:00" }[:state]   # Ravi Nair's Mondays, not created yet
end
test "test_second_call_changes_nothing" do
  propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later")
  assert_equal "reschedule_waiting", assert_raises(Requests::Refused) { propose_change(:chloe_today, starts_at: t("2026-12-13 09:00"), scope: "all_later") }.code
end
```

Plus the example test (`coach_series_change_options.json`: `chloe_today`, `scope=until`, `until_on=2027-01-02`, `from=2026-12-13`, with one confirmed lesson created in the test at Sun 20 Dec 9:00 am so the taken-weeks list shows).

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** (inside `CoachLock.with`), the endpoints, example and README.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: change a series for a period or for good"`

### Task 11: The coach cancels a lesson

**Files:**
- Create: `backend/app/services/coach/cancellation_preview.rb`, `backend/app/services/lessons/cancel_by_coach.rb`, `docs/api/examples/coach_cancellation_preview.json`
- Modify: controllers and routes, `docs/api/README.md`
- Test: `backend/test/services/coach/cancellation_preview_test.rb`, `backend/test/services/lessons/cancel_by_coach_test.rb`, `backend/test/integration/api/v1/coach/cancellation_test.rb`

**Interfaces:**
- Consumes: Task 2 (`Rules`, `OutcomeLines`), Tasks 1, 3, 4.
- Produces:
  - Reasons `weather`, `student_asked`, `other` (→ kinds `coach_weather`, `coach_student_asked`, `coach_other`); scopes `this_lesson`, `all_later` (series lessons only).
  - `Coach::CancellationPreview.new(coach_profile, lesson, reason:, scope:, now:).call` → `GET /api/v1/coach/lessons/:id/cancellation_preview?reason=other&scope=this_lesson` → `{"reason", "scope", "lessons_count", "outcome": [lines]}`; for `all_later` the lines are summed ("3 lessons are cancelled. Lisa isn't charged; 3 h of credit goes back to Lisa's package." and "You get 1 penalty point, for the lesson less than 24 hours away." when any).
  - `Lessons::CancelByCoach.new(coach_profile, lesson, reason:, scope:, now:).call -> [Lesson]` — per lesson: `Cancellation` (reason, `cancelled_by` the coach, `inside_window`), `cancelled`, a `PenaltyPoint` when the decision says, a waiting reschedule request → `lapsed`, `Notify` `lesson_cancelled_by_coach`; `this_lesson` on a series lesson frees that week (the lesson row decides; nothing else is recorded); `all_later` sets the series `cancelled`, so it holds nothing more. `POST /api/v1/coach/lessons/:id/cancellation` `{reason, scope}` → `200` lesson details. Refusals: `invalid_reason`, `invalid_scope`, `not_cancellable`.

- [ ] **Step 1: Write the failing tests**

```ruby
test "cancelling Priya's Sun 13 Dec lesson, Other: a penalty point" do
  cancel(:priya_next_sunday, "other")
  l = lessons(:priya_next_sunday).reload
  assert_equal ["cancelled", "coach", false], [l.status, l.cancellation.reason, l.cancellation.charged?]
  assert_equal 1, coach.penalty_points.count
end
test "the preview example is exactly what the endpoint returns" do
  get "/api/v1/coach/lessons/#{lessons(:priya_next_sunday).id}/cancellation_preview", params: { reason: "other", scope: "this_lesson" }, headers: auth(:daniel)
  assert_equal JSON.parse(File.read(example("coach_cancellation_preview.json"))), response.parsed_body
end
test "weather and the student asked, within 24 hours: charged, no penalty point" do
  cancel(:priya_next_sunday, "weather"); cancel(:marcus_today, "student_asked")
  assert_equal 0, coach.penalty_points.count
end
test "all later on Chloe's series: Sat 12, 19 Dec and 2 Jan cancelled, one point, the series ends and holds nothing" do
  cancel(:chloe_today, "other", scope: "all_later")
  assert_equal %w[cancelled cancelled cancelled], [lessons(:chloe_today), lessons(:chloe_dec_19), lessons(:chloe_jan_2)].map { _1.reload.status }
  assert_equal [1, "cancelled"], [coach.penalty_points.count, recurring_series(:chloe_saturdays).reload.status]
  assert_nil Series::Holds.holder(coach, t("2027-02-13 11:00"), t("2027-02-13 12:00"))
end
test "cancelling one series lesson frees that week's time" do
  cancel(:chloe_dec_19, "other")
  assert_equal "free", Coach::FreeSlots.new(coach, date: Date.new(2026, 12, 19), length_minutes: 60, now: now).call[:slots].find { _1[:starts_at] == "2026-12-19T11:00:00+08:00" }[:state]
end
test "cancelling Alex's lesson closes his waiting reschedule request" do
  cancel(:alex_next_sunday, "other")
  assert_equal "lapsed", reschedule_requests(:alex_moves_sunday).reload.status
end
test "test_second_call_changes_nothing" do
  2.times { post "/api/v1/coach/lessons/#{lessons(:priya_next_sunday).id}/cancellation", params: { reason: "other", scope: "this_lesson" }, headers: auth(:daniel), as: :json }
  assert_response :conflict
  assert_equal [1, 1], [Cancellation.where(lesson: lessons(:priya_next_sunday)).count, coach.penalty_points.count]
end
test "a lesson that has started cannot be cancelled" do
  assert_equal "not_cancellable", assert_raises(Requests::Refused) { cancel(:marcus_today, "other", now: t("2026-12-12 09:05")) }.code
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** (inside `CoachLock.with`), endpoints, example and README.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: the coach cancels a lesson"`

### Task 12: The coach reports weather

**Files:**
- Create: migration `create_weather_reports`; `backend/app/models/weather_report.rb`; `backend/app/services/weather.rb`, `backend/app/services/weather/report.rb`, `backend/app/services/coach/weather_options.rb`; `docs/api/examples/coach_weather_options.json`
- Modify: `backend/app/models/lesson.rb` (`has_one :weather_report, dependent: :destroy`), `backend/app/models/notification.rb` (kinds `weather_reported`, `weather_waived`), `backend/app/services/requests/refused.rb` (`invalid_time` is a 422), `backend/app/services/coach/lesson_details.rb` (`weather`, `report_weather`), controllers and routes, `docs/api/README.md`
- Test: `backend/test/models/weather_report_test.rb`, `backend/test/services/weather_test.rb`, `backend/test/services/weather/report_test.rb`, `backend/test/services/coach/weather_options_test.rb`, `backend/test/integration/api/v1/coach/weather_test.rb`

**Interfaces:**
- Consumes: Task 2 (`Waivable`, `Copy`, `Lessons::Payment`), Task 3 (lesson details), Task 1 (`CoachLock`, `Notify`).
- Produces:
  - `weather_reports`: `lesson` (unique), `reported_by` (user), `stopped_at`, `step_minutes`, `played_minutes`, `unplayed_minutes`, `waived_minutes`, `waived_at`, `waived_by` (user), `reported_at`. `WeatherReport` includes `Waivable` with `#rules_credit_back_minutes` = `unplayed_minutes`, so the most a coach can waive is the time played.
  - `Weather.step_minutes_for(coach_profile) -> 15` — the spec's default; the setting (15, 20, 30 or 60) comes with coach settings, and this is the only method that changes then. `Weather.played_minutes(lesson, stopped_at:, step_minutes:)` = the minutes from the start to `stopped_at`, rounded up to the step, at most the lesson's length.
  - `Coach::WeatherOptions.new(coach_profile, lesson, now:).call` → `GET /api/v1/coach/lessons/:id/weather_options` (`marcus_today`, S$80 on card, at Sat 12 Dec 9:25 am):

```json
{
  "lesson": "LESSON_CARD (marcus_today)",
  "step_line": "Time played rounds up to the next 15 minutes.",
  "before_start": null,
  "stop_times": [
    { "stopped_at": "2026-12-12T09:00:00+08:00", "label": "9:00 am", "played_minutes": 0, "unplayed_minutes": 60,
      "button": "Report weather at 9:00 am",
      "lines": ["Nothing played. Marcus gets 1 h of credit to book with you again.", "Marcus's card is charged in full.", "Your earnings for this lesson don't change."] },
    { "stopped_at": "2026-12-12T09:20:00+08:00", "label": "9:20 am", "played_minutes": 30, "unplayed_minutes": 30,
      "button": "Report weather at 9:20 am",
      "lines": ["30 min played. Marcus gets 30 min of credit to book with you again.", "Marcus's card is charged in full.", "Your earnings for this lesson don't change."] }
  ]
}
```

  (the example has all six times, 9:00 to 9:25 am). Stop times are every 5 minutes from the start to the earlier of `now` and the end, keeping only those that leave credit to give back. A lesson paid with credits says "The lesson's credit is used." instead of the card line. Before the start: `stop_times: []` and `before_start: {"line": "The lesson hasn't started. If weather stops it before then, cancel it for weather.", "button": "Cancel for weather"}`.
  - `Weather::Report.new(coach_profile, lesson, stopped_at:, now:).call -> WeatherReport` (inside `CoachLock.with`) — `stopped_at` must be one of the stop times (`422 invalid_time`); records the report with the step used; the lesson stays `confirmed`; no penalty point, no calendar change; `Notify` `weather_reported` to the payer with `data: {stopped_at, played_minutes, unplayed_minutes}`. `POST /api/v1/coach/lessons/:id/weather_report` `{stopped_at}` → `201` lesson details. Refusals: `not_reportable` (not confirmed, not started, ended, already reported).
  - Lesson details `weather`: `{"stopped_at", "played_minutes", "unplayed_minutes", "line": "Weather stopped play at 9:20 am: 30 min played. Marcus gets 30 min of credit back.", "waived_minutes", "waived_at", "waived_line", "waiver"}` (`waiver` as Task 3's, its maximum the time played; whole-amount lines say "Marcus gets the whole lesson back as credit with you."). `report_weather` is no longer offered once reported; `waive` is while the weather report is waivable.

- [ ] **Step 1: Write the failing tests**

```ruby
test "test_weather_rounds_up_to_the_step" do
  l = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 13:00"), ends_at: t("2026-12-12 15:00"))
  assert_equal [0, 30, 30, 45, 120], %w[13:00 13:20 13:30 13:35 14:50].map { Weather.played_minutes(l, stopped_at: t("2026-12-12 #{_1}"), step_minutes: 15) }
  # the spec's example: stopped at 1:20 pm, 30 minutes played, 1.5 hours back
end
test "every coach uses the 15-minute default until the setting exists" do
  assert_equal 15, Weather.step_minutes_for(coach)
end
test "a stop time that would give nothing back is not offered" do
  assert_equal "9:45 am", weather_options(:marcus_today, now: t("2026-12-12 09:59"))[:stop_times].last[:label]
end
test "before the start there are no stop times, and a way to cancel for weather" do
  o = weather_options(:priya_next_sunday, now: now)
  assert_equal [[], "Cancel for weather"], [o[:stop_times], o.dig(:before_start, :button)]
end
test "reporting records the decision and tells Marcus; the lesson stays confirmed" do
  r = Weather::Report.new(coach, lessons(:marcus_today), stopped_at: t("2026-12-12 09:20"), now: t("2026-12-12 09:25")).call
  assert_equal [30, 30, 15], [r.played_minutes, r.unplayed_minutes, r.step_minutes]
  assert_equal "confirmed", lessons(:marcus_today).reload.status
  assert Notification.exists?(user: users(:marcus), kind: "weather_reported")
  assert_equal 0, coach.penalty_points.count
end
test "a time not offered is refused" do
  assert_equal "invalid_time", assert_raises(Requests::Refused) { Weather::Report.new(coach, lessons(:marcus_today), stopped_at: t("2026-12-12 09:22"), now: t("2026-12-12 09:25")).call }.code
end
test "after the lesson's end nothing can be reported" do
  assert_equal "not_reportable", assert_raises(Requests::Refused) { Weather::Report.new(coach, lessons(:marcus_today), stopped_at: t("2026-12-12 09:20"), now: t("2026-12-12 10:00")).call }.code
end
test "the lesson details show the weather line and a waiver up to the time played" do
  Weather::Report.new(coach, lessons(:marcus_today), stopped_at: t("2026-12-12 09:20"), now: t("2026-12-12 09:25")).call
  d = Coach::LessonDetails.new(coach, lessons(:marcus_today), now: t("2026-12-12 09:30")).call
  assert_equal "Weather stopped play at 9:20 am: 30 min played. Marcus gets 30 min of credit back.", d.dig(:weather, :line)
  assert_equal 30, d.dig(:weather, :waiver, :max_minutes)
  assert_includes d[:actions], "waive"; refute_includes d[:actions], "report_weather"
end
test "test_second_call_changes_nothing" do
  travel_to(t("2026-12-12 09:25")) do
    2.times { post "/api/v1/coach/lessons/#{lessons(:marcus_today).id}/weather_report", params: { stopped_at: "2026-12-12T09:20:00+08:00" }, headers: auth(:daniel), as: :json }
  end
  assert_response :conflict
  assert_equal [1, 1], [WeatherReport.count, Notification.where(kind: "weather_reported").count]
end
```

Plus the example test (exact equality with `coach_weather_options.json`, `marcus_today` at 9:25 am).

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the migration, model, services, endpoints, example and README.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: the coach reports weather"`

### Task 13: Waivers, in full or in part, and changing them

**Files:**
- Create: `backend/app/services/waivers/set.rb`
- Modify: `backend/app/services/coach/lesson_details.rb` (the waived line and the change buttons), controllers and routes, `docs/api/README.md`
- Test: `backend/test/services/waivers/set_test.rb`, `backend/test/integration/api/v1/coach/waiver_test.rb`

**Interfaces:**
- Consumes: `Waivable` (Task 2) on `Cancellation` and `WeatherReport` (Task 12), lesson details (Task 3).
- Produces: `Waivers::Set.new(coach_profile, lesson, minutes:, now:).call -> Cancellation | WeatherReport` (inside `CoachLock.with`) — takes the lesson's cancellation, or its weather report; `minutes` is the new total given back and must be one of `waiver_steps` (`422 invalid_amount`), so waiving again and changing the amount, up or down, are the same call; sets `waived_minutes`, `waived_at`, `waived_by`; `Notify` `cancellation_waived` or `weather_waived` with `data: {minutes, previous_minutes}`; the amount already given changes nothing and records nothing. `POST /api/v1/coach/lessons/:id/waiver` `{minutes}` → `200` lesson details. `409 not_waivable` when not waivable (not charged, nothing left to waive, past 2 weeks after the end). Lesson details: `waived_line` "Waived Sat 12 Dec: James gets 35 min of credit back." (the date of the latest change).

- [ ] **Step 1: Write the failing tests**

```ruby
test "waiving 35 min of James Wong's late cancellation" do
  Waivers::Set.new(coach, lessons(:james_wong_cancelled), minutes: 35, now: now).call
  assert_equal 35, cancellations(:james_wong_late).reload.credit_back_minutes
end
test "waiving all of it leaves Daniel's earnings alone" do
  before = Coach::HomeSummary.new(coach, now: now).call.dig(:month, :earned_cents)
  Waivers::Set.new(coach, lessons(:james_wong_cancelled), minutes: 60, now: now).call
  assert_equal before, Coach::HomeSummary.new(coach, now: now).call.dig(:month, :earned_cents)
end
test "an amount that is not a step is refused" do
  [0, 6, 65].each { |m| assert_equal "invalid_amount", waive_error(:james_wong_cancelled, m) }
end
test "the student asked inside the window can be waived; weather cannot" do
  cancel(:priya_next_sunday, "student_asked"); assert waive_ok?(:priya_next_sunday, 60)
  cancel(:marcus_today, "weather"); assert_equal "not_waivable", waive_error(:marcus_today, 5)
end
test "the coach can waive again or change the amount, up or down" do
  [35, 50, 10].each { waive(:james_wong_cancelled, _1) }
  assert_equal 10, cancellations(:james_wong_late).reload.waived_minutes
  assert_equal [50, 10], Notification.where(kind: "cancellation_waived").order(:created_at).last.data.values_at("previous_minutes", "minutes")
end
test "test_total_back_never_exceeds_lesson" do
  Weather::Report.new(coach, lessons(:marcus_today), stopped_at: t("2026-12-12 09:20"), now: t("2026-12-12 09:25")).call
  assert_equal "invalid_amount", waive_error(:marcus_today, 35, now: t("2026-12-12 09:30"))   # only 30 min were played
  waive(:marcus_today, 30, now: t("2026-12-12 09:30"))
  assert_equal 60, lessons(:marcus_today).weather_report.reload.credit_back_minutes
  assert Notification.exists?(user: users(:marcus), kind: "weather_waived")
end
test "no change after 2 weeks past the lesson's end" do
  assert_equal "not_waivable", waive_error(:james_wong_cancelled, 35, now: lessons(:james_wong_cancelled).ends_at + 14.days + 60)
end
test "test_second_call_changes_nothing" do
  2.times { waive(:james_wong_cancelled, 35) }
  assert_equal 1, Notification.where(kind: "cancellation_waived").count
end
test "the details after a partial waiver can still be changed" do
  post "/api/v1/coach/lessons/#{lessons(:james_wong_cancelled).id}/waiver", params: { minutes: 35 }, headers: auth(:daniel), as: :json
  body = response.parsed_body
  assert_equal "Waived Sat 12 Dec: James gets 35 min of credit back.", body.dig("cancellation", "waived_line")
  assert_equal ["waive"], body["actions"]
  options = body.dig("cancellation", "waiver", "options")
  assert_equal [35, nil, "Change to 50 min"], [body.dig("cancellation", "waiver", "current_minutes"), options[6]["button"], options[9]["button"]]
end
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: full, partial and changeable waivers"`

### Task 14: Coach holiday

**Files:**
- Create: `backend/app/services/coach/holiday_preview.rb`, `backend/app/services/holidays/set.rb`, controller `api/v1/coach/holidays_controller.rb`, `docs/api/examples/coach_holiday_preview.json`
- Modify: `backend/config/routes.rb`, `docs/api/README.md`
- Test: `backend/test/services/coach/holiday_preview_test.rb`, `backend/test/services/holidays/set_test.rb`, `backend/test/integration/api/v1/coach/holidays_test.rb`

**Interfaces:**
- Consumes: Tasks 1, 2, 4 (`Occurrences`, `SkipWeek`), 5 (declining requests).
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
      "outcome": ["1 h of credit goes back to Lisa's package."] }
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

  `lessons` holds every lesson and every series week in the dates; a series week not created yet has a card with `id: null` and the outcome "Skipped. Nothing is charged.". Within 24 hours: "Ravi gets the lesson back as 1 h of credit." and "You get 1 penalty point."; when the holiday has lessons on both sides of the line, the others get "No penalty: more than 24 hours away." and `what_happens` has no penalty line. `requests` counts and names the requests declined ("2 requests in these dates are declined: James Wu and Priya Lim.").
  - `Holidays::Set.new(coach_profile, starts_on:, ends_on:, now:).call -> Hash` — creates `CoachHoliday`; each series week in the dates → `Series::SkipWeek` reason `holiday` with the holiday (its lesson, when created, cancelled as `coach_holiday`); each other `confirmed` or `waiting_for_student` lesson in the dates, not started → cancelled `coach_holiday`; a `PenaltyPoint` for each other (non-series) lesson it cancels within 24 hours (series weeks get theirs from `Series::SkipWeek`; one point per lesson, so never both); waiting requests in the dates declined, a series request only skipping its weeks in the holiday when it is later accepted (Task 4 already does that); `Notify` `coach_holiday` once per payer with `data: {starts_on, ends_on, resume_on, skipped_dates}`. `POST /api/v1/coach/holidays` `{starts_on, ends_on}` → `201` the preview shape with `done`: `{"title": "2 lessons cancelled", "lines": ["Sarah Chen on Thu 24 Dec and Chloe on Sat 26 Dec. Sarah isn't charged; Lisa's credit is back in the package."], "told": "Sarah Chen and Lisa Moh have been told", "resume": "Sarah Chen on Thu 31 Dec. Chloe on Sat 2 Jan."}`.
  - Refusals: `invalid_date` (bad date, end before start, start before today), `holiday_overlaps`.

- [ ] **Step 1: Write the failing tests** (the 24–27 Dec state: destroy `coach_holidays(:daniel_christmas)` and the fixture's skipped weeks, then `Series::Extend` creates Thu 24 and Sat 26 Dec)

```ruby
test "the Holiday-review board, Thu 24 - Sun 27 Dec" do
  p = preview("2026-12-24", "2026-12-27", now: now)
  assert_equal ["Sarah Chen", "Chloe"], p[:lessons].map { _1.dig(:lesson, :learner_name) }
  assert_equal ["Lessons resume Thu 31 Dec.", "Chloe's lessons resume Sat 2 Jan."], p[:students].map { _1[:line] }
  assert_equal "No penalty: every lesson is more than 24 hours away.", p[:what_happens].first
end
test "the short-notice board: set Sun 13 Dec 8:00 pm for Mon 14 - Wed 16 Dec" do
  create_confirmed(learner: :chloe, payer: :lisa, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"), reserved_credit_minutes: 60)
  p = preview("2026-12-14", "2026-12-16", now: t("2026-12-13 20:00"))
  assert_equal ["Ravi gets the lesson back as 1 h of credit.", "You get 1 penalty point."], p[:lessons].first[:outcome]
  assert_equal ["1 h of credit goes back to Lisa's package.", "No penalty: more than 24 hours away."], p[:lessons].last[:outcome]
  assert_equal ["Lessons resume Mon 21 Dec.", "Chloe's lessons carry on Sat 19 Dec."], p[:students].map { _1[:line] }
  assert_equal "2 requests in these dates are declined: James Wu and Priya Lim.", p.dig(:requests, :line)
end
test "a holiday beyond the created weeks lists the series weeks it skips" do
  p = preview("2027-02-01", "2027-02-07", now: now)
  ravi = p[:lessons].find { _1.dig(:lesson, :learner_name) == "Ravi Nair" }
  assert_nil ravi.dig(:lesson, :id); assert_equal ["Skipped. Nothing is charged."], ravi[:outcome]
end
test "setting it skips the series weeks, cancels created lessons and tells each payer once" do
  Holidays::Set.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 16), now: t("2026-12-13 20:00")).call
  assert_equal ["cancelled", "coach_holiday"], [lessons(:ravi_nair_dec_14).reload.status, lessons(:ravi_nair_dec_14).cancellation.reason]
  assert SeriesWeek.exists?(usual_starts_at: t("2026-12-14 19:00"), status: "skipped", reason: "holiday")
  assert_equal 1, coach.penalty_points.count
  assert_equal 1, Notification.where(user: users(:ravi_nair), kind: "coach_holiday").count
end
test "a far-off holiday's series weeks are never created later" do
  Holidays::Set.new(coach, starts_on: Date.new(2027, 2, 1), ends_on: Date.new(2027, 2, 7), now: now).call
  Series::Extend.new(recurring_series(:ravi_mondays), now: t("2027-01-20 03:17")).call
  refute Lesson.exists?(starts_at: t("2027-02-01 19:00"))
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
- [ ] **Step 3: Implement** (inside `CoachLock.with`), controller, routes, example and README. The fixture holiday's skipped weeks come from Task 1.
- [ ] **Step 4: Run the tests.** Expected: PASS. `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: coach holiday"`

### Task 15: Lesson details on the app

**Files:**
- Create: `mobile/lib/features/lesson/{lesson_details,lesson_controller,lesson_screen}.dart`, `mobile/lib/core/widgets/{lesson_action_bar,bottom_sheet,button}.dart` (where the slice 1 widgets don't already cover them)
- Modify: `mobile/lib/app/router.dart` (`Routes.lesson(id) -> '/lessons/$id'`), the lesson card taps on Home, Schedule (Day, Week, lists) and Requests, `mobile/test/support/parse_example.dart`, `mobile/CLAUDE.md` (add `lesson` and `holiday` to the feature folders)
- Test: `mobile/test/features/lesson/lesson_screen_test.dart`, `lesson_details_test.dart`

**Interfaces:**
- Consumes: `GET /api/v1/coach/lessons/:id` (Task 3).
- Produces: `LessonDetails.fromJson` (strict) with `card`, `title`, `sportName`, `courtBooker`, `paymentLine`, `notes`, `originalStartsAt`, `series` (`weekday`, `startTime`, `repeatsLine`, `untilChoices`), `reschedule` (`RescheduleInfo`: `id`, `requestedBy`, `newStartsAt`, `newEndsAt`, `scope`, `untilOn`, `skippedDates`, `status`, `lines`), `cancellation` (`CancellationInfo` with `waivedLine` and `waiver`), `weather` (`WeatherInfo`: `line`, `waivedLine`, `waiver`), where `waiver` is a `WaiverInfo` (`maxMinutes`, `ofLine`, `currentMinutes`, `options` [`minutes`, `label`, `button` (nullable), `lines`]), `actions`. `lessonDetailsProvider.family(String id)`. `LessonScreen(id:)`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Chloe\'s lesson, as the Lesson-details board', (t) async {
  await pumpLesson(t, example: 'coach_lesson');
  for (final s in ["Chloe's backhand", 'Sat 12 Dec, 11:00 am to 12:00 pm', 'Chloe (Lisa Moh)', 'Lisa books the court',
                   "1 h of credit reserved from Lisa's package", 'Only you see this', 'Reschedule', 'Message', 'Report weather', 'Cancel']) {
    expect(find.text(s), findsOneWidget);
  }
});
testWidgets('no custom title shows "Tennis lesson"', (t) async {});
testWidgets('only the actions the API allows are shown', (t) async {});
testWidgets('Message opens the coming-later screen (Report weather too, until Task 20)', (t) async {});
testWidgets('a coach request waiting shows "Request sent to Lisa", the new time and the request\'s lines', (t) async {});
testWidgets('accepted: "Lisa accepted. Chloe\'s lesson has moved." and "Moved from Sat 12 Dec, 11:00 am"', (t) async {});
testWidgets('tapping a lesson card on Schedule opens its details', (t) async {});
testWidgets('load error: "Couldn\'t load this lesson." and Try again', (t) async {});
test('both lesson examples parse', () {
  parseExample('coach_lesson', readExample('coach_lesson'));
  parseExample('coach_lesson_cancelled_late', readExample('coach_lesson_cancelled_late'));
});
```

- [ ] **Step 2: Run and see them fail.** Run: `cd mobile && flutter test test/features/lesson`. Expected: FAIL.
- [ ] **Step 3: Implement** from `Lesson-details.dc.html`, `Reschedule-sent.dc.html`, `Reschedule-accepted.dc.html` and the LessonActionBar, StatusChip, ListRow and Button READMEs.
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: lesson details"`

### Task 16: Accept and decline on Requests

**Files:**
- Modify: `mobile/lib/features/schedule/{requests_view,schedule_controller,schedule_models}.dart`
- Test: `mobile/test/features/schedule/requests_view_test.dart`

**Interfaces:**
- Consumes: Tasks 5–6 endpoints; each request's `id` and `kind`.
- Produces: `RequestItem.id`; `ScheduleController.answer(RequestItem, {required bool accept}) -> Future<AnswerResult>` (POST to `bookings`, `series` or `reschedule_requests` by kind; replaces the list with the response; refreshes the Schedule tab badge).

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Accept is live and posts to the booking', (t) async {
  // tap "Accept" on James Wu -> POST /api/v1/coach/bookings/<id>/accept
  // snackbar "Lesson confirmed. Priya Lim was told the time is taken."; Priya's card gone; badge 2
});
testWidgets('"Accept every Wed" posts to the series; a skipped week is named in the snackbar', (t) async {
  // "Every Wed confirmed. Wed 23 Dec is skipped: you already have a lesson then."
});
testWidgets('Decline on Alex Tan\'s reschedule posts to reschedule_requests', (t) async {});
testWidgets('a held-time refusal shows the API message', (t) async {});
testWidgets('button disabled while sending', (t) async {});
testWidgets('screen readers no longer hear "Coming soon"', (t) async {});
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement.** Accept stays a secondary button.
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: accept and decline requests"`

### Task 17: Reschedule one lesson on the app

**Files:**
- Create: `mobile/lib/features/lesson/{series_scope_sheet,reschedule_options,reschedule_screen}.dart`, `mobile/lib/core/widgets/{day_strip,slot_chip}.dart`
- Modify: `mobile/lib/features/lesson/lesson_screen.dart`, `mobile/lib/app/router.dart` (`/lessons/:id/reschedule?scope=&until=`), `mobile/test/support/parse_example.dart`
- Test: `mobile/test/features/lesson/series_scope_sheet_test.dart`, `reschedule_screen_test.dart`

**Interfaces:**
- Consumes: Task 8 endpoints; `LessonDetails` (Task 15).
- Produces: `enum SeriesScope { thisLesson, until, allLater }`; `showSeriesScopeSheet(context, {required SeriesSheetKind kind, required LessonDetails details}) -> Future<SeriesScope?>` (`kind` reschedule: three options; cancel: two); `RescheduleOptions.fromJson` (slots with `takenWeeks`); `RescheduleScreen(lessonId:, scope:, untilOn:)`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Reschedule on a series lesson offers three options', (t) async {
  // "Reschedule which lessons?", "Chloe's lesson repeats every Sat at 11:00 am. This one is Sat 12 Dec.",
  // "This lesson only", "From this lesson until…", "This and all later lessons", "Go back"
});
testWidgets('the cancel kind offers two options', (t) async {});
testWidgets('a one-off lesson goes straight to the picker', (t) async {});
testWidgets('Sun 13 Dec, as the Reschedule-pick board', (t) async {
  // "Pick a new time", "Booked Sat 12 Dec, 11:00 am · Condo court, East Coast", "This lesson only.",
  // "The series stays on Saturdays at 11:00 am.", "Your Sunday hours: 7:00 am – 11:00 am",
  // 8:00 am "Priya Lim" and 10:00 am "Alex Tan" not tappable; Fri "Day off" not tappable
});
testWidgets('a held slot reads "Ravi Nair\'s series" and is not tappable', (t) async {});
testWidgets('choosing 9:00 am makes the primary button "Send Sun 13 Dec, 9:00 am to Lisa"', (t) async {
  // and "Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson stays at Sat 12 Dec, 11:00 am."
});
testWidgets('sending posts and returns to the lesson showing "Request sent to Lisa"', (t) async {});
testWidgets('a week with no free time offers the next free day', (t) async {
  // "No free times on Sun 13 Dec." + "Next free day: Mon 14 Dec"
});
testWidgets('button disabled while sending', (t) async {});
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** from `Series-edit-sheet.dc.html`, `Reschedule-pick.dc.html` and the DayStrip, SlotChip, BottomSheet and RadioRow READMEs.
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: reschedule one lesson"`

### Task 18: Change a series on the app (for a period or for good)

**Files:**
- Create: `mobile/lib/features/lesson/{until_picker_sheet,taken_weeks_section,week_picker_sheet,skip_week_sheet}.dart` (the last for Task 4c's "Skip a week")
- Modify: `mobile/lib/features/lesson/reschedule_screen.dart`, `mobile/test/support/parse_example.dart`
- Test: `mobile/test/features/lesson/series_change_test.dart`

**Interfaces:**
- Consumes: Task 10 endpoints, `showSeriesScopeSheet` and `RescheduleScreen` (Task 17).
- Produces: `showUntilPicker(context, LessonDetails) -> Future<DateTime?>`; `TakenWeeksSection(weeks:, choices:, onChanged:)`; `showWeekPicker(context, {lessonId, date, startsAt}) -> Future<DateTime?>` (the API's suggested times first, then the rest of that week); the send body carries `scope`, `until_on` and `weeks`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('"From this lesson until…" opens the end picker of the series\' own dates', (t) async {
  // "Until which lesson?", rows "Sat 19 Dec", "Sat 26 Dec", …,
  // "After it, Chloe's lessons go back to Saturdays at 11:00 am."
});
testWidgets('the picker shows the period line', (t) async {
  // "From Sat 12 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am."
});
testWidgets('choosing a time with taken weeks lists them before sending', (t) async {
  // "Some weeks are taken at this time", "Sun 20 Dec is taken", "Skip this week" selected,
  // "Skipped weeks aren't charged. Lisa can pick another time for them."
});
testWidgets('"Pick another time" shows the suggested times first, then the rest of that week', (t) async {
  // "Another time for Sun 20 Dec", "Suggested times": "Sun 20 Dec, 8:00 am", …;
  // "Or any free time that week" over the day strip Mon 14 – Sun 20 Dec
});
testWidgets('choosing a time shows the choice on the taken week', (t) async {
  // "Sun 20 Dec moves to 8:00 am" (same day), "Sun 20 Dec moves to Sat 19 Dec, 5:00 pm" (another day)
});
testWidgets('sending posts scope, until_on and one entry per taken week', (t) async {});
testWidgets('"This and all later lessons" shows "From Sat 12 Dec, every Sun at 9:00 am."', (t) async {});
testWidgets('button disabled while sending', (t) async {});
test('the series change example parses', () {
  parseExample('coach_series_change_options', readExample('coach_series_change_options'));
});
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** with the BottomSheet, RadioRow and ListRow components; none of this is drawn, so follow the "Undrawn copy" rows exactly.
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: change a series for a period or for good"`

### Task 19: Cancel and waive on the app

**Files:**
- Create: `mobile/lib/features/lesson/{cancel_sheet,cancellation_preview,waive_section}.dart`, `mobile/lib/core/widgets/stepper.dart`
- Modify: `mobile/lib/features/lesson/lesson_screen.dart`, `mobile/test/support/parse_example.dart`
- Test: `mobile/test/features/lesson/cancel_sheet_test.dart`, `waive_section_test.dart`

**Interfaces:**
- Consumes: Tasks 11 and 13 endpoints, `showSeriesScopeSheet` (Task 17).
- Produces: `showCancelSheet(context, LessonDetails, SeriesScope, {String? reason}) -> Future<LessonDetails?>` (`reason` preselects one, for Task 20's "Cancel for weather"); `CancellationPreview.fromJson`; `WaiveSection(lessonId:, name:, waiver:)` (a stepper over the API's `waiver.options`, starting at `currentMinutes` or the last option; it never works out an amount), used for cancellations here and for weather in Task 20.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('the Cancel-reason-sheet board for Priya', (t) async {
  // "Why are you cancelling?", "Priya Lim · Sun 13 Dec, 8:00 am", "Weather", "The student asked", "Other",
  // "What happens" lines exactly as coach_cancellation_preview.json, "Cancel lesson" (destructive), "Keep the lesson"
});
testWidgets('changing the reason fetches that reason\'s lines', (t) async {});
testWidgets('Cancel lesson posts and the lesson shows Cancelled', (t) async {});
testWidgets('the Late-cancel-waive board for James Wong, starting at the whole amount', (t) async {
  // "Cancelled late", "James cancelled at 8:30 am today", "Inside your 24-hour cancellation window",
  // "S$80 charged to James's card", "Make an exception for James", "How much to give back?", "1 h" over "of 1 h",
  // the board's two lines, primary "Waive late cancellation"
});
testWidgets('stepping down to 35 min changes the line and the button', (t) async {
  // "James gets 35 min of credit back with you." and "Give back 35 min"; the stepper stops at 5 min and at 1 h
});
testWidgets('waiving posts the chosen minutes and shows the waived line with "Change"', (t) async {
  // "Waived Sat 12 Dec: James gets 35 min of credit back."
});
testWidgets('changing starts at the amount given; the button is "Change to 50 min" and disabled at 35 min', (t) async {});
testWidgets('button disabled while sending', (t) async {});
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** from `Cancel-reason-sheet.dc.html` and `Late-cancel-waive.dc.html` (the amount stepper is not drawn: follow "Undrawn copy").
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: cancel a lesson; full, partial and changeable waivers"`

### Task 20: Report weather on the app

**Files:**
- Create: `mobile/lib/features/lesson/{weather_options,weather_sheet}.dart`
- Modify: `mobile/lib/features/lesson/lesson_screen.dart` ("Report weather" opens the sheet instead of the coming-later screen; the weather line and the waive section on a weather-stopped lesson), `mobile/test/support/parse_example.dart`
- Test: `mobile/test/features/lesson/weather_sheet_test.dart`, `mobile/test/features/lesson/lesson_screen_test.dart`

**Interfaces:**
- Consumes: Task 12 endpoints; `WaiveSection` and `showCancelSheet` (Task 19).
- Produces: `WeatherOptions.fromJson`; `showWeatherSheet(context, LessonDetails) -> Future<LessonDetails?>`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Report weather opens "When did weather stop play?" with the API\'s times', (t) async {
  // "When did weather stop play?", "Marcus Tan · Sat 12 Dec, 9:00 am", "Time played rounds up to the next 15 minutes.",
  // "9:00 am" … "9:25 am"
});
testWidgets('choosing 9:20 am shows its lines and "Report weather at 9:20 am"', (t) async {
  // "30 min played. Marcus gets 30 min of credit to book with you again.", "Marcus's card is charged in full.",
  // "Your earnings for this lesson don't change."
});
testWidgets('reporting posts stopped_at; the lesson shows the weather line and "Make an exception for Marcus"', (t) async {
  // snackbar "Weather reported. Marcus is told."; "Weather stopped play at 9:20 am: 30 min played. Marcus gets 30 min of credit back."
});
testWidgets('before the start the sheet offers "Cancel for weather", which opens the cancel sheet with Weather chosen', (t) async {});
testWidgets('button disabled while sending', (t) async {});
test('the weather example parses', () {
  parseExample('coach_weather_options', readExample('coach_weather_options'));
});
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** with the BottomSheet, RadioRow and Button components; none of this is drawn, so follow the "Undrawn copy" rows exactly.
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: report weather"`

### Task 21: Holiday on the app

**Files:**
- Create: `mobile/lib/features/holiday/{holiday_preview,holiday_controller,holiday_dates_screen,holiday_review_screen,holiday_done_screen,date_range_grid}.dart`
- Modify: `mobile/lib/features/schedule/week_view.dart` ("Set a holiday"), `mobile/lib/app/router.dart` (`/holiday`, `/holiday/review`, `/holiday/done`), `mobile/test/support/parse_example.dart`
- Test: `mobile/test/features/holiday/*_test.dart`

**Interfaces:**
- Consumes: Task 14 endpoints.
- Produces: `HolidayPreview.fromJson` (a lesson row's card may have a null `id`); `HolidayController` (`pick(DateTime day)`; `preview()`; `set() -> Future<HolidayPreview>`).

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Week view offers "Set a holiday", which opens the dates screen', (t) async {});
testWidgets('the Holiday-dates board: tap 24 then 27', (t) async {
  // "Set a holiday", "Tap your first day away, then your last.", "Thu 24 – Sun 27 Dec", "· 4 days",
  // "December 2026", "2 lessons fall in these dates", "You see each one before anything is cancelled.", "Continue";
  // past days and days of an existing holiday can't be picked
});
testWidgets('the Holiday-review board', (t) async {
  // "Review your holiday", "Lessons to cancel · 2", each outcome line, "Students who will be told",
  // "Sarah Chen" / "Lessons resume Thu 31 Dec.", "Lisa Moh, for Chloe" / "Chloe's lessons resume Sat 2 Jan.",
  // "They get your holiday dates and when their lessons resume.", the three lines, "Set holiday and cancel 2 lessons"
});
testWidgets('the short-notice review: "If you set it now, Sun 13 Dec, 8:00 pm", "Within 24 hours" on Ravi, and the requests line', (t) async {});
testWidgets('a series week not created yet shows its date with "Skipped. Nothing is charged." and is not tappable', (t) async {});
testWidgets('setting it shows the Holiday-done board; "Back to schedule" returns to Week view', (t) async {});
testWidgets('no lessons in the dates: the review says "No lessons fall in these dates."', (t) async {});
testWidgets('button disabled while sending', (t) async {});
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** from the four Holiday boards; the date-range grid stays composed on its screen.
- [ ] **Step 4: Run the mobile gate.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "App: set a holiday"`

### Task 22: End-to-end check and hand-over

**Files:**
- Modify: `docs/api/README.md` (every new endpoint and error code), `docs/api/running-locally.md`, `backend/db/seeds/sample_world.rb` if the run finds drift; create the slice 2 handover `docs/handover/<date>-slice-2-handover.md`
- Test: the full backend and mobile gates

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1: Run both gates.** `cd backend && bin/ci`; `cd mobile && dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos && flutter test`. Expected: all green.
- [ ] **Step 2: Walk the journeys** against `bin/rails db:seed` data on an Android emulator: accept James Wu (Priya's card disappears); accept Sarah Koh's series (four Wednesdays appear); reschedule Chloe to Sun 13 Dec 9:00 am, then `bin/rails "dev:answer_reschedule[<id>,accept]"` and see the accepted banner; change Ravi's series until a date with a taken week, skip one and move one, and accept it with the command; cancel Priya (Other) and see the point; waive 35 min of James Wong's charge, then change it to 50 min; report weather on a lesson in progress (create one starting a few minutes ago in `bin/rails console`) and waive part of the time played; set a holiday on dates with lessons and with series weeks beyond 4 weeks. Note anything that does not match the boards or the "Undrawn copy".
- [ ] **Step 3: Write the slice 2 handover:** what was built, the rulings made while building, deferred findings, and what later slices must carry out from the recorded decisions (charges and credits per `Cancellation`, waived credit, notifications with `sent_at` null, calendar sync from lesson state, search hiding from `PenaltyPoint`, lesson links and the booking page using `Series::Holds`, students picking another time for skipped weeks and seeing "your other open times" from `Suggestions::OtherTimes`, weather credit from `WeatherReport` and weather stops in insights, the weather-step setting behind `Weather.step_minutes_for`, and the rule that lowering a waiver can't go below the credit already used).
- [ ] **Step 4: Commit.** `git commit -m "Slice 2: end-to-end check and hand-over"`
