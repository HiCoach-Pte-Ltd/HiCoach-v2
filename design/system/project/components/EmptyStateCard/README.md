# EmptyStateCard

An empty-state card fills an empty section with the next step to take, never with a zero amount or an empty list.

## When to use

Whenever a section has nothing to show yet, mostly for a new coach: "Send your first lesson link" (with "Money from lessons shows here."), "Set your hours so students can book", "Invite a student". Never show S$0.00 or "0 lessons", and never promise an amount: the card names the next step, not what it will earn. Parts: `hc-empty__icon`, `hc-empty__label` (the section name, in sentence case), `hc-empty__title` (the next step as a plain sentence), `hc-empty__text` (one short line), and `hc-empty__action` (a verb, Emerald 700 with a chevron). Emerald 50 fill, radius 20px.

## States

The card itself is static. Its action has pressed (Emerald 800 text) and focus (2px Emerald 700 ring) states and a 44px tap height.
