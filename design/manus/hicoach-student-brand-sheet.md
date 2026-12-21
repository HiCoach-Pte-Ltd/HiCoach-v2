# HiCoach brand sheet for the student side

For an outside designer or design tool that draws student and parent screens. It is a short copy of
`docs/brand.md` as it stood on 21 Dec 2026. Where the two differ, `docs/brand.md` is right.

The older "HiCoach Brand Deck.pdf" (v1.0, 2 Dec 2026, on Google Drive) differs from this sheet in five
places. This sheet is the current one:

| The v1.0 deck says | Current rule |
| --- | --- |
| "session" | "lesson" |
| White text on the green button | Ink text on Emerald 500 |
| Line icons at 1.8px (Lucide style) | Material Symbols Rounded |
| "First session free" on the sample card | Left out. HiCoach has no such offer |
| "Find better coaches. Train smarter." as the promise | Student line: "Verified coaches. Seamless booking." |

## What HiCoach is

HiCoach is a Singapore marketplace for sports coaching. Tennis is the only sport at launch. Students
and parents find a coach, book lessons, buy packages of lesson hours and pay. Coaches run their
lessons, students and payouts in the same app.

To students and parents the brand is welcoming and trustworthy. It is never childish, loud or
"sporty" in a generic way.

## Logo

One mark, coloured in code. Never stretch it, rotate it, recolour it or add effects.

```svg
<svg viewBox="0 0 100 100"><g fill="currentColor"><rect x="22" y="30" width="15.5" height="50" rx="4.5"/><rect x="62.5" y="20" width="15.5" height="60" rx="4.5"/><path d="M22 60 L78 49 L78 60.5 L22 71.5 Z"/></g></svg>
```

- On light backgrounds the mark is Emerald 500 and the wordmark is Ink.
- On Ink the mark and the wordmark are white.
- The wordmark is "HiCoach" in Sora 700 with letter-spacing of -0.03em.
- Keep clear space around the mark at least as tall as its bar.

## Colours

| Name | Hex | Use |
| --- | --- | --- |
| Emerald 50 | #EBFEF4 | Tinted backgrounds, picked rows |
| Emerald 100 | #CFFCE3 | Chips, tinted backgrounds |
| Emerald 200 | #A4F6CC | Progress tracks |
| Emerald 400 | #26D58C | Accent text on dark |
| Emerald 500 | #09C07A | The logo, the primary button fill, the verified seal |
| Emerald 600 | #009C63 | Pressed state |
| Emerald 700 | #007D53 | Green text and links on light backgrounds |
| Emerald 800 | #026343 | Text on green tints |
| Ink | #0B1311 | Main text, dark areas |
| Ink 2 | #13201C | Cards on dark |
| Paper | #F6FAF8 | Cards and sheets |
| Paper 2 | #EEF3F0 | Page background behind cards, secondary buttons |
| Line | #DDE6E1 | 1px card borders |
| Grey | #5D6B65 | Secondary text, the border of boxes to type in |
| Grey 2 | #8A978F | Disabled text only |
| Grey on dark | #A9B6AF | Secondary text on Ink |
| Gold | #C6A86A | Rare premium cues, never text on light |
| Danger | #B5443F | Errors, money lost |
| Amber soft | #FFF1CC | Fill of a card that needs the person's answer |
| Amber | #B86E00 | Its border and icon |
| Amber deep | #6E3E00 | Its text |

Rules:

- Green means "now" or "yes": the next lesson, the picked day, the picked time. It is never decoration.
- Green text on a light background is Emerald 700, never Emerald 500.
- Amber is only for something the person must answer.
- No gradients, glows or neon. There is no pure white and no pure black.
- Never show a state by colour alone. Add a word, a tick or an icon.

## Type

Sora for titles, numbers and prices. Plus Jakarta Sans for everything else. Both are on Google Fonts.

| Style | Font | Size / line | Weight | Use |
| --- | --- | --- | --- | --- |
| display | Sora | 34 / 40 | 700 | First-run and empty screens |
| title1 | Sora | 26 / 32 | 700 | Screen titles |
| title2 | Sora | 20 / 26 | 600 | Section and card titles |
| price | Sora | 18 / 24 | 700 | Prices, ratings, counts |
| body | Plus Jakarta Sans | 16 / 24 | 400 | Paragraphs |
| bodyStrong | Plus Jakarta Sans | 16 / 24 | 600 | Buttons, emphasis |
| label | Plus Jakarta Sans | 14 / 20 | 500 | Form labels, list details |
| labelStrong | Plus Jakarta Sans | 14 / 20 | 600 | Section and status labels |
| caption | Plus Jakarta Sans | 12 / 16 | 500 | Times, helper text |

- Nothing is smaller than 12px.
- No capital-letter labels with wide spacing. Labels are sentence case.
- Text must be able to grow with the phone's text size. Let boxes grow with it.

## Shape and spacing

- Corner radius: 10px for small chips, 13px for buttons and inputs, 18 to 22px for cards and sheets,
  100px for pills.
- Cards are Paper with a 1px Line border. Use a shadow only on a raised card:
  `0 14px 30px -20px rgba(0,0,0,.25)`.
- Spacing steps: 4, 8, 12, 16, 20, 24, 32, 40. Screen margins are 20px.
- Every button and tappable row is at least 44px tall.

## The dark band

Each full screen has one dark area: an Ink band at the top that holds the screen's most important
thing, not only a title. The page under it is Paper 2 and the cards on it are Paper. On the band,
main text is Paper, secondary text is Grey on dark and accents are Emerald 400. A sheet that slides
up has no band. Joshua kept the band for the new student screens on 21 Dec 2026.

## Icons

Material Symbols Rounded, outlined, never filled. Weight about 360, 24px. Use an icon only where it
plainly means the thing beside it.

## Components

| Component | How it looks |
| --- | --- |
| Primary button | Emerald 500 fill, Ink text 18px semibold, radius 13px. Never white text |
| Secondary button | Paper 2 fill, 1px Line border, Ink semibold text, radius 13px |
| Small "Book" pill | Emerald 500 fill, Ink text 13px semibold, radius 100px, tap area at least 44px |
| Verified badge | A 26px Emerald 500 circle with a tick, then the words "Verified Coach" |
| Coach card | Paper, 1px Line border, radius 18 to 22px. Photo, name, badge, rating, sport and hourly rate |
| Picked chip | Emerald 50 fill, Emerald 700 border and a tick |

One primary button per screen. Pressed is Emerald 600. Disabled is Paper 2 with Grey text.

## Photos

Real people mid-lesson in natural light, with muted colours. No posed stock smiles. A person without
a photo shows their initial on Emerald 100.

## Words

- One name for each thing: coach, student, lesson, package, booking. A booked hour is always a
  "lesson", never a "session" or a "class". A "group class" is the only use of "class".
- Sentence case for buttons, titles and labels. No exclamation marks.
- Plain and short: "Book a lesson", not "Smash your goals today".
- Show the fact, not an adjective: the sport, the hourly rate, the rating.
- Errors are calm and say the next step: "Payment didn't go through. Try another card."
- No empty dead ends. An empty screen shows the next useful fact or one action.
- Money is Singapore dollars, written "S$80". Times are Singapore time, written "Sat 12 Dec, 9:00 am".
- Student-side tagline: "Verified coaches. Seamless booking."
