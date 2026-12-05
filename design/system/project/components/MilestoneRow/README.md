# MilestoneRow

A milestone row shows one step on the coach's way: done, under way with its count, or not started with the action that starts it.

## When to use

The "On your way" section of the coach home: first lesson, first 5 students, first package sold (which unlocks paid upfront). Once the coach has history, the same row compares this month with their best month. Put rows in an `hc-list`. Parts: `hc-milestone__icon`, `hc-milestone__title`, `hc-milestone__sub`, an optional `hc-milestone__bar`, and either `hc-milestone__state` ("Done") or `hc-milestone__action`. Counts and amounts come from the backend. A milestone not started shows its next step ("Create a package"), never "0 of 5".

## States

| Milestone | Look | Markup |
| --- | --- | --- |
| Done | check on Emerald 500, the word "Done" | `is-done` |
| Under way | icon on Emerald 50, the count in words and a bar | `is-progress` |
| Not started | icon on Paper 2 and an action | |
