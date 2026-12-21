# Audit 005: the admin panel

21 Dec 2026. Checked against the anti-slop design rules (`.claude/skills/antislop`, with the UI,
human and mobile-layout parts) and `docs/brand.md`. The build loop fixes what plainly breaks a rule
(numbers marked "Fixed"); the rest waits for Joshua to pick.

## What was checked, and how

Every page in the admin bar: Chats (each tab), Chat log, Reviews, Coaches, Students, Lessons,
Response times, Sports, Banners, Payouts, Unpaid, Disputes and Staff.

- **Run for real:** the backend on its own database with the sample world and sample week loaded,
  signed in as a made-up staff member. The admin panel signs in with Google only, so Google's token
  check was stubbed in a scratch file that is not in the repo. Each page photographed at 390 and
  1280 wide; Banners, Coaches and Payouts also at 1024 and 1700. Each was checked for sideways
  scrolling.
- **Not run:** a screen reader, the keyboard, a real Google sign-in, sending a payout (this machine
  has no Airwallex keys), and the inner pages (a coach, a student, a lesson). With the sample week
  most lists were empty or short.

The photos are on the build machine, in the session's scratch folder `sa/`, named `adm-<page>-<width>`.

## Findings

| # | What | Where | Rule |
| --- | --- | --- | --- |
| 1 | **The top bar took three lines on a 1280 screen** (216px of a 800px window): the 14 links wrapped with "Staff" alone on the second line, and the email and Sign out took a third. Fixed 21 Dec: who is signed in sits on the logo's line at the right and the links have one line of their own under it (121px at 1280 and 1700; two lines of links at 1024). The links are 8px apart inside rather than 12px. | Every page | Spacing |
| 2 | **On a phone the Banners page scrolled sideways by 34px**: the image picker was wider than the screen. Fixed 21 Dec: it stays inside the page. | Banners | R-03 |
| 3 | Text sizes are in pixels, so a larger default text size set in the browser does nothing; zooming works. Already with Joshua as finding 22 of the 9 Dec student pages audit; the admin panel and the website are the same. | Every page | Text that cannot zoom |

Held up well: the tab strips and tables on a phone (fixed 16 Dec), the empty lists (each says what
would be there, such as "Every student has had a reply within 24 hours."), the Payouts warning that
this site has no Airwallex keys, and the Admin label in Gold, which keeps the panel from looking like
the coach's pages.
