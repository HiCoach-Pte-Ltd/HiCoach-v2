# CoachCard

A coach card introduces one coach in a list: photo, name, sport and years coaching, rating, starting price and a Book pill.

## When to use

Find a coach lists and a coach's own preview of their listing. Parts: `hc-coach-card__photo` (or initials), `hc-coach-card__name` with the inline verified seal when verified, `hc-coach-card__meta` ("Tennis · 12 years coaching"), then one row with `hc-coach-card__rating` (star, rating in Sora, review count) and `hc-coach-card__price` ("From S$80", price in Sora) and the Book pill. A coach without reviews shows "New on HiCoach" instead of a rating, never a zero. Paper fill, 1px Line border, radius 20px, the card shadow. Sample coaches (Daniel Reyes, Sara Lin) are always labelled illustrative.

## States

| State | Look | Markup |
| --- | --- | --- |
| Default | as above | |
| Pressed | Emerald 600 border | `:active` or `is-pressed` |
| Focus (web only) | 2px Emerald 700 ring | `:focus-visible` or `is-focus` |

The Book pill has its own states (see Button).
