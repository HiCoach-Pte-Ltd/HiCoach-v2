# DayStrip

A day strip shows one week as seven tappable days, so a coach can move through the schedule or pick a day for a new time.

## When to use

Above a day of lessons (Schedule, day view) and above the times to pick from (Reschedule). Markup: `hc-daystrip` (`role="group"`, labelled with the week) holding seven `hc-daystrip__day` buttons, each with `hc-daystrip__name` (caption, "Sun") and `hc-daystrip__date` (the price style, Sora 18 / 24, "13"). Each button's `aria-label` is the full date ("Sun 13 Dec"), plus ", today" or ", day off" when that applies. Which days are days off comes from the coach's weekly hours on the backend.

## States

| State | Look | Markup |
| --- | --- | --- |
| Default | Paper, Ink date, Grey day name | `aria-pressed="false"` |
| Chosen | Ink fill, Paper date, Grey on dark day name | `aria-pressed="true"` or `is-selected` |
| Today | an Ink ring (when not chosen) | `aria-current="date"` |
| Day off | Paper 2 fill, dashed Grey 2 border, Grey text and the words "Day off" under the date; can't be picked | `aria-disabled="true"` plus `hc-daystrip__note`, or `is-off` |
| Pressed | Emerald 50 fill, Emerald 600 border | `:active` or `is-pressed` |
| Focus (web only) | 2px Emerald 700 ring | `:focus-visible` or `is-focus` |

A day off is shown in a picker. In a schedule view the coach can still open that day.
