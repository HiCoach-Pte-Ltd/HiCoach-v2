# TabBar

The tab bar is the coach app's main navigation: Home, Schedule, Students, Messages and Wallet, always in that order.

## When to use

At the bottom of every top-level coach screen. Each tab is an icon plus its name, at least 44px tall. An unread count (`hc-tabbar__badge`, Ink on Emerald 500, 12px: never below the caption size) can sit on Messages, with the count also given to screen readers. Mark the current tab with `aria-current="page"`.

## States

| State | Look | Markup |
| --- | --- | --- |
| Current | Emerald 700 icon and name, semibold, and a bar along the top edge | `aria-current="page"` or `is-selected` |
| Other | Grey icon and name | |
| Pressed | Emerald 50 fill | `:active` |
| Focus (web only) | 2px Emerald 700 ring | `:focus-visible` |
