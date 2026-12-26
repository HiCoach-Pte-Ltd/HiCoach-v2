#!/usr/bin/env bash
# What only the real Airwallex can tell us, tried on its test site (docs/deploy/airwallex-tries.md, where each number is
# explained). Run it in Google's Cloud Shell: bash airwallex-tries.sh, or with the numbers to try: bash airwallex-tries.sh 4 5
# Every request goes to the test site's address below and to no other. The test keys are read from Secret Manager and never
# shown. It stops at the first answer that isn't what HiCoach counts on.
set -euo pipefail

BASE=https://api.sandbox.airwallex.com/api/v1
SCRIPTS=https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/staging
SEEN='{id, payment_intent_id, stage, status, amount, currency, created_at, due_at, code}'
REFUNDS='.items[] | {id, status, amount, request_id, payment_intent_id, created_at, failure_details}'

surprise() {
  echo
  echo "STOPPED at number $POINT: $1"
  echo "Nothing after it was tried. Send Claude everything above."
  exit 1
}
trap 'surprise "a step failed in a way nobody expected."' ERR
set -E

key() { gcloud secrets versions access latest --secret="$1" --project=hicoach-app; }

# What a key or a token is sent with: https only, and never on to another address.
ask() { curl -sS --proto '=https' --max-redirs 0 "$@"; }

sign_in() {
  local id secret
  id=$(key staging-airwallex-client-id)
  secret=$(key staging-airwallex-api-key)
  printf 'x-client-id: %s\nx-api-key: %s\n' "$id" "$secret" | ask -X POST -H @- "$BASE/authentication/login" | jq -er .token
}

# awx GET|POST address [what to send]: Airwallex's answer, also when it says no.
awx() {
  local token version=()
  token=$(sign_in)
  case "$2" in *transfers*) version=(-H 'x-api-version: 2025-06-30') ;; esac
  printf 'Authorization: Bearer %s\n' "$token" | ask -X "$1" -H @- "${version[@]}" -H 'Content-Type: application/json' ${3:+--data "$3"} "$BASE/$2"
}
new() { cat /proc/sys/kernel/random/uuid; }
at() { date -u -d "$1" +%Y-%m-%dT%H:%M:%SZ; }
pause() { sleep "${PAUSE:-$1}"; }

# must '<what has to be true of $ANSWER, in jq>' "what is wrong when it isn't"
must() { jq -e "$1" <<< "$ANSWER" > /dev/null || surprise "$2"; }
show() { jq -c "$1" <<< "$ANSWER"; }

# hold 10.00: that much held on the newest test card typed in on the test site. Its number goes into PAY.
hold() {
  local card customer consent
  ANSWER=$(awx GET 'pa/payment_consents?status=VERIFIED&next_triggered_by=merchant&page_size=100')
  card=$(jq -c '[.items[]? | select(.payment_method.type == "card")] | sort_by(.created_at) | last' <<< "$ANSWER")
  [ "$card" != null ] || surprise "there is no saved test card. Save one first (joshua-steps.md, C2, step 1)."
  customer=$(jq -r .customer_id <<< "$card")
  consent=$(jq -r .id <<< "$card")
  ANSWER=$(awx POST pa/payment_intents/create "{\"request_id\":\"$(new)\",\"amount\":$1,\"currency\":\"SGD\",\"merchant_order_id\":\"try-$(new)\",\"customer_id\":\"$customer\"}")
  must .id "the payment couldn't be made."
  PAY=$(jq -r .id <<< "$ANSWER")
  ANSWER=$(awx POST "pa/payment_intents/$PAY/confirm" "{\"request_id\":\"$(new)\",\"customer_id\":\"$customer\",\"payment_consent_id\":\"$consent\",\"payment_method_options\":{\"card\":{\"auto_capture\":false}}}")
  echo "held on payment $PAY: $(show '{status, code}')"
}
take() {
  ANSWER=$(awx POST "pa/payment_intents/$PAY/capture" "{\"request_id\":\"$(new)\",\"amount\":$1}")
  echo "S\$$1 taken: $(show '{status, amount, captured_amount, code}')"
}
paid() {
  hold 10.00
  must '.status == "REQUIRES_CAPTURE"' "the test card wasn't held."
  take 10.00
  must '.status == "SUCCEEDED"' "the held money couldn't be taken."
}
# dispute RFI: the bank asks about PAY. dispute CHARGEBACK: it takes the money.
dispute() {
  ANSWER=$(awx POST simulation/pa/payment_disputes/create "{\"payment_intent_id\":\"$PAY\",\"stage\":\"$1\",\"reason_code\":\"10.4\",\"due_at\":\"$(at '10 days')\"}")
  show "$SEEN"
  must .id "the test dispute couldn't be made. Has the test key the box Simulations, Write?"
  DISPUTE=$(jq -r .id <<< "$ANSWER")
  must '.created_at and .amount == 10 and .stage and .status and .payment_intent_id' "something HiCoach needs is missing from the dispute, or the amount isn't 10."
}
end_dispute() {
  ANSWER=$(awx POST "simulation/pa/payment_disputes/$DISPUTE/resolve" "{\"in_favor_of\":\"$1\"}")
  show "$SEEN"
}
refunds() { ANSWER=$(awx GET "pa/refunds?payment_intent_id=$PAY&page_size=100"); show "$REFUNDS"; must '.items | type == "array"' "the list of refunds can't be read."; }

