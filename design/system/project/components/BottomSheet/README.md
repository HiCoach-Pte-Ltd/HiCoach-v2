# BottomSheet

A bottom sheet asks one short question or offers a few choices without leaving the screen.

## When to use

Choices that belong to the screen underneath: "This lesson only" or "This and all future lessons" when changing a lesson in a series, the reason for cancelling, the share choices for a link. Keep it to a title, one line of text and two or three buttons, the safest choice as the primary. Parts: `hc-sheet__handle`, `hc-sheet__title`, `hc-sheet__text`, `hc-sheet__actions`. The sheet has rounded top corners (radius 20px) and sits on `hc-sheet-scrim`, an Ink wash over the screen. Use `role="dialog"` and `aria-modal="true"`.

## States

Open or closed. Its buttons carry their own states (see Button). Dragging down or tapping the scrim closes it, the same as "Go back".
