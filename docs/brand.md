# HiCoach brand rules for developers

Source: "HiCoach App Brand Guidelines (Developer)" (Joshua Tan Kai Le, 2 Dec 2026, coach-first
revision) and the HiCoach Brand Guidelines deck v2.0 (2026), both in the HiCoach project. The deck
is the why; this file is the how. When code and these rules disagree, fix one so they match;
never pick a value ad hoc in code.

## Positioning (deck v2.0)

HiCoach is a business tool for coaches. It helps them get in front of more clients, manage
students and lessons, get paid without chasing, get a real push notification for every lesson
request, keep their calendar in sync, get a nightly brief of the next day, and plan around their
own data. The student marketplace is how coaches get found and paid, not the headline. Every
screen and page serves that coach-first story; students and parents are still welcomed.

- What it is: a business tool for coaches (profile, students, lessons, payments, calendar sync,
  insights, nightly brief), with a marketplace that puts coaches in front of new clients.
- Who it serves: independent coaches first, across sports. Students and parents book, pay and
  follow their lessons through it.
- Brand promise: Coach more. Chase less.
- Personality: professional, smart, trustworthy, verified, seamless, coach-first and
  student-friendly.

## Decisions (2 Dec 2026)

- Primary buttons: **Ink text on Emerald 500** (7.92:1). Never white on Emerald 500 (2.38:1).
- One name for a booked hour in all UI copy: **lesson**. The other terms: coach, student,
  package, booking.
- The developer guidelines still say "session"; Joshua's decision ("lesson") wins until the
  guidelines doc is updated to match.
- Public copy may use the deck's claims as written, by Joshua's decision. Where the deck and
  `docs/requirements.md` differ, copy follows the spec (see "Copy that follows the spec" below).
  Sample coaches (Daniel Reyes, Sara Lin) are always labelled illustrative, never shown as real
  coaches with real ratings.
- Questions and calendars that open over a screen in the app are cards too: Paper, radiusLg, a title2 title
  (a calendar's date is title1). Dates in them read "Tue 22 Dec" and are typed day first (Recommended: Claude's
  choice, 22 Dec 2026).
- Cards (Decided, 5 Dec 2026): coach and lesson cards use Paper with a 1px Line border; there is
  no white colour token. "White" in the core components table means Paper.
- The verified badge reads **"Verified Coach"** with a capital C (Decided, 5 Dec 2026), the one
  exception to sentence case; its screen-reader label stays "Verified coach".
- Values the guidelines mark "proposed" (app type scale, spacing, minimum logo size, tap
  targets, danger colour) are used as written until Joshua signs them off or changes them.

## Design rules (Joshua, 9 Dec 2026)

