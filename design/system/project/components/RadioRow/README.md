# RadioRow

A radio row is one choice in a short list where exactly one answer applies, such as the reason for cancelling a lesson.

## When to use

Two to five plain choices in a sheet or form. Put the rows in an `hc-list` with `role="radiogroup"` and an `aria-label`; each row is an `hc-radio` button with `role="radio"`, `aria-checked`, an `hc-radio__mark` and its words (body, 16px). The list draws the dividers. For more choices, or choices that need a line of detail, use a PickerRow that opens a list instead.

## States

| State | Look | Markup |
| --- | --- | --- |
| Not chosen | an empty Grey 2 ring, regular weight | `aria-checked="false"` |
| Chosen | an Emerald 700 ring with a filled dot, the words in semibold | `aria-checked="true"` or `is-checked` |
| Pressed | Emerald 50 fill | `:active` or `is-pressed` |
| Disabled | Grey words on Paper 2 | `disabled`, `aria-disabled="true"` or `is-disabled` |
| Focus (web only) | 2px Emerald 700 ring inside the row | `:focus-visible` or `is-focus` |

The chosen row differs by its filled dot and weight, not by colour alone. Rows are at least 48px tall.
