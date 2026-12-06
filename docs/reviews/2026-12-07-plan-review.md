# Review of the whole plan, 7 Dec 2026

For Joshua. A read-through of the plan as it stood on 7 Dec 2026, looking for gaps, cost, efficiency,
user experience and missing functions. Nothing here is decided: most sections end with a question
numbered like the section, and each recommendation is Claude's, yours to accept or change (the spec's
"Recommended" label).

**What was read:** `docs/requirements.md`, the slice 1 and slice 2 plans (`docs/superpowers/plans/`),
the app design spec (`docs/superpowers/specs/2026-12-04-app-design-design.md`), the handover
(`docs/handover/2026-12-05-slice-1-handover.md`) and the data retention draft, all as on
`feature/slice-2-coach-journeys` at 39fbf06. The built backend and app were spot-checked (schema,
recurring jobs, services, production database setup, the app's packages).

**Not read:** the data model doc, the design canvases, `docs/brand.md` in full, the website.

**How sure:** points marked "checked" were confirmed in the files or the code. Prices from Airwallex and
the Cloud SQL connection limit come from public pages that disagree slightly; confirm them before
relying on them. Legal points are flags for a lawyer, not legal advice.

## Joshua's answers, 7 Dec 2026

The decisions are recorded in `docs/requirements.md` ("Decisions from the plan review, 7 Dec 2026",
"Group classes" and "Open decisions") and the order of work in `docs/roadmap.md`. The text below this
section is the review as written, before the answers.

| # | Answer | State |
|---|---|---|
| 1 | Airwallex told Joshua 2.9% + S$0.50 for Singapore cards; he is confirming. At that price HiCoach keeps 0.5% + S$0.50 of a card payment (S$0.90 on S$80), more than the table below shows | Recorded; other prices open |
| 2 | Yes, run the Airwallex trial | On the roadmap |
| 3 | Yes, staging and a test build before slice 2's app screens | On the roadmap |
| 4 | Yes, write the roadmap | Done: `docs/roadmap.md` |
| 5 | Yes, split slice 2 | On the roadmap |
| 6 | Yes: available and pending; withdrawals take available money only | Decided |
| 7 | The charge is retried until the end of the day; then the lesson stays cancelled with no credit; rebooking is not blocked | Decided |
| 8 | No grace: a failed hold cancels the lesson at once | Decided (unchanged) |
| 9 | The coach gets the money for expired credits | Decided; each credit rounded down, leftover cents on the last |
| 10 | A coach can't leave while they have obligations; students get back per-lesson package money still held; the admin panel shows coaches who aren't answering | Decided; the upfront shortfall is open |
| 11 | Bookable group classes, with capacity, links or joining in the app, pay per class or by monthly subscription | Decided, at launch; needs its own design |
| 12 | No cap for now; removal from search stays 1 month, points reset after 14 days | Decided |
| 13 | Removing a future holiday restores its series weeks | Decided: only lessons more than 24 hours away come back; one-off lessons stay cancelled and the coach is shown which |
| 14 | Yes: a go or no-go check before release, and no going back after it | Decided |
| 15 | Not for now | Decided |
| 16 | Yes | Decided |
| 17 | Yes, PayNow first, all on one screen | Decided |
| 18 | Yes to all three: always on for production, chat connection on the chat screen only, a cap on instances | Decided |
| 19 | Yes | On the roadmap |
| 20 | Yes | On the roadmap |
| 21 | Yes, move progress notes to the handover | At Task 22 |
| 22 | None wait: all seven are essential | Decided |
| 23 | After seeing the wording, Joshua leaned towards making early cancellation free instead. Also: a student can offer several times when rescheduling | Open (early cancellation); Decided (several times) |
| 25 | Yes, as long as it adds no cost (it doesn't: the copy is on the phone) | Decided |
| 26 | Yes | Decided |
| 27 | Yes | "Open decisions" fixed; the other two at Task 22, on the slice 2 branch |

## Summary

| # | Finding | Why it matters |
|---|---|---|
| 1 | The fee barely covers card costs | About S$0.58 kept on an S$80 card lesson, at public rates |
| 2 | Payments are built last, but slices already record money decisions | Rework if Airwallex behaves differently from the spec |
| 3 | Nobody has used the app on a phone | Feedback arrives late, after work is built |
| 4 | No roadmap from spec to slices, and no launch cut line | Features with no home; no way to say "done enough to launch" |
| 5 | Slice 2 is one very large change | Hard to review, merge and test in pieces |
| 6–16 | Eleven rule gaps in the spec | Each needs a decision before its slice is built |
| 17–22 | Cost and efficiency | Hosting, rework, setup time, launch scope |
| 23–26 | User experience | Disputes, locked money, weak signal, notification load |
| 27 | Documents out of step | Three places where the documents contradict each other |

## The five that matter most

### 1. The fee barely covers card costs

HiCoach's fee is 3.4% + S$1 per payment, rounded up (spec, Fees and payments). Public Airwallex rates
in Singapore are about 3.3% + S$0.50 for local cards, about 3.6% + S$0.50 for international cards, and
about 1% for PayNow.

| Payment | HiCoach's fee | Airwallex's cost (public rates) | HiCoach keeps |
|---|---|---|---|
| S$80 lesson, local card | S$3.72 | about S$3.14 | about S$0.58 |
| S$80 lesson, international card | S$3.72 | about S$3.38 | about S$0.34 |
| S$1,000 package, local card | S$35.00 | about S$33.50 | about S$1.50 |
| S$1,000 package, PayNow | S$35.00 | about S$10.00 to S$10.50 | about S$24.50 to S$25.00 |
| Lesson paid with credits | S$0 | S$0 | S$0 (the fee was taken on the package) |

Out of what HiCoach keeps come chargeback fees, HiCoach-paid promo codes, hosting, Codemagic, email and
any Airwallex payout or hold fees. The spec records no Airwallex rates at all (checked), so it cannot
show whether the business covers its costs.

**Question 1.** What are HiCoach's actual Airwallex rates, including any fee for a hold that is released,
a zero-amount card check, a payout and a chargeback? **Recommended:** write them into the spec next to the
fee, with a table like the one above, so every later money decision can be checked against it.

### 2. Payments are built last, but everything depends on them

Slice 2 records charges, holds and credit decisions as rows for a later payments slice to carry out
(slice 2 plan, "What each journey records but does not carry out"). The spec's money rules rest on
Airwallex doing several things together: a zero-amount card check at booking, a hold 6 days ahead,
charging less than the hold, moving a hold when a lesson moves, splitting money to coaches, paying out
PayNow money, and charging imported cards with nobody present. Airwallex confirmed most of these by
email (30 Nov 2026); none has been tried.

**Question 2.** Run a short trial of the whole money loop in Airwallex's test environment before more
slices record money decisions? **Recommended:** yes, as the next piece of work after slice 2's backend:
one lesson link, the student's confirm page, card check, hold, charge, the coach's earning, a payout.

### 3. Nobody has used the app on a phone

Slice 1 is merged and slice 2 is half built, tested only by automated tests. There is no staging backend
and no deploy workflow (handover section 8), and Joshua's PC cannot run the backend (Docker Desktop
fails to start). Joshua's feedback on 6 Dec changed built work several times (Home's money wording, empty
states, fee rounding, "weather" for "rain", credit shown in hours and minutes).

