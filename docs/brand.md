# HiCoach brand rules for developers

Source: "HiCoach App Brand Guidelines (Developer)" (Joshua Tan Kai Le, 2 Dec 2026) and the
HiCoach Brand Guide deck v1.0 (2026), both in the HiCoach project. The deck is the why;
this file is the how. When code and these rules disagree, fix one so they match; never
pick a value ad hoc in code.

## Decisions (2 Dec 2026)

- Primary buttons: **Ink text on Emerald 500** (7.92:1). Never white on Emerald 500 (2.38:1).
- One name for a booked hour in all UI copy: **lesson**. The other terms: coach, student,
  package, booking.
- Public copy may use the deck's claims as written ("100% verified coaches", "1 app",
  "0 WhatsApp back-and-forth"), by Joshua's decision. The developer guidelines list the
  evidence each needs; sample coaches (Daniel Reyes, Sara Lin) are always labelled
  illustrative, never shown as real coaches with real ratings.
- Values the guidelines mark "proposed" (app type scale, spacing, minimum logo size, tap
  targets, danger colour) are used as written until Joshua signs them off or changes them.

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
| paper | #F6FAF8 | App background |
| paper2 | #EEF3F0 | Surface grey, secondary buttons |
| line | #DDE6E1 | Hairline borders (light) |
| lineDark | #1F2F2A | Hairline borders (dark) |
| grey | #5D6B65 | Secondary text |
| grey2 | #8A978F | Placeholder / disabled text only |
| gold | #C6A86A | Premium cues only |
| goldSoft | #E7D9BB | Premium tint backgrounds |

Semantic (proposed): success = emerald700, danger = #B5443F; warning and info not chosen yet.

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
| caption | Plus Jakarta Sans | 12 / 16 | 500 | +0.01em | Timestamps, helper text |
| eyebrow | Plus Jakarta Sans | 12 / 16 | 600 | +0.08em, uppercase | Section kickers |

Support system text scaling; don't clamp text, let containers grow.

## Shape, spacing, elevation, icons

| Token | Value | Use |
| --- | --- | --- |
| radiusSm | 10px | Small chips, small icons |
| radiusMd | 13–14px | Buttons, inputs |
| radiusLg | 18–22px | Cards, sheets |
| radiusPill | 100px | Compact "Book" buttons, tags |
| border | 1px line (light) / lineDark (dark) | All cards and inputs |
| shadowCard | 0 14px 30px −20px rgba(0,0,0,.25) | Raised cards only |
| space (proposed) | 4, 8, 12, 16, 20, 24, 32, 40 | Padding and gaps; 20px screen margins |
| tapTarget (proposed) | 44–48px minimum | Every tappable element |

Icons: linear, 1.8px stroke, rounded caps and joins, 24px grid (Lucide at stroke 1.8). Never filled or cartoonish.
Photography: real athletes mid-session, natural light, shallow depth, muted tones with emerald accents; no staged stock smiles.

## Core components

| Component | Spec |
| --- | --- |
| Primary button | Emerald 500 fill, Ink text 18px semibold, radius 13px, padding 14px |
| Secondary button | Paper2 fill, 1px Line border, semibold text, radius 13px |
| Compact "Book" pill | Emerald 500 fill, Ink text 13px semibold, padding 7×14px, radius 100px, tap area ≥ 44px |
| Verified badge | 26px Emerald 500 circle seal, check stroke 3.4, "Verified Coach"; screen-reader label "Verified coach" |
| Coach card | White, 1px Line, radius 18–22px; photo, name, sport · years, ★ rating, "From $X" (price in Sora; rating and price on one row) |

States for every interactive component: default, pressed (Emerald 600), disabled (Paper2 fill, Grey text), loading, focus ring (2px Emerald 700, web only).

## Accessibility

| Pairing | Contrast | AA normal text |
| --- | --- | --- |
| Ink on Paper | 17.88:1 | Pass |
| Ink on Emerald 500 | 7.92:1 | Pass |
| Emerald 500 on Ink | 7.92:1 | Pass |
| Emerald 800 on Emerald 50 | 6.98:1 | Pass |
| Grey on Paper | 5.31:1 | Pass |
| White on Emerald 700 | 5.17:1 | Pass |
| Emerald 700 on Paper | 4.92:1 | Pass |
| White on Emerald 600 | 3.54:1 | Large text only |
| Grey2 on white | 3.04:1 | Large text only |
| White on Emerald 500 | 2.38:1 | Fail |
| Gold on white | 2.28:1 | Fail |

Emerald text on light uses Emerald 700, never 500. Grey2 only for disabled and placeholder
text. Gold on light is decoration only; gold text works on Ink (8.26:1). Never signal state
by colour alone.

## Voice and UI copy

Premium, verified, trustworthy, modern, seamless; confident for coaches, welcoming for every
student. Never childish, loud or generically "sporty". Plain and short ("Book a lesson").
Specific over hype. Calm on errors ("Payment didn't go through. Try another card.").
Sentence case; no exclamation marks in UI.

Approved taglines: 1. Verified coaches. Seamless booking. (primary) 2. Find better coaches.
Train smarter. 3. The smarter way to book sports coaching. 4. Where great coaches meet
serious students. 5. Coaching, booked better.
