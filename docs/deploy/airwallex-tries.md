# What only the real Airwallex can tell us

HiCoach's tests talk to a stand-in that we wrote ourselves, from Airwallex's public pages. This page lists what HiCoach counts on and nobody has seen
the real Airwallex do. Tick each point on Airwallex's **test site** (the sandbox) before the opening. No real money moves there.

- **Written** on 26 Dec 2026 from Airwallex's pages and our code. The script was tried against a stand-in only, so a button or a word may differ.
- **The script stops at the first surprise**, asks nothing but the test site, and shows no key and no card number.

## Joshua's part, as short as it gets (about 35 minutes, 10 of them waiting; nobody has timed it)

**Why you:** steps 1 and 4 need your sign-in at Google, or that of somebody you let into the Google Cloud project `hicoach-app`.

1. - [ ] **Airwallex's messages: only look** (2 minutes). They were set up already: the test site's release of 26 Dec 2026 ran with them on. In the sandbox open **Developer → Webhooks** and the subscription whose
   address ends in `/webhooks/airwallex`. Under **PaymentDispute** and under **Transfer** every event must be ticked. One isn't? Tick it and save: the secret key stays as it is.
   No such subscription there? Then do [staging.md](staging.md), step 9.
2. - [ ] **One more box on the test key** (once). In the sandbox: **Settings → Developer → API keys**, the three dots beside the test key, **Edit API key**. Under **Simulations** tick **Simulations**, Write.
   It lets the script make a dispute, or a payout that fails. **Never tick it on the real key.**
