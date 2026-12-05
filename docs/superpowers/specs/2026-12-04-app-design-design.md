# HiCoach v2 app design: how we design it, and area 1 (coach core)

Date: 4 Dec 2026. Status: approved by Joshua, 5 Dec 2026.

This document sets how the v2 app's screens get designed before Claude Code builds them in Flutter,
and what the first design area, the coach core, must contain. Areas 2 to 5 get their own short
design notes when we reach them; their scope is listed at the end so nothing falls between them.

Source of truth for rules: `docs/requirements.md`. This document never changes a business rule;
where a screen depends on one, it names the section. Brand: `docs/brand.md`.

## Why

v2 is a rebuild with a new UI and user experience. Joshua, coaching on v1 himself, named what is
wrong today (his words, 4 Dec 2026):

1. Weekly recurring lessons only appear the day before, which makes planning very difficult.
2. Rescheduling means the coach cancels and asks the student to rebook; a student who wants to
   move a lesson also has to cancel and rebook.
3. Lesson cards have no notes, so facts such as the condo unit number for the security guard are
   easy to forget.
4. Parents want to tell their own lessons apart from their child's, and to choose easily who is
   taking a lesson.
5. Parents find WhatsApp easier. The coach wants to lock in the date there and send a link the parent
   confirms at once on the web or in the app, rather than hoping they book in the app later.
6. Confirmed lessons must appear in Google Calendar, and cancelled ones must be deleted from it.
7. Coaches and students need to set holiday periods easily; affected students are told, the lessons
   in that period are cancelled, and recurring lessons resume afterwards.
8. Students need to pay with Apple Pay and Google Pay.

The design succeeds if each of these is visibly solved on the screen where the problem happens,
not hidden in a menu.

## Principles (Joshua's, 4 Dec 2026)

- **Start somewhere, never from zero.** A new coach's home must not show discouraging zero
  earnings. (Supported by the endowed progress effect: a 10-stamp card with 2 stamps pre-filled was
  completed by 34% of customers against 19% for a plain 8-stamp card; Nunes & Drèze, 2006.)
- **Invitations first, discovery second.** Most launch coaches are new to HiCoach. Their students
  come both from the coach's invitations and from HiCoach, with more emphasis on invitations.
- **Recurring lessons with the same coach** are what the app is built around; finding a coach is a
  side feature.
- **An invited student does not see other coaches.** They can find "Find a coach" only if they go
  looking for it.

## Goals

- Settled, high-fidelity screens for area 1 that Claude Code can build in Flutter without asking
  how anything looks or behaves.
- Clickable journeys for the flows that cross screens (listed below).
- A filled HiCoach design system that areas 2 to 5 reuse, so later areas are faster.

## Non-goals

- No business-rule changes. Fees, holds, credits, cancellation and refunds stay as the spec says,
  and the app only displays what the backend returns (root `CLAUDE.md`).
- Not designing areas 2 to 5 now (scope listed at the end).
- No Android-specific variants in this round: screens are drawn at iPhone size (390 × 844) and
  Flutter adapts them; platform differences are noted where they matter (Apple Pay vs Google Pay).
- No dark theme in this round (the brand's dark tokens are for dark surfaces such as the home
  header, not a full dark mode).

## Anti-goals (a failure even if it works)

- A new coach opening the app to S$0.00 and empty lists.
- Rescheduling that still feels like cancelling and rebooking.
- A student invited by their coach being shown other coaches.
- Recurring lessons that cannot be seen a month ahead.
- Copy that says "session" or "class" for a booked hour (brand: always "lesson").

## Approaches considered

