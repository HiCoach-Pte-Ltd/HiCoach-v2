# HiCoach v2 roadmap

Written 7 Dec 2026, after the plan review (`docs/reviews/2026-12-07-plan-review.md`). It maps every
feature in `docs/requirements.md` to the piece of work that builds it, and marks what must be ready
when v2 replaces v1.

This page is a map, not a plan. Each slice still gets its own plan, written after its open questions
are answered. The order of slices 3 to 15 is Claude's recommendation, for Joshua to change.

## The launch line

"Cutover" is the night v2 replaces v1: the old app is switched off, the data is moved to Google Cloud,
and v2 goes out as an update on the same App Store and Google Play listings (spec, Cutover plan).

Decided 7 Dec 2026: everything in the spec is built before cutover, except the items under
"After launch" at the end of this page. Nothing else is deferred.

## Where things stand (7 Dec 2026)

| Piece | State |
| --- | --- |
| Slice 1: foundations, sign-in, Home, Schedule | Merged (pull request #28) |
| Forgotten password | Built on the branch `claude/affectionate-lovelace-kwxnkb`, not merged |
| Slice 2: coach journeys, backend and app screens (all 22 tasks) | Merged on 7 Dec (pull requests #30 and #29). Nobody has tapped through it on a phone yet |
| Joshua's 7 Dec answers, built into slice 2 | Merged on 7 Dec (pull request #32; slice 2 handover, section 11). Nobody has tapped through it on a phone yet |
| Removing or changing a coach holiday | Merged (pull request #36) |
| Coach app in the browser, with a layout for computers | Merged (pull requests #37 and #39) |
| Staging and coach.hicoach.app | Written (`.github/workflows/staging.yml`, `docs/deploy/staging.md`); waits for Joshua's one-time setup |
| Slice 13, admin panel, piece A: staff sign-in, the staff list, the chats (8 Dec, asked by Joshua ahead of the order) | Merged (pull requests #93 and #98). Piece C (coaches, the verified badge, penalty points, sports, reports dealt with) merged too (pull request #111). The Sunday payouts, decided 9 Dec (automatic sending; bank accounts kept with Airwallex only): the coach's bank account on the server (pull request #127) and the Payouts page in the admin panel, which sends the transfers (pull request #129), are merged; only named staff approve payouts (decided 9 Dec, pull request #134); the bank account screen in the coach app is built (its own pull request, 9 Dec). Settling an unpaid lesson from the admin panel (HiCoach pays the coach, or marked paid outside the app; decided 9 Dec) is merged (pull request #160; a fix to its "are you sure" question is pull request #170); the warning when the hold check stops is merged (pull request #163). The Students page (decided 9 Dec: the list, one student's page, last seen) is merged (pull request #174). Its three staff actions: extending a credit's expiry (pull request #175) and changing an upcoming lesson, with a weekly lesson's later weeks and a place picked on the map (#177), are merged; stopping a student booking (#176) is built. None of it has been tried in Airwallex's test environment yet, and real payouts wait for open decision 13. Plan `docs/superpowers/plans/2026-12-08-slice-13-admin-panel.md` |
| Everything below slice 2 | Not planned |

## Next, in order (Decided 7 Dec 2026)

1. **Build Joshua's 7 Dec answers into slice 2's code.** Done and merged on 7 Dec (pull request
   #32; the list is under Slice 2 below; what
   was built is in the slice 2 handover, section 11). Editing or removing a coach holiday is merged
   too (pull request #36). Still to build from that day: a reschedule request that offers several
   times. Slice 2's wording
   list (slice 2 handover, sections 6.2 and 11.3) waits until Joshua can see the screens on a phone.
2. **A staging backend on Cloud Run and a Codemagic test build**, so Joshua can use slice 2 on a
   phone. Decided 7 Dec 2026: the coach app is published at coach.hicoach.app against staging, as a
   test site until cutover; the workflow is written and waits for the setup in `docs/deploy/staging.md`. It also proves the deploy path, the sign-in settings and the iPhone build. Joshua supplies
   the items in the slice 1 handover's section 8; the hosting choices are decided (spec, Decisions from the plan review).
3. **A trial of the whole money loop in Airwallex's test environment**: one lesson link, the student's
   confirm page, the card check, a hold, a charge, the coach's earning, a payout. It is a trial to
   find out what Airwallex really does, not the payments slice. Joshua supplies Airwallex test keys
   (as a secret of the cloud environment, never in the repo or in chat).
4. **Slice 3 onward.** Joshua asked on 7 Dec 2026 for the whole coach side to be built, in this order
   (Recommended by Claude, accepted the same day): slices 3, 6, 10, 4, 5, 8, 9, 12, then 14. Each
   slice's questions are still answered in one sitting before it is built.

Small things to do along the way:

- A set-up script for cloud sessions (Ruby 3.4.13, Flutter 3.50.1, PostgreSQL), written and tested
  inside a cloud session from the handover's "Workspace setup that worked", so a new session doesn't
  spend about 10 minutes building Ruby. Joshua adds it to the cloud environment's settings once.
- Move the progress notes and rulings that are still in the slice 2 plan into the slice 2 handover
  (`docs/handover/2026-12-06-slice-2-handover.md`), which replaces the slice 1 handover.

## How the work is run (Decided 7 Dec 2026)

- A slice's open questions are answered in one sitting before its plan is built.
- A plan file holds the plan. Progress notes and rulings go in the handover file.
- A slice is merged in pieces small enough to review in one sitting: the backend first, then the app
  screens.

## Every feature, and the slice that builds it

### Slice 1: foundations (merged)

Accounts and roles; sign-in with email, Google and Apple, including Apple on Android; linking Google
to an existing account; the coach's Home with the month's money; Schedule and the lesson lists;
sample data; the fee calculation with the S$1.04 minimum.

### Slice 2: coach journeys (merged)

Answering requests (accept, decline, competing requests, the answer deadline); accepting a series,
its held time, skipped weeks, lessons created 4 weeks ahead; lesson details; the coach rescheduling
one lesson or changing a series; suggested other times; the coach cancelling; waivers, full or
partial; the coach reporting weather; a coach holiday; penalty points recorded; notifications
recorded but not sent; money and credit decisions recorded but not carried out.

Follow-ups that belong with it: the 7 Dec answers, merged on 7 Dec in pull request #32
(early cancellation is free; a free lesson gives no
credit; a clashing series is accepted with its clashing weeks skipped; a lapsed reschedule tells the
side that asked; withdrawing an unaccepted link; weather for one lesson only, within 2 hours; a typed
reason for "Other"; one notification for "all later"; the long-holiday warning; overlap with a
holiday; who a "told" line names; "credits" on the cancel sheet); and, not built yet, editing or
removing a coach holiday (decided 7 Dec: removing a future holiday restores its series weeks that are
more than 24 hours away); a reschedule request that offers several times (decided 7 Dec).

### Slice 3: lesson links and the student's confirm page

The coach creates a lesson (one-off or a series) and sends it as a link; link addresses and their
random codes; "New student" and claiming a link; the web confirm page with Google or Apple sign-in;
the booking details page; when links close; the coach's public booking page address; Invite students;
editing a lesson's title, notes and place; who books the court. This is the first page a student
sees, and the Airwallex trial uses it.

### Slice 4: payments with Airwallex (being built)

Joshua said on 8 Dec 2026 to build it, with HiCoach as the coaches' business tool and payment
facilitator (spec, "Payments: HiCoach as the coaches' business tool"). The plan is
`docs/superpowers/plans/2026-12-08-slice-4-payments.md`; the trial of the money loop (step 3 above)
happens piece by piece on the test site once the Airwallex test keys are stored.

Saving a card with 3-D Secure; Apple Pay and Google Pay; the zero-amount card check at booking; the
hold 6 days ahead; the charge at the lesson's end; failed holds, and a series ending after 3; the
charge at cancellation; the minimum charge and the nothing-to-pay rule; HiCoach's fee (3.6% + S$1
from 11 Dec 2026, and 3.6% + S$0.50 + S$0.50 an hour on a package); distance
surcharges charged to the card; earnings from real charges; the wallet with available and pending
money; withdrawals and Sunday payouts; coaches' payout accounts; chargebacks; "HICOACH" on card
statements. It carries out the money decisions slices 2 and 3 only record.

### Slice 5: packages and credits

Packages of 10 or 20 lessons with a discount and an expiry; credit batches, reservations and
soonest-expiring first; "Paid upfront" and "Paid per lesson"; PayNow, shown first at package
checkout; package links; coach-issued credit refunds; credit given back by waivers, weather and early
cancellations made real; expired credits; a coach who leaves.

### Slice 6: coach set-up

Availability; smart scheduling with travel time; minimum booking notice; sports and rates, and adding
a new sport; distance surcharge tiers; the cancellation window and weather step settings; price
rises; the profile picture and showcase video; the six coach tags; the fee and a suggested price
shown wherever a coach types a price (Decided 11 Dec 2026).

### Slice 7: student and parent core (web first, then the app; being built)

Joshua answered its questions on 8 Dec 2026 (spec, "Student side, 8 Dec 2026"): the web pages at
hicoach.app come first, in seven pieces, and the app's student screens follow. The plan is
`docs/superpowers/plans/2026-12-08-slice-7-student-side.md`. The web pages, pieces 1
to 6, are built (11 Dec 2026). Next are the app's student screens, in ten pieces that start with
drawings for Joshua to agree: `docs/superpowers/plans/2026-12-11-student-app.md`. The drawings are
agreed, signing in to either side is built, and so is the server for Home, Lessons and a lesson's
page (11 Dec 2026); their screens are next. Piece 7, links that open the app,
comes after them.

The student's "my coach" home; booking from the booking page, several lessons in one go, for me or a
child; parent accounts and children; the student rescheduling and cancelling, with the early-cancel
wording (decided 7 Dec: cancelling early is free); student holidays, and a coach's holiday for one student; picking another
time for a skipped week; student weather reports and the coach's approval; coach no-show; the
48-hour contest window; links that open the app, and Android's install referrer.

### Slice 8: notifications

Push, email (Amazon SES) and in-app delivery; the reminder schedule; the alarm-style pop-up; the
coach's daily briefing; the student's lesson reminder; the notification settings screen. First a
check of what iPhone and Android allow (decided 7 Dec).

### Slice 9: calendars

Google Calendar for coaches and students (events created, moved and deleted; busy times block
availability; students see which slots are free for them); Apple Calendar through the phone.
Google's verification of the Calendar permission takes time and should be started early.

### Slice 10: chat

Chat carried over from v1, as text and cards with no photos or videos (a button opens WhatsApp for
those); WhatsApp numbers at sign-up; the lesson card and the booking page card; "Seen"; report and
block; messages from HiCoach staff; the coach's response time (spec, Chat, 8 Dec 2026).

### Slice 11: find a coach

hicoach.app/explore and "Find a coach" in the app; matching by location; search by sport and tag;
reviews and ratings; favourite coaches; the verified badge; a coach at 5 penalty points hidden from
search; promotion banners; HiCoach's promo codes and coaches' own.

### Slice 12: coach insights

Month by month: earnings, cancellations, weather stops, hours taught, how full the schedule is;
students who haven't booked in 30 days; students with unused credits; upcoming earnings, student
no-shows, answer speed, profile views; the holiday outlook calendar. Added 8 Dec 2026: the earnings
dashboard (monthly averages, earnings lost by reason, top students, time periods, graphs, and eight
more figures such as real hourly earnings and a yearly income statement), and on the lesson card the
previous notes, the chance of rain and rain check, and the package progress (spec, Coach Home, lesson
cards and earnings data). The weather lines need a weather source (open decision 16) and the chat.
Earnings, Stats, Students away and, on 11 Dec 2026, the last parts (booking page views, returning
students, weather by time of day, the yearly income statement, and travel once a month for each
coach) are built. Left open: whether to add a "Student didn't show up" button, without which no-shows
can't be counted.

### Slice 13: admin panel

Started 8 Dec 2026 at Joshua's request; pieces A (sign-in, staff list, chats; pull requests #93 and #98) and C (coaches,
sports, penalty points; pull request #111) are merged. The plan is
`docs/superpowers/plans/2026-12-08-slice-13-admin-panel.md`.

Staff sign-in with HiCoach Google accounts and 2-step verification; reading chats, with every chat
opened logged; the dispute log and contests; coaches who aren't answering; verifying coaches; promo
codes and banners; settings.

### Slice 14: group classes

A coach creates a class with a capacity, a description and a prerequisite; students join by link or
find it in the app; classes hidden from particular students; what happens when a class isn't full;
paying per class or by monthly subscription. Decided 7 Dec 2026: at launch. It needs its own design
session with Joshua first (open decision 8), and it may fit better earlier in the order once designed.

### Slice 15: the move from v1

The import script and its rehearsals on a copy of the live data; the Stripe card export to Airwallex;
cards that don't transfer; coaches setting up payout accounts; account closing and the data retention
jobs; the privacy policy and terms; new passwords and keys; the cutover night and its go or no-go
check (spec, Cutover plan).

### After launch

- AppsFlyer, for iPhone fresh-install links and install attribution (spec: planned for later).

## Things only Joshua can do, and when they are needed

| What | Needed for |
| --- | --- |
| Confirm with Airwallex what the card check, a payout and a chargeback cost (open decision 2) | Before launch: HiCoach's fee is fixed, so the prices change what HiCoach keeps, not what is built |
| Airwallex test keys, stored with the Cloud Shell block in `docs/deploy/staging.md`, step 7 | Trying cards on the test site (slice 4) |
| Ask Airwallex what it needs from each coach when HiCoach is their payment facilitator (open decision 13) | Slice 4's wallet and payout pieces |
| The Codemagic settings, Apple Developer changes and backend secrets in the handover's section 8 | Staging and the test build |
| The one-time setup in `docs/deploy/staging.md` (Cloud Shell script, the coach site in Firebase, the DNS record for coach.hicoach.app, one GitHub variable) | Staging and coach.hicoach.app |
| Start Google's verification for the Calendar permission | Slice 9, but it takes weeks |
| Airwallex's written confirmation of the wallet setup, and the lawyer's review (open decision 14) | Before any real payment is taken |
| Ask Airwallex to turn on a name per payment ("dynamic descriptor") on the live account, or check that the account's registered business name already reads as HiCoach. Without it card statements show the registered name, not the "HICOACH" the backend sends (seen on the sandbox, 9 Dec 2026) | Before any real payment is taken |
| Confirm the data retention draft with the accountant or lawyer | Slice 15 |
