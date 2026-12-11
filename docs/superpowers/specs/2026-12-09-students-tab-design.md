# The coach's Students tab: design

Written 9 Dec 2026 with Joshua. For his approval before anything is built.

## Why

The Students tab is in the coach app's bottom tabs and left menu, but it opens "Students is coming in
a later update". It is the only place in the menu that leads nowhere, and later pieces (Earnings,
insights, the holiday outlook) point to students. Joshua's words for what it does: "see his
students, how many lessons they have had, how much he has earned from them, last lesson had,
package credits left and action buttons".

## What the coach sees (Decided by Joshua, 9 Dec 2026, unless marked)

A list of the coach's students, one row per child (Decided: "One per child"). A parent who pays
for two children shows as two rows. Each row:

```
Chloe · 9 this year · Lisa Moh pays
14 lessons · S$1,120 earned · Last lesson Sat 5 Dec
████████░░  Lisa has 3 h of tennis credit left, expires 30 Nov 2027
[ Message ]  [ New lesson ]  [ Package ]
```

The three buttons are always one row of three equal buttons, icon above a short word (Joshua,
9 Dec 2026: buttons of different widths that wrapped onto two or three lines looked "very non
uniform"). Screen readers hear the whole action: "Message Lisa", "New lesson for Chloe", "Send
Lisa a package".

Details Claude filled in (Recommended, for Joshua to correct):

- **Who is on the list:** everyone the coach has as a student today, the same people New lesson's
  student picker finds (a learner and the person who pays for them). Someone who bought a package
  but hasn't booked yet is not on it, as the spec already says ("joins the coach's Students when
  they book or confirm their first lesson").
- **Lessons:** lessons actually taught with this coach, from the start (completed lessons). A
  charged late cancellation isn't a lesson, but its money counts in "earned".
- **Earned:** what reached the coach's wallet from this student's lessons after HiCoach's fee,
  from the start: lesson charges, charged cancellations, package credit used, and package money
  paid upfront or expired unused, counted for the student the way Home's "Your students" card
  counts it. A chargeback takes its amount off. Shown as "S$1,120 earned"; with nothing yet,
  left off.
- **Last lesson:** the date of the last lesson taught. A student with none taught yet shows
  "No lessons yet" and, when one is booked, "Next lesson Sat 12 Dec".
  Since 12 Dec 2026 (Recommended: Claude's choice, from issue #263) every student with a lesson
  booked shows it, on a line under the figures: "Next lesson Sat 12 Dec, 11:00 am".
- **Credit left:** credit belongs to the person who pays (spec, Charging and credits, rule 9), so
  the line names them: "Lisa has 3 h of tennis credit left, expires 30 Nov 2027", the sentence the
  lesson screen already uses. One line per sport with credit; none with no credit. When the credit
  came from a package, a bar shows how much of that package is used, like the lesson card's
  package bar. Two children of one parent show the same credit, because either can use it.
- **Buttons:**
  - "Message" opens the chat with whoever pays (Lisa, for Chloe). With no chat yet it opens a
    new one, as the lesson's "Message" does.
  - "New lesson" opens New lesson with this student already picked.
  - "Package" opens "Send a package" with this student already picked. When the coach has no
    package on offer it opens Packages to add one, so the row keeps its three buttons.
  - Tapping the row itself does nothing for now: a student's own page is not part of this piece.
- **Order:** the most recent lesson first; students with none taught yet at the top, by when they
  joined. Same date, by name.
- **Search:** a box above the list, by the student's or the payer's name, as in New lesson.
- **Top of the screen:** "Students" and the count, "12 students".
- **Nobody yet:** "Your students show here once they book or confirm a lesson.", with the Invite
  and New lesson buttons.
- **Two parents for one child** (rare): still one row for the child. Lessons and earnings add up
  both parents' bookings. The credit lines name each parent with credit. "Message" goes to the
  parent who booked the latest lesson; the other's chat stays in Messages.
- **On a computer:** the list sits beside the left menu at its usual width, one row under another,
  as other screens do.
- **Speed:** the whole list comes in one request. No paging until a coach has several hundred
  students.

## How it is built (Decided by Joshua, 9 Dec 2026)

A new list on the server made for this tab, `GET /api/v1/coach/students/overview` or similar. The
server works out every figure; the app only shows them (spec: "The figures come from the backend;
the app never works them out"). It reuses what Home and the lesson screen already do:
`CoachStudent` for who is a student, `CoachEarning` for earned (as `Coach::HomeStudents` adds up a
month), `Credits.balance` and `Credits.line` for credit left, and the lesson card's package bar.

Approaches that were weighed:

1. A new server list for this tab (chosen). Matches the rule that figures come from the server,
   and "earned" agrees with Home. Costs one new endpoint.
2. Adding the figures to New lesson's student search. Less new code, but that search is kept small
   (50 names) and fast for the picker, and money sums would slow it and cut off big lists.
3. The app adding up the figures from the lesson lists. Dropped: against the spec's rule, and its
   totals could differ from Home's.

Two pull requests, both with tests: the server list first, then the screen.

## Not in this piece

- A page for one student (their lessons, notes, history).
- Filters (packages only, quiet students) and other orders.
- Students who haven't booked in 30 days, credits expiring soon and rankings: those belong to
  Earnings and insights (slice 12).
- Group-class-only students: they appear only if they are a `CoachStudent` today.

## Must not happen

- A figure the app adds up itself, or one that disagrees with Home or the wallet.
- A student's phone number or email shown on the list.
- A row for someone who is not the coach's student.

## Left to the builder

The endpoint's exact name and shape (documented in `docs/api/README.md` with an example in
`docs/api/examples/`), the queries, and the screen's widgets, following `docs/brand.md`, the
anti-slop design rules and the existing list rows and package bar.
