# Audit 003: the coach screens

16 Dec 2026. Checked against the anti-slop design rules (`.claude/skills/antislop`, with the UI,
human and mobile-layout parts) and `docs/brand.md`. Joshua picks the numbers to fix; nothing is
changed until he does.

## What was checked, and how

The coach side of the app: Home (with the request pop-up), Schedule (Week, Day, Requests, Completed,
Cancelled), Students and one student, a lesson in four states (confirmed, reschedule asked,
completed, cancelled late), New lesson, Invite, Messages and a chat, Wallet (Balance, Earnings,
Stats), Set a holiday, Your holidays, Students away, Notifications, and Settings with Sports and
rates, Packages, Weekly hours, Google Calendar, Bank account and Notifications. Find a coach,
reviews and favourites (slice 11) are left out.

- **Run for real:** the app built for the browser (`flutter build web`) against the backend on its
  own database with the sample world loaded, signed in as Daniel, today being Wed 16 Dec 2026.
  Every screen above was opened and photographed at phone size (390 by 844) and the main ones at
  computer size (1280 by 800).
- **Large text:** the same screens with the browser's text at 200%, which the app follows.
- **Keyboard:** Tab pressed 16 times on Home at computer size, with a photo after each press.
- **Loading and failed states:** the API was slowed and then cut off for Students, Wallet,
  Messages, a lesson and Settings.
- **Measured:** colour contrast with the standard formula, from the colours in the code and from
  the pixels of the photos.
- **Not run:** the nightly briefing screen (in the browser it opens Home), the holiday's review and
  done steps, Group class and Package on New lesson, Day view with lessons in it (today was free),
  a screen reader, and real phones. Sample photos did not load (this machine can't reach
  hicoach.app), so everyone shows their initial.

The photos are in `/mnt/project-files/coach-audit/`, named as in the last column.

Already noted elsewhere and folded in here so there is one list: the request pop-up's "1 hr 15 min"
against "1 h 15 min" (number 9), the coach Home at 200% text (numbers 1 and 2) and the pale
loading circle (number 6), all from `docs/roadmap.md`, "To fix".

## Findings

