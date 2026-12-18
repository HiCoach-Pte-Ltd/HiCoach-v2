# Handover: past stats stay as they were, and busy times are deleted, 17 Dec 2026

For Joshua, and for the next Claude Code session. Read `CLAUDE.md` first.

## The rule (Joshua, 17 Dec 2026)

A coach's past stats show their diary as it was on the day. Changing their weekly hours, holidays or travel time
later doesn't rewrite past days. In Joshua's words: "how it was in the past should stay that way and it shouldn't
change just because the coach has changed his available time range." It is in `docs/requirements.md`, "Earnings
dashboard", and under "Decisions made for Joshua" in `docs/roadmap.md`.

## What was built

- `coach_day_hours`: one row per coach per Singapore day that is over. It holds 24 numbers for each of lessons,
  travel, free and busy, in seconds for each hour from midnight. Busy is open time that the coach's calendar made
  unavailable and that had no lesson in it. Only these totals are kept, never the busy times or titles.
- `Coach::DayHours` and `DayHoursJob`, every night at 3:34 am Singapore time (`config/recurring.yml`, both
  environments), late enough that a lesson running past midnight has ended. For each coach it saves every day from their first lesson to yesterday that has no row yet.
  It then deletes every `CalendarBusyBlock` that ended more than a day ago, for coaches and students alike. A
  coach whose days failed to save keeps their busy times until a night they are saved (the failure goes to the
  error report).
- `Coach::OpenHours` reads a saved day from its row and works out a day with no row from what is set now (today,
  and yesterday until 3:34 am). So the Stats page's open hours, its average month, its busy-hours grid and the
  Earnings page's "of open hours taken" all read saved days. What the app receives is unchanged.

## What to know

- **Days before the first run.** The first night's run saves every past day of every coach at once, using the
  weekly hours, holidays, travel time and busy times as they are set at that moment. So days before the release
  use the hours as they were set then, not as they were on the day. On the test site, a coach's past days are
  saved the first night after the deploy.
- **The first run is slow.** It works through every day since each coach's first lesson. With years of v1
  history that is minutes, one coach after another. Later nights save one day per coach.
- **Lessons are kept as they were too.** A lesson cancelled after its day was saved still counts on that day. If
  a coach's past lessons arrive later (the v1 import puts lessons in for a coach who already has saved days), delete
  that coach's `coach_day_hours` rows and the next night saves them again from what is set then.
- **Schedule.** The coach's Schedule opens on this week from Monday. Busy times older than a day are gone, so
  earlier days of this week show no grey busy blocks. Lessons still show.
- **Waiting on Joshua.** `docs/data-retention.md` has no row for busy times. The question is under "Questions for
  Joshua" in `docs/roadmap.md`.

## How it was checked

- `backend/test/services/coach/day_hours_test.rb`: a saved day reads the same as before it was saved; Stats and
  Earnings stay the same after the weekly hours, travel time and holidays change and the busy times are deleted,
  while today still counts what is set now; nothing is saved before the first lesson or for today; a missing day is
  saved again and saved days are left alone; only busy times that ended over a day ago are deleted, for a coach
  and a student, and times ending later stay; a coach whose days can't be saved keeps their busy times.
- Each of those tests fails when the code is broken on purpose (saved days not read, or busy times deleted at once).
- The hourly split was checked against the whole-day split with the app's own `Coach::OpenHours` code on 2,000
  random days: every hour adds up exactly, to the day and to the grid's 2-hour squares.
- Not tried on the test site or with a real calendar.
