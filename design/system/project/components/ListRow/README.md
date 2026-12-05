# ListRow

A list row is one tappable line in a list: a leading avatar or icon, a title with a line of detail, and a value or chevron at the end.

## When to use

Students, settings, wallet and connections lists. Put rows in an `hc-list` (Paper, 1px Line border, radius 20px), which draws a hairline between rows. Parts: `hc-row__lead` (an icon on Emerald 50) or an `hc-avatar`; `hc-row__title` and `hc-row__sub`; `hc-row__trail` with an optional `hc-row__value` (amounts in Sora, from the backend) and a chevron. Rows are at least 56px tall.

## States

| State | Look | Markup |
| --- | --- | --- |
| Default | Paper fill | |
| Pressed | Emerald 50 fill | `:active` or `is-pressed` |
| Disabled | Paper 2 fill, Grey title, a lock icon and a line saying why | `disabled` or `is-disabled` |
| Focus (web only) | 2px Emerald 700 ring inside the row | `:focus-visible` or `is-focus` |
