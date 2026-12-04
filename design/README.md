# HiCoach app design

The app's screens, drawn before they are built. Area 1 (coach core) is done: every screen a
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
  python3 -m unittest design/test_design.py design/test_canvas.py
  ```

## The sample world

Every screen shows the same week, so the screens agree with each other.

- Today is **Sat 12 Dec 2026**. The coach is **Daniel Reyes**, S$80 an hour.
- His weekly hours (from the "Weekly hours" setup screen): Mon 7:00 am – 10:00 am and
  5:00 pm – 9:00 pm; Tue 5:00 pm – 9:00 pm; Wed 7:00 am – 10:00 am and 5:00 pm – 9:00 pm;
  Thu 5:00 pm – 9:00 pm; Fri day off; Sat 7:00 am – 12:00 pm and 4:00 pm – 7:00 pm;
  Sun 7:00 am – 11:00 am.
- **Every sample lesson time sits inside those hours.** The tests check this; keep it true when you
  add a screen.
- The cast, people from the website with their photos: Marcus Tan, Lisa Moh (books for her
  daughter Chloe, every Sat 11:00 am, paid from Lisa's package), Priya Lim, James Wu, Sarah Koh,
  Alex Tan, Ravi Nair (every Mon) and Sarah Chen (every Thu). Places are Singapore courts
  (Farrer Park, Kallang, condo courts in East Coast, Novena and Bukit Timah).
- Daniel's holiday is **Thu 24 – Sun 27 Dec**; Chloe's series resumes Sat 2 Jan.
- Tennis only, for now.

## The four journeys

Open the canvas, press Play on `Main.dc.html` (or on a journey's first screen) and tap the button a
coach would tap. Each journey card on Main starts at its first screen.

1. **New coach: first invite.** Sign in → setup path → choose what to send → add students →
   share on WhatsApp.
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
- The sample people, dates and amounts are sample data, not copy to hard-code.

## Open questions for Joshua

1. The lesson link's address format: the screens use a sample, `hicoach.app/daniel-reyes/16-dec`.
2. Does a booking request that has not been answered yet block its time for other students?
   (Drawn as not blocking.)
3. When a coach sets a holiday at short notice, is it one penalty point for the holiday, or one for
   each lesson inside 24 hours? (Drawn with only one such lesson, so both readings fit.)
4. On a short-notice holiday, a card-paid lesson is not charged. Does that student also get a
   credit hour? (No card-paid lesson is drawn inside 24 hours.)
5. If the coach has not connected Google Calendar, what replaces the "removed from Google Calendar"
   lines on the holiday screens?

## Design calls made along the way (open to correction)

- Cards are Paper with a Line border; the brand has no white token.
- "Verified Coach" keeps its capital C, as brand.md writes it.
- Home has a dark Ink header.
- One primary button per screen. On Requests, the Accept buttons are secondary.
- The spec's example "Waiting for Mrs Lim to confirm" is drawn with the cast's name: "Waiting for
  Lisa Moh to confirm".
- The short-notice holiday outcome is drawn on its own variant board, because the sample holiday
  has no lesson within 24 hours.
- Some controls the design system does not have yet are composed inline on the screens: the
  destructive button, radio rows, the switch, time-slot chips, the day strip, the date-range picker
  and the calendar grid. They should be added to the design system later.
