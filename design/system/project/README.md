# HiCoach brand book

HiCoach is a business tool for coaches, with a marketplace that puts coaches in front of new
clients. Brand promise: Coach more. Chase less. Personality: professional, smart, trustworthy,
verified, seamless, coach-first and student-friendly.

This book is for designers and builders. Every value comes from `docs/brand.md`; when this book
and that file disagree, fix one so they match. Use tokens, never hex, in screens.

## Voice and copy

To coaches, HiCoach sounds like a sharp business partner: practical, data-led and on their side.
To students and parents it stays welcoming and trustworthy. Never childish, loud or generically
"sporty", and never promise income or results the data can't back.

- Plain and short ("Book a lesson", not hype about smashing goals).
- Specific over hype: show the fact (sport, years coaching, rating) instead of adjectives.
- Calm on errors: say what happened and the next step ("Payment didn't go through. Try another card.").
- Sentence case for buttons, titles and labels; no exclamation marks in UI.
- One name for each thing: coach, student, lesson, package, booking.

A booked hour is always a "lesson" in UI copy. Never "session" or "class".

Taglines:

1. Coach more. Chase less. (primary, coach-facing)
2. Run your coaching like a real business.
3. Get found. Get booked. Get paid.
4. Plan with real data, not guesswork.
5. Verified coaches. Seamless booking. (student-facing)

Sample coaches are always labelled illustrative, never shown as real coaches with real ratings.

## Colour

One light theme. Reference tokens, never hex. The full list, with usage notes, is in `tokens.json`.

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
| paper | #F6FAF8 | App background |
| paper2 | #EEF3F0 | Surface grey, secondary buttons |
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
| greyOnDark | #A9B6AF | Secondary text on Ink and Ink 2 (needs sign-off) |
| danger | #B5443F | Error state (proposed) |

Rules:

- Primary buttons: Ink text on Emerald 500 (7.92:1). Never white on Emerald 500 (2.38:1).
- Emerald text on light uses Emerald 700, never 500.
- Grey2 only for disabled and placeholder text.
- Gold on light is decoration only; gold text works on Ink (8.26:1). Gold sparingly.
- Never signal state by colour alone.
- Gradients, glows and neon are out (the app icon gradient is the one exception).

## Type

Sora (600 to 800, tight tracking) for titles, numbers and short statements; Plus Jakarta Sans
(400 to 600) for body, labels and UI. Numbers (prices, ratings, stats) use Sora. Support system
text scaling; don't clamp text, let containers grow.

| Style | Font | Size / line | Weight | Tracking | Use |
| --- | --- | --- | --- | --- | --- |
| display | Sora | 34 / 40 | 700 | -0.03em | Onboarding, empty states |
| title1 | Sora | 26 / 32 | 700 | -0.02em | Screen titles |
| title2 | Sora | 20 / 26 | 600 | -0.01em | Section and card titles |
| price | Sora | 18 / 24 | 700 | 0 | Prices, ratings, stats |
| body | Plus Jakarta Sans | 16 / 24 | 400 | 0 | Paragraphs |
| bodyStrong | Plus Jakarta Sans | 16 / 24 | 600 | 0 | Buttons, emphasis |
| label | Plus Jakarta Sans | 14 / 20 | 500 | 0 | Form labels, list meta |
| caption | Plus Jakarta Sans | 12 / 16 | 500 | +0.01em | Timestamps, helper text |
| labelStrong | Plus Jakarta Sans | 14 / 20 | 600 | 0 | Section and status labels, in sentence case |

## Shape and spacing

| Token | Value | Use |
| --- | --- | --- |
| radius-sm | 10px | Small chips, small icons |
| radius-md | 14px | Buttons, inputs |
| radius-lg | 20px | Cards, sheets |
| radius-pill | 100px | Compact "Book" buttons, tags |
| shadowCard | 0 14px 30px -20px rgba(0,0,0,.25) | Raised cards only |
| space | 4, 8, 12, 16, 20, 24, 32, 40 | Padding and gaps; 20px screen margins |

- Every card and input has a 1px border: line on light, lineDark on dark.
- Every tappable element is at least 44 to 48px (proposed).

## Icons

Linear, 1.8px stroke, rounded caps and joins, 24px grid (Lucide at stroke 1.8). Never filled or
cartoonish. Photography: real athletes mid-session, natural light, shallow depth, muted tones with
emerald accents; no staged stock smiles.

## Components

The components live in `components/`: one folder each, with a README (what it is, when to use it,
its states) and a live preview. Their styles are in `components/bundle.css`, loaded after
`tokens.css`; screens use the `hc-` names from there (`hc-btn hc-btn--primary`, `hc-lesson-card`,
`hc-chip hc-chip--confirmed` and so on) and never restyle them with raw values.

| Group | Components |
| --- | --- |
| Actions | Button (primary, secondary, Book pill, text, small, destructive) |
| Status | StatusChip, SeriesMark |
| Lessons | LessonCard, LessonActionBar |
| Scheduling | DayStrip, SlotChip |
| Cards | CoachCard, EmptyStateCard |
| Lists | ListRow |
| Progress | ProgressSteps, MilestoneRow |
| Navigation | TabBar, SegmentedControl |
| Forms | TextField, PickerRow, RadioRow, Switch |
| Overlays | BottomSheet |
| People | Avatar, VerifiedBadge |

Where `docs/brand.md` gives a component its own value, the component uses it rather than the
nearest token:

| Component | Spec |
| --- | --- |
| Primary button | Emerald 500 fill, Ink text 18px semibold, radius 13px, padding 14px |
| Secondary button | Paper2 fill, 1px Line border, semibold text, radius 13px |
| Compact "Book" pill | Emerald 500 fill, Ink text 13px semibold, padding 7x14px, radius-pill (100px), tap area at least 44px |
| Verified badge | 26px Emerald 500 circle seal, check stroke 3.4, "Verified Coach"; screen-reader label "Verified coach" |
| Coach card | 1px Line, radius-lg (20px, brand range 18 to 22px), card shadow; photo, name, sport · years, rating, "From S$X" (price in Sora; rating and price on one row) |
| Cards and sheets | radius-lg (20px); inputs and picker rows radius-md (14px); status chips radius-sm (10px) |

Brand.md asks for a white coach card; there is no white token, so cards use Paper with the
Line border until a surface token is signed off.

States for every interactive component: default, pressed (Emerald 600), disabled (Paper2 fill,
Grey text), loading, focus ring (2px Emerald 700, web only). Text sizes are relative, so larger
system text makes components taller instead of clipping them. Status is never shown by colour
alone: every chip carries its word and an icon.

Screens set no font sizes of their own: text on a screen is one of the nine type styles (the
type classes `title1`, `label`, `caption` and so on) or comes from a component, and no text in the
system is smaller than the 12px caption.