**Must** breaks a rule the rulebook treats as absolute (something can't be read, seen or used).
**Should** is a real fault a coach will notice. **Could** is consistency and polish.

### Must

| # | What is wrong | Where | Rule | Photo |
| --- | --- | --- | --- | --- |
| 1 | **With large text, money and words break in the middle.** At 200% the month's total on Home reads "S$ / 3,1 / 98. / 52" down four lines; the wallet reads "S$1,399.5 / 6"; buttons read "Messa / ge", "Packa / ge" and "Decli / ne"; the Schedule title reads "Sched / ule" and the weekdays "Mo / n", "We / d"; Stats reads "Lesson / s". Fixed 20 Dec on Home, Schedule, Wallet, Earnings, Stats and Students; "Decli / ne" on a lesson the same day. Fixed 23 Dec on the screens found since: Your holidays, Weekly hours, Notifications, Students away, a group class, New lesson, the lists in Schedule, the leaderboard and the side menu. | Home, Wallet, Stats, Students, a lesson, Schedule | R-03; brand "let containers grow" | t200-50-home-390, t200-53-wallet-390, t200-53b-wallet-stats-390, t200-52-students-390, t200-54-lesson-390, t200-51-schedule-390 |
| 2 | **With large text, the bottom tabs cut their names**: "Sche", "Stude", "Mess", "Walle". Fixed 16 Dec (#428): the tab names stop growing at 120%, nothing to pick. | Every tab | R-03 | t200-50-home-390 |
| 3 | **"Weather cancellation" breaks mid-word at normal text size** on a phone ("cancellatio / n") when a lesson has a reschedule request, because its four buttons then share one row. Fixed 20 Dec: the row measures its longest word and makes a second row first; this also fixes 1's "Messa / ge" on a lesson; "Decli / ne" is a separate button and still open. | A lesson with a reschedule request | R-03 | 18-lesson-reschedule-asked-390 |
| 4 | **A switch that is off is almost invisible.** "Repeats" on New lesson is a pale grey pill on a pale card (1.2 to 1, where 3 to 1 is the minimum), with a thumb you can hardly see. It looks switched off and disabled at the same time. Every switch uses the same default look, so the off state of "For a child" and the Settings switches is the same. | New lesson; Settings | Non-text contrast, R-25 | 22b-new-lesson-390-scrolled |
| 5 | **Text boxes have an edge you can hardly see**: the pale Line on white is 1.27 to 1, and example text inside ("Search your students") is Grey 2 at 3.04 to 1. The student pages were changed to a Grey edge on 9 Dec, and `docs/brand.md` says the coach app's boxes are checked at this audit. | Sign-in, WhatsApp number, New lesson, Invite, Students search, a student's note, chat | Non-text contrast, R-25; brand "Design rules" | 01-whatsapp-number-390, 22b-new-lesson-390-scrolled, 23-invite-390, 19-student-chloe-390 |

### Should

| # | What is wrong | Where | Rule | Photo |
| --- | --- | --- | --- | --- |
| 6 | **The loading circle is too pale**: Emerald 500 on the grey page is 2.12 to 1. The student screens use a darker one. Fixed 16 Dec (#428): Emerald 700 everywhere, nothing to pick. | Every coach screen while loading | Non-text contrast | 75-students-loading-390 |
| 7 | **With large text, the request pop-up has almost no room for requests.** Its title and "Snooze" take most of the height, leaving less than one request visible between them. Fixed 20 Dec: with large text everything in the pop-up scrolls together. | Home, request pop-up | R-03 | t200-49-requests-popup-390 |
| 8 | **On a computer, Tab jumps around Home.** Focus went from the lesson card to the leaderboard to the chart's switch, then back up to "Requests waiting" and the money band, and some presses showed no focus ring anywhere on screen. Seen in photos after each press; not traced with a screen reader. Fixed 20 Dec: each column is its own Tab group, so Tab finishes the day on the left before the money on the right; the missing ring not yet checked in a browser. Fixed 23 Dec, checked in a browser: Tab also reaches the side menu, every stop shows a ring and is scrolled into view, and the request pop-up goes through its requests before Snooze. | Home, computer | R-32 | k-tab-2 to k-tab-16 |
| 9 | **Hours are written two ways**: a lesson is "1 hr" but credit and Stats say "h" ("1 h of 1 h", "Paid with 1 h of credit", "20 h"). In the request pop-up a package lesson reads "1 hr 15 min" over "1 h 15 min" (from the roadmap; the sample data has no such request, so not seen again here). Fixed by 23 Dec: "h" everywhere ("1 h 15 min"). | Lesson, student, Stats, request pop-up | C-1; brand "one name for each thing" | 15-lesson-confirmed-390, 16-lesson-cancelled-late-390, 19-student-chloe-390, 09-wallet-stats-390 |
| 10 | **The withdraw deadline is worded two ways.** Home: "Withdraw by 11:59 pm Sat 19 Dec to be paid Sun 20 Dec". Wallet: "Withdraw by Sat 19 Dec, 11:59 pm to be paid on Sun 20 Dec." Home writes its own sentence in the app; Wallet shows the server's. Fixed 23 Dec: Home uses the Wallet's words; on the day itself it says "11:59 pm tonight". | Home, Wallet | C-1; CLAUDE.md (the app shows the server's words) | 03-home-390, 07-wallet-390 |
| 11 | **Home's best-month line reads wrong when this month is the best.** "S$3,198.52 of your best month, S$3,083.36" sounds short of the best, though it is already more; the bar is simply full. Fixed by 23 Dec: "Your best month so far. The best before it was ..." | Home, money band | C-1; brand "data-led" voice | 03-home-390 |
| 12 | **Completed and cancelled lesson cards look cut off.** Their time block is the same grey as the page, so the card seems to start a third of the way in, and the names don't line up from card to card because the block's width follows the time ("10:00 am" is wider than "9:00 am"). Fixed 23 Dec: the block is as wide at every hour, and a grey one has a Line edge. | Schedule, Completed and Cancelled | R-03; brand rule 2 | 13-schedule-completed-390, 14-schedule-cancelled-390 |
| 13 | **On a computer, screens sit in different places.** Students and Wallet's Balance are a narrow column pinned to the left with two thirds of the screen empty; a lesson, New lesson, Settings and chat are centred; Home and Stats use two columns. | Students, Wallet, computer | Layoutmobile, "no stretched or stranded layout"; C-1 | 42-students-1280, 44-wallet-1280, 45-lesson-1280 |
| 14 | **Two colours for "this needs your answer".** A reschedule request is amber, as you chose on 9 Dec for anything the coach must answer, but a new booking request is a black "Requested" chip. Needs your say: should booking requests be amber too? | Requests, request pop-up, Home | Brand amber; R-29 | 12-schedule-requests-390, 02-home-390 |

### Could

| # | What is wrong | Where | Rule | Photo |
| --- | --- | --- | --- | --- |
| 15 | **Filled icons on the student cards** (Message, Package), where the brand asks for outlined icons only; and "Package" shows a send arrow. Fixed 20 Dec: both outlined, and Package shows the ticket Settings uses for packages. | Students, a student | Brand "Icons"; R-04 | 05-students-390 |
| 16 | **New lesson's student list shows the same grey person outline for everyone,** where Students, Messages and New message show each person's initial. Fixed 23 Dec. | New lesson | Brand rule 5 "Faces" | 22-new-lesson-390 |
| 17 | **The dark band is not applied the same way.** On a phone, Students and Messages (two of the five tabs) have none, while Home, Schedule and Wallet do. On a computer, Home, Wallet's Stats and Students away show two dark areas: the side menu and the dark money card. Needs your say on which screens carry the band. | Students, Messages; computer | Brand rule 1 "One dark area per screen"; R-20 | 05-students-390, 06-messages-390, 40-home-1280 |
| 18 | **Time ranges are written three ways**: "9:00 am to 10:00 am" on a lesson, "8:00 to 9:00 am" in a student's history, "7:00 am – 10:00 am" with a dash in Weekly hours. On a lesson, "10:00 am to 11:00 am" also wraps with "am" alone on the second line. Fixed 23 Dec for lessons and classes: "9:00 to 10:00 am" everywhere, as the server writes it. Weekly hours keep their dash: they are opening hours, and the server sends them so. | Lesson, student, Weekly hours | C-1 | 15-lesson-confirmed-390, 19c-student-chloe-390-end, 35-weekly-hours-390, 18-lesson-reschedule-asked-390 |
| 19 | **Google Calendar settings show a heading with nothing under it** ("Calendars that block lesson times") when the calendar list is empty. Fixed 20 Dec: one sentence says so, under no heading. | Settings, Google Calendar | R-27 | 34-calendar-390 |
| 20 | **The coach's tags are in Title Case** ("Balls Provided", "Court Booking Required"), where the brand uses sentence case. The spec lists them that way (v1's tags, Decided), and students see the same labels in Find a coach, so it needs your say. | Settings, Tags | Brand "Sentence case" | 24c-settings-390-end |
| 21 | **The bar marking the open tab sits above the tab bar** and reads as an underline of whatever scrolls behind it (it underlines "S$76.12" on Wallet). Fixed 23 Dec: it is under the tab's own name. | Bottom tabs | C-1 | 07b-wallet-390-scrolled |
| 22 | **What a choice will do is in the smallest text (12px)**: "If you accept James, we'll inform Priya and show your other open times", "The 10:00 am lesson stands unless you accept", "If you decline, Alex is told and the lesson stays as booked". Fixed 23 Dec: 14px. | Requests, a lesson | R-06 | 12-schedule-requests-390, 18-lesson-reschedule-asked-390 |
| 23 | **Two kinds of apostrophe**: "computer’s" and "Alex’s card" (curly) beside "Alex's card" and "Marcus's card" (straight) on the same lesson screen in different states. Fixed 20 Dec: straight everywhere, the curly ones in Google Calendar settings too. | A lesson | C-1 | 17-lesson-completed-390, 18-lesson-reschedule-asked-390 |
| 24 | **Some chart colours are too pale to tell apart.** "All reasons" on Earnings is a light green square at 1.2 to 1 on its card; in "Busy and empty hours" the first booked level is 1.07 to 1 against "Never booked". The sentence above each chart says the main point in words. Fixed 23 Dec: colours under 3 to 1 on their card have an Emerald 700 edge (4.92 to 1), "Never booked" a Grey one, and the steps between are wider. | Wallet, Earnings and Stats | Non-text contrast | 08b-wallet-earnings-390-scrolled, 44b-wallet-stats-1280 |
| 25 | **Emerald used where nothing is "now or yes"**: the "Every Sat" repeat lines are Emerald 700 text, which reads like a link, and the top two leaderboard rows are tinted green. Fixed 23 Dec for the repeat lines: Grey. The leaderboard's tint is written in the spec as Recommended, so it needs your say. | Schedule, Home, a student | Brand rule 3; R-29 | 04-schedule-week-390, 03e-home-390-s400 |

## What passed

- No em dashes, invented numbers, made-up reviews or claims. Every figure is from the sample data.
- Primary buttons are Ink on Emerald 500 everywhere checked. Text colour pairings pass, including
  Grey on Paper (5.31 to 1) and Emerald 400 on Ink (9.84 to 1).
- A booked hour is a "lesson" in every screen seen.
- Empty, loading and failed states exist on every list tried: failed lists say what failed with
  "Try again", and empty ones say what fills them ("No one right now. Students who haven't booked
  in 30 days ... show here").
- At 390px nothing scrolls sideways at normal text size, and "New lesson" scrolls clear of the
  end of each list.
- On the computer, the cards, links, chart switch and dropdowns that took focus showed the Emerald
  700 ring.
- The Schedule fixes from audit 002 hold (the four filters fit, the holiday row's edge is whole).

## What I would fix first

Fixed 20 Dec 2026 by the build loop: 4 (the off switch is a Paper 2 track with a Grey edge and a
Grey thumb) and 5 (text boxes have a Grey edge and Grey example text), in the app's theme.
Fixed 20 Dec 2026: 1's "Decli / ne", on a lesson and in Requests; the two answers go one under another at
large text.

Fixed 23 Dec 2026: 8, 10, 12, 16, 18, 21, 22, 24, the repeat lines of 25, and the rest of 1. 9 and 11 were
fixed before then. Still open, each waiting for your say: 13, 14, 17, 20 and the leaderboard's tint in 25.

1 to 5: they stop a coach reading or using a screen. Then 9 to 12, which are small word and layout
changes. 14 and 17 need one answer from you first.