**Question 3.** Set up a staging backend on Cloud Run and a Codemagic test build now, before slice 2's
app screens are built? **Recommended:** yes. It also proves the deploy path, the sign-in settings and
the Codemagic iOS step, none of which has run for real.

### 4. No roadmap from spec to slices, and no launch cut line

The design spec lists six areas, and two slices have plans. Nothing maps every spec feature to a slice,
or says which features v2 must have on cutover day. These features are assigned to no slice or area
(checked against the design spec's "Later areas" and both plans' "Out" lists):

- Notification delivery (push, email), the alarm-style pop-up, the daily briefing, reminders
- Reviews and ratings, favourite coaches, promo codes and promotion banners
- Coach no-show, the 48-hour contest window, the dispute log
- Deep links and the Android install referrer
- The v1 data import, the Stripe card export, the cutover itself
- Editing or removing a coach holiday; a holiday for one student
- Penalty points hiding a coach from search; the verified badge
- Account closing and the data retention jobs

**Question 4.** Write one roadmap page: every spec feature, the slice that builds it, and a line marking
what must be ready at cutover? **Recommended:** yes, before the slice 3 plan. Because v2 replaces v1 on
the same store listing, the cut line must include everything v1 users rely on today.

### 5. Slice 2 is one very large change

`feature/slice-2-coach-journeys` is 57 commits, 151 files and about 11,500 added lines with 11 of 22
tasks done (checked). The repo's rule is "keep changes small enough to review in one sitting".

**Question 5.** Split slice 2 into several pull requests? **Recommended:** merge the backend (Tasks 1 to
14) as one pull request when it is done, then the app screens as one or two more.

## Rule gaps in the spec

Each of these needs a decision before the slice that builds it.

### 6. Pending and available wallet money

A lesson's earnings are paid out only after its 48-hour contest window closes (spec, Reports and
contests). The wallet has one balance, and an earning carries no "available from" date (checked:
`coach_earnings` has `amount_cents`, `source`, `earned_at`). A lesson taught on Saturday would look
withdrawable for Sunday's payout.

**Question 6.** Should the wallet show two amounts, available and pending? **Recommended:** yes:
"S$1,486 available" and "S$160 available from Mon 14 Dec", with Withdraw taking only what is available.

