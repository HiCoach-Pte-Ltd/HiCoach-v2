# Audit 002: the coach app's Schedule

9 Dec 2026. Checked against the anti-slop design rules (`.claude/skills/antislop`, with the UI,
human and mobile-layout parts) and `docs/brand.md`. Joshua picks the numbers to fix.

**Status.** Joshua approved 1, 2, 3, 4, 6 and 8 on 9 Dec 2026, then the rest the same day ("fix
everything"). All ten are fixed on branch `ccr-7ae67f4c-x66yy5`. What changed, against each finding:

- 1: `HcPressable` takes Tab, Enter and Space, shows the hand cursor, a faint tint under the mouse
  and the 2px Emerald 700 focus ring; the calendar's day cells use it too. This reaches every
  screen built on it (Home, the side menu, Students, Messages and others), not only Schedule.
- 2: `HcList` draws its border above its rows. The cause, found by reading the pixels of the
  old screen: the holiday row's fill covered the border where its corners curve in.
- 3: the week list's time column is as wide as "10:00 pm" at the phone's text size.
- 4: the switch measures its labels. If they fit, nothing changes. If not, segments take their
  label's width with tighter side padding and every label shrinks by the same amount, never
  below 12px. On a phone too narrow even for that (320px), the four filters sit in two rows at
  full size. At 390px they fit on one row at about 12.5px.
- 6: Day and Week show only on Upcoming. Hidden, they keep their space (so the header does not
  jump) and cannot be reached with Tab or by a screen reader.
- 5: Day view has a line above its day strip with the week ("Mon 14 – Sun 20 Dec") between
  "Previous week" and "Next week" arrows. They move to the same weekday a week back or on, and
  stop at the first and last of the four weeks Schedule loads.
- 7: on a tablet (600 to 1023px) the header and every view are held to 720px, centred, as the
  lists already were on a computer. The computer's two-column Week view is unchanged.
- 8: a 16px gap under the header on Week, Day, Requests, Completed and Cancelled.
- 9: in Day view for today, the next lesson or class still on gets the solid Emerald 500 block
  with "Next", by the same rule as Home (the rule now lives in one place, `DayItem`). A class
  that has ended today shows as over, as on Home.
- 10: Day view leaves out the "Confirmed" chip, as Week view does; any other status still shows.
  Home and the other lists keep it (`HcLessonCard(quietWhenConfirmed: true)` is Day view only).

## What was checked, and how

Schedule in the coach app (`mobile/lib/features/schedule/`): the header with its two switches,
Week view (the four-week calendar and each week's list), Day view, Requests, Completed and
Cancelled, plus the shared pieces they are built from (`HcPressable`, `HcList`,
`HcSegmentedControl`, `HcLessonCard`).

- **Read in full:** the schedule screen, Week view, Day view, the lesson lists and the shared
  widgets above, and the design files `Schedule-week`, `Schedule-day` and `Requests`.
- **Drawn:** each view rendered with the app's real fonts and icons and the sample data the tests
  use (Saturday 12 Dec, 8:45 am), at 320px and 390px (phones), 820px (tablet) and 1366px (computer).
- **Tried with the keyboard:** pressed Tab 40 times on Week view in a test and listed what took
  focus.
- **Measured:** the existing 127 tests for Schedule and the shared widgets pass.
- **Not run:** the app in a real browser against the real backend, a screen reader, and the
  Completed and Cancelled lists with lessons in them (the sample data has none, so only their
  empty and error states were drawn).

Left out: Accept on Requests is an outlined button, not a filled Emerald one. That matches the
`Requests` design file, so it is a choice, not a fault.

## Findings

Priority follows the rulebook: HIGH breaks a rule it treats as absolute (function, honesty,
accessibility, mobile layout), MEDIUM is a technique or a gap that needs a reason, LOW is
consistency and identity.

### HIGH

| # | Finding | Rule | Why it matters |
| --- | --- | --- | --- |
| 1 | **Almost nothing on Schedule can be used from the keyboard.** Tab reaches only "Set a holiday", "Your holidays" and "New lesson". The Day/Week switch, the four filters, the calendar's days, the day strip, every lesson row and card, the holiday row and the bottom tabs are skipped, and Enter does nothing on them. They also show no focus ring, no hand cursor and no change when the mouse is over them. The cause is one shared piece (`HcPressable`, used in 31 places) plus the calendar's day cells. | R-32, R-39 | The coach app is built for the browser first. A coach on a laptop who uses Tab, or anyone who cannot use a mouse, cannot open a lesson or switch views. Fixing the shared piece fixes it across the whole app (Home, the side menu, Students and Messages too), so it is worth doing once, carefully. |
| 2 | **A holiday or calendar-busy row tears the edge of its card.** The row's grey fill is drawn over the card's border, and it is the same grey as the page. When it is the last row (the holiday in "Mon 21 – Sun 27 Dec"), the card's sides stop short and its bottom line floats loose below the text. | R-03, C-4 | It looks broken on every screen size, on the row that tells the coach about their holiday. |
| 3 | **"10:00 am" breaks onto two lines in the week list.** The time column is 72px wide and any time with two digits before the colon and a 10, 11 or 12 o'clock hour does not fit ("10:00 / am"). Seen at every width, phone to computer. | R-03 | Times are what the coach scans first in this list (brand rule "Numbers lead"). |
| 4 | **The four filters shrink to unreadable text on a small phone.** To fit, each label scales itself down on its own: at 320px "Completed" and "Cancelled" are about 10px, below the app's smallest text style (12px). At 390px "Completed" is already smaller than "Upcoming" beside it, and the count on "Requests" drops onto a second line, so that one segment is taller than the rest. | R-03, R-06 | The filters are how the coach moves around Schedule, and the request count is the one number here that asks for action. |

### MEDIUM

| # | Finding | Rule | Why it matters |
| --- | --- | --- | --- |
| 5 | **Day view cannot move to another week.** The strip shows only the week of the day being viewed. To see next Tuesday the coach goes back to Week, finds the day in the calendar and taps it. The design file does not draw a way to move either, so this needs your say: for example small "previous week" and "next week" arrows beside the strip, within the four weeks the screen loads. | C-2, C-3 | Day view is the one a coach uses to plan a day, and planning is often for next week. |
| 6 | **The Day/Week switch stays on Requests, Completed and Cancelled, where it does nothing to the list.** It still shows Week as picked. Tapping Day there quietly leaves the list and jumps to Upcoming. | R-26, C-1 | A switch that does not change what is on screen reads as broken; one that changes the filter as well is a surprise. Hiding it (or switching it off) outside Upcoming makes the header say what is on screen. |
| 7 | **On a tablet the phone layout stretches to the full width.** At 820px the calendar card is 780px wide with day cells about 110px apart, and each lesson row has a wide empty right side. The computer layout already holds lists to 720px; tablets (600 to 1023px) get no such limit. | R-03 (layoutmobile: no stretched stack between phone and computer) | iPads and small laptop windows are a likely way to use a browser-first coach app. |

### LOW

| # | Finding | Rule | Why it matters |
| --- | --- | --- | --- |
| 8 | **The content starts flush against the dark header.** The day strip, the calendar card and the first request card touch the bottom of the Ink band with no space between them; elsewhere the screen uses 16 to 20px gaps. | Whitespace as structure, R-05 | Small, but it makes the top of every view look cramped and unfinished. |
| 9 | **Day view never marks the next lesson.** Brand rule 3 ("Emerald means now or yes") puts the next lesson's time block in solid Emerald 500, and Home does. In Day view for today, every lesson has the same pale block, so the 9:00 am lesson at 8:45 am looks like any other. | R-20, brand rule 3 | The one deliberate accent this view should have is missing. |
| 10 | **Day view shows "Confirmed" on every normal lesson; Week view hides it.** Most lessons are confirmed, so in Day view the chip repeats on every card and the cards that need attention (a reschedule request, waiting for the student) stand out less. Week view already shows a chip only when the status is not the usual one. | R-09, C-1 | A badge is for a real, useful status. This card is shared with Home, so changing it changes Home too. |

## What a fix would touch

- 1: `mobile/lib/core/widgets/pressable.dart` (focus, Enter and Space, hover, hand cursor, a 2px
  Emerald 700 focus ring as `docs/brand.md` asks) and the calendar cells in `week_view.dart`.
  Shared: every screen that uses it changes.
- 2: `HcList` in `mobile/lib/core/widgets/milestone_row.dart` (draw the border above the rows).
  Shared with Home, Students and settings lists.
- 3: the time column in `week_view.dart`.
- 4: `HcSegmentedControl` in `mobile/lib/core/widgets/segmented_control.dart`, or the four
  filters' labels on a phone. Shared with other switches.
- 5, 6, 8, 9: `schedule_screen.dart` and `day_view.dart`.
- 7: `schedule_screen.dart` and `week_view.dart`.
- 10: `HcLessonCard`, shared with Home.

Each fix comes with tests, and every view is drawn again at the four widths before and after.