point_1() {
  local said
  said=$(curl -fsSL "$SCRIPTS/airwallex-checks.sh" | bash) || true
  echo "$said"
  grep -q "All 6 are right" <<< "$said" || surprise "not all six checks are right."
}

point_2() {
  local payout next
  ANSWER=$(awx GET 'transfers?page_size=1000')
  payout=$(jq -r '[.items[]? | select(.reference == "HiCoach check")] | sort_by(.created_at) | last | .id' <<< "$ANSWER")
  [ "$payout" != null ] || surprise "there is no test payout. Number 1 makes one."
  for next in '"PROCESSING"' '"SENT"' '"PAID"' '"FAILED","failure_type":"ACCOUNT_CLOSED"'; do
    ANSWER=$(awx POST "simulation/transfers/$payout/transition" "{\"next_status\":$next}")
    echo "to $next: $(show '{status, code}')"
    # A no to the first two is fine: it was past them.
    case "$next" in *PAID*) must '.status == "PAID"' "the payout couldn't be made paid." ;; *FAILED*) must '.status == "FAILED" or .status == "CANCELLED"' "a paid payout couldn't be made to fail." ;; esac
  done
  ANSWER=$(awx GET "transfers/$payout"); show '{id, status, request_id, failure_reason}'
  must '.status == "FAILED" or .status == "CANCELLED"' "the payout that failed has another status."
  pause 60
  ANSWER=$(awx GET "transfers/$payout"); show '{id, status, request_id, failure_reason}'
  must '.request_id and (.status == "FAILED" or .status == "CANCELLED")' "a minute later the payout says something else."
  jq -e .failure_reason <<< "$ANSWER" > /dev/null || echo "The reason is gone by now. That is no harm, but Claude wants to know."
}

point_4() {
  local first
  paid
  dispute RFI
  first=$DISPUTE
  ANSWER=$(awx POST "simulation/pa/payment_disputes/$DISPUTE/escalate" "{\"due_at\":\"$(at '10 days')\"}"); show "$SEEN"
  must ".id == \"$first\" and .stage != \"RFI\"" "the enquiry didn't grow into a dispute with the same number."
  ANSWER=$(awx POST pa/refunds/create "{\"request_id\":\"$(new)\",\"payment_intent_id\":\"$PAY\",\"amount\":4}")
  echo "a refund meanwhile: $(show '{status, code}')"
  must '.code' "Airwallex made a refund while the bank's dispute was open."
  end_dispute MERCHANT
  must '.status == "WON" or .status == "REVERSED"' "a won dispute has another status."
  paid
  dispute CHARGEBACK
  end_dispute CUSTOMER
  must '.status == "LOST"' "a lost dispute has another status."
  ANSWER=$(awx GET "pa/payment_disputes?from_updated_at=$(at '1 hour ago')&size=1000")
  must "[.items[]?.id] | index(\"$first\") and index(\"$DISPUTE\")" "today's disputes aren't in the list of what changed."
  echo "both are in the list of what changed"
}

point_5() {
  hold 10.00
  must '.status == "REQUIRES_CAPTURE"' "the test card wasn't held."
  take 4.00
  ANSWER=$(awx GET "pa/payment_intents/$PAY"); show '{status, amount, captured_amount}'
  must '.status == "SUCCEEDED" and .captured_amount == 4' "S\$4 of S\$10 wasn't taken, or Airwallex doesn't say so."
  take 6.00
  must '.code == "invalid_status_for_operation"' "a second taking isn't refused in the words HiCoach knows."
}

