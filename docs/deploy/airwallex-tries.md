# What only the real Airwallex can tell us

HiCoach's tests talk to a stand-in that we wrote ourselves, from Airwallex's public pages. This page lists what HiCoach counts on and nobody has seen
the real Airwallex do. Tick each point on Airwallex's **test site** (the sandbox) before the opening. No real money moves there.

- **Order:** the most money at risk first.
- **Time:** about 2 hours, guessed from the number of steps. Nobody has timed it. Points 1 to 5 come first, and take about an hour of it.
- **Written** on 26 Dec 2026 from Airwallex's pages and our code. Nothing here has been run, so a button or a word may differ.

## Who

| Points | What is needed |
|---|---|
| 1 to 9 | **Joshua**, or somebody he lets into Google Cloud's project `hicoach-app`: they are pasted in Cloud Shell. Also a sign-in to Airwallex's sandbox |
| 10 to 12 | Anybody with the test site's sample sign-ins and a sign-in to the sandbox. Claude can do the HiCoach half |
| "Only with real money", at the end | **Joshua**, with a real card and a real bank account |

## Before you start (15 minutes, once)

- [ ] **Airwallex's messages.** Do [staging.md](staging.md), step 9: it tells the sandbox where to send its messages. **Joshua**: it needs Google Cloud and GitHub.
- [ ] **One more box on the test key.** In the sandbox, open **Settings → Developer → API keys**, press the three dots beside the test key, then **Edit API key**. Under
      **Simulations** tick **Simulations**, Write. It lets the pastes below make a dispute or a failed payout on request. **Never tick it on the real key.**
- [ ] **A test card.** [joshua-steps.md](joshua-steps.md), C2, step 1.
- [ ] **The helpers.** Open Cloud Shell and paste this. It prints "Ready." The keys stay in Secret Manager and are never on the screen. Every request goes to the
      sandbox's address. When Cloud Shell was closed, paste it again.

```sh
awx() { # awx GET|POST address [what to send]
  local id key token base=https://api.sandbox.airwallex.com/api/v1 version=()
  id=$(gcloud secrets versions access latest --secret=staging-airwallex-client-id --project=hicoach-app) || return 1
  key=$(gcloud secrets versions access latest --secret=staging-airwallex-api-key --project=hicoach-app) || return 1
  token=$(printf 'x-client-id: %s\nx-api-key: %s\n' "$id" "$key" | curl -sS -X POST -H @- "$base/authentication/login" | jq -r .token)
  case "$2" in *transfers*) version=(-H 'x-api-version: 2025-06-30') ;; esac
  printf 'Authorization: Bearer %s\n' "$token" | curl -sS -X "$1" -H @- "${version[@]}" -H 'Content-Type: application/json' ${3:+--data "$3"} "$base/$2"
}
new() { cat /proc/sys/kernel/random/uuid; }
ago() { date -u -d "$1" +%Y-%m-%dT%H:%M:%SZ; }
hold() { # hold 10.00: that much held on the newest test card typed in on the test site. Its number goes into $PAY
  local card customer consent answer
  card=$(awx GET 'pa/payment_consents?status=VERIFIED&next_triggered_by=merchant&page_size=100' | jq -c '[.items[] | select(.payment_method.type == "card")] | sort_by(.created_at) | last')
  customer=$(jq -r .customer_id <<< "$card"); consent=$(jq -r .id <<< "$card")
  PAY=$(awx POST pa/payment_intents/create "{\"request_id\":\"$(new)\",\"amount\":$1,\"currency\":\"SGD\",\"merchant_order_id\":\"try-$(new)\",\"customer_id\":\"$customer\"}" | jq -r .id)
  answer=$(awx POST "pa/payment_intents/$PAY/confirm" "{\"request_id\":\"$(new)\",\"customer_id\":\"$customer\",\"payment_consent_id\":\"$consent\",\"payment_method_options\":{\"card\":{\"auto_capture\":false}}}")
  jq -c --arg pay "$PAY" '{payment: $pay, status, code}' <<< "$answer"
}
take() { awx POST "pa/payment_intents/$PAY/capture" "{\"request_id\":\"$(new)\",\"amount\":$1}" | jq -c '{status, amount, captured_amount, code}'; }
dispute() { # dispute RFI: the bank asks about $PAY. dispute CHARGEBACK: it takes the money. Its number goes into $DISPUTE
  local answer
  answer=$(awx POST simulation/pa/payment_disputes/create "{\"payment_intent_id\":\"$PAY\",\"stage\":\"$1\",\"reason_code\":\"10.4\",\"due_at\":\"$(ago '10 days')\"}")
  DISPUTE=$(jq -r .id <<< "$answer"); jq -c "$SEEN" <<< "$answer"
}
SEEN='{id, payment_intent_id, stage, status, amount, currency, created_at, due_at, code}'
REFUNDS='.items[] | {id, status, amount, request_id, payment_intent_id, created_at, failure_details}'
echo "Ready."
```

