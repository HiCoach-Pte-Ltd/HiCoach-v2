# Button

Buttons start an action: primary for the one thing a screen is for, secondary for the alternatives, and the compact Book pill on coach cards and lists.

## When to use

- **Primary** (`hc-btn hc-btn--primary`): at most one per screen or sheet, for the main action ("Book a lesson", "Send lesson link"). Ink text on Emerald 500, 18px semibold, radius 13px, padding 14px.
- **Secondary** (`hc-btn hc-btn--secondary`): the other choices ("Message", "Cancel lesson"). Paper 2 fill, 1px Line border, semibold, radius 13px.
- **Book pill** (`hc-btn hc-btn--pill`): only the compact "Book" on coach cards and rows. Emerald 500 fill, Ink text 13px semibold, padding 7 x 14px, fully rounded; it draws small but its tap area is at least 44 x 44px.
- **Text** (`hc-btn hc-btn--text`): a quiet way out of a sheet ("Keep the lesson") or a header action ("Done", "Skip"), Emerald 700 text.
- **Small** (`hc-btn--sm`, added to secondary or text): where several buttons share a card or a header, such as Decline and Accept on a request or Withdraw on Home. bodyStrong (16px semibold), padding 10 x 12px, still at least 44px tall.
- **Destructive** (`hc-btn hc-btn--destructive`): the button that confirms something that can't be undone, such as "Cancel lesson" or "Set holiday and cancel 2 lessons". Paper fill, 1.5px Danger border, Danger text. It is never the primary, the label names the act (so it never relies on colour), and the outcome is shown above it before the coach taps.
- Add `hc-btn--block` for a full-width button on a phone.
- Labels are sentence case and start with a verb. Never white text on Emerald 500.

## States

| State | How it looks | Markup |
| --- | --- | --- |
| Default | as above | |
| Pressed | primary and pill: Emerald 600 fill; secondary: Emerald 50 fill, Emerald 600 border; destructive: Paper 2 fill, Danger border | `:active` or `is-pressed` |
| Disabled | Paper 2 fill, Grey text | `disabled`, `aria-disabled="true"` or `is-disabled` |
| Loading | keeps its fill, a spinning loader icon before a shorter label ("Sending") | `is-loading` plus `aria-busy="true"` |
| Focus (web only) | 2px Emerald 700 ring, 2px out | `:focus-visible` or `is-focus` |

Every button is at least 44px tall.