point_7() {
  local request waited
  paid
  request=$(new)
  ANSWER=$(awx POST pa/refunds/create "{\"request_id\":\"$request\",\"payment_intent_id\":\"$PAY\",\"amount\":4}"); show '{id, status, code}'
  must .id "the refund wasn't made."
  for waited in 0 10 60; do
    pause "$waited"
    echo "after $waited more seconds:"
    refunds
  done
  must "any(.items[]; .request_id == \"$request\" and .created_at and .amount == 4)" "the refund isn't in the list, or something HiCoach needs is missing from it."
  must 'all(.items[]; .status as $s | ["RECEIVED", "ACCEPTED", "SETTLED"] | index($s))' "the refund has a status HiCoach doesn't know, or it failed."
  ANSWER=$(awx GET "pa/payment_intents?from_created_at=$(at '10 minutes ago')&page_size=100")
  must "has(\"has_more\") and any(.items[]; .id == \"$PAY\")" "the payment isn't in the list of payments, or the list doesn't say whether there is more."
  echo "the payment is in the list of payments"
}

point_3() {
  paid
  dispute RFI
  echo
  echo "YOUR TURN: in Airwallex's sandbox open Payments, Disputes. Find dispute $DISPUTE (S\$10, just now) and ACCEPT it. Make no refund."
  read -r -p "Then press Enter here. It waits 10 minutes and looks. " _
  pause 600
  ANSWER=$(awx GET "pa/payment_disputes/$DISPUTE"); show "$SEEN"
  must '.status == "ACCEPTED"' "the enquiry isn't accepted."
  refunds
  must '.items == []' "Airwallex refunded the student BY ITSELF. Tell Claude today: staff must not refund an accepted enquiry."
  echo "No refund came by itself."
  echo
  echo "YOUR TURN: open Payments, Payment Activity, All payments. Find payment $PAY, press its three dots, then Refund, S\$10."
  read -r -p "Then press Enter here. " _
  pause 60
  refunds
  must 'any(.items[]; .created_at and .amount == 10 and .payment_intent_id and .status)' "the refund you made isn't in the list, or something HiCoach needs is missing from it."
}

point_6() {
  local amount
  echo "YOUR TURN: on the test site, as Lisa, replace the card with 5307 8373 6054 4518, any later date and any 3 digits."
  read -r -p "Then press Enter here. " _
  for amount in 80.51 80.05; do
    hold "$amount"
    must '.code == "issuer_declined"' "the bank's no isn't in the word HiCoach knows (is the new card really saved?)."
  done
  echo "Put the card 4035 5010 0000 0008 back now."
}

# held_for_hicoach: the payments that wait and that HiCoach made itself, the newest last.
held_for_hicoach() {
  ANSWER=$(awx GET 'pa/payment_intents?status=REQUIRES_CAPTURE&page_size=100')
  must '.items | type == "array"' "the list of payments can't be read."
  jq -r '[.items[] | select((.merchant_order_id // "") | startswith("try-") or startswith("check-") | not)] | sort_by(.created_at) | last | .id' <<< "$ANSWER" > "$HELD"
}
point_9() {
  local cancel
  echo "YOUR TURN: on the test site, as Lisa, ask Daniel for a lesson in 2 to 5 days. As Daniel, accept it."
  read -r -p "Then press Enter here. It cancels the hold, waits 15 minutes and looks for a new one. " _
  HELD=$(mktemp)
  held_for_hicoach
  PAY=$(cat "$HELD")
  [ "$PAY" != null ] || surprise "no held payment of HiCoach's was found."
  cancel="{\"request_id\":\"$(new)\"}"
  ANSWER=$(awx POST "pa/payment_intents/$PAY/cancel" "$cancel"); show '{id, status, code}'
  must '.status == "CANCELLED"' "the hold couldn't be cancelled."
  cancel="{\"request_id\":\"$(new)\"}"
  ANSWER=$(awx POST "pa/payment_intents/$PAY/cancel" "$cancel"); show '{status, code}'
  must '.code == "invalid_status_for_operation"' "cancelling it again isn't refused in the words HiCoach knows."
  pause 900
  held_for_hicoach
  echo "the newest hold now: $(cat "$HELD")"
  [ "$(cat "$HELD")" != "$PAY" ] && [ "$(cat "$HELD")" != null ] || surprise "HiCoach made no new hold for the lesson."
}

point_8() {
  ANSWER=$(awx GET "financial_transactions?from_created_at=$(at '1 day ago')&page_size=1000")
  show '.has_more, (.items[]? | {source_type, transaction_type, source_id, amount, fee, status, created_at})'
  must '.items | length > 0' "the list is empty, or can't be read."
}

[ $# -gt 0 ] || set -- 1 2 4 5 7 3
POINT=0
sign_in > /dev/null || surprise "Airwallex's test site doesn't take the saved test keys. The real account's keys never work there. An error line above this one? Then the reason is there, and not the keys."
for POINT in "$@"; do
  [[ "$POINT" =~ ^[1-9]$ ]] || surprise "this can only try 1 to 9."
  echo
  echo "=== Number $POINT"
  "point_$POINT"
  echo "Number $POINT is right."
done
echo
echo "ALL RIGHT: $*. Copy everything above and send it to Claude."
