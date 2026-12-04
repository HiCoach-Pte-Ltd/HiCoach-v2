# EmptyStateCard

An empty-state card fills an empty section with the next step to take, never with a zero amount or an empty list.

## When to use

Whenever a section has nothing to show yet, mostly for a new coach: "Your first lesson pays S$80 into your wallet", "Set your hours so students can book", "Invite a student". Never show S$0.00 or "0 lessons". Parts: `hc-empty__icon`, `hc-empty__eyebrow` (the section name), `hc-empty__title` (the next step as a plain sentence), `hc-empty__text` (one short line), and `hc-empty__action` (a verb, Emerald 700 with a chevron). Emerald 50 fill, radius 20px. Amounts in the copy come from the backend (the coach's own rate).

## States

The card itself is static. Its action has pressed (Emerald 800 text) and focus (2px Emerald 700 ring) states and a 44px tap height.
