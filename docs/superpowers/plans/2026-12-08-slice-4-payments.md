# Slice 4: payments with Airwallex

Plan of 8 Dec 2026. Joshua said to build payments "as a payment facilitator", with HiCoach as "the
business tool for these individual coaches". What that means, and the details Claude chose, are in
the spec, `docs/requirements.md`, under "Payments: HiCoach as the coaches' business tool, 8 Dec
2026". Other parts of the spec this slice carries out: "Fees and payments", "Charging and credits",
"Distance surcharges", "Recurring lessons" (failed holds), "Payouts and earnings" and "Decisions from
the plan review, 7 Dec 2026" (Money).

## What already exists

- Lessons record how they would be paid, not a payment: `Lessons::Payment` works out the card part
  from the rate, the length and the reserved credit, and projects the hold from the 6-day rule.
  Cancellations, waivers and weather reports record their decision ("hold released", "charged in
  full") in words only.
- `Fees` holds the fee and the S$1.04 minimum charge.
- `coach_earnings` and `withdrawals` exist for Home's month figures and the sample data. Nothing
  creates an earning from a real payment, and there is no pending and available split.
- Students have no app yet (slice 7). They confirm lesson links and join group classes on web pages
  served by the backend, signed in with a session cookie. Those pages confirm without paying.
- Jobs run on Solid Queue (`config/recurring.yml`): on the test site inside the web server, so only
  while it is awake.
- Notifications are recorded but not sent (slice 8). The admin panel is slice 13.
- When this was written there were no Airwallex keys. The test keys are in the test site since 9 Dec 2026,
  and saving and holding a card have been tried (pull request #186).

## How Airwallex is used

- One HiCoach account takes every payment; the coach is recorded on HiCoach's side. If Airwallex
  wants each coach registered with it (open decision 13), that is added to the payout piece.
- A login becomes an Airwallex "customer", known to Airwallex only by HiCoach's id for it.
- A saved card is an Airwallex "payment consent": permission to charge the card later with the
  student absent. It is made by a zero-amount payment that Airwallex's own card form completes in
  the browser, 3-D Secure included.
- A hold is a payment that is authorised and not captured. The charge at the lesson's end captures
  it, for the same amount or less. Releasing a hold cancels the payment.
- Airwallex tells HiCoach about changes through webhooks (signed messages to an address on the
  backend). HiCoach also asks Airwallex directly before it believes anything the browser says.
- `Payments.gateway` is the one place that talks to Airwallex (`Payments::Airwallex`); tests use
  `Payments::Fake`. Without keys payments are off and the pages work as before.

## Pieces (each its own pull request)

- **A, saving a card (this pull request):** the Airwallex connection; the saved card; "Your card" at
  `hicoach.app/account/card`; a lesson link needs a card before it can be confirmed when part of it
  is paid by card; the Cloud Shell block for the test keys.
- **B, the money on a lesson:** a `payments` record for each hold and charge; the card check at
  booking for a card saved earlier; the hold 6 days before (at booking when the lesson is nearer); the
  charge at the lesson's end for what credits don't cover, with the minimum charge and the
  nothing-to-pay rule; a hold replaced when the place or time changes the amount; the hold released
  or the charge made when a lesson is cancelled, waived or stopped for weather, as each rule already
  says in words; a failed hold cancels the lesson, and the third in a series ends the series; a
  bank's 3-D Secure request on a hold gives the student a page to approve it on; Airwallex's webhooks;
  "HICOACH" on card statements. The coach's lesson screens then show what really happened ("S$80
  held", "S$80 charged"), not a projection. Built in parts: **B1** (8 Dec 2026) the `card_payments`
  record, the hold at confirming and by `CardHoldsJob`, a failed hold cancelling the lesson and
  the third ending a series, the release for a cancellation that isn't charged, "HICOACH"; **B2**
  (8 Dec 2026) the charge at the lesson's end and at a charged cancellation, with the earning
  (`Payments::Charge`, `CardChargesJob`); **B2b** (8 Dec 2026, open decision 22 answered: a card
  declined after the lesson must never happen) a lesson still without its hold at its deadline
  (`Payments::PlaceHold.deadline`: 24 hours before, or when free cancellation ends) is cancelled, and
  a hold the lesson has outgrown (moved more than 6 days past it, or costing more) is replaced;
  **B2c** (9 Dec 2026, the safety net Joshua chose for when it still happens) a lesson whose card
  says no at its end is recorded as unpaid (`UnpaidCharge`, `Payments::Unpaid`): staff see it in the
  admin panel, the payer can't confirm a lesson link until it is paid on "Your card", and the
  coach's earning is recorded when the money arrives; **B3a** (9 Dec 2026) Airwallex's messages
  (`POST /webhooks/airwallex`, `Payments::Webhook`, `Payments::Sync`): a hold dropped at Airwallex
  is recorded as released and replaced, an approval given is recorded as held, and a saved card
  whose permission ended stops being the student's card; **B3b** (9 Dec 2026) the 3-D Secure page,
  "Approve your payment" (`Payments::Approval`, `/account/pay/:lesson_id`): a fresh payment for the
  lesson that Airwallex's form completes with the student there, reached from a lesson link, the
  student's lesson page and "Your card"; **B4** (9 Dec 2026) the coach's lesson screen says what
  has really happened on the card (`Coach::LessonCardMoney`): held, waiting for the bank, not held
  yet, charged, unpaid, or cancelled because the hold failed, with a second sentence (`payment.note`)
  under "Price and payment".
- **C, earnings and the wallet:** an earning from each real charge, after the fee; pending until the
  lesson's 48-hour contest window closes, then available; the wallet in the coach app with both
  amounts; a withdrawal takes what is available and is listed for the coming Sunday; the coach's
  bank account, kept with Airwallex. Built on 8 Dec 2026, ahead of B: the wallet's two amounts,
  withdrawing (`Coach::Wallet`, `Coach::Withdraw`) and the Wallet tab in the app. Still to come:
  the earning from each real charge (with B) and the bank account.
- **Singapore cards only (9 Dec 2026, decided by Joshua):** a card is saved only if Airwallex says
  it was issued in Singapore (`Payments.card_allowed?`, `Payments::SaveCard`), and a payment the
  bank approves on any other card is let go at once (`Payments::Sync`). The test site also takes
  American test cards (`AIRWALLEX_TEST_CARD_COUNTRIES`), since Airwallex has no Singapore test card.
- **D, chargebacks:** Airwallex's dispute messages; the amount comes off the coach's wallet, which
  can go below zero and then pauses withdrawals; the evidence kept for each lesson. Built on 9 Dec
  2026 (`CardDispute`, `Payments::Chargeback`, `payment_dispute.*` in `Payments::Webhook`): the
  disputed amount is an earning below zero while the bank has the money and goes back when the
  dispute is won or dropped; a withdrawal not yet paid is reduced first; the coach is told and sees
  it in the wallet and on the lesson's screen; staff see a "Disputes" page in the admin panel.
  A disputed lesson's evidence on one page for staff, to print or save as a PDF, was built 20 Dec 2026
  (`Admin::DisputeEvidence`), for a lesson and, the same day, for a group class place.
- **E, Apple Pay and Google Pay** on the card page, once HiCoach's web address is registered with
  Airwallex and Apple.
- **With the admin panel (slice 13):** Joshua approves the Sunday list and the transfers are sent
  from Airwallex; the buffer kept for refunds and chargebacks.
- **With the group classes work:** the card step on a class's join page, and what a class charges.

Packages, credits and PayNow are slice 5.

## What can't be checked until the test keys exist

Piece A's tests run against a stand-in for Airwallex, written from Airwallex's documentation. The
real card form in the browser and the real answers from Airwallex have not been seen. The first thing
to do once the keys are stored is to add one of Airwallex's test cards on the test site and fix
whatever differs.

## Waiting on Joshua or others

- Airwallex's message address and its secret, set up with `docs/deploy/staging.md`, step 9.
- Airwallex's written copy of its answer (open decision 13). No lawyer's review is needed (open decision 14).
- Airwallex's prices (open decision 2).
