# TextField

A text field takes typed input, with a label above it and help or an error message below.

## When to use

Forms: lesson title, notes, a student's name and mobile number. Always a visible label (`hc-field__label`), never a placeholder alone. Parts: `hc-field__control` (Paper, 1px Line border, radius 14px, at least 48px tall), `hc-field__input` (an `input` or `textarea`), an optional `hc-field__prefix` ("+65"), `hc-field__help` and `hc-field__error`. Placeholder text is Grey 2.

## States

| State | Look | Markup |
| --- | --- | --- |
| Default | Line border | |
| Focus | 2px Emerald 700 outline | `:focus-within` or `is-focus` |
| Error | 2px Danger outline plus an alert icon and a message that says what happened and what to do | `is-error`, `aria-invalid="true"` |
| Disabled | Paper 2 fill, Grey text | `is-disabled` and `disabled` on the input |