3. - [ ] **A test card** (once). [joshua-steps.md](joshua-steps.md), C2, step 1.
4. - [ ] **One paste.** Open Cloud Shell, paste this and press Enter:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/staging/airwallex-tries.sh -o airwallex-tries.sh && bash airwallex-tries.sh
   ```

   **It says 404?** Then the repository is private by now. Open `deploy/staging/airwallex-tries.sh` on GitHub, press **Download raw file**, then in Cloud Shell the three dots → **Upload**, and
   paste `bash airwallex-tries.sh`.

   It does points 1, 2, 4, 5 and 7 by itself. Then, for point 3, it says **YOUR TURN** twice: accept an enquiry in the sandbox, and later refund a payment there. It gives you the number to look for each time.
5. - [ ] **One answer back.** Copy everything it printed and send it to Claude, whatever the last line says.

**The rest, an hour later or another day** (about 30 minutes, 15 of them waiting). Points 8, 6 and 9, with two clicks on the test site that it asks for:

```sh
bash airwallex-tries.sh 8 6 9
```

"No such file"? Paste the line of step 4 with ` 8 6 9` behind it. After something was put right, only that point can be tried again: `bash airwallex-tries.sh 4`.

Points 10 to 12 need no Google sign-in: anybody with the test site's sample sign-ins and a sign-in to the sandbox can do them, and Claude can do the HiCoach half.

## The points, the most money at risk first

### 1. Nothing is taken, sent back or paid out twice

- [ ] **What it does:** the six checks of [joshua-steps.md](joshua-steps.md), C2. Done those already? It does them again.
- **Right:** "All 6 are right. Nothing more to do."
- **If not:** an answer that gets lost can charge a student, refund a card or pay a coach twice.

### 2. A payout the bank sends back after it was paid

- [ ] **What it does:** takes the payout of point 1 to paid, and then lets the bank turn it away because the account is closed. It looks again a minute later.
- [ ] **By hand, after it:** open **Settings → Developer → Events** in the sandbox and click `payout.transfer.failed`. Under **Request payload**, does `"data"` begin with `"object"`, or with the payout itself?
  Send Claude which one.
- **Right:** PAID, then FAILED or CANCELLED. `failure_reason` still names the closed account a minute later. The event is there, with HTTP status 200.
- **If not:**
  - No event, or one that HiCoach reads in the wrong place: HiCoach asks about a paid payout for 3 days only. One sent back later stays "Paid" for the coach, who doesn't have the money.
    Only the morning comparison (point 8) would tell staff.
  - Another word than PAID, FAILED or CANCELLED at the end: the payout stays "Being sent", and staff get an email after 3 days.
  - No reason a minute later: no harm (HiCoach keeps the first one), but tell Claude.

### 3. A bank's enquiry: does accepting it refund the student by itself?

Airwallex's pages say both. HiCoach follows the one that says no: staff make the refund themselves, and then record it.

- [ ] **What it does:** makes an enquiry about S$10. **You** accept it under **Payments → Disputes**. It waits 10 minutes and looks for a refund. Then **you** make one, under **Payments → Payment Activity → All payments**, and it looks again.
- **Right:** the enquiry has a `created_at`, `amount` 10, `stage` RFI and `status` ACCEPTED. No refund came by itself. The one made by hand is in the list, with `created_at`,
  `amount`, `payment_intent_id` and a `status`.
- **If not:**
  - A refund came by itself: staff who then make one too **send the student the money twice**. Tell Claude before anybody answers a real enquiry.
  - The refund made by hand isn't in the list, or has no `created_at`: staff can't record it, so the coach keeps money that HiCoach gave back.
  - The enquiry has no `created_at`: a refund made before HiCoach heard of the enquiry can't be recorded. The rest works.

### 4. A dispute: the bank takes the money, and gives it back

- [ ] **What it does:** makes an enquiry that grows into a dispute, asks for a refund meanwhile, and lets HiCoach win. Then a second one that is lost.
- **Right:** the first keeps its `id` when it grows, and becomes PRE_CHARGEBACK or CHARGEBACK. The refund of S$4 is refused with a `code`. The first ends WON or REVERSED and the second LOST.
  Both are in the list of what changed. Each has `amount`, `created_at` and `payment_intent_id`.
- **If not:**
  - Another `id` after it grew: HiCoach sees two disputes of one payment. It has rules for that, but tell Claude.
  - The refund was made: a student can get the money from us and from the bank.
  - Another word at the end: HiCoach goes on treating the dispute as open, so the coach's wallet waits.
  - No `payment_intent_id`: HiCoach can't tell which lesson it is about, and the coach keeps money the bank took back.
  - Missing from the list: a dispute whose message got lost is never found.

### 5. Less is taken than was held

For example, S$80 is held and the price goes down before the lesson.

- [ ] **What it does:** holds S$10, takes S$4, and tries to take S$6 more.
- **Right:** SUCCEEDED, `captured_amount` 4. The S$6 is refused with `invalid_status_for_operation`.
- **If not:**
  - Refused: a lesson that got cheaper can't be charged, and the coach isn't paid.
  - `captured_amount` is 10: the student paid too much.
  - `captured_amount` is `null`: after a lost answer HiCoach can't see how much was taken.
  - The S$6 is taken too: more was taken than the lesson cost, or the rest stays held on the student's card.

### 6. The bank says no

- [ ] **What it does:** asks **you** to save the card `5307 8373 6054 4518` as Lisa, and holds S$80.51 and S$80.05 on it, which that test card always refuses. Put `4035 5010 0000 0008` back afterwards. If the first card
  can't be saved, tell Claude.
- **Right:** `code` is `issuer_declined` both times. HiCoach also knows `provider_declined`, `risk_declined`, `authentication_declined`, `3ds_not_supported`, `no_3ds_liability_shift` and
  `card_brand_not_supported`.
- **If not:** HiCoach doesn't count another word as the bank's no. It keeps trying the same card, and the lesson isn't handled the way a declined card is.

### 7. How a refund ends, and how soon Airwallex's lists show something

- [ ] **What it does:** refunds S$4 of S$10, and looks in the lists at once, after 10 seconds and after 70.
- **Right:** the refund and the payment are in the lists at once. The refund goes from RECEIVED to ACCEPTED, and perhaps SETTLED, and keeps its `request_id`. The list says whether more follow.
- **If not:**
  - In the list later than 30 minutes: HiCoach lets staff send the money another way after that, so **a refund could go out twice**. The same time counts for payouts.
  - No `request_id`: HiCoach can't find a refund whose answer was lost.
  - Another last word than ACCEPTED or SETTLED: the refund stays "on its way", and staff get an email after 7 days.

### 8. Airwallex's own list of what moved

HiCoach compares its books with this list every morning.

- [ ] **What it does:** prints the list of the last day. It comes at least an hour after the others, because a line can be late. Claude reads it.
- **Right:** a line for each payment, refund, payout and lost dispute. `source_id` is a number that was printed before, or a payment's attempt (it begins with `att_`). A payment has a `fee`.
- **If not:** the comparison says that it couldn't compare, or calls a right payment missing. No money goes wrong by it, but nobody would be told when some does.

### 9. A hold that is let go

- [ ] **What it does:** asks **you** to book a lesson as Lisa and accept it as Daniel, cancels its hold at Airwallex, and looks 15 minutes later for a new one.
- [ ] **By hand, after it:** under **Settings → Developer → Events**, does `payment_intent.cancelled` have status 200?
- **Right:** CANCELLED, then a no with `invalid_status_for_operation`. The message has status 200. Within
  15 minutes there is a new hold for the same lesson.
- **If not:** HiCoach believes in a hold that is gone. It finds out when the lesson has ended and the charge fails.

### 10. A whole lesson, and a package

- [ ] **Do:** as Lisa and Daniel on the test site: ask for a lesson later today, accept it, and look an hour after it ended. Then buy a package as Lisa, by card.
- **Right:** the lesson's payment is **Succeeded** in the sandbox, for exactly the price in the app. Daniel's Wallet has his share. The package shows at once, and was paid once.
- **If not:** coaches aren't paid for lessons that were given, or students pay for a package they don't have.

### 11. Airwallex's messages

- [ ] **Do:** after the points above, open **Settings → Developer → Events** in the sandbox and filter on **Failed**.
- **Right:** nothing failed. There are messages of all four kinds: `payment_intent`, `payment_consent`, `payment_dispute` and `payout.transfer`. A test event that you sent yourself doesn't count: it is signed with another key and gets 400.
- **If not:** all of them failed with 400: the secret isn't the right one, or Airwallex signs in another way than its page says. HiCoach then hears of nothing by itself. It asks every few minutes to every hour, so most
  things come right later.

### 12. PayNow sent back

- [ ] **Do:** as Lisa, buy a package with PayNow (the test site pays it by itself in seconds). In the sandbox, refund S$1 of it as in point 3.
- **Right:** the refund is taken and ends as ACCEPTED or SETTLED.
- **If not:** money paid by PayNow can't go back the way it came, and staff have to pay it back by hand.

## Only with real money (Joshua)

The test site can't answer these. The steps are in [joshua-steps.md](joshua-steps.md), S, tries 6 and 7, and the questions in [airwallex-emails.md](airwallex-emails.md).

| | What must hold | If not |
|---|---|---|
| a | A Singapore card says that it is Singapore's, typed in and also through Apple Pay and Google Pay | HiCoach refuses a card whose country Airwallex leaves out, so that student can't pay |
| b | A hold lasts the 6 days from holding it to the lesson. Airwallex says 7 for most cards, and that a bank may drop it earlier | HiCoach holds again. If the bank then says no, the lesson can be cancelled |
| c | A real payout arrives, and says so | Coaches ask where their money is |
| d | The fee on a real payment is 3.3% + S$0.50, and 1% + S$0.50 for PayNow | HiCoach earns less than it counts on. The weekly comparison says so |
| e | Card statements say HICOACH | Students don't know the charge and dispute it |
| f | A refund can fail after ACCEPTED, or it can't. Airwallex's page says the money then comes back to our account later | HiCoach counts it as given back. Only the morning comparison would show it |

## Where each of these is in the code (for Claude)

The stand-in is `backend/app/services/payments/fake.rb`, the real one `airwallex.rb` beside it, the messages `webhook.rb`. When an answer differs, change the stand-in first, so that a test fails, and then the code.
Airwallex's API pages mark every field named above as optional, apart from a payout's `id`, `status`, `request_id`, amount and `created_at`.
