# Audit 004: the student and parent app

20 Dec 2026. Checked against the anti-slop design rules (`.claude/skills/antislop`, with the UI,
human and mobile-layout parts) and `docs/brand.md`. The build loop fixes what plainly breaks a rule
(numbers marked "Fixed"); the rest waits for Joshua to pick.

## What was checked, and how

The student side of the app, signed in as Lisa (a parent, child Chloe): the WhatsApp number step,
Home, Lessons (Coming up and History), a lesson, Messages, Account, Find a coach, booking Daniel,
Your packages, Your children, Holidays, Google Calendar, Notifications, Your card and the
notifications list.

- **Run for real:** the app built for the browser (`flutter build web`) against the backend on its
  own database with the sample world and sample week loaded. Today in the app was Mon 21 Dec 2026.
  Every screen above photographed at phone size (390 by 844); Home, Find a coach, booking and Account
  at computer size (1280 by 800).
- **Large text:** Home, Lessons, a lesson, Find a coach, booking, Account, Messages, Your children,
  Your packages and Holidays with the page's text at 200%, which the app follows.
- **Measured:** words split across lines, by widget tests at 390 and 320 wide with the app's fonts.
- **Not run:** a screen reader, the keyboard, slowed or cut-off loading, real phones, the card form
  (the browser build says cards can't be added there), Google and Apple sign-in, a lesson link, a
  package link and a group class. Coach photos did not load (this machine can't reach hicoach.app),
  so coaches show their initial.

The photos are on the build machine, in the session's scratch folder `sa/`, named by screen.

## Findings

| # | What | Where | Rule |
| --- | --- | --- | --- |
| 1 | **With large text, words break in the middle.** At 200% a lesson card reads "11:00 / am" and "Sat 26 / Dec" in its narrow time column; the booking calendar reads "Mo / n", "We / d" and "2 / 2"; the holiday calendar "Mo / n" and, 320 wide, "2 / 0" and "Decem / ber"; a coach's tag "Kid- / Friendly". Fixed 20 Dec: the time goes above the lesson on one line, and a day's name and number, the month and a tag are drawn smaller rather than split, as on the coach side. | Home, Lessons, booking, Holidays | R-03 |
| 2 | **With large text, Find a coach cuts words off.** The area box reads "Anywhere in" with the rest of "Anywhere in Singapore" gone, and the "Coaches / Group classes" switch runs past the screen's edge. Fixed 21 Dec: the area picked is drawn on one line, smaller if need be, and rows in the list grow with the text; the switch was cut by the bottom of the photo, not the side (its words already shrink to fit). | Find a coach | R-03 |
| 3 | **Your packages, empty, is a dead end**: "You have no packages or credit yet." with no next step. A package is bought from a coach's link, so the step could be "Ask your coach for a package link" or a way to their booking page. Fixed 23 Dec: it opens the packages of each of their coaches who has some on offer, else booking their coach, and for someone with no coach, Find a coach. | Your packages | Empty states |
| 4 | **Your card in the browser** says "Cards can't be added here yet." and nothing else; hicoach.app's card page could be linked. Checked 23 Dec, not changed: this shows only while payments are off, when hicoach.app has no card page either. With payments on, the browser build links to hicoach.app's card page. | Your card | Empty states |
| 5 | **Two kinds of back control**: a chevron (‹) on the inner screens, an arrow (←) on "Sign in with email". | Sign in, inner screens | Consistency |
| 6 | **The notifications list has its own header**: a light bar with the title beside the back control, where the other inner screens use the Ink band with the title under it. | Notifications | Consistency |
| 7 | On a computer the student app stays a phone-width column in the middle of the page. Noted only: the student side on a computer is hicoach.app's own pages. | All | – |

Held up well: the tab bar at 200%, the lesson page at 200% (its third button goes to a row of its
own, words whole), Account, History, the Google Calendar page and the holiday form's own words.

## What the build loop did

Fixed 20 Dec 2026: 1. Fixed 21 Dec 2026: 2. Fixed 23 Dec 2026: 3
(`docs/brand.md`, "No dead ends"). 4 shows only while payments are off (see its row).
5 and 6 are matters of taste, for Joshua to pick.