**After each point** copy what it printed and send it to Claude, right or wrong. It holds Airwallex's numbers and test amounts, and no key or card number. A `code` that isn't `null`
is Airwallex saying no. `null` for something that this page says must be there means that Airwallex left it out: that is an answer too, so send it.

## The points

### 1. Nothing is taken, sent back or paid out twice

- [ ] **Do:** [joshua-steps.md](joshua-steps.md), C2, the whole of it (5 minutes). The points below use what it makes.
- **Right:** "All 6 are right. Nothing more to do."
- **If not:** an answer that gets lost can charge a student, refund a card or pay a coach twice.

### 2. A payout the bank sends back after it was paid

- [ ] **Do:** right after point 1, paste this. It takes the newest test payout through its steps.

  ```sh
  T=$(awx GET 'transfers?page_size=1000' | jq -r '.items | sort_by(.created_at) | last | .id')
  for next in '"PROCESSING"' '"SENT"' '"PAID"' '"FAILED","failure_type":"ACCOUNT_CLOSED"'; do
    awx POST "simulation/transfers/$T/transition" "{\"next_status\":$next}" | jq -c '{id, status, code}'; done
  awx GET "transfers/$T" | jq -c '{id, status, request_id, failure_reason, code}'
  sleep 60; awx GET "transfers/$T" | jq -c '{status, failure_reason, code}'
  ```

  A no to PROCESSING or SENT is fine: the payout was past that step.
- [ ] Then open **Settings → Developer → Events** in the sandbox and click `payout.transfer.failed`. Look at **Request payload**: does `"data"` begin with `"object"`, or
  with the payout itself? Send Claude which one.
- **Right:** PAID, then FAILED or CANCELLED. `failure_reason` still names the closed account in the last line. The event is there, with HTTP status 200.
- **If not:**
  - No event, or one that HiCoach reads in the wrong place: HiCoach asks about a paid payout for 3 days only. One sent back later stays "Paid" for the coach, who doesn't have the money.
    Only the morning comparison (point 8) would tell staff.
  - Another word than PAID, FAILED or CANCELLED at the end: the payout stays "Being sent", and staff get an email after 3 days.
  - No reason in the last line: staff and the coach read "Cancelled at Airwallex" in place of "Account closed".

### 3. A bank's enquiry: does accepting it refund the student by itself?

Airwallex's pages say both. HiCoach follows the one that says no: staff make the refund themselves, and then record it.

- [ ] **Do:** paste this.

  ```sh
  hold 10.00; take 10.00; dispute RFI
  ```

- [ ] In the sandbox, open **Payments → Disputes**, find it (S$10, just now) and accept it. Wait 5 minutes, then paste:

  ```sh
  awx GET "pa/payment_disputes/$DISPUTE" | jq -c "$SEEN"; awx GET "pa/refunds?payment_intent_id=$PAY&page_size=100" | jq -c "$REFUNDS"
  ```

- [ ] If no refund shows, make one: **Payments → Payment Activity → All payments**, the three dots beside the payment, **Refund**, S$10. Paste the last line again.
- **Right:** the enquiry has a `created_at`, `amount` 10, `stage` RFI and `status` ACCEPTED. No refund came by itself. The one made by hand is in the list, with `created_at`,
  `amount`, `payment_intent_id` and a `status`.
- **If not:**
  - A refund came by itself: staff who then make one too **send the student the money twice**. Tell Claude before anybody answers a real enquiry.
  - The refund made by hand isn't in the list, or has no `created_at`: staff can't record it, so the coach keeps money that HiCoach gave back.
  - The enquiry has no `created_at`: a refund made before HiCoach heard of the enquiry can't be recorded. The rest works.

### 4. A dispute: the bank takes the money, and gives it back

- [ ] **Do:** paste this. It makes one that grows from an enquiry and is won, and one that is lost.

  ```sh
  hold 10.00; take 10.00; dispute RFI
  awx POST "simulation/pa/payment_disputes/$DISPUTE/escalate" "{\"due_at\":\"$(ago '10 days')\"}" | jq -c "$SEEN"
  awx POST pa/refunds/create "{\"request_id\":\"$(new)\",\"payment_intent_id\":\"$PAY\",\"amount\":4}" | jq -c '{status, code, message}'
  awx POST "simulation/pa/payment_disputes/$DISPUTE/resolve" '{"in_favor_of":"MERCHANT"}' | jq -c "$SEEN"
  hold 10.00; take 10.00; dispute CHARGEBACK
  awx POST "simulation/pa/payment_disputes/$DISPUTE/resolve" '{"in_favor_of":"CUSTOMER"}' | jq -c "$SEEN"
  awx GET "pa/payment_disputes?from_updated_at=$(ago '1 hour ago')&size=1000" | jq -c '.items[] | {id, stage, status}'
  ```

