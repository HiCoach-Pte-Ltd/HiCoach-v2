# SegmentedControl

A segmented control switches between two to four views of the same content, such as Day and Week.

## When to use

Switching views in place: Day and Week on the schedule, the schedule filters (Requests, Upcoming, Completed, Cancelled), Lesson, Package or Booking page when inviting. Not for actions. Each segment is at least 44px tall; a count (`hc-seg__count`, Ink on Emerald 500) can follow a label. Use `role="tablist"` with `role="tab"` and `aria-selected` on each segment.

## States

| State | Look | Markup |
| --- | --- | --- |
| Selected | a raised Paper segment with a Line border and Ink text | `aria-selected="true"` or `is-selected` |
| Not selected | Grey text on the Paper 2 track | |
| Pressed | Emerald 50 fill, Emerald 600 border | `:active` or `is-pressed` |
| Disabled | Grey 2 text | `disabled` or `is-disabled` |
| Focus (web only) | 2px Emerald 700 ring | `:focus-visible` or `is-focus` |
