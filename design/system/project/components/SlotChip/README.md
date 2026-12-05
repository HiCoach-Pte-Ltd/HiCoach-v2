# SlotChip

A slot chip is one start time a coach can pick, shown free, chosen, or blocked with the reason in words.

## When to use

In a grid of times for the chosen day (Reschedule; later, booking). Markup: an `hc-slot` button with `hc-slot__time` (bodyStrong, "9:00 am") and, when needed, `hc-slot__note` (caption size, semibold) under it. Only times inside the coach's weekly hours are offered, and whether a time is free comes from the backend: the app never works it out. A booking request that has not been answered does not block its time (open question 2 in design/README.md).

## States

| State | Look | Markup |
| --- | --- | --- |
| Free | Paper, Line border, Ink time | `aria-pressed="false"` |
| Chosen | Emerald 50 fill, 2px Emerald 700 border, a check and the word "Chosen" in Emerald 800 | `aria-pressed="true"` or `is-selected` |
| Blocked | Paper 2 fill, dashed Grey 2 border, the time struck through and the reason under it ("Priya Lim", "Busy"); can't be picked | `aria-disabled="true"` with an `aria-label` such as "8:00 am, Priya Lim's lesson", or `is-blocked` |
| Pressed | Emerald 50 fill, Emerald 600 border | `:active` or `is-pressed` |
| Focus (web only) | 2px Emerald 700 ring | `:focus-visible` or `is-focus` |

State is never colour alone: chosen says "Chosen", blocked is struck through and names why.
