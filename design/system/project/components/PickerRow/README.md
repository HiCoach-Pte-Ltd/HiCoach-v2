# PickerRow

A picker row shows a chosen value, such as a date, time or student, and opens a picker when tapped.

## When to use

Creating or editing a lesson: student, date, time, repeat. Parts: `hc-picker__icon` (or an `hc-avatar` once a student is chosen), `hc-picker__label` (small, Grey) and `hc-picker__value`, then a chevron (down for a picker that opens in place, right for one that opens a new screen). At least 56px tall, radius 14px. Dates read "Sat 12 Dec", times "9:00 am to 10:00 am", Singapore time.

## States

| State | Look | Markup |
| --- | --- | --- |
| Chosen | the value in Ink, semibold | |
| Nothing chosen | a prompt in Grey 2 ("Choose a student") | `is-empty` |
| Pressed | Emerald 50 fill, Emerald 600 border | `:active` or `is-pressed` |
| Disabled | Paper 2 fill, Grey text | `disabled` or `is-disabled` |
| Focus (web only) | 2px Emerald 700 ring | `:focus-visible` or `is-focus` |
