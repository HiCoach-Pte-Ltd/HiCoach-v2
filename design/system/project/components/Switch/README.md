# Switch

A switch turns one setting on or off, and says which in words beside it.

## When to use

A yes-or-no setting that applies straight away in a form, such as "For a child" or "Repeats" on a new lesson. Markup: an `hc-switch` button with `role="switch"` and `aria-checked`, holding an optional `hc-switch__icon`, `hc-switch__body` (`hc-switch__label` in bodyStrong and `hc-switch__sub` in caption size) and the `hc-switch__track` with its `hc-switch__thumb`. The sub line starts with the state, "On ·" or "Off ·", then what it means. The whole row is the tap target, at least 56px tall. For a choice between named options, use a SegmentedControl.

## States

| State | Look | Markup |
| --- | --- | --- |
| Off | Paper 2 track, Grey 2 border, thumb at the left, "Off ·" | `aria-checked="false"` |
| On | Emerald 700 track, thumb at the right, "On ·" | `aria-checked="true"` |
| Pressed | Emerald 50 fill, Emerald 600 border | `:active` or `is-pressed` |
| Disabled | Paper 2 row, Grey label | `disabled`, `aria-disabled="true"` or `is-disabled` |
| Focus (web only) | 2px Emerald 700 ring | `:focus-visible` or `is-focus` |

The state shows by the thumb's side and the word, never by colour alone.