### 7. A charge with no hold behind it

A student who cancels is charged at the moment of cancellation, even in advance. More than 6 days ahead
there is no hold yet, so the charge can fail. The spec does not say what happens then.

**Question 7.** If that charge fails, what happens? **Recommended:** the lesson is still cancelled and the
student gets no credit back until the charge succeeds; they are asked to fix the card, and can't book
again with that coach until they do.

### 8. A failed hold cancels the lesson at once

The spec cancels a lesson immediately when its hold fails. It already gives time in two other cases: a
3-D Secure request (until the end of the day before the lesson) and cards lost at cutover (2 weeks). A
card that fails once for a passing reason loses the lesson 6 days ahead.

**Question 8.** Give a failed hold the same grace as a 3-D Secure request? **Recommended:** yes: tell the
student at once, retry daily, and cancel at the end of the day before the lesson.

### 9. Expired credits on "paid per lesson" packages

With "paid per lesson", the package money sits with Airwallex and reaches the coach as each credit is
used. The spec does not say who gets what is left when credits expire unused. Per-credit rounding is
still marked open in the same paragraph.

**Question 9.** Who receives the money for expired credits: the coach, or HiCoach? And how are amounts
that don't divide to the cent rounded? **Recommended:** the coach receives it when the credits expire;
round each credit down and put the leftover cents on the last credit.

### 10. A coach who leaves

For "paid upfront" packages, HiCoach takes the value of unused credits from the coach's wallet and
refunds the students. Nothing says who covers the students when the wallet holds less than that (the
coach may have withdrawn it). "Paid per lesson" packages are not covered at all.

**Question 10.** Who covers a shortfall, and what happens to per-lesson packages when a coach leaves?
**Recommended:** per-lesson package money still held is refunded to the student; for a shortfall on
upfront packages, ask the lawyer (see 15), because the answer is a liability HiCoach may be taking on.

### 11. Group lessons

"Group Lessons" is one of the six coach tags on the student web app. A lesson holds one learner and one
payer (checked: `lessons.learner_id`, `lessons.payer_id`).

**Question 11.** Is a group lesson a tag only at launch, or bookable? **Recommended:** a tag only at
launch; the coach sends each student their own lesson link.

### 12. Penalty points on a sick day

A coach gets one point for each lesson cancelled less than 24 hours ahead, including through a
short-notice holiday. At 5 points the profile leaves search for a month. A coach who is ill and cancels
five lessons that day is hidden for a month from one event.

**Question 12.** Cap points for one event? **Recommended:** at most 2 points for lessons cancelled in one
action (a holiday, or "this and all later").

### 13. Holidays can't be undone

Setting a holiday cancels every lesson in the dates at once. Editing or removing a holiday is "not
built" (slice 2 plan) and no later slice owns it. A wrong date range can't be reversed.

**Question 13.** When is editing or removing a holiday built? **Recommended:** with slice 2's follow-ups.
Removing a future holiday restores its series weeks; one-off lessons it cancelled stay cancelled and the
coach is shown which.

### 14. Cutover has no way back

The cutover plan has four stages and no step for what happens if v2 fails on the night or in the first
days, once new bookings and payments are in the new database.

**Question 14.** Add a rollback rule to the cutover plan? **Recommended:** a go or no-go check before
releasing v2 in the stores (the point of no return), and for after it, a written rule that problems are
fixed forward, with the old system kept read-only.

### 15. The legal review covers the wallet only

The spec sends the wallet setup to Airwallex and a Singapore fintech lawyer. Three other rules are worth
putting to the same lawyer: package credits (prepaid, expiring, not refundable), charging a card for a
lesson cancelled well in advance and returning credit instead of money, and who refunds students when a
coach leaves (see 10).

**Question 15.** Add these to the lawyer's brief? **Recommended:** yes, in the same review.

### 16. Admin panel access

HiCoach staff can read student and coach chats in the admin panel. The spec does not say how staff sign
in, who can see what, or that their actions are logged (the retention draft assumes a security log).

**Question 16.** What are the admin sign-in rules? **Recommended:** Google sign-in limited to HiCoach's
own accounts with two-step verification, and a log line for every chat opened.

## Cost and efficiency

### 17. Steer package buyers to PayNow

PayNow is the one payment where the margin is healthy (see 1). The spec offers it for packages only.

**Question 17.** Show PayNow first at package checkout? **Recommended:** yes, with cards and Apple Pay or
Google Pay under it. A student still needs a saved card for distance surcharges.

### 18. Hosting set-up

- **Cold starts.** Cloud Run scaling to zero means the first request after a quiet spell waits for Rails
  to start. **Recommended:** keep one instance always on at launch; it costs a few dollars a month.
- **Chat connections.** An open chat connection keeps a Cloud Run instance billed for as long as it is
  open. **Recommended:** open it only while the chat screen is showing; everything else uses push.
