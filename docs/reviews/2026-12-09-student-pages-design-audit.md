# Audit 001: the student and parent pages

9 Dec 2026. Checked against the anti-slop design rules (release 4.1.0) and `docs/brand.md`.
Joshua picks the numbers to fix.

**Status.** Joshua picked 1, 3, 5, 6, 7 and 8 on 9 Dec 2026; they are fixed in the pull request
that added this file (branch `fix/student-pages-audit-001`).

**Checked again on 23 Dec 2026**, after the pages were redrawn on 12 Dec: the more than 530 different states the
integration tests open, each in Chromium at 320, 390 and 1280 wide, and sign-in, a pop-up and a chat on a
running server. The findings below describe the pages of 9 Dec; this is where each stands now.

| # | Now |
| --- | --- |
| 2 | Still held. **Fixed 23 Dec:** every box to type or pick in gets the 2px Emerald 700 ring. |
| 4 | Gone since 12 Dec: on a phone the top bar holds only the logo, and nothing wraps at 320. |
| 9 | Still held. **Fixed 23 Dec:** the page no longer waits for Apple's script. Pressed too early, the button says it is still loading; if the script can't load, the button goes. |
| 10 | Mostly gone. **The rest fixed 23 Dec:** the line under a link thickens under the mouse, and tick boxes show the hand. |
| 11 | Every page has one main heading and marked navigation. **Fixed 23 Dec:** the pop-ups are marked as dialogs and take the focus when they open. |
| 12 | Still held. **Fixed 23 Dec:** the coach's and HiCoach's new messages are said once each as they arrive. |
| 13 | Gone since 12 Dec: every row of the details looks the same. The old rule, used by no page, is deleted. |
| 14 | Still held. **Fixed 23 Dec:** a sentence of its own is 14px. The last one, the distance charge under a place on the booking page, followed the same day (#797). |
| 15 | Gone since 12 Dec: only pop-ups have a shadow. |
| 17 | Gone since 12 Dec: information is on Paper, and what needs the student's answer is amber. |
| 20 | Gone since 12 Dec for those two. **Fixed 23 Dec:** "Show 1 more class" on the booking page has an arrow, and closes them again. |
| 22 | Still held. **Fixed 23 Dec:** text sizes follow the size set in the browser. At its usual size the pages look as they did. At 125%, 150% and 200% no page scrolls sideways at 320 or 390 wide, nor at 768 and 1280 at 200%. With large text on a phone a long picked value on the booking page ends in "…", and at 200% on a 320 screen a few of the longest words in headings still break ("Disagreement"). |
| 23 | Still held. **Fixed 23 Dec:** one style, looking as it did. |
| 16, 19 | Settled by the redraw Joshua asked for on 12 Dec: the Ink band, the four tabs with the current one marked, and "Your card" on Account. |
| 18, 21 | Matters of taste, waiting for Joshua. |

Also fixed on 23 Dec, found by the same check: three links in a sentence ("Approve it with your bank", "See
that class", another parent's link) were 21 to 24px tall to tap; they are 44px now. On Home a notice touched the heading
under it; there is a gap now.

Not run: a real screen reader, a real phone, Google's and Apple's own sign-in, and Airwallex's card form.

## What was checked, and how

All 24 student page templates, the page frame and the two style sheets, on the branch that holds
everything built so far (main plus the second-parent and holiday pages, commit `bad7a42`).

- **Read in full:** every template and style rule.
- **Measured:** colour contrast for every text and control pairing, worked out with the standard
  formula (23 pairings).
- **Measured on a test copy:** this PC cannot run the real pages, so I built one test page from
  the real style sheet, the real fonts and the pages' own markup, with sample data, and measured
  it at phone widths of 320, 360 and 390 pixels.
- **Not run:** the real pages with real data, the Google and Apple sign-in buttons, and the
  Airwallex card form. Findings that depend on those say so.

Left out: the capital-letter labels, which you already decided to drop and which are being
changed in another session.

## Findings

Priority follows the rulebook: HIGH breaks a rule it treats as absolute (function, honesty,
accessibility), MEDIUM is a technique used without a reason, LOW is consistency and identity.

### HIGH

| # | Finding | Rule | Why it matters |
| --- | --- | --- | --- |
| 1 | **Text boxes, dropdowns and time chips are almost invisible.** Their border is a pale line on a pale card: 1.21 to 1, where 3 to 1 is the minimum. Example text inside boxes ("For example, Court 3") is 4.38 to 1, just under the 4.5 needed. | Non-text contrast, R-25 | A parent filling the booking form can hardly see where to type. Collides with the brand guide, which asks for the pale Line border on all inputs, so it needs your say. |
| 2 | **The box you are typing in is not clearly marked.** A focused text box gets a 1 pixel border change and a glow that measures 1.07 to 1. The brand guide asks for a 2 pixel Emerald ring. | R-32 | Keyboard users lose their place. From the code and the contrast figures; not seen live. |
| 3 | **Four kinds of link are too small to tap reliably.** Measured heights: "Your lessons" in the top bar 21px, the back link 18px, "Change" (card) 15px, "Not now" and "Back" 21px. The minimum is 44px. | R-03 | Thumbs miss them. |
| 4 | **On a narrow phone (320px) the top bar breaks.** "Your lessons" wraps onto two lines and the bar grows from 69px to 77px. | R-03 | Looks broken on small or zoomed phones. |
| 5 | **The Google sign-in button is wider than its card on most phones.** It is fixed at 320px, and the space inside the card is 238px on a 320px phone and 308px on a 390px phone. On the test copy a 320px stand-in stuck out of the card on both sides. | R-03 | First thing a new parent sees. Measured with a stand-in, not Google's real button. |
| 6 | **Buttons that are working look unchanged.** After tapping "Add a card" or "Approve with your bank" the button is switched off but looks exactly the same, and nothing says it is loading. | R-27, R-39 | People tap again or think it is stuck, at the moment they are paying. |
| 7 | **Time chips shown before sign-in look tappable but do nothing.** On a coach's booking page, a signed-out visitor sees the same chips as the bookable ones. | R-26 | A dead control at the point where a new student decides to book. |
| 8 | **No link to the Terms, the Privacy policy or Support on any student page.** The pages take sign-ups and card details. All three pages exist on hicoach.app. | R-38, C-5 | Trust, and people have nowhere to turn. |
| 9 | **Apple's sign-in script holds up the rest of the page** while it loads from Apple's server (Google's does not). | R-40 | Slow first view on a weak connection. |
| 10 | **Nothing changes when a mouse is over a button or link,** and dropdowns show the arrow cursor instead of the hand. | R-39 | Matters on a laptop only. |
| 11 | **"Your lessons" has no main heading when there are lessons,** the top bar is not marked as navigation, and the "cancel my place" pop-up is not marked as a dialog. | R-39 | Screen-reader users land with no title. Invisible to everyone else. |
| 12 | **New chat messages are not announced to screen readers** when they arrive on the open page. | R-39 | A blind parent would not know the coach replied. |

### MEDIUM

| # | Finding | Rule | Why it matters |
| --- | --- | --- | --- |
| 13 | **The last row of every details list is large and bold, whatever it is.** It was meant for the price. On a lesson with a distance charge, "Distance charge $5.00" is larger than "Price $80.00"; on the card page "Expires" is; on the payment page "For Chloe" can be. | R-06, R-31 | The eye goes to the wrong number. Seen on the test copy. |
| 14 | **Sentences about money are in the smallest text (12px):** a package's terms, "Nothing is charged until he accepts", what a cancellation costs, who is told. | R-06 | The lines a parent most needs to read are the hardest to read. |
| 15 | **Every card has a shadow.** The brand guide says shadows are for raised cards only. On "Your lessons" three to five cards all float. | R-12 | When everything is raised, nothing is. |

### LOW

| # | Finding | Rule | Why it matters |
| --- | --- | --- | --- |
| 16 | **The student pages do not carry the app's look.** Your 7 Dec decisions (one dark Ink band holding the most important thing, numbers leading, faces) are in the coach app but not here: every page is pale cards on a pale page. Swap the logo and it could be any booking site. | R-20, Sterile default | The largest visual change on this list, and it needs your direction first: for example the next lesson's day and time in an Ink band at the top of "Your lessons". |
| 17 | **Emerald is used for general information boxes** (the coach's policy, notes, "What each student pays"), though the brand guide says emerald means "now or yes". And things that need the student's answer are shown in emerald (the coach asks to move a lesson) or in error red (the bank wants to approve a payment), not in the amber you added for "this needs your answer". | R-29, one accent | The colours stop meaning anything. Needs your say: does amber apply to students too? |
| 18 | **The footer says "Coach more. Chase less."** to students and parents. The brand guide marks that line coach-facing; the student line is "Verified coaches. Seamless booking." | C-1 | Speaks to the wrong reader on every page. |
| 19 | **Getting around is an afterthought.** "Holidays" and "Your children" are two loose links under "Your lessons", "Your card" has no link from there at all, and the top bar does not show which page you are on. | Navigation shell | A parent cannot find where to change their card. |
| 20 | **Two expanders look like plain links:** "Sign in with email and password" and "Report or block" show no arrow, so nothing says they open. | R-39 | Small. |
| 21 | **On a laptop every page is a phone-width column** (520px). | R-03 | May be fine as a choice; it has never been decided. |
| 22 | **Text sizes are fixed in pixels,** so they ignore a larger default text size set in a desktop browser. Zooming still works. | Text that cannot zoom | Small; the brand guide asks for text scaling. |
| 23 | **One style ("notice") is defined twice with two different looks,** and the result on screen is an accident of the order. | C-1 | Housekeeping; no visible change if tidied. |

## What passed

- No invented numbers, reviews, badges or claims. No em dashes, emoji or decorative icons.
- No gradients, glows, glass or patterns. The palette stays within the brand colours.
- All 15 text colour pairings pass (the lowest is 4.61 to 1, links on the grey page).
- Every empty page says what to do next, and every error says what happened in words, not colour
  alone.
- Every field has a visible label. Every control is a real button, link or form field, so the
  keyboard reaches all of them.
- No sideways scrolling at 320, 360 or 390 pixels on the test copy. Buttons, chips, tick boxes
  and list rows are 44px or taller.
- Nothing moves on its own.

## What I would fix first

1, 3, 5, 6, 7 and 8: they affect a parent booking and paying on a phone, and each is a small
change. Then 13 and 14. Number 16 is worth doing but needs a short design conversation with you
first, and 17 needs one answer from you.