Every screen and page is checked against the anti-slop skill (`.claude/skills/`, and "Design
work" in the root `CLAUDE.md`). The skill is a filter that removes generic AI-looking design; it
sets no colours, fonts or layouts. This file stays the direction, and the skill is applied on top
of it. Joshua chose to use it both ways: new and changed screens follow it as they are built, and
screens that already exist are audited one area at a time, with only the findings he picks fixed.

Where this file asked for something the skill flags, Joshua decided (9 Dec 2026):

- **Capital-letter labels are dropped.** The eyebrow style (12/16, weight 600, +0.08em,
  uppercase: "NEXT LESSON", "BOOKED") is gone from the app, the student pages, the admin panel and
  the mock-ups, as it already was from the website; none is added again. A status or section
  label is written in sentence case ("Next lesson", "Booked") in the `labelStrong` style: 14/20,
  weight 600, no tracking. Joshua chose this on 9 Dec 2026, over keeping the 12px size and over
  Ink for section names. Colour: Grey, or Emerald 700 when the label says something is done
  ("Booked", "Bought"). A label on a coloured fill keeps that fill's text colour, as before: Ink
  on Emerald 500 ("Next" on a lesson card, "Now" once it has started: Recommended, Claude's choice, 24 Dec 2026), Emerald 800 on Emerald 50 (an empty-state card).
  Admin table headings and the "Admin" tag follow the same rule.
- **Icons are Material Symbols Rounded, not Lucide.** The guidelines asked for Lucide-style line
  icons; the skill flags that set as a look many AI-made sites share. Joshua compared five styles
  drawn on the coach Home and lesson screens (Material icons as built, Lucide, Phosphor, Fluent and
  Material Symbols Rounded) and picked Material Symbols Rounded (9 Dec 2026; this closes Open
  decision 30 in `docs/requirements.md`). Why: it is the only one that has all 77 icons the app
  uses, tennis included, plus badminton, pickleball, swimming and golf for later sports; its
  rounded ends suit the rounded cards and buttons; its names match the Material icons built today
  one for one; and it is free to use (Apache 2.0). An icon still appears only where it clearly
  means the thing beside it; otherwise no icon. The swap is built (9 Dec 2026): a new icon in the
  coach app is a `Symbols.<name>_rounded` icon. Before it, Joshua picked (9 Dec 2026) which icons
  go rather than being redrawn: the icon on the empty cards (No messages yet, All caught up,
  Lessons you teach show here, No cancellations), the "i" before help lines, and the light bulb
  before the package suggestion. Drawings that meant the same thing were merged into one: one
  calendar for a date, one chat bubble, one "invite" person and one "confirmed" tick. The icons
  that carry two meanings stay as they are (no-entry: declined, block, can't; clock: a time,
  cancelled late; flag: report, last lesson of a package), because the words beside them say
  which.
- **The welcome ball rallies, then rests.** The tennis ball on the coach welcome screen plays its
  rally for about 5 seconds and then comes to rest, instead of looping for ever (this replaces the
  looping rally of 7 Dec 2026). It still holds still when motion is turned off.
- **Crowns on the students leaderboard** (Joshua, 9 Dec 2026: "crowns but different crowns for
  first second and third place (ranking by grandiose)", approved from a drawn preview). On the
  coach's Home, the 1st row wears a gold crown with five points, pearls and emerald jewels, the 2nd
  a lower silver crown with three points, the 3rd a lower bronze one, and the 4th and 5th an iron
  circlet ("for 4 and 5 i want there to be like iron circlets"). The crowns go by row even when
  students tie ("it should just be a gold silver bronze iron iron even if there are ties"); the tie
  is still said in words. The Emerald 50 row and the bolder amount are the first row's alone, also in
  a tie (Decided, Joshua, 23 Dec 2026). Silver, bronze and iron are colours for these crowns only (see the
  palette); each metal's edge measures at least 3:1 on Paper.
  The place is also said in words to screen readers, so it never rests on the crowns alone.
- **Boxes to type or pick in have a Grey edge** (audit 001 of the student pages, finding 1). A text
  box, dropdown or time chip on a Paper card with a Line border measures 1.21:1, and 3:1 is the
  least a control's edge needs. On the student pages their border is Grey (5.31:1 on Paper), and
  example text inside a box is Grey too, not Grey 2 (3.04:1). Cards keep the Line border. The
  app's boxes have the same Grey edge and Grey example text (coach screens audit, finding 5,
  fixed 20 Dec 2026), and a switch that is off is a Paper 2 track with a Grey edge and a Grey
  thumb, as on hicoach.app (finding 4). The app's start times and day tiles have it too, and its boxes
  are filled Paper (23 Dec 2026). So do its two- to four-way switches (Day / Week): Grey in the light, Grey 2 on
  Ink, as Line was 1.14:1 and Line on dark 1.34:1. A switch that is off while it saves keeps its Grey edge
  and still shows on or off (23 Dec 2026).
- **Small text on the student pages** (audit 001, finding 14; Recommended: Claude's choice, 23 Dec 2026).
  A sentence that stands on its own, such as what a card pays or what cancelling costs, is `label` size,
  14/20. The 12px `caption` is for the short help inside a field, times and dates.
- **The student pages look like the student side of the app** (Joshua, 12 Dec 2026: "The student
  page looks very ugly, and there is no navigation bars, everything looks messy and blotchy. I
  needs to follow the aesthetics and design principles of what we have been doing. It needs to be
  polished and aesthetic so people will want to use it"). The pages at hicoach.app/home and below
  use the app's four tabs (Home, Lessons, Messages, Account) with its icons, at the bottom of a
  phone and beside the logo on a wide screen, and the app's parts as drawn in `design/student`:
  the Ink band on Home, the agenda card with its time block, the rows, the switch, the chips and
  the empty card. They share one spacing scale and one button height (`web.css`). A page that has
  no drawing yet still sits in the same frame and uses the same parts.
- **Same-time requests fly off like flash cards** (Joshua, 11 Dec 2026). He asked for "a card
  swiping style where one is placed behind the other" with "a flash card style animation". It is
  the one larger motion in the coach app, above MOTION 1: the front card slides and turns off
  the side and fades in about 0.3 seconds while the next one grows into place. With reduced
  motion on, the card just changes. See "Booking a lesson" in `docs/requirements.md`.
- **Schedule rows are weighted by what the coach must do** (Joshua, 21 Dec 2026: "everything is so
  monotone", "the lesson cards need to have some accenting so that my eyes know where to focus
  based on priority"). In the week list a row has one of four weights, and most rows have none:
  Amber soft fill with Amber deep small words for a lesson that waits for the coach's answer
  (Requested, Reschedule requested); Emerald 50 fill for a booked lesson that is today; no fill
  for a lesson booked for another day; no fill and Grey words for one that is over (completed,
  cancelled, expired, declined, stopped by weather). The Completed chip is green (Paper fill, Emerald 700
  border and text) because it says something is done; Stopped by weather keeps the grey chip.
  The weight is a fill across the whole row, never a stripe down one side. Which rows get which
  weight is Recommended: Claude's choice, 21 Dec 2026.

The skill's three dials, which say how bold a screen should be (Recommended, read from "The app's
look" below; Joshua has not been asked): ENERGY 2 (balanced: one Ink band and large numbers, not
loud), RHYTHM 2 (consistent screens with a few deliberate breaks), MOTION 1 (small motion only).
The admin panel: ENERGY 1, RHYTHM 1, MOTION 1.

## Logo

One SVG, coloured in code (`fill="currentColor"`); never ship recoloured PNGs.

```svg
<svg viewBox="0 0 100 100"><g fill="currentColor"><rect x="22" y="30" width="15.5" height="50" rx="4.5"/><rect x="62.5" y="20" width="15.5" height="60" rx="4.5"/><path d="M22 60 L78 49 L78 60.5 L22 71.5 Z"/></g></svg>
```

| Version | Mark colour | Background | Where |
| --- | --- | --- | --- |
| Primary lockup | Emerald 500 | White / Paper | App bar, splash, web header |
| Reversed | White | Ink | Dark screens, marketing |
| Monochrome | Ink | White / Paper | Receipts, invoices, one-colour print |
| App icon | White | Gradient Emerald 400 → 600 → 700 (150°) | Launcher, favicon |
| Avatar | White on Emerald, or Emerald on white with 1px Line border | Circle | Social profiles, default avatars |

- Wordmark: "HiCoach" in Sora 700, letter-spacing −0.03em; Ink on light, Paper on dark.
- Mark-to-wordmark gap ≈ 0.4 × wordmark size. Clear space ≥ the bar's height on all sides.
- In the app icon the mark is ~54% of the icon width; icon radius 24/96 (iOS: square 1024px, the OS masks it).
- Minimum size (proposed): mark 16px; full lockup 24px tall.
- Never stretch, recolour outside the table, rotate, add effects or crowd the mark. No tennis balls or sports clip-art as the logo.

## Colour tokens

Define once (Flutter `ThemeExtension`, CSS custom properties) and reference tokens, never hex, in widgets and views.

| Token | Hex | Role |
| --- | --- | --- |
| emerald50 | #EBFEF4 | Tinted backgrounds, selected rows |
| emerald100 | #CFFCE3 | Tinted backgrounds, chips |
| emerald200 | #A4F6CC | Tinted backgrounds, progress tracks |
| emerald300 | #69ECB1 | Illustration, charts |
| emerald400 | #26D58C | Accent text on dark, icon gradient start |
| emerald500 | #09C07A | Primary: logo, primary button fill, verified seal |
| emerald600 | #009C63 | Pressed state, icon gradient |
| emerald700 | #007D53 | Emerald text and links on light backgrounds |
| emerald800 | #026343 | Text on emerald tints |
| emerald900 | #035138 | Dark accents |
| emerald950 | #002E21 | Deepest emerald surfaces |
| ink | #0B1311 | Primary text, dark surfaces |
| ink2 | #13201C | Cards on dark |
| paper | #F6FAF8 | Cards and sheets in the app; website background |
| paper2 | #EEF3F0 | App page background (behind cards), surface grey, secondary buttons |
| line | #DDE6E1 | Hairline borders (light) |
| lineDark | #1F2F2A | Hairline borders (dark) |
| grey | #5D6B65 | Secondary text |
| grey2 | #8A978F | Placeholder / disabled text only |
| gold | #C6A86A | Premium cues only |
| goldSoft | #E7D9BB | Premium tint backgrounds |
| goldDeep | #9C7E42 | Edge of the gold crown only (3.64:1 on Paper) |
| silver | #C9CFD3 | Fill of the silver crown only |
| silverDeep | #808A90 | Edge of the silver crown only (3.35:1 on Paper) |
| bronze | #C88A55 | Fill of the bronze crown only |
| bronzeDeep | #8E5A32 | Edge of the bronze crown only (5.45:1 on Paper) |
| bronzeSoft | #E9C9A6 | The bronze crown's pearl only |
| iron | #7A858B | Fill of the iron circlet only (3.59:1 on Paper) |
| ironDeep | #4E585D | Edge of the iron circlet only (6.93:1 on Paper) |

Semantic (proposed): success = emerald700, danger = #B5443F; info not chosen yet.

Money lost and nothing lost (Joshua, 11 Dec 2026, for "Students away"): money a coach loses is shown in red, and nothing lost reads as good news, in green with a tick. The values are Recommended.

| Token | Hex | Role | Measured |
| --- | --- | --- | --- |
| danger | #B5443F | An amount lost on Paper; the fill where more is lost | 5.16:1 on Paper, and for Paper on it |
| dangerSoft | #F6D5D1 | The fill of a day or week that loses money | |
| dangerDeep | #7E2723 | Its text | 6.98:1 on dangerSoft |
| dangerOnDark | #F29A92 | An amount lost on Ink | 8.80:1 on Ink |
| emerald100 | #CFFCE3 | The fill of a day or week that loses nothing, with emerald800 text | 6.51:1 |

Amber, for "this needs your answer" (Joshua asked for it on 9 Dec 2026, for a reschedule request the coach has to answer; the values are Recommended). It is used only where the coach must act, never as decoration, so it keeps its meaning. A new booking request's "Requested" chip is amber too, as a request to move a lesson is (Decided, Joshua, 23 Dec 2026; it was Ink). It is a clear orange-amber so it is never mistaken for Gold.

| Token | Hex | Role | Measured |
| --- | --- | --- | --- |
| amberSoft | #FFF1CC | Fill of a chip or card that needs an answer | |
| amber | #B86E00 | Its border and icon | 3.55:1 on amberSoft |
| amberDeep | #6E3E00 | Its text | 7.95:1 on amberSoft |

Added while building the website (not in the guidelines; need Joshua's sign-off):

| Token | Hex | Role | Why |
| --- | --- | --- | --- |
| greyOnDark | #A9B6AF | Secondary text on Ink and Ink 2 | Grey (#5D6B65) is too dark on Ink; this measures 8.96:1 on Ink, 7.99:1 on Ink 2 |
| goldTint | #FBF7EE | Background of notices with a Gold border | Ink text on it measures 17.61:1 |
Gradients, glows and neon are out (the app icon gradient is the one exception). Gold sparingly.

## Typography

Sora (600–800, tight tracking) for titles, numbers and short statements; Plus Jakarta Sans
(400–600) for body, labels and UI. Numbers (prices, ratings, stats) use Sora. Flutter bundles
the font files (no runtime `google_fonts`); the web self-hosts woff2 with `font-display: swap`.

App scale (proposed, logical px):

| Style | Font | Size / line | Weight | Tracking | Use |
| --- | --- | --- | --- | --- | --- |
| display | Sora | 34 / 40 | 700 | −0.03em | Onboarding, empty states |
| title1 | Sora | 26 / 32 | 700 | −0.02em | Screen titles |
| title2 | Sora | 20 / 26 | 600 | −0.01em | Section and card titles |
| price | Sora | 18 / 24 | 700 | 0 | Prices, ratings, stats |
| body | Plus Jakarta Sans | 16 / 24 | 400 | 0 | Paragraphs |
| bodyStrong | Plus Jakarta Sans | 16 / 24 | 600 | 0 | Buttons, emphasis |
| label | Plus Jakarta Sans | 14 / 20 | 500 | 0 | Form labels, list meta |
| labelStrong | Plus Jakarta Sans | 14 / 20 | 600 | 0 | Section and status labels, in sentence case (replaced the uppercase eyebrow on 9 Dec 2026; see "Design rules") |
| caption | Plus Jakarta Sans | 12 / 16 | 500 | +0.01em | Timestamps, helper text |

Support system text scaling; don't clamp text, let containers grow. On the student pages the sizes are written
in px as above and sent as rem, so they follow the browser's text size. The one exception is the four tabs on a
phone, whose words grow only as far as all four fit (Recommended: Claude's choice, 23 Dec 2026), also when the
phone itself draws text larger. On a narrow screen with large text the edges shrink from 20 to 12px and what stands
side by side is stacked (`web_large_text.css`; Recommended: Claude's choice, 24 Dec 2026). In the coach
app the calendar a day is picked from stops growing at 130%: seven days share a phone's width, and at 200% "10"
broke in two (Recommended: Claude's choice, 23 Dec 2026).

## Shape, spacing, elevation, icons

| Token | Value | Use |
| --- | --- | --- |
| radiusSm | 10px | Small chips, small icons |
| radiusMd | 13–14px | Buttons, inputs |
| radiusLg | 18–22px | Cards, sheets |
| radiusPill | 100px | Compact "Book" buttons, tags |
| border | 1px line (light) / lineDark (dark) | All cards and inputs (on the student pages, inputs use Grey: see "Design rules") |
| shadowCard | 0 14px 30px −20px rgba(0,0,0,.25) | Raised cards only |
| space (proposed) | 4, 8, 12, 16, 20, 24, 32, 40 | Padding and gaps; 20px screen margins |
| tapTarget (proposed) | 44–48px minimum | Every tappable element |

Icons: Material Symbols Rounded (Decided, Joshua, 9 Dec 2026; replaces "Lucide at stroke 1.8", see "Design rules"). Outlined, never filled (fill 0), grade 0, 24px optical size, rounded caps and joins. The line weight is set to look like a 1.8px line: Recommended weight 360, as on the comparison page, confirmed by the trial build before the swap. Never cartoonish. In Flutter: the `material_symbols_icons` package (`Symbols.*`, Apache 2.0); on the web: Google's Material Symbols Rounded font or its SVGs.
Photography: real athletes mid-session, natural light, shallow depth, muted tones with emerald accents; no staged stock smiles.

## The app's look (Decided, 7 Dec 2026)

Joshua found the app "a little too white" and agreed these principles. They use only the tokens
above; gradients, glows and stock photos stay out.

1. **One dark area per screen.** An Ink band at the top holds the screen's most important thing,
   not just a title. Home: this month's money (Month to date in Sora 34 on Emerald 400, the
   wallet, the bar against the best month, when to withdraw). Schedule: the title and both
   switches. Sign-in: the whole screen is Ink. Students (with how many) and Messages (with New
   message) have the band on a phone too (Decided, Joshua, 23 Dec 2026), so all five coach tabs do;
   on a computer their title is on the page (`HcTabBand`). The student's Lessons, Messages and Account have
   it as well, so all four student tabs do (Recommended: Claude's choice, 24 Dec 2026).
   **One kind of page top** (Decided, Joshua, 23 Dec 2026): every page opened from another, in the coach
   app as in the student app, has the same Ink band: Back, the title, then a line under it. A small word
   such as Done, or the status chip, sits at the right of Back. The rest is Recommended: Claude's
   choice, 23 Dec 2026. The band scrolls away with the page and the strip behind the phone's clock stays
   Ink. A step that is given up has a cross (Close) in place of Back. On a computer the side menu is
   the dark area, so the same top is drawn on the page, in Ink words. The pages opened from Sign in
   (email, forgotten password, a code to type) have it too. So do the two pages that finish signing up
   (your name, your WhatsApp number), with the logo where Back would be (Recommended: Claude's choice, 24 Dec 2026). A page with a fixed name shows it while it
   loads and when it can't load. In code: `HcInnerPage` with `HcPageBand`.
2. **Grey page, light cards.** Screens sit on Paper 2, the coach's inner pages too (Decided, Joshua,
   23 Dec 2026); cards and lists are Paper with a Line border, so they stand out by colour rather than
   by lines alone. A box straight on the page is Paper, not Paper 2. On a computer a page that is one
   column sits in the middle beside the menu, the Students list and the wallet's Balance included
   (Decided, Joshua, 23 Dec 2026).
3. **Emerald means now or yes.** Solid Emerald 500 marks the one thing that is next or picked:
   the next lesson's time block, the picked day, today in the week grid. Emerald 50 marks a
   confirmed lesson's time block, and the days between a holiday's first and last. Anything waiting, done or cancelled stays Paper 2. The block is as wide
   at every hour, and a Paper 2 one has a Line edge, as Paper 2 is also the page's colour (Recommended:
   Claude's choice, 23 Dec 2026). Emerald is
   never decoration.
4. **Numbers lead.** Money, times and counts use Sora, large enough to be the first thing seen.
5. **Faces.** People show their photo, or their initial when there is none. Student photos
   are not in the lesson data yet.
6. **Fewer lines.** Space and colour separate things inside a card; hairlines are for card
   edges and lists.
7. **Small motion.** When motion is added it stays small and follows the reduce-motion setting.
8. **The welcome screen is all Ink**, with a tennis ball in a rally (about 5 seconds, then it
   rests; Joshua, 9 Dec 2026, replacing the looping rally) over diagonal Ink 2
   bands, behind "Your lessons. Booked and paid. All in one place." (docs/requirements.md, "Coach
   welcome screen"). The ball is tennis-ball optic yellow (#DFFF4F) with a Paper seam (Joshua, 7 Dec 2026, replacing the green ball decided earlier the same day). It is the only colour outside the palette, and only for this ball.

## Core components

| Component | Spec |
| --- | --- |
| Primary button | Emerald 500 fill, Ink text 18px semibold, radius 13px, padding 14px |
| Secondary button | Paper2 fill, 1px Line border, semibold text, radius 13px |
| Text button | No fill or edge, Emerald 700 semibold text: a quiet way out ("Go back", "Keep the lesson", "Not now") or an action at the top of a page. Never Ink, so it reads as a button |
| A question before a change | On both sides it slides up from below, with its button and then the way out under it (Recommended: Claude's choice, 24 Dec 2026). "Leave without saving?" stays in the middle: it can open over a sheet |
| The yes in a question over a page | When it is what the coach came for ("Withdraw", "Replace" for a bank account), a primary button, with "Not now" as a text button under it (Recommended: Claude's choice, 24 Dec 2026) |
| A button that can't be undone | Paper fill, 1.5px Danger edge, Danger text, in a sheet and in a question over a page ("Cancel lesson", "Delete", "Leave" without saving); the way out beside it is a text button. Both as in `design/system/project/components/Button/README.md` |
| Compact "Book" pill | Emerald 500 fill, Ink text 13px semibold, padding 7×14px, radius 100px, tap area ≥ 44px |
| Verified badge | 26px Emerald 500 circle seal, check stroke 3.4, "Verified Coach"; screen-reader label "Verified coach" |
| "ID checked" badge | The same circle as an outline only: 2px stroke and check in the words' green, no fill; "ID checked" (Recommended: Claude's choice, 22 Dec 2026) |
| Coach card | White, 1px Line, radius 18–22px; photo, name, sport · years, ★ rating, "From $X" (price in Sora; rating and price on one row) |

States for every interactive component: default, pressed (Emerald 600), disabled (Paper2 fill, 1px Line border, Grey text), loading, focus ring (2px Emerald 700, web only).
On Ink the ring is Emerald 400: 9.84:1, where Emerald 700 is 3.64:1. In a browser Tab goes through the screen and then the side menu,
and what it reaches is scrolled into view (Recommended: Claude's choice, 23 Dec 2026).

## Accessibility

| Pairing | Contrast | AA normal text |
| --- | --- | --- |
| Ink on Paper | 17.88:1 | Pass |
| Ink on Emerald 500 | 7.92:1 | Pass |
| Emerald 500 on Ink | 7.92:1 | Pass |
| Emerald 800 on Emerald 50 | 6.98:1 | Pass |
| Grey on Paper | 5.31:1 | Pass |
| White on Emerald 700 | 5.17:1 | Pass |
| Grey on Paper 2 | 4.98:1 | Pass |
| Emerald 700 on Paper | 4.92:1 | Pass |
| Emerald 700 on Paper 2 | 4.61:1 | Pass |
| White on Emerald 600 | 3.54:1 | Large text only |
| Grey2 on white | 3.04:1 | Large text only |
| White on Emerald 500 | 2.38:1 | Fail |
| Gold on white | 2.28:1 | Fail |

Emerald text on light uses Emerald 700, never 500. Grey2 only for disabled and placeholder
text. Gold on light is decoration only; gold text works on Ink (8.26:1). Never signal state
by colour alone.

A chart colour under 3:1 on its card gets a 1px Emerald 700 edge, in the chart and in its key. What a
choice will do is at least 14px. The repeat mark ("Every Sat") is Grey, as Emerald words read as a
link. The bar for the open tab sits under the tab's own name. (Recommended: Claude's choice, 23 Dec 2026.)

## Voice and UI copy

To coaches, HiCoach sounds like a sharp business partner: practical, data-led and on their side.
To students and parents it stays welcoming and trustworthy. Never childish, loud or generically
"sporty", and never promise income or results the data can't back.

- Plain and short ("Book a lesson", not "Smash your goals today!").
- Specific over hype: show the fact (sport, years coaching, rating) instead of adjectives.
- Calm on errors: say what happened and the next step ("Payment didn't go through. Try another card.").
- Sentence case for buttons, titles and labels; no exclamation marks in UI.
- One name for each thing: coach, student, lesson, package, booking.
- One way to write a lesson's time: "9:00 to 10:00 am", or "11:00 am to 12:00 pm" across noon
  (Recommended: Claude's choice, 23 Dec 2026). Weekly hours keep their dash: "7:00 am – 10:00 am".
- No dead ends (Decided by Joshua, 6 Dec 2026): where a screen would be empty, show the next useful
  fact or one action that changes it, never just "nothing here". Examples: no lessons today shows the
  next lesson, or "Send a lesson link"; no requests says the coach is caught up and offers "Share your
  booking page". Good news can stay short with no action ("No cancellations."). Errors keep "Try again".

Taglines (v2 set; the guidelines mark them proposed, the deck uses them):

1. Coach more. Chase less. (primary, coach-facing)
2. Run your coaching like a real business.
3. Get found. Get booked. Get paid.
4. Plan with real data, not guesswork.
5. Verified coaches. Seamless booking. (student-facing)

Retired as headlines (they speak to students, not coaches): "Find better coaches. Train
smarter.", "The smarter way to book sports coaching.", "Where great coaches meet serious
students.", "Coaching, booked better."

## Copy that follows the spec

The deck shows some features more broadly than `docs/requirements.md` decides them. Public copy
says only what the spec decides, until Joshua decides the rest:

| Deck says | Copy says (spec) | Open decision |
| --- | --- | --- |
| Calendar sync with "your calendar" | Google Calendar and Apple Calendar, both ways | Outlook at launch? (not in the spec) |
| Nightly brief at [9:00 pm] with package endings, rain forecast and waiting requests | Brief at 8 pm listing tomorrow's lessons | Send time, and whether the brief adds those items |
| Insights from local weather patterns and student habits | The coach's own history, month by month: earnings, hours taught, how full the schedule is, cancellations and rain-outs, students who haven't booked in 30 days, unused credits | Weather data source per coach; a "when students take time off" insight |
| "Paid on booking" | Card checked at booking, charged after the lesson; the coach withdraws from their wallet and is paid out on the next Sunday | None: this is how payments work |
| "First session free" on the sample card | Left out | Only if the product offers it |

## The website (hicoach.app)

The home page is built on the taste-skill kit (`website/public/assets/kit`) and its finish gate.
Where the kit and this file differ, this file wins, through `website/public/assets/css/hicoach.css`:

- Fonts: Sora (headings at 600, the brand's lightest) and Plus Jakarta Sans, self-hosted. The kit
  would deal other faces and keep headings at 400 to 500.
- Colours: the brand palette above, not a dealt palette; buttons Ink on Emerald 500 at radius 13;
  focus ring Emerald 700. Panels behind app mock-ups use the Emerald 50 to 100 tints.
- Section kickers (eyebrows) are not used on the website: the kit bans tracked capitals, and every
  heading names its subject instead.
- The app's screens lead the home page, as images in phone frames (`website/screens.json`;
  replace one with `website/tools/screens.py`). Until the v2 app exists they come from the Screen
  Specs mockup, so they still say "session", "class" and "Hot slots" in places: the real screens
  must follow this file. No stock photographs, and no sample coach card with a rating.
- The hero's business cards (Joshua, 7 Dec 2026): beside the phones, four small cards come in
  one after another, the way a coach's week goes: a lesson request, the lesson booked, paid
  after the lesson, and this month's total counting up. They are labelled "Example figures"
  (no income promises). With reduced motion they show at once, with the final total.

