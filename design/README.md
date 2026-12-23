# HiCoach app design

The app's screens, drawn before they are built. The student and parent screens are in
`design/student/` (see "The student screens"). Area 1 (coach core) is done: every screen a
coach uses each week, at iPhone size (390 × 844), plus four journeys you can click through.

## What is where

- `design/system/project/` is the **HiCoach Design System**: colours, type, spacing and the
  components (buttons, lesson card, status chip, bottom sheet and so on), each with a README and a
  preview. Published as https://claude.ai/artifact/Wt7V7WFQELdyeddMNE7CZ2.
- `design/canvas/project/` is the **area 1 canvas**: one `*.dc.html` file per screen (an
  "artboard"), `canvas.json` (where each screen sits and the row titles), and `img/people/` (the
  cast's photos). Published as https://claude.ai/artifact/Y3sxKFgBNy7ApATXUyVBPU.
  `Main.dc.html` is the overview page and the way into the journeys.
- `design/canvas/project/ds/hicoach/` is a copy of the design system that the screens use. Do not
  edit it: change `design/system/project/` and run `python3 design/build_ds_copy.py`.
- `design/test_design.py` checks the design system; `design/test_canvas.py` checks the canvas
  (layout, links, copy rules, colours only from the system, and that the sample world agrees with
  itself). Run both from the repo root:

  ```
  python3 -m unittest design/test_design.py design/test_canvas.py design/test_student.py
  ```

## The sample world

Every screen shows the same week, so the screens agree with each other.

- Now is **Sat 12 Dec 2026, about 8:45 am**, on every board. So Marcus Tan's 9:00 am lesson today
  is still Confirmed, James Wong's late cancellation happened at 8:30 am, Priya Lim's Sun 13 Dec,
  8:00 am lesson is under 24 hours away, and a withdrawal made by 11:59 pm tonight is paid on
  Sun 13 Dec. The one exception is the short-notice holiday variant, which says it is set on
  Sun 13 Dec, 8:00 pm (so Ravi Nair's Mon 7:00 pm lesson is "tomorrow").
- The coach is **Daniel Reyes**, S$80 an hour.
- His weekly hours (from the "Weekly hours" setup screen): Mon 7:00 am – 10:00 am and
  5:00 pm – 9:00 pm; Tue 5:00 pm – 9:00 pm; Wed 7:00 am – 10:00 am and 5:00 pm – 9:00 pm;
  Thu 5:00 pm – 9:00 pm; Fri day off; Sat 7:00 am – 12:00 pm and 4:00 pm – 7:00 pm;
  Sun 7:00 am – 11:00 am.
- **Every sample lesson, slot, proposed time and busy block sits inside those hours.** The tests
  check every board that shows one (deadlines such as "by 7:00 am" and "cancelled at" times are not
  lesson times); keep it true when you add a screen.
- The cast, people from the website with their photos: Marcus Tan, Lisa Moh (books for her
  daughter Chloe, every Sat 11:00 am, paid from Lisa's package), Priya Lim, James Wu, Sarah Koh,
  Alex Tan, James Wong, Ravi Nair (every Mon) and Sarah Chen (every Thu). Places are Singapore
  courts: Farrer Park Tennis Centre, Kallang Tennis Centre, and condo courts in East Coast, Novena,
  Bukit Timah and Tiong Bahru.
- Four requests wait for Daniel. James Wu and Priya Lim both ask for Tue 15 Dec, 6:00 pm, so
  Requests shows them as one stack of cards with James, who asked first, in front (Joshua,
  11 Dec 2026). Sarah Koh asks for every Wed, and Alex Tan asks to move his Sun 13 Dec lesson.
  Requests-priya is the same screen after a tap on Priya's name; Requests-accept-sheet is the question
  asked before James is accepted. Ticking "Don't ask me again" adds a line under it, which isn't drawn.
  The lines on the cards ("New student", "Earns the same as Priya", "You earn S$76.12") are the
  backend's, from `docs/api/examples/coach_requests.json`.
- Daniel's holiday is **Thu 24 – Sun 27 Dec**; Chloe's series resumes Sat 2 Jan.
- Tennis only, for now.

## The student screens

Drawn 11 Dec 2026 (piece A1 of `docs/superpowers/plans/2026-12-11-student-app.md`), waiting for Joshua
to agree them. Twenty-one screens in `design/student/project/`, published as
https://claude.ai/artifact/DjJfJcMLj1xogPEHFWybQg. `design/test_student.py` checks them.

- They follow the **built** coach app, which has moved on since area 1 was drawn: Material Symbols
  icons, a dark band at the top, a coloured time block on each lesson, and amber for "this needs your
  answer". `student.css` holds those parts; everything else comes from the design system.
- Amber is the app's own (`hicoach_colors.dart`) and isn't in the design system yet, so `student.css`
  defines it.
- The words started as the website's (`backend/app/services/student/`) and were cut on 11 Dec 2026, when
  Joshua found the screens crowded. The rules are the same; the sentences are shorter.
- The same sample Saturday, as Lisa Moh sees it. Two things happen only here: Daniel asked to move
  Chloe's Sat 19 Dec lesson to Mon 14 Dec, 5:00 pm, and Lisa asked for a lesson of her own on Wed
  16 Dec, 7:30 pm, for 1 h. That day Daniel isn't free 8:00 to 9:00 am or 6:00 to 7:00 pm.
- Airwallex's own card screen isn't drawn: Airwallex designs it.

## The four journeys

To click through, open Main on the canvas (`Main.dc.html`), or a journey's first screen, and tap
the button a coach would tap. Each journey card on Main starts at its first screen.

1. **New coach: first invite.** Sign in → setup path → choose what to send → add students → tap
   "Send on WhatsApp" for Marcus Tan, which opens his WhatsApp chat with the ready message (WhatsApp
   itself is not drawn) → back in HiCoach, Marcus is marked "Sent on WhatsApp" and each other
   student is one tap away.
2. **Lock in a lesson on WhatsApp.** New lesson → share the link → waiting for Lisa Moh → confirmed.
3. **Reschedule a series lesson.** Chloe's lesson details → "This lesson only" → pick Sun 13 Dec,
   9:00 am → request sent (Sat 12 Dec, 11:00 am stands until Lisa answers) → Lisa accepted, the
   lesson moved, in both Google Calendars, with its reserved credit; the series carries on Sat 19 Dec.
4. **Holiday.** Pick the dates → review the lessons it cancels and who is told → done.

Where a step waits for the other person (Lisa confirming the link in journey 2, Lisa accepting the
new time in journey 3), **tap the waiting lesson card** to move on. That is a prototype shortcut
only: in the app the screen changes when the other person answers, and the card is not a button.

## How to publish

The controller (the Claude session running the design work) publishes, not the people editing files:

1. If the design system changed, publish `design/system/project` to the Design System artifact
   first, then run `python3 design/build_ds_copy.py` so the canvas's copy matches.
2. Publish the changed canvas files to the canvas artifact with root `design/canvas/project`
   (the changed `*.dc.html` files, `canvas.json`, and any new images).
3. Run the tests before and after.

## How Claude Code uses this when building the Flutter app

- Read the screen's artboard (`design/canvas/project/<Screen>.dc.html`) for layout, order and the
  exact words.
- Take values (colours, type, spacing, radius) from `docs/brand.md` and
  `design/system/project/tokens.json`, never from the artboard's markup.
- Read the component READMEs in `design/system/project/components/<Name>/README.md` for behaviour
  and states.
- The business outcomes on the screens (what a student is charged, credits returned, penalty
  points, payout amounts, whether a time is free) come from the backend
  (`backend/app/services/`). The app shows what the API returns and never works these out itself.
  The outcome sentences on the screens ("Priya isn't charged. The S$80 hold on her card is
  released.") come from the backend's result too; whether the API sends them as ready text or as
  fields the app puts into fixed wording is decided when the API is designed.
- Type: every text style on a screen is one of the nine brand styles (the type classes `title1`,
  `label`, `caption` and so on in `tokens.json`) or comes from a component. Screens set no font
  sizes of their own, and nothing is smaller than the 12px caption; the tests check this.
- The sample people, dates and amounts are sample data, not copy to hard-code.

## Decided by Joshua (5 Dec 2026)

These were open questions; the answers are in `docs/requirements.md`.

1. Link addresses ("Link addresses"): the booking page stays readable, `hicoach.app/daniel-reyes`.
   A lesson or package link is private: `hicoach.app/l/` or `hicoach.app/p/` plus a random
   10-character code in two groups of five, for example `hicoach.app/l/K7QM4-XP2RD`, with nothing
   personal in the address. Link-share draws this format and a test checks it.
2. A booking or reschedule request the coach hasn't answered does not block its time.
3. A holiday set at short notice gives one penalty point for each lesson inside 24 hours.
4. On a short-notice holiday, a card-paid lesson is never charged and its student gets no credit
   hour; only reserved credits go back.
5. A screen mentions a calendar only when one is connected. "The lesson leaves your Google
   Calendar and Priya's" names only connected calendars and disappears when neither person has
   connected one. Daniel and the sample students are drawn as connected, so the lines show.

## Design calls made along the way (open to correction)

- Cards are Paper with a Line border; the brand has no white token.
- "Verified Coach" keeps its capital C, as brand.md writes it.
- Home has a dark Ink header.
- One primary button per screen. On Requests, the Accept buttons are secondary.
- The spec's example "Waiting for Mrs Lim to confirm" is drawn with the cast's name: "Waiting for
  Lisa Moh to confirm".
- The short-notice holiday outcome is drawn on its own variant board, because the sample holiday
  has no lesson within 24 hours.
- The controls the screens needed are in the design system now: Button's destructive and small
  variants, LessonActionBar, DayStrip, SlotChip, RadioRow and Switch, and the "Cancelled late"
  status chip. Two are still composed on their screens: the holiday date-range picker
  (Holiday-dates) and the four-week calendar grid (Schedule-week). They should join the system
  when a second screen needs them.
- Payouts are not automatic: Home shows the wallet balance, "Withdraw by 11:59 pm tonight to be
  paid Sun 13 Dec" and a Withdraw button (secondary). Withdrawing is area 3 and not drawn.
- Sending a package (1.7) is drawn only as the Package tab on the new lesson screen; the package
  flow is deferred to area 3 (coach business), with the wallet and withdrawals.
- In a day picker a day off (Friday) says "Day off" and can't be picked; in the schedule's day view
  the coach can still open it.
