# LessonCard

The lesson card shows one lesson at a glance: time, who it is for, place, status, series mark and the first line of the coach's private note.

## When to use

In the coach's Today list, the schedule and student pages. Parts:

- `hc-lesson-card__time`: start time in Sora ("9:00 am") and length ("1 hr"), in a column of its own so a long name never runs into it.
- `hc-lesson-card__who`: the student, or a child with the parent ("Ethan (Mrs Lim)", "Alexander Tan-Wijaya (for Isabelle)"). Long names wrap; nothing is cut off.
- `hc-lesson-card__place`: map pin plus the place ("Bishan Sports Hall, court 3").
- `hc-lesson-card__note`: lock icon plus the first line of the coach's private note. Only the coach sees it; leave it out when there is no note.
- `hc-lesson-card__status`: holds the status chip. It sits in `hc-lesson-card__meta`, a row across the foot of the card (under the time too), with the series mark beside it when the lesson repeats, so a long name or a long status never squeezes against the time.

Card: Paper fill, 1px Line border, radius 20px (`--radius-lg`), 16px padding. Text sizes are relative, so larger system text makes the card taller instead of clipping it (see the 130% example).

## States

| State | Look | Markup |
| --- | --- | --- |
| Default | as above | |
| Pressed | Emerald 50 fill, Emerald 600 border | `:active` or `is-pressed` |
| Focus (web only) | 2px Emerald 700 ring | `:focus-visible` or `is-focus` |

The lesson's own state (requested, confirmed, cancelled and so on) is shown by the chip, never by tinting the card.
