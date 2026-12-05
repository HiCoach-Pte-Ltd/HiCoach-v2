# ProgressSteps

Progress steps show how far a coach is through a short checklist, such as setup, with the count in words ("2 of 6 done") and the next step marked.

## When to use

The coach setup path, which starts part-done: account and sport count as done, so a new coach first sees "2 of 6 done". Parts: `hc-steps__title`, `hc-steps__count`, `hc-steps__bar` (one segment per step, `role="progressbar"`), and a list of `hc-steps__item` rows. Every step can be opened, skipped and returned to.

## States

| Step | Look | Markup |
| --- | --- | --- |
| Done | check in an Emerald 100 circle, Grey name, the word "Done" | `is-done` |
| Next | Emerald 700 outlined icon and a "Next" label | `is-next` |
| To do | outlined icon and a chevron | |
| Pressed | Emerald 50 fill | `:active` |
| Focus (web only) | 2px Emerald 700 ring | `:focus-visible` |

Done is always shown by the check and the word, not only by colour.
