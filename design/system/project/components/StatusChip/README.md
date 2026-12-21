# StatusChip

A status chip names where a lesson stands, always as a word plus an icon, never by colour alone.

## When to use

On lesson cards, lesson details and request lists. One chip per lesson. The wording is fixed so coaches and students learn it:

| Status | Modifier | Icon | Look |
| --- | --- | --- | --- |
| Requested | `hc-chip--requested` | inbox | Ink fill, Paper text: it needs an answer |
| Confirmed | `hc-chip--confirmed` | circle check | Emerald 100 fill, Emerald 800 text |
| Waiting for confirmation | `hc-chip--waiting-for-confirmation` | hourglass | dashed border, Grey text: a link not answered yet |
| Reschedule requested | `hc-chip--reschedule-requested` | calendar clock | Emerald 50 fill, dashed Emerald 700 border: the original time stands until the other side answers |
| Cancelled | `hc-chip--cancelled` | circle x | Danger border and text |
| Cancelled late | `hc-chip--cancelled-late` | clock | Danger border and text: the student cancelled inside the coach's cancellation window, so the late-cancellation rules applied |
| Completed | `hc-chip--completed` | double check | Paper fill, Emerald 700 border and text: green because it is done (Joshua, 21 Dec 2026), outlined so it stays quieter than Confirmed |
| Stopped by weather | `hc-chip--stopped-by-weather` | cloud | Paper 2 fill, Grey text: play is over. Shown from the weather stop on, in place of Confirmed and, once the lesson is charged, of Completed (Joshua, 11 Dec 2026) |

The status comes from the backend; the app shows it and never works it out. When the lesson is waiting on a named person, the screen may say so in words beside the chip ("Waiting for Mrs Lim to confirm").

## States

Chips are not interactive: no pressed, disabled or focus state. Text size scales with the system setting; the chip wraps rather than cuts its word.