- **Database connections.** The backend opens four connection pools (main, cache, queue, cable; checked
  in `backend/config/database.yml`), and the small Cloud SQL machine reportedly allows about 50
  connections (unconfirmed). **Recommended:** set a maximum instance count on Cloud Run, and check
  `max_connections` on the real database.

**Question 18.** Accept these three for the Cloud Run deploy task?

### 19. Decide rules before building

Tasks 4b and 4c (slice 2) and F1 and F2 (slice 1) all redid built work after decisions made on 6 Dec,
and fee rounding went from down to up the same day.

**Question 19.** Before each slice's plan is built, go through its open questions in one sitting?
**Recommended:** yes. Slice 2's open questions 2 to 8 are the current batch; some change work already
built (Task 11).

### 20. Set-up time for each cloud session

Each cloud session builds Ruby 3.4.13 from source, about 10 minutes, then installs Flutter and
PostgreSQL. **Recommended:** save a cloud environment with these installed, or add a set-up script the
environment runs once.

**Question 20.** Set that up?

### 21. The plan file is also the progress log

The slice 2 plan is 1,635 lines; about 95 of them are progress notes that every new session reads along
with the plan. **Recommended:** keep the plan as the plan, and move progress notes and rulings to the
handover file.

### 22. Launch scope

Candidates to leave until after cutover, because v1 has none of them and none is among the eight
problems the design spec sets out to solve: Apple Calendar sync, the holiday outlook calendar, coach
promo codes, the booking card in chat, coaches adding a new sport, the showcase video, students reading
their own Google Calendar on the booking page.

**Question 22.** Which of these wait until after cutover? (Part of question 4's cut line.)

## User experience

### 23. Early cancellation charges the card

A student who cancels a week ahead is charged in full at once and gets credit with that coach, which
expires. This is decided. Expect questions and card disputes unless the booking page and the cancel
screen both say it plainly before the student confirms.

**Question 23.** Approve wording for both screens when the student side is designed? **Recommended:**
"Cancel now and you are charged S$80 today. You get 1 h of credit with Daniel, to use by 12 Dec 2027."

### 24. Weekly holds on debit cards

With a weekly series, each lesson is held 6 days ahead, so the student always has one lesson's money
held. On a debit card that is their own money, unavailable. No change proposed; say it on the series
booking screen.

### 25. Weak signal at courts

The app keeps no copy of Home or Schedule (checked: no storage package besides the sign-in token). A
coach with poor reception at a court sees an error screen instead of today's lessons.

**Question 25.** Keep the last loaded Home and Schedule on the phone and show them, marked "Last updated
8:45 am", when there is no signal? **Recommended:** yes, read-only; actions still need a connection.

### 26. Notification load

The reminder schedule includes a reminder every 30 minutes in the last 3 hours, ignoring quiet hours,
and every 10 minutes for weather reports. On iPhone, breaking through Focus needs Apple's time-sensitive
permission, and an alarm that sounds on silent needs a special approval from Apple. There are no
notification settings for users in the spec.

**Question 26.** Check what iPhone and Android allow before the notification slice is planned, and add
a small settings screen? **Recommended:** yes; a user who turns notifications off entirely is worse for
HiCoach than a quieter schedule.

## 27. Documents out of step

Checked in the files:

- `docs/requirements.md`, "What happens to the held amount": a weather cancellation still gives "1 credit
  to book with that coach again". The later rule (6 Dec) is the lesson's length.
- `docs/requirements.md`, "Open decisions": lists 1 item. Open as of today: per-credit rounding (marked
  open in Payouts and earnings), slice 2's open questions 2 to 8, the Declined chip, the scope of the
  coach's computer version, and questions 6 to 16 above.
- The handover (section 7.3, item 8) lists password reset as an open question. The spec has it decided
  (6 Dec), and it is built on the branch `claude/affectionate-lovelace-kwxnkb` (3 commits, not merged).
- The handover file is still named for slice 1 and now carries slice 2's state too.

**Recommended:** fix the first two in the spec now; fold the handover into a slice 2 handover at Task 22.

## Sources for prices and limits

- [Airwallex Singapore fee schedule](https://www.airwallex.com/en-sg/terms/fee-schedule)
- [Stripe vs Airwallex comparison (Airwallex)](https://www.airwallex.com/sg/blog/comparison-stripe-vs-airwallex)
- [HitPay's Airwallex comparison](https://hitpayapp.com/sg/airwallex-alternative) (a competitor's page)
- [Cloud SQL connection limits (DEV Community)](https://dev.to/gleb_otochkin/demystifying-max-connections-limit-in-cloud-sql-for-postgresql-55o6)
- [Cloud SQL quotas and limits](https://docs.cloud.google.com/sql/docs/quotas?hl=en)
