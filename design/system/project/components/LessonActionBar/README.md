# LessonActionBar

The lesson action bar puts a lesson's actions in one row, each an icon over its word, with the destructive one last.

## When to use

At the top of lesson details and wherever a lesson is shown on its own (lesson details, confirmed, accepted reschedule, behind its sheets). The usual four are Reschedule, Message, Report rain and Cancel, in that order; show only the actions the backend says apply (a lesson waiting on a reschedule offers Message and Cancel). Markup: `hc-lesson-actions` holding `hc-lesson-actions__item` buttons or links, each an `hc-icon` (22px) and its word in caption size (12px), semibold. Cancel adds `hc-lesson-actions__item--danger`: Danger text plus its word and icon, never colour alone. Items share the row equally, are at least 64px tall and wrap a long word onto a second line rather than cutting it. Paper 2 fill, Line border, radius 13px, like a secondary button.

The bar starts an action; what the action does (who is charged, credits, penalty points) is shown on the next screen or sheet, from the backend.

## States

| State | Look | Markup |
| --- | --- | --- |
| Default | Paper 2 fill, Line border, Ink icon and word | |
| Destructive | Danger icon and word | `hc-lesson-actions__item--danger` |
| Pressed | Emerald 50 fill, Emerald 600 border (destructive: Paper fill, Danger border) | `:active` or `is-pressed` |
| Disabled | Grey icon and word | `disabled`, `aria-disabled="true"` or `is-disabled` |
| Focus (web only) | 2px Emerald 700 ring | `:focus-visible` or `is-focus` |
