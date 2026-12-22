# Audit 006: hicoach.app, a second look

21 Dec 2026. A re-check of hicoach.app's student pages (first audited 9 Dec,
`2026-12-09-student-pages-design-audit.md`) and a first look at the website's pages, against the
anti-slop design rules and `docs/brand.md`. Nothing here plainly breaks a rule, so nothing was changed;
the two findings wait for Joshua.

**Checked again on 23 Dec 2026:** finding 1 still holds. Finding 2 is the website's and wasn't looked at.

## What was checked, and how

- **Student pages, run for real** on the backend with the sample world and sample week, signed in as
  Lisa: Home, Lessons, History, Messages, a chat, Account, Your children, Holidays, Find a coach and
  booking Daniel. Each photographed at 390 and 1280 wide, and at 320 (the width a 640px window has at
  200% zoom). None scrolls sideways at any of the three.
- **Website, run for real** from `website/public` on a local server: the home page, About, Roadmap,
  Investors, Support, Privacy, Terms, Get the app, Sign in and the 404 page, at 390 and 1280. None
  scrolls sideways. The home page's phone tours were also scrolled through at 390, with and without
  reduced motion; every screen loads.
- **Not run:** a screen reader, the keyboard, the browser's own text-size setting (the pages set text
  in pixels, finding 22 of 9 Dec, still with Joshua), real phones, Google and Apple sign-in.

The photos are on the build machine, in the session's scratch folder `sa/`, named `web-<page>-<width>`
and `site-<page>-<width>`.

## Findings

| # | What | Where | Rule |
| --- | --- | --- | --- |
| 1 | At 320 wide the booking page's length switch reads "1 h 30" over "min". No word is split, but the length is. | hicoach.app/<coach> | – (taste) |
| 2 | **The website's app screens are the Screen Specs mockup, not the app.** The booking screen in the home page's tour says "Set your own rate for this session", "Review & confirm", "1.5h" and uses capital-letter labels, where the built app says "lesson", "1 h 30 min" and uses sentence case. `docs/brand.md` asks for "lesson" in UI copy. | hicoach.app home page | Copy; R-38 (the screens look real) |

Held up well: the student pages' cards, the bottom tab bar on a phone and the top bar on a computer;
the website's header menus, its footer at both widths and the Sign in page's two ways in.
