# VerifiedBadge

The verified badge marks a coach HiCoach has verified: a 26px Emerald 500 seal with an Ink check, and the words "Verified Coach".

## When to use

On coach profiles and coach cards, only for coaches the backend marks as verified. Use the full badge (seal plus words) on a profile; use `hc-verified--inline` (the seal alone, 18px) right after a name. Screen readers hear "Verified coach" (`role="img"` with that `aria-label`), so the visible words are hidden from them. The check has a 3.4 stroke on the seal.

## States

Not interactive; one look only. Never shown for a coach who is not verified, and never recoloured.