| | Approach | Trade-off | |
| --- | --- | --- | --- |
| A | Design in Claude Design: fill the HiCoach Design System, then design each area as phone screens on a Design canvas, key journeys clickable; Claude Code builds the approved screens in Flutter | One translation step from design to Flutter; fastest to iterate; Joshua can comment, compare and edit | **Chosen** (Joshua, 4 Dec 2026) |
| B | Design directly in Flutter, reviewed as a web build | What is approved is what ships; every change is slower and Joshua can't adjust it himself; code is locked in before flows are settled | Kept for the build itself |
| C | Quick clickable HTML prototype (like the website's drawn phones) | Fastest feel for journeys; throwaway and only roughly styled, so a design step is still needed | Not used |

Order of areas (proposed, not objected to): 1 coach core, 2 student and parent core,
3 coach business, 4 find a coach (app and /explore), 5 admin panel.

## Where the work lives

- **Design system:** the existing, still empty "Design System" artifact
  (https://claude.ai/artifact/Wt7V7WFQELdyeddMNE7CZ2), renamed "HiCoach". Filled from
  `docs/brand.md` and the Flutter theme in `mobile/lib/app/theme/` (exact values, no new colours),
  with the core components from brand.md (primary and secondary buttons, Book pill, verified badge,
  coach card) plus the ones area 1 needs: lesson card, status chip, segmented control, bottom sheet,
  list row, empty-state card, progress steps, text field, date and time picker rows.
- **Screens:** the existing, still empty Design canvas (https://claude.ai/artifact/Y3sxKFgBNy7ApATXUyVBPU),
  titled "HiCoach app", one page per area. Area 1 is the first page.
- **The Screen Specs PDF (65 screens)** is reference only: it predates the December decisions (it
  has Hot Slots, says "session", and lacks payment links, booking from chat, parents, multi-sport,
  distance surcharges, rain and insights).
- **Sample content:** Singapore names and places, tennis only for now (Joshua, 4 Dec 2026), the people
  already used on the website (coach Daniel Reyes; students Marcus Tan, Lisa Moh, James Wu, Priya Lim
  and others) and their generated photos.

## Area 1: coach core, screen by screen

Each item names the spec section it displays. "New" marks something decided in this conversation
that the spec does not hold yet; the spec gets those lines when this document is approved.

### 1.1 First run for a new coach
- Sign-in (spec: Payment links, Sign-in): Google, Apple, and email for existing users.
- Coach setup path that starts part-done: account and sport count as done, so the coach first sees
  "2 of 6 done". Remaining steps: photo and showcase video, rate (and packages, optional), weekly
  hours, invite your students. Each step is short and can be skipped and returned to.
- v1 coaches skip the setup path and land on the full home with their migrated lessons and earnings
  (spec: Data migration).

### 1.2 Home
In this order (Joshua: lessons for the day, money coming in, something motivating):
1. **Today:** each lesson's time, who it is for (parent and child shown as "Ethan (Mrs Lim)"), place,
   and the private note's first line.
2. **Money coming in:** this week's expected earnings from booked lessons, the wallet balance, and
   the next Sunday payout (spec: Payouts and earnings; amounts come from the backend).
3. **On your way:** milestones (first lesson, first 5 students, first package sold, which unlocks
   paid upfront: spec, Lesson packages) until there is history; then this month against the coach's
   best month.
- Never a large S$0.00: an empty section shows its next step instead ("Your first lesson pays S$80
  into your wallet", "Set your hours so students can book", "Invite a student").
- An "Invite" action is always one tap from home.

### 1.3 Schedule
- Day and week views; recurring series visible 4 weeks ahead as real lessons, each marked as part
  of a series (spec: Recurring lessons, "4 weeks, on a rolling basis").
- Tabs or filters for requests waiting, upcoming, completed, cancelled.
- Holiday periods shown as shaded days.

### 1.4 Lesson card and lesson details
- Card: time, student (and child), place, status, series mark, and the private note's first line
  (problem 3).
- Details: title; the three notes (private coach note, note for the student, the student's note:
  spec, Roles and features, "Class title and note"); place and who books the court; price and how it
  is paid (credits or card, from the backend); actions: Reschedule, Cancel, Message, Report rain.
- Editing anything on a series lesson asks "This lesson only" or "This and all later lessons"
  (spec: Recurring lessons).
- Cancel asks the reason first (weather, the student asked, other), because what the student is
  charged and whether the coach gets a penalty point depend on it (spec: Cancellations); the screen
  shows the outcome the backend returns before the coach confirms.
- Message opens the chat with that student (chat and its booking card are designed in area 3);
  Report rain opens the rain flow (area 3).

### 1.5 Requests
- Booking and reschedule requests with Accept and Decline, the student's note, and for a series,
  one acceptance for the whole series (spec: Booking a lesson; Recurring lessons).

### 1.6 Reschedule (problem 2)
- One action on the lesson: pick a new time from free slots, send; the lesson shows "Reschedule
  requested" until the other side answers; the original time stands until then (spec: Rescheduling,
  rules 1 to 8). The student-proposed version appears as a request (1.5).

### 1.7 Create a lesson and send it as a link (problem 5)
- Fields (spec: Payment links): student (search existing, or "New student", or "for a child"),
  date and time, repeat or not (start date and how often), place (coach enters, or left to the
  student), who books the court, title, notes. Price from the coach's rate plus any travel fee,
  shown before sending.
- Send: the phone's share sheet with WhatsApp first and a ready message; the lesson then shows
  "Waiting for Mrs Lim to confirm" until the link is answered.
- The same flow sends a package instead of a lesson.

### 1.8 Invite students (new)
- One "Invite" entry with three choices: your booking page, a lesson (1.7), a package.
- Add existing students in bulk: from the phone's contacts or typed name and mobile, then one tap
  per student opens WhatsApp with a ready message (the coach's own WhatsApp; no paid messaging).
- An invited student lands on that coach only (spec: deep links remember the coach).

### 1.9 Holidays (problem 7)
- Coach sets a date range; the app lists the lessons it will cancel (all of them) and the students who
  will be told; confirm cancels those lessons and notifies the students; recurring series resume
  after the range.
  **New**: the spec had student holidays only (Recurring lessons, "Holiday periods"); the coach
  version's rules are under "Coach holiday rules" below.

### 1.10 Google Calendar (problem 6)
- Connect in setup or settings; a connected state shown in the schedule (spec: Google Calendar sync).
  Busy times from the calendar shown as blocked in the coach's availability.

### Clickable journeys in area 1
1. New coach: sign in, setup path to "Invite your students", send the first invite.
2. Lock in a lesson on WhatsApp: create lesson, send link, the lesson appears as waiting, then
   confirmed in the schedule and in Google Calendar.
3. Reschedule a series lesson: "This lesson only", request sent, accepted, moved.
4. Holiday: set dates, see affected lessons and students, confirm.

## Decided in this conversation, not yet in the spec

- Coach holidays that cancel every lesson in the range, notify the students and let series resume.
- Coaches can waive the late-cancellation rule for a student who cancels inside the window.
- Apple Pay and Google Pay wherever a student pays, not only on payment links.
- Invited students never see other coaches, but can reach "Find a coach" if they look for it.
- Invitations are the main way coaches bring students; the coach's setup path counts invites.
- The home leads with today's lessons, then money coming in, then motivation; new coaches never
  start at zero.

## Left to the designer and builder (calls made here, open to correction)

- Exact layout, spacing and component styling, within brand.md.
- Phone size 390 × 844; the bottom tabs for coaches: Home, Schedule, Students, Messages, Wallet.
- The wording of empty states and the ready-made WhatsApp messages (brand voice; "lesson" always).
- Where the setup path lives once done (it collapses to a small card, then disappears).

## Coach holiday rules (Joshua, 5 Dec 2026)

- The coach sets a date range; every lesson inside it is cancelled. There is no per-lesson choice.
- Students are notified with the dates and when their lessons resume; series pause and resume after
  the range; the lessons leave both Google Calendars; the coach's availability is blocked for it.
- A coach-cancelled lesson is never charged: holds are released and reserved credits return (spec:
  Cancellations, "Coach cancels").
- Penalty (confirmed): the coach's own standard is the spec's fixed 24-hour rule for coach
  cancellations, not the window the coach sets for students. Lessons more than 24 hours away: no
  penalty. A holiday set less than 24 hours before a lesson: the coach gets a penalty point for each
  such lesson and the student a full refund in credit hours (the reserved credits go back); the
  student never gets money back in this case. A card-paid lesson is never charged and gets no
  credit hour (Joshua, 5 Dec 2026).
- A lesson the student was paying by card: the hold is released and the card is never charged
  (Joshua, 5 Dec 2026).

## Waiving a late cancellation (Joshua, 5 Dec 2026)

- The coach sets the student cancellation window (hours, default 24). A coach can make an exception
  for a student who cancels inside it: waiving the late-cancellation rule. The student gets the
  lesson back as credits, as if they had cancelled in time (confirmed).
- In area 1 this is an action on a lesson the student cancelled late: "Waive late cancellation".

## Later areas (scope only)

2. Student and parent core: "my coach" home, booking for me or a child, paying with Apple Pay,
   Google Pay or card, the payment-link web page, reschedule and cancel, holidays, credits.
3. Coach business: packages, students and credits, wallet and withdrawals, insights (including the holiday outlook calendar), availability
   and calendar sync settings, chat and its booking card, rain reports and coach-issued credit refunds.
4. Find a coach: the in-app side feature and hicoach.app/explore.
5. Admin panel.
6. Coach on a computer: a browser version of the coach app, wanted by Joshua at a later stage, after the mobile app (5 Dec 2026). Scope not decided yet.

## Then

Once Joshua approves this document: an implementation plan for the design work (fill the design
system, then area 1 screens and journeys), then review rounds on the canvas, then a build plan for
Claude Code to implement area 1 in Flutter.