- **Right:** the first keeps its `id` when it grows, and becomes PRE_CHARGEBACK or CHARGEBACK. The refund of S$4 is refused with a `code`. The first ends WON or REVERSED and the second LOST.
  The last lines name all of today's. Each has `amount`, `created_at` and `payment_intent_id`.
- **If not:**
  - Another `id` after it grew: HiCoach sees two disputes of one payment. It has rules for that, but tell Claude.
  - The refund was made: a student can get the money from us and from the bank.
  - Another word at the end: HiCoach goes on treating the dispute as open, so the coach's wallet waits.
  - No `payment_intent_id`: HiCoach can't tell which lesson it is about, and the coach keeps money the bank took back.
  - Missing from the last lines: a dispute whose message got lost is never found.

### 5. Less is taken than was held

For example, S$80 is held and the price goes down before the lesson.

- [ ] **Do:**

  ```sh
  hold 10.00; take 4.00; awx GET "pa/payment_intents/$PAY" | jq -c '{status, amount, captured_amount}'; take 6.00
  ```

- **Right:** SUCCEEDED, `captured_amount` 4. The last one is refused with `invalid_status_for_operation`.
- **If not:**
  - Refused: a lesson that got cheaper can't be charged, and the coach isn't paid.
  - `captured_amount` is 10: the student paid too much.
  - `captured_amount` is `null`: after a lost answer HiCoach can't see how much was taken.
  - The last one works: the rest stays held on the student's card.

### 6. The bank says no

- [ ] **Do:** on the test site, as Lisa, replace the card with `5307 8373 6054 4518`, any later date and any 3 digits. Then:

  ```sh
  hold 80.51; hold 80.05
  ```

  Put `4035 5010 0000 0008` back afterwards. If the first card can't be saved, write that down and go on.
- **Right:** `code` is `issuer_declined` both times. HiCoach also knows `provider_declined`, `risk_declined`, `authentication_declined`, `3ds_not_supported`, `no_3ds_liability_shift` and
  `card_brand_not_supported`.
- **If not:** HiCoach doesn't count another word as the bank's no. It keeps trying the same card, and the lesson isn't handled the way a declined card is.

### 7. How a refund ends, and how soon Airwallex's lists show something

- [ ] **Do:**

  ```sh
  hold 10.00; take 10.00; R=$(new)
  awx POST pa/refunds/create "{\"request_id\":\"$R\",\"payment_intent_id\":\"$PAY\",\"amount\":4}" | jq -c '{id, status, code}'
  for wait in 0 10 60; do sleep $wait; awx GET "pa/refunds?payment_intent_id=$PAY&page_size=100" | jq -c "$REFUNDS"
    awx GET "pa/payment_intents?from_created_at=$(ago '10 minutes ago')&page_size=100" | jq -c --arg pay "$PAY" '{more: .has_more, payment_in_list: any(.items[]; .id == $pay)}'; done
  ```

- **Right:** the refund and the payment are in the lists at once. The refund goes from RECEIVED to ACCEPTED, and perhaps SETTLED, and keeps its `request_id`. `more` is true or false.
- **If not:**
  - In the list later than 30 minutes: HiCoach lets staff send the money another way after that, so **a refund could go out twice**. The same time counts for payouts.
  - No `request_id`: HiCoach can't find a refund whose answer was lost.
  - Another last word than ACCEPTED or SETTLED: the refund stays "on its way", and staff get an email after 7 days.

### 8. Airwallex's own list of what moved

HiCoach compares its books with this list every morning.

- [ ] **Do:** at least an hour after points 1 to 7:

  ```sh
  awx GET "financial_transactions?from_created_at=$(ago '6 hours ago')&page_size=1000" | jq -c '.has_more, (.items[] | {source_type, transaction_type, source_id, amount, fee, status, created_at})'
  ```

- **Right:** a line for each payment, refund, payout and lost dispute. `source_id` is a number that was printed in an earlier point, or a payment's attempt (it begins with `att_`). A payment has a `fee`.
- **If not:** the comparison says that it couldn't compare, or calls a right payment missing. No money goes wrong by it, but nobody would be told when some does.

### 9. A hold that is let go

- [ ] **Do:** as Lisa on the test site, ask Daniel for a lesson in 2 to 5 days, and accept it as Daniel. Its hold is then the newest payment that waits. Paste this:

  ```sh
  PAY=$(awx GET 'pa/payment_intents?status=REQUIRES_CAPTURE&page_size=100' | jq -r '.items | sort_by(.created_at) | last | .id')
  awx POST "pa/payment_intents/$PAY/cancel" "{\"request_id\":\"$(new)\"}" | jq -c '{status, code}'; awx POST "pa/payment_intents/$PAY/cancel" "{\"request_id\":\"$(new)\"}" | jq -c '{status, code}'
  ```

- **Right:** CANCELLED, then a no with `invalid_status_for_operation`. Under **Settings → Developer → Events** the message `payment_intent.cancelled` has status 200. Within about 15 minutes the
  sandbox shows a new hold for the same lesson.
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
