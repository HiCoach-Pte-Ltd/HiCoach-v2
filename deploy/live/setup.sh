#!/usr/bin/env bash
# =============================================================================
# The live server on Google Cloud: making it, checking it, watching it, taking it away
# =============================================================================
# Written 23 Dec 2026. NOT run for real: Claude can't sign in to Google Cloud. It was tried against a stand-in for
# Google Cloud that fails at each step in turn (backend/test/deploy/live_setup_test.rb), and every command was put
# through Google's own command-line tool, which checks the names and not whether Google accepts them.
#
# For Joshua, in Google Cloud Shell. The steps are in docs/deploy/live.md.
#   bash live.sh make           make everything (about 25 minutes, mostly waiting; costs start here)
#   bash live.sh check          a list of what is right, what is wrong and what comes later. It changes nothing
#   bash live.sh ready          the evening before the night: is everything there? READY, or what is missing. It changes nothing
#   bash live.sh records        the records to add at GoDaddy, again
#   bash live.sh keys           the keys that are still missing. With a name it replaces one:
#                               keys airwallex | webhook | email | calendar | apple | words
#   bash live.sh staff          put a person on the staff list, who may also approve payouts
#   bash live.sh reviewers      make the app stores' two sign-ins, or put them back as new
#   bash live.sh explore open   show "Find a coach" on hicoach.app, on the night. "explore closed" hides it again
#   bash live.sh watch          the checks and alerts that email you
#   bash live.sh restore-test   copy the database as it was an hour ago, to see that a backup works
#   bash live.sh restore-done   delete that copy
#   bash live.sh lost-hours     after the database went back: what Airwallex did since that HiCoach forgot. It changes nothing
#   bash live.sh take-away      delete the live server and everything in it (asks for typed words)
#
# It stops at the first error. Every command can be run again: what is there is kept, and no key is ever replaced
# unless you name it after "keys". No password or key is shown. It releases nothing, switches no job on and sends
# nothing to anyone.
# =============================================================================
set -euo pipefail

# ---- the choices: the questions "Live 1" to "Live 8" in docs/deploy/live.md -------------------------------------
# Each stands for the recommended answer. To choose another, put it before the command:
#   SECOND_DATABASE=yes bash live.sh make

# Live 1. A project of its own. The release workflow and deploy/rehearsal/setup.sh use this name too: change all three.
PROJECT=${PROJECT:-hicoach-live}
# Live 2. A load balancer, about US$18 a month, so hicoach.app shows both the website and the student pages.
LOAD_BALANCER=${LOAD_BALANCER:-yes}
# Live 3. "yes": a second database machine that takes over by itself. It doubles the database's cost.
SECOND_DATABASE=${SECOND_DATABASE:-no}
# Live 4. An email from Google when the month's bill reaches half of this, 90% of it, and all of it. It stops nothing.
ALERT_USD=${ALERT_USD:-250}
# Live 8. Daily backups kept 14 days; back to an exact second for the last 7, the most this kind of database allows.
BACKUPS=14
EXACT_DAYS=7
# Live 5 (who else gets the alerts) is asked by "watch". Live 6 ("Find a coach" closed until
# the night) is "explore". Live 7 is about when you do things, not about this script.

# ---- the names --------------------------------------------------------------
TEST_PROJECT=hicoach-app
REGION=asia-southeast1
DATABASE=hicoach-live
RESTORE=hicoach-restore-test
LINKS=link-codes
WEB=hicoach-live-web
WORKER=hicoach-live-jobs
TASK=hicoach-live-task
DOOR=hicoach-live
WEBSITE=hicoach-website
SITE=hicoach-app.web.app
BUCKET=hicoach-live-media
ID_BUCKET=hicoach-live-ids
RUN_SA=hicoach-live-run@$PROJECT.iam.gserviceaccount.com
DEPLOY_SA=github-live-deploy@$PROJECT.iam.gserviceaccount.com
MAPS_KEY=hicoach-live-server
BUDGET="HiCoach live"
# How many connections the database takes at once. 4 web servers and the jobs worker, twice over while a release changes
# them, open 176 at the most (docs/deploy/live.md, "The sum of the connections").
# The other two keep a refused row out of the database's log: PostgreSQL would quote it, with the person's email.
CONNECTIONS=200
DATABASE_FLAGS="max_connections=$CONNECTIONS,log_error_verbosity=terse,log_min_error_statement=panic"
DOMAINS=(hicoach.app www.hicoach.app api.hicoach.app admin.hicoach.app)

# What the website on Firebase answers. Everything else on hicoach.app is the server's. A new page or folder of the
# website goes here, or the server answers "not found" (backend/test/deploy/live_setup_test.rb looks).
WEBSITE_PATHS=("/" "/index.html" "/about" "/about.html" "/roadmap" "/roadmap.html" "/investors" "/investors.html"
  "/support" "/support.html" "/privacy" "/privacy.html" "/terms" "/terms.html" "/get" "/get.html" "/sign-in"
  "/sign-in.html" "/share.jpg" "/assets/css/*" "/assets/fonts/*" "/assets/img/*" "/assets/js/*" "/assets/kit/*"
  "/assets/screens/*" "/.well-known/apple-app-site-association" "/.well-known/assetlinks.json"
  # With a slash at the end Firebase sends people on to the page; the server would say "not found".
  "/about/" "/roadmap/" "/investors/" "/support/" "/privacy/" "/terms/" "/get/" "/sign-in/"
  # Firebase answers these two today. Nothing known uses them, and they weren't tried through the door.
  "/apple-app-site-association" "/__/*")

# Made here with random numbers, and how many bytes long. Nobody ever sees them. The three "ar" keys lock people's
# calendar connections and Apple links: with another key those can't be read, so this never replaces one.
MADE=("live-database-password 24" "live-secret-key-base 64" "live-devise-jwt-secret-key 64" "live-ar-primary-key 16"
  "live-ar-deterministic-key 16" "live-ar-key-derivation-salt 16" "live-review-coach-password 8"
  "live-review-student-password 8")
# What the web server, the jobs and the one-off job may read. Only these: the copy of v1's keys are in this project
# too on the night (deploy/rehearsal/setup.sh), and the web server has no business with them.
READS=(live-database-password live-secret-key-base live-devise-jwt-secret-key live-ar-primary-key
  live-ar-deterministic-key live-ar-key-derivation-salt live-review-coach-password live-review-student-password
  live-google-maps-api-key live-airwallex-client-id live-airwallex-api-key live-airwallex-webhook-secret
  live-smtp-address live-smtp-username live-smtp-password live-google-calendar-client-id
  live-google-calendar-client-secret live-apple-team-id live-apple-sign-in-key-id live-apple-sign-in-key
  live-blocked-words)

SERVICES=(cloudresourcemanager.googleapis.com cloudbilling.googleapis.com billingbudgets.googleapis.com
  iam.googleapis.com iamcredentials.googleapis.com run.googleapis.com sqladmin.googleapis.com
  secretmanager.googleapis.com storage.googleapis.com compute.googleapis.com certificatemanager.googleapis.com
  apikeys.googleapis.com places.googleapis.com routes.googleapis.com fcm.googleapis.com monitoring.googleapis.com
  logging.googleapis.com)

# GitHub names a run by the repository's name and, for one made after 15 July 2026 as this one was, by its numbers too.
# Claude couldn't see which of the two this repository uses, so both are let in. Only a run on "main" is.
RELEASERS=("repo:HiCoach-Pte-Ltd@232783443/HiCoach-v2@1479395535:ref:refs/heads/main"
  "repo:HiCoach-Pte-Ltd/HiCoach-v2:ref:refs/heads/main")

# ---- small tools ------------------------------------------------------------

# gcloud keeps a log of its commands with their arguments, and one of them is the database's password. So no log.
# No questions from gcloud either: this script asks its own.
export CLOUDSDK_CORE_DISABLE_FILE_LOGGING=1 CLOUDSDK_CORE_DISABLE_PROMPTS=1
PAUSE=${PAUSE:-10}   # seconds between two looks at something Google is still making
WORK=$(mktemp -d)
NOW="starting"
SAID=0

say() { printf '%s\n' "$*"; }
step() { NOW=$*; printf '\n== %s\n' "$*"; }
halt() {
  printf '\nSTOPPED: %s\n' "$*" >&2
  SAID=1
  exit 1
}

finish() {
  local code=$?
  rm -rf "$WORK"
  if [ "$code" -ne 0 ] && [ "$SAID" = 0 ]; then
    printf '\nSTOPPED while: %s\nThe lines above say why. What was made before this stays. Copy the last ten lines to Claude. The same command\ncan be pasted again: it goes on from here.\n' "$NOW" >&2
  fi
}
trap finish EXIT

# Google's tool says a lot about each thing it makes, and most of it reads like a warning. So for a command that changes
# something its words are shown only when it fails. What a command was asked to tell is passed on as it is.
gcloud() {
  case " $* " in
    *" describe "* | *" list "* | *" access "* | *" get-iam-policy "* | *" list-network-endpoints "* | *" list-configs "* | *" get-key-string "* | *" read "*) command gcloud "$@" ;;
    *) command gcloud "$@" > "$WORK/words" 2>&1 || { cat "$WORK/words" >&2; return 1; } ;;
  esac
}

# Is it there? Only a clear "not found" counts as no. Any other answer stops: taking a slip in the connection for "not
# there" would make a thing twice, or give a new value to a key that is already in use.
there() {
  if "$@" > /dev/null 2> "$WORK/why"; then return 0; fi
  if grep -qiE 'NOT_FOUND|not found|cannot find|does not exist' "$WORK/why" && ! grep -qiE 'PERMISSION_DENIED|403' "$WORK/why"; then return 1; fi
  cat "$WORK/why" >&2
  halt "Google didn't say whether something is there already. Nothing was changed by that question. Wait a minute and paste the same command again. If it says so twice, copy the last ten lines to Claude."
}

# A new account or a service just switched on can take a minute to be known everywhere at Google.
patiently() {
  local n
  for n in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if "$@" > /dev/null 2> "$WORK/why"; then return 0; fi
    [ "$n" = 12 ] || sleep "$PAUSE"
  done
  cat "$WORK/why" >&2
  halt "Google said no 12 times while: $NOW. Copy the last ten lines to Claude."
}

project_number() { gcloud projects describe "$1" --format='value(projectNumber)'; }
# The front door has two: IPv4, and IPv6 under the name that ends in -v6 (docs/deploy/live.md, "Why two addresses").
fixed_address() { gcloud compute addresses describe "$DOOR${1:-}" --global --project "$PROJECT" --format='value(address)'; }
auth_name() { printf 'auth-%s' "${1//./-}"; }

# What the world sees for a name, one on each line, without the last dot.
dns() {
  curl -fsS -m 20 "https://dns.google/resolve?name=$1&type=$2" | python3 -c '
import json, sys
kind = {"A": 1, "CNAME": 5, "AAAA": 28}[sys.argv[1]]
for answer in json.load(sys.stdin).get("Answer", []):
    if answer["type"] == kind:
        print(answer["data"].rstrip("."))' "$2"
}

signed_in() {
  there gcloud projects describe "$TEST_PROJECT" ||
    halt "Can't see the project $TEST_PROJECT. Sign in to Cloud Shell as its owner, press Authorize if a box asks, and paste the command again."
}

need_project() {
  signed_in
  # For a project that isn't there Google says "no permission, or it may not exist", so these two can't tell which.
  gcloud projects describe "$PROJECT" > /dev/null 2>&1 || halt "Google shows no project $PROJECT to this sign-in. If you haven't made the live server yet, run: bash live.sh make. If you have, wait a minute and paste the same command again."
  export CLOUDSDK_CORE_PROJECT=$PROJECT
}

# ---- keys -------------------------------------------------------------------

# Airwallex's own webhook key may have to wait until the server answers, and the server doesn't start without one
# (backend/lib/server_settings.rb). So a made-up one stands in, marked "waiting": every message is refused with it, and
# the jobs can't be switched on.
STANDS_IN=live-airwallex-webhook-secret
stand_in() { [ "$(gcloud secrets describe "$STANDS_IN" --project "$PROJECT" --format='value(labels.waiting)')" = yes ]; }
make_stand_in() {
  if has_value "$STANDS_IN"; then return 0; fi
  there gcloud secrets describe "$STANDS_IN" --project "$PROJECT" ||
    gcloud secrets create "$STANDS_IN" --project "$PROJECT" --labels=waiting=yes --replication-policy=user-managed --locations="$REGION" > /dev/null
  make_key "$STANDS_IN" 32
  say "The webhook's key is a made-up one for now, until you have the real one."
}

has_value() { there gcloud secrets versions describe latest --secret="$1" --project "$PROJECT"; }

# Gives a key its value. The value never goes on a command line, where a list of running programs would show it.
keep() {
  [ -n "$2" ] || halt "The value for $1 was empty. Nothing was kept."
  if there gcloud secrets describe "$1" --project "$PROJECT"; then
    printf %s "$2" | gcloud secrets versions add "$1" --project "$PROJECT" --data-file=- > /dev/null || halt "Couldn't keep $1. Paste the same command again."
  else
    printf %s "$2" | gcloud secrets create "$1" --project "$PROJECT" --data-file=- \
      --replication-policy=user-managed --locations="$REGION" > /dev/null || halt "Couldn't keep $1. Paste the same command again."
  fi
}

let_server_read() {
  patiently gcloud secrets add-iam-policy-binding "$1" --project "$PROJECT" \
    --member="serviceAccount:$RUN_SA" --role=roles/secretmanager.secretAccessor
}

make_key() {
  if has_value "$1"; then return 0; fi
  local value
  value=$(openssl rand -hex "$2")
  [ "${#value}" = $(($2 * 2)) ] || halt "Couldn't make a random key for $1. Nothing was kept for it."
  keep "$1" "$value"
}

# Asks for one value, unseen. Enter alone leaves it for later.
TYPED=""
typed() {
  local value
  while :; do
    read -r -s -p "  $1 (it stays invisible; press Enter after it): " value || halt "Nothing was typed."
    printf '\n'
    value=${value//[[:space:]]/}
    [ -n "$value" ] || return 1
    if [[ $value =~ $2 ]]; then TYPED=$value; return 0; fi
    say "  That can't be it: $3. Paste it again, or press Enter to leave it for later."
  done
}

AIRWALLEX_ID="" AIRWALLEX_KEY="" WEBHOOK="" SMTP_USER="" SMTP_PASS=""

# Asks Airwallex itself, by signing in. That moves no money and changes nothing there. The sandbox's keys are refused
# by the real address, so a mix-up shows here and not on the first lesson.
ask_airwallex() {
  local answer
  say "From the REAL Airwallex account, not the sandbox. How to make the key, and which six boxes to tick: docs/deploy/joshua-steps.md, U."
  while :; do
    typed "Client ID" '^[A-Za-z0-9_-]{10,}$' "it is one line of letters and numbers" || return 0
    AIRWALLEX_ID=$TYPED
    typed "API key" '^[A-Za-z0-9._-]{20,}$' "it is one long line of letters and numbers" || { AIRWALLEX_ID=""; return 0; }
    AIRWALLEX_KEY=$TYPED
    answer=$(printf 'header = "x-client-id: %s"\nheader = "x-api-key: %s"\n' "$AIRWALLEX_ID" "$AIRWALLEX_KEY" |
      curl -sS -m 30 -o /dev/null -w '%{http_code}' -K - -H 'Content-Type: application/json' -d '' \
        https://api.airwallex.com/api/v1/authentication/login 2> /dev/null) || true
    case "$answer" in
      200 | 201) say "  Airwallex took them. They are the real account's. This can't see whether all six boxes are ticked: compare them once more with that page."; return 0 ;;
      400 | 401 | 403) AIRWALLEX_ID="" AIRWALLEX_KEY=""; say "  Airwallex refused these two. One was cut short, or they are the sandbox's. Paste both again, or press Enter to leave them for later." ;;
      *) say "  NOTE: Airwallex couldn't be asked just now, so these two are kept unchecked. Tell Claude."; return 0 ;;
    esac
  done
}

ask_webhook() {
  say "The secret key of the webhook for https://api.hicoach.app/webhooks/airwallex. If Airwallex wouldn't make the webhook yet, press Enter."
  typed "Webhook secret key" '^[A-Za-z0-9._+/=-]{16,}$' "it is one long line of letters and numbers" || return 0
  WEBHOOK=$TYPED
}

# Signs in to Amazon's mail server and sends nothing.
SMTP_HOST="email-smtp.ap-southeast-1.amazonaws.com"
ask_email() {
  local code
  while :; do
    say "The login HiCoach sends its emails with, as Amazon gave it (docs/deploy/staging.md, \"Email\")."
    typed "Amazon SMTP user name" '^[A-Z0-9]{16,}$' "it is 20 capital letters and numbers" || return 0
    SMTP_USER=$TYPED
    typed "Amazon SMTP password" '^[A-Za-z0-9+/=]{20,}$' "it is one long line of letters and numbers" || { SMTP_USER=""; return 0; }
    SMTP_PASS=$TYPED
    code=0
    printf 'user = "%s:%s"\n' "$SMTP_USER" "$SMTP_PASS" |
      curl -sS -m 30 --ssl-reqd -K - -X NOOP -o /dev/null "smtp://$SMTP_HOST:587" 2> /dev/null || code=$?
    case "$code" in
      0) say "  Amazon took them. Nothing was sent."; return 0 ;;
      67) SMTP_USER="" SMTP_PASS=""; say "  Amazon refused these two. Paste both again, or press Enter to leave them for later." ;;
      *) say "  NOTE: Amazon couldn't be asked just now, so these two are kept unchecked. Tell Claude."; return 0 ;;
    esac
  done
}

keep_airwallex() { [ -z "$AIRWALLEX_KEY" ] || { keep live-airwallex-client-id "$AIRWALLEX_ID"; keep live-airwallex-api-key "$AIRWALLEX_KEY"; say "Kept: Airwallex's keys."; }; }
keep_webhook() {
  [ -n "$WEBHOOK" ] || return 0
  keep "$STANDS_IN" "$WEBHOOK"
  if stand_in; then gcloud secrets update "$STANDS_IN" --project "$PROJECT" --remove-labels=waiting > /dev/null; fi
  say "Kept: the webhook's key."
}
keep_email() {
  [ -n "$SMTP_PASS" ] || return 0
  keep live-smtp-address "$SMTP_HOST"
  keep live-smtp-username "$SMTP_USER"
  keep live-smtp-password "$SMTP_PASS"
  say "Kept: the email login."
}

test_site_has() { there gcloud secrets versions describe latest --secret="$1" --project "$TEST_PROJECT"; }

# Copies a value the test site uses and the live server may share, without showing it.
copy_from_test_site() {
  local value
  value=$(gcloud secrets versions access latest --secret="$1" --project "$TEST_PROJECT")
  keep "$2" "$value"
}

# The live server signs in to Amazon with the test site's own login unless another is named: both send as hicoach.app
# from one Amazon account, so a second login protects nothing more.
email_from_test_site() {
  test_site_has staging-smtp-password || return 1
  copy_from_test_site staging-smtp-address live-smtp-address
  copy_from_test_site staging-smtp-username live-smtp-username
  copy_from_test_site staging-smtp-password live-smtp-password
  say "Kept: the email login, the same as the test site's."
}

# The questions come before the waiting. $1 is 1 when the project is there and may hold some of the answers.
ask_first() {
  local old=$1
  step "The keys only you have. Anything can wait: press Enter to leave it"
  if [ "$old" = 1 ] && has_value live-airwallex-api-key; then say "Airwallex's keys are kept already."; else ask_airwallex; fi
  if [ "$old" = 1 ] && has_value "$STANDS_IN" && ! stand_in; then say "The webhook's key is kept already."; else ask_webhook; fi
  if [ "$old" = 1 ] && has_value live-smtp-password; then
    say "The email login is kept already."
  elif test_site_has staging-smtp-password; then
    say "The email login is copied from the test site."
  else
    ask_email
  fi
}

keys() {
  need_project
  case "${1:-}" in
    "")
      ask_first 1
      keep_airwallex
      keep_webhook
      if ! has_value live-smtp-password; then email_from_test_site || keep_email; fi
      ;;
    airwallex) ask_airwallex; keep_airwallex ;;
    webhook) ask_webhook; keep_webhook ;;
    email) ask_email; keep_email ;;
    calendar)
      say "From the client \"HiCoach live calendar\" (docs/deploy/live.md, \"Google Calendar\")."
      local id
      typed "Client ID" '\.apps\.googleusercontent\.com$' "it ends in .apps.googleusercontent.com" || return 0
      id=$TYPED
      typed "Client secret" '^[A-Za-z0-9_-]{16,}$' "it is one line of letters and numbers" || return 0
      keep live-google-calendar-client-id "$id"
      keep live-google-calendar-client-secret "$TYPED"
      say "Kept: the login for Google Calendar."
      ;;
    apple)
      test_site_has staging-apple-sign-in-key ||
        halt "The test site has no Apple key yet. Do docs/deploy/joshua-steps.md, P, first. This copies it from there."
      copy_from_test_site staging-apple-team-id live-apple-team-id
      copy_from_test_site staging-apple-sign-in-key-id live-apple-sign-in-key-id
      copy_from_test_site staging-apple-sign-in-key live-apple-sign-in-key
      say "Kept: Apple's key, the same as the test site's."
      ;;
    words)
      [ -s "$HOME/words.txt" ] || halt "Upload the list first, as a file called words.txt: the three dots at the top right, then Upload."
      keep live-blocked-words "$(cat "$HOME/words.txt")"
      rm "$HOME/words.txt"
      say "Kept: the list of offensive words. The upload words.txt is deleted."
      ;;
    *) halt "There is no key called \"$1\". The names are: airwallex, webhook, email, calendar, apple, words." ;;
  esac
  let_server_read_all
  say ""
  say "Done. A server that is already running uses a new key only after the next release: GitHub, Actions, Live, Run workflow."
}

let_server_read_all() {
  local name
  for name in "${READS[@]}"; do
    if there gcloud secrets describe "$name" --project "$PROJECT"; then let_server_read "$name"; fi
  done
}

# ---- make -------------------------------------------------------------------

plan() {
  local database="one machine" costs=60 a_month="130 to 200"
  if [ "$SECOND_DATABASE" = yes ]; then database="two machines"; costs=110; a_month="180 to 250"; fi
  say "This makes the live server's parts in Singapore, in the Google Cloud project $PROJECT:"
  say "  - the database, $database, with a backup every night kept $BACKUPS days: about US\$$costs a month, a little more as it fills up, from today"
  if [ "$LOAD_BALANCER" = yes ]; then say "  - the front door for hicoach.app (a load balancer): about US\$18 a month, from today"; fi
  say "  - its keys, a private place for photos and videos, and two accounts: about US\$1 a month"
  say "  - an email from Google at half, 90% and all of US\$$ALERT_USD a month"
  say "The web server and the jobs come later, with the first release. All together it is then about US\$$a_month a month."
  say "It puts nothing online, moves nothing on hicoach.app, charges no card and sends nothing to anyone."
  say "To take it all away again: bash live.sh take-away"
}

make_project() {
  step "The project $PROJECT, and who pays for it"
  local state parent billing
  if state=$(gcloud projects describe "$PROJECT" --format='value(lifecycleState)' 2> /dev/null); then
    [ "$state" = ACTIVE ] ||
      halt "$PROJECT was deleted less than 30 days ago. To bring it back, paste: gcloud projects undelete $PROJECT. Then paste the command again."
  else
    # In the same place as the test site's project, so the same rules hold for both.
    parent=$(gcloud projects describe "$TEST_PROJECT" --format='value(parent.type,parent.id)')
    case "$parent" in
      organization*) gcloud projects create "$PROJECT" --name="HiCoach live" --organization="${parent##*[[:space:]]}" ;;
      folder*) gcloud projects create "$PROJECT" --name="HiCoach live" --folder="${parent##*[[:space:]]}" ;;
      *) gcloud projects create "$PROJECT" --name="HiCoach live" ;;
    esac
  fi
  export CLOUDSDK_CORE_PROJECT=$PROJECT
  patiently gcloud services enable cloudresourcemanager.googleapis.com cloudbilling.googleapis.com --project "$PROJECT"
  billing=$(billing_account "$TEST_PROJECT")
  [ -n "$billing" ] || halt "Couldn't see which billing account pays for $TEST_PROJECT. You need to be its owner."
  if [ "$(billing_account "$PROJECT")" != "$billing" ]; then
    gcloud billing projects link "$PROJECT" --billing-account="$billing" > /dev/null
  fi
  say "It is there, on the same bill as the test site."
}

billing_account() { gcloud billing projects describe "$1" --format='value(billingAccountName)' | sed 's|^billingAccounts/||'; }

switch_on() {
  step "Switching on the parts of Google Cloud it uses (a minute or two)"
  gcloud services enable "${SERVICES[@]}" --project "$PROJECT"
  # Each answers a question only once it is really on.
  patiently gcloud secrets list --project "$PROJECT"
  patiently gcloud iam service-accounts list --project "$PROJECT"
  patiently gcloud sql instances list --project "$PROJECT"
  patiently gcloud compute addresses list --project "$PROJECT"
  patiently gcloud certificate-manager maps list --project "$PROJECT"
  patiently leave_links_out
  say "They are on. Addresses of personal links are left out of Google's request list."
}

# Addresses of personal links are left out of Google's own list of requests (HiCoach's own log leaves the code out by
# itself). It works on requests that come after it, so it is here before the first release. Given again, it is changed.
leave_links_out() {
  local how=add
  gcloud logging sinks describe _Default --project "$PROJECT" --format=json > "$WORK/sink" || return 1
  if grep -q "\"$LINKS\"" "$WORK/sink"; then how=update; fi
  gcloud logging sinks update _Default --project "$PROJECT" "--$how-exclusion=name=$LINKS,filter=httpRequest.requestUrl=~\"/(l|lesson_links|parent|emails/stop)/\""
}

find_budget() { gcloud billing budgets list --billing-account="$1" --billing-project="$PROJECT" --filter="displayName=\"$BUDGET\"" --format='value(name)'; }

# First of all the parts, because everything after it costs money. Without it the work goes on, and "check" shows it red.
make_budget() {
  step "The email about the bill"
  local billing currency amount
  billing=$(billing_account "$PROJECT")
  if [ -n "$(find_budget "$billing" 2> /dev/null)" ]; then say "It is there already."; return 0; fi
  # Google takes the amount only in the currency of the bill.
  currency=$(gcloud billing accounts describe "$billing" --format='value(currencyCode)' 2> /dev/null) || currency=""
  case "$currency" in
    SGD) amount=$((ALERT_USD * 13 / 10)) ;;
    USD) amount=$ALERT_USD ;;
    *) say "NOTE: couldn't see the bill's currency, so there is no email about the bill yet."; return 0 ;;
  esac
  if gcloud billing budgets create --billing-account="$billing" --billing-project="$PROJECT" --display-name="$BUDGET" \
    --budget-amount="$amount$currency" --filter-projects="projects/$PROJECT" --threshold-rule=percent=0.5 \
    --threshold-rule=percent=0.9 --threshold-rule=percent=1.0 > /dev/null 2> "$WORK/why"; then
    if [ "$currency" = SGD ]; then amount="S\$$amount (about US\$$ALERT_USD)"; else amount="US\$$amount"; fi
    say "Google emails you when a month's bill reaches half of $amount, 90% of it, and all of it."
  else
    tail -3 "$WORK/why"
    say "NOTE: Google didn't take it, so there is no email about the bill yet. The rest goes on."
  fi
}

make_accounts() {
  step "The account the server runs as, and the one GitHub releases with"
  local pool who member
  there gcloud iam service-accounts describe "$RUN_SA" --project "$PROJECT" ||
    gcloud iam service-accounts create hicoach-live-run --project "$PROJECT" --display-name="Live server"
  there gcloud iam service-accounts describe "$DEPLOY_SA" --project "$PROJECT" ||
    gcloud iam service-accounts create github-live-deploy --project "$PROJECT" --display-name="GitHub: live release"

  # The server may reach the database, and sign the links that photos are sent and shown with.
  patiently gcloud projects add-iam-policy-binding "$PROJECT" --member="serviceAccount:$RUN_SA" --role=roles/cloudsql.client --condition=None
  patiently gcloud iam service-accounts add-iam-policy-binding "$RUN_SA" --project "$PROJECT" --member="serviceAccount:$RUN_SA" --role=roles/iam.serviceAccountTokenCreator
  # It may send notices to phones through the app's Firebase project, and do nothing else there.
  patiently gcloud projects add-iam-policy-binding "$TEST_PROJECT" --member="serviceAccount:$RUN_SA" --role=roles/firebasecloudmessaging.admin --condition=None

  # GitHub may release, as the account above. It sees the names of the keys and the fixed address, never a key's value.
  for who in roles/run.admin roles/secretmanager.viewer roles/compute.networkViewer; do
    patiently gcloud projects add-iam-policy-binding "$PROJECT" --member="serviceAccount:$DEPLOY_SA" --role="$who" --condition=None
  done
  patiently gcloud iam service-accounts add-iam-policy-binding "$RUN_SA" --project "$PROJECT" --member="serviceAccount:$DEPLOY_SA" --role=roles/iam.serviceAccountUser
  pool=projects/$(project_number "$TEST_PROJECT")/locations/global/workloadIdentityPools/github
  for who in "${RELEASERS[@]}"; do
    patiently gcloud iam service-accounts add-iam-policy-binding "$DEPLOY_SA" --project "$PROJECT" --role=roles/iam.workloadIdentityUser \
      --member="principal://iam.googleapis.com/$pool/subject/$who"
  done

  # The live server runs the very image the test site runs. Google's own Cloud Run account fetches it, and that account
  # may not be there until it is asked for.
  patiently gcloud beta services identity create --service=run.googleapis.com --project "$PROJECT"
  for member in "$DEPLOY_SA" "service-$(project_number "$PROJECT")@serverless-robot-prod.iam.gserviceaccount.com"; do
    patiently gcloud artifacts repositories add-iam-policy-binding hicoach --project "$TEST_PROJECT" --location="$REGION" --member="serviceAccount:$member" --role=roles/artifactregistry.reader
  done
  patiently gcloud run services add-iam-policy-binding hicoach-backend-staging --project "$TEST_PROJECT" --region="$REGION" --member="serviceAccount:$DEPLOY_SA" --role=roles/run.viewer
  say "Both are there."
}

make_keys() {
  step "The keys"
  local line key
  keep_airwallex
  keep_webhook
  make_stand_in
  if ! has_value live-smtp-password; then email_from_test_site || keep_email; fi
  for line in "${MADE[@]}"; do
    make_key "${line% *}" "${line#* }"
  done
  if ! has_value live-google-maps-api-key; then
    if ! there gcloud services api-keys describe "$MAPS_KEY" --project "$PROJECT"; then
      # Google's answer holds the key, so it isn't shown.
      gcloud services api-keys create --project "$PROJECT" --key-id="$MAPS_KEY" --display-name="HiCoach live server" \
        --api-target=service=places.googleapis.com --api-target=service=routes.googleapis.com > /dev/null 2> "$WORK/why" ||
        halt "Google didn't make the key for places and travel distance. Paste the command again. If it says so twice, tell Claude."
    fi
    key=$(gcloud services api-keys get-key-string "$MAPS_KEY" --project "$PROJECT" --format='value(keyString)')
    keep live-google-maps-api-key "$key"
  fi
  let_server_read_all
  say "The others were made here, and nobody has seen them. The server may read them all, and nobody else was let in."
}

make_buckets() {
  step "The private places for files: photos, videos and chat files, and the pictures of coaches' IDs"
  there gcloud storage buckets describe "gs://$BUCKET" ||
    gcloud storage buckets create "gs://$BUCKET" --project "$PROJECT" --location="$REGION" --uniform-bucket-level-access --public-access-prevention
  # Google keeps a deleted file for 7 days unless it is told not to. A picture of an ID has to be gone at once.
  there gcloud storage buckets describe "gs://$ID_BUCKET" ||
    gcloud storage buckets create "gs://$ID_BUCKET" --project "$PROJECT" --location="$REGION" --uniform-bucket-level-access --public-access-prevention \
      --soft-delete-duration=0
  cat > "$WORK/cors.json" << 'JSON'
[{"origin": ["https://hicoach.app", "https://coach.hicoach.app", "https://hicoach-coach.web.app"],
  "method": ["PUT", "GET"],
  "responseHeader": ["Content-Type", "x-goog-content-length-range", "x-goog-if-generation-match"],
  "maxAgeSeconds": 3600}]
JSON
  local bucket
  for bucket in "$BUCKET" "$ID_BUCKET"; do
    gcloud storage buckets update "gs://$bucket" --cors-file="$WORK/cors.json" > /dev/null
    patiently gcloud storage buckets add-iam-policy-binding "gs://$bucket" --member="serviceAccount:$RUN_SA" --role=roles/storage.objectAdmin
  done
  say "They are there. Nobody outside can open them."
}

start_database() {
  step "The database (Google takes 10 to 15 minutes; the rest goes on meanwhile)"
  local kind=zonal
  if there gcloud sql instances describe "$DATABASE" --project "$PROJECT"; then say "It is there already."; return 0; fi
  [ "$SECOND_DATABASE" != yes ] || kind=regional
  # Times are UTC: 19:00 is 3 am in Singapore, and Tuesday's is Wednesday 3 am.
  gcloud sql instances create "$DATABASE" --project "$PROJECT" --database-version=POSTGRES_17 --edition=enterprise \
    --tier=db-custom-1-3840 --region="$REGION" --availability-type="$kind" \
    --storage-size=20 --storage-auto-increase --database-flags="$DATABASE_FLAGS" \
    --backup-start-time=19:00 --retained-backups-count="$BACKUPS" \
    --enable-point-in-time-recovery --retained-transaction-log-days="$EXACT_DAYS" \
    --maintenance-window-day=TUE --maintenance-window-hour=19 --deletion-protection --async > /dev/null
  say "Google has started on it."
}

wait_for_database() {
  local name=$1 state n
  step "Waiting for the database. Leave this window open"
  for n in $(seq 1 180); do
    state=$(gcloud sql instances describe "$name" --project "$PROJECT" --format='value(state)')
    case "$state" in
      RUNNABLE) printf '\nIt runs.\n'; return 0 ;;
      PENDING_CREATE | MAINTENANCE | "") [ $((n % 3)) != 0 ] || printf '.' ;;
      *) halt "Google says the database is \"$state\". Tell Claude." ;;
    esac
    sleep "$PAUSE"
  done
  halt "Google is still making the database after half an hour. Wait 10 minutes and paste the same command again."
}

make_database_login() {
  step "The server's login for the database"
  local password
  # A list that can't be read stops here, so it never looks like a login that isn't there.
  gcloud sql users list --instance="$DATABASE" --project "$PROJECT" --format='value(name)' > "$WORK/users"
  if grep -qx hicoach "$WORK/users"; then say "It is there already."; return 0; fi
  password=$(gcloud secrets versions access latest --secret=live-database-password --project "$PROJECT")
  [ -n "$password" ] || halt "The database's password is empty in Secret Manager. Tell Claude."
  gcloud sql users create hicoach --instance="$DATABASE" --project "$PROJECT" --password="$password" > /dev/null
  say "It is there."
}

make_address() {
  step "The two fixed addresses, and the certificate for hicoach.app"
  local domain names="" auths=""
  there gcloud compute addresses describe "$DOOR" --global --project "$PROJECT" ||
    gcloud compute addresses create "$DOOR" --global --ip-version=IPV4 --project "$PROJECT"
  there gcloud compute addresses describe "$DOOR-v6" --global --project "$PROJECT" ||
    gcloud compute addresses create "$DOOR-v6" --global --ip-version=IPV6 --project "$PROJECT"
  for domain in "${DOMAINS[@]}"; do
    there gcloud certificate-manager dns-authorizations describe "$(auth_name "$domain")" --project "$PROJECT" ||
      gcloud certificate-manager dns-authorizations create "$(auth_name "$domain")" --domain="$domain" --project "$PROJECT"
    names=$names,$domain auths=$auths,$(auth_name "$domain")
  done
  there gcloud certificate-manager certificates describe "$DOOR" --project "$PROJECT" ||
    gcloud certificate-manager certificates create "$DOOR" --domains="${names#,}" --dns-authorizations="${auths#,}" --project "$PROJECT"
}

backend_service() {
  there gcloud compute backend-services describe "$1" --global --project "$PROJECT" ||
    gcloud compute backend-services create "$@" --global --load-balancing-scheme=EXTERNAL_MANAGED --protocol=HTTPS --project "$PROJECT"
}

# Whether the backend service $1 already sends to something.
sends_somewhere() { [ -n "$(gcloud compute backend-services describe "$1" --global --project "$PROJECT" --format='value(backends[].group)')" ]; }

# While these are the website's, it answers "page isn't here", as it does today.
EXPLORE_PATHS=("/explore" "/explore/*")

# explore_is open | closed, from the list that is at Google now.
explore_is() {
  gcloud compute url-maps describe "$DOOR" --global --project "$PROJECT" --format=json > "$WORK/map" || halt "Couldn't read who gets what at the front door. Nothing was changed. Paste the same command again."
  if grep -qF '"/explore"' "$WORK/map"; then [ "$1" = closed ]; else [ "$1" = open ]; fi
}

# Writes the front door's list. The words after it are more addresses that the website answers.
door_map() {
  local all=projects/$PROJECT/global/backendServices path
  {
    cat << YAML
name: $DOOR
defaultService: $all/$WEB
hostRules:
- hosts: ["hicoach.app"]
  pathMatcher: site
- hosts: ["www.hicoach.app"]
  pathMatcher: www
pathMatchers:
- name: www
  defaultUrlRedirect:
    hostRedirect: hicoach.app
    httpsRedirect: true
    redirectResponseCode: MOVED_PERMANENTLY_DEFAULT
    stripQuery: false
- name: site
  defaultService: $all/$WEB
  pathRules:
  - service: $all/$WEBSITE
    paths:
YAML
    for path in "${WEBSITE_PATHS[@]}" "$@"; do printf '    - "%s"\n' "$path"; done
  } > "$WORK/map.yaml"
  gcloud compute url-maps import "$DOOR" --global --source="$WORK/map.yaml" --project "$PROJECT" > /dev/null
}

explore() {
  need_project
  there gcloud compute url-maps describe "$DOOR" --global --project "$PROJECT" || halt "There is no front door yet. Run: bash live.sh make"
  case "$1" in
    open) door_map; say "\"Find a coach\" is open: in some minutes hicoach.app/explore shows the coaches. To close it: bash live.sh explore closed" ;;
    closed) door_map "${EXPLORE_PATHS[@]}"; say "\"Find a coach\" is closed: in some minutes hicoach.app/explore says the page isn't here. To open it: bash live.sh explore open" ;;
    *) halt "Say which: bash live.sh explore open, or: bash live.sh explore closed" ;;
  esac
}

make_door() {
  step "The front door"
  local domain v6
  # The server. It is named before the first release makes it. If Google wants it to be there first, this stops, and
  # the same command after the first release finishes the door.
  if ! there gcloud compute network-endpoint-groups describe "$WEB" --region="$REGION" --project "$PROJECT"; then
    gcloud compute network-endpoint-groups create "$WEB" --region="$REGION" --network-endpoint-type=serverless --cloud-run-service="$WEB" --project "$PROJECT" ||
      halt "Everything but the front door is made. Google may want the first release before it. Add the records above, do the first release, then paste the same command again."
  fi
  backend_service "$WEB"
  sends_somewhere "$WEB" ||
    gcloud compute backend-services add-backend "$WEB" --global --network-endpoint-group="$WEB" --network-endpoint-group-region="$REGION" --project "$PROJECT"

  # The website, which stays on Firebase.
  there gcloud compute network-endpoint-groups describe "$WEBSITE" --global --project "$PROJECT" ||
    gcloud compute network-endpoint-groups create "$WEBSITE" --global --network-endpoint-type=internet-fqdn-port --project "$PROJECT"
  gcloud compute network-endpoint-groups list-network-endpoints "$WEBSITE" --global --project "$PROJECT" --format=json > "$WORK/endpoints"
  grep -q "$SITE" "$WORK/endpoints" ||
    gcloud compute network-endpoint-groups update "$WEBSITE" --global --add-endpoint="fqdn=$SITE,port=443" --project "$PROJECT"
  backend_service "$WEBSITE" --custom-request-header="Host: $SITE"
  sends_somewhere "$WEBSITE" ||
    gcloud compute backend-services add-backend "$WEBSITE" --global --network-endpoint-group="$WEBSITE" --global-network-endpoint-group --project "$PROJECT"

  # Who gets what. "Find a coach" starts closed (Live 6). Run again, this leaves it as it is.
  if there gcloud compute url-maps describe "$DOOR" --global --project "$PROJECT" && explore_is open; then door_map; else door_map "${EXPLORE_PATHS[@]}"; fi
  cat > "$WORK/http.yaml" << YAML
name: $DOOR-http
defaultUrlRedirect:
  httpsRedirect: true
  redirectResponseCode: MOVED_PERMANENTLY_DEFAULT
  stripQuery: false
YAML
  gcloud compute url-maps import "$DOOR-http" --global --source="$WORK/http.yaml" --project "$PROJECT" > /dev/null

  there gcloud certificate-manager maps describe "$DOOR" --project "$PROJECT" ||
    gcloud certificate-manager maps create "$DOOR" --project "$PROJECT"
  for domain in "${DOMAINS[@]}"; do
    there gcloud certificate-manager maps entries describe "entry-${domain//./-}" --map="$DOOR" --project "$PROJECT" ||
      gcloud certificate-manager maps entries create "entry-${domain//./-}" --map="$DOOR" --certificates="$DOOR" --hostname="$domain" --project "$PROJECT"
  done
  there gcloud compute target-https-proxies describe "$DOOR" --global --project "$PROJECT" ||
    gcloud compute target-https-proxies create "$DOOR" --global --url-map="$DOOR" --certificate-map="$DOOR" --project "$PROJECT"
  there gcloud compute target-http-proxies describe "$DOOR-http" --global --project "$PROJECT" ||
    gcloud compute target-http-proxies create "$DOOR-http" --global --url-map="$DOOR-http" --project "$PROJECT"
  for v6 in "" -v6; do
    there gcloud compute forwarding-rules describe "$DOOR-https$v6" --global --project "$PROJECT" ||
      gcloud compute forwarding-rules create "$DOOR-https$v6" --global --load-balancing-scheme=EXTERNAL_MANAGED --address="$DOOR$v6" --target-https-proxy="$DOOR" --ports=443 --project "$PROJECT"
    there gcloud compute forwarding-rules describe "$DOOR-http$v6" --global --project "$PROJECT" ||
      gcloud compute forwarding-rules create "$DOOR-http$v6" --global --load-balancing-scheme=EXTERNAL_MANAGED --address="$DOOR$v6" --target-http-proxy="$DOOR-http" --ports=80 --project "$PROJECT"
  done
  say "It is made."
}

# The value Google wants to see at _acme-challenge for a domain: "name value".
wanted_record() {
  gcloud certificate-manager dns-authorizations describe "$(auth_name "$1")" --project "$PROJECT" --format='value(dnsResourceRecord.name,dnsResourceRecord.data)' |
    awk '{ sub(/\.$/, "", $1); sub(/\.$/, "", $2); print $1, $2 }'
}

records() {
  local domain name value address address6
  say ""
  say "Add these six records at GoDaddy (docs/deploy/live.md, step 2). Only add: change nothing that is there."
  say "$(printf '%-7s %-22s %s' Type Name Value)"
  for domain in "${DOMAINS[@]}"; do
    wanted_record "$domain" > "$WORK/record"
    read -r name value < "$WORK/record"
    say "$(printf '%-7s %-22s %s' CNAME "${name%.hicoach.app}" "$value")"
  done
  address=$(fixed_address)
  address6=$(fixed_address -v6)
  for name in api admin; do say "$(printf '%-7s %-22s %s' A "$name" "$address")"; done
  # The server has to know its IPv6 address before anybody comes by it, or they all count as one person.
  say "Not now: these two wait for step 4, item 7, after the first release."
  for name in api admin; do say "$(printf '%-7s %-22s %s' AAAA "$name" "$address6")"; done
}

make() {
  case "$LOAD_BALANCER$SECOND_DATABASE" in yesyes | yesno | noyes | nono) ;; *) halt "LOAD_BALANCER and SECOND_DATABASE are each yes or no." ;; esac
  [[ $ALERT_USD =~ ^[1-9][0-9]*$ ]] || halt "ALERT_USD is a whole number of US dollars, such as 250."
  signed_in
  plan
  local answer old=0
  say ""
  read -r -p "Type yes and press Enter to start: " answer || true
  [ "$answer" = yes ] || halt "Nothing was made."
  if gcloud projects describe "$PROJECT" > /dev/null 2>&1; then
    old=1
    gcloud services list --enabled --project "$PROJECT" --format='value(config.name)' > "$WORK/on"
    grep -qx secretmanager.googleapis.com "$WORK/on" || old=0
  fi
  ask_first "$old"
  say ""
  say "That was the last question. The rest takes about 20 minutes. Leave the window open and come back. If Cloud Shell
went to sleep meanwhile, press Reconnect and paste the same command again: it goes on from there."
  make_project
  switch_on
  make_budget
  make_accounts
  start_database
  make_keys
  make_buckets
  if [ "$LOAD_BALANCER" = yes ]; then
    make_address
    records
    say "You can add them now, in another window, while this goes on."
  fi
  wait_for_database "$DATABASE"
  make_database_login
  if [ "$LOAD_BALANCER" = yes ]; then make_door; else say "No load balancer, as you chose. hicoach.app then needs another way to show the student pages: tell Claude."; fi
  local well=1
  check || well=0
  if [ "$LOAD_BALANCER" = yes ]; then records; fi
  say ""
  if [ "$well" = 0 ]; then say "Made, but a line in the list above is RED. Do that one first. The page is docs/deploy/live.md."; return 0; fi
  say "Made. Next: the records above at GoDaddy (step 2 of the page docs/deploy/live.md), then step 3."
}

# ---- check ------------------------------------------------------------------

GREEN=0 RED=0 LATER=0
if [ -t 1 ]; then G=$'\e[32m' R=$'\e[31m' E=$'\e[0m'; else G="" R="" E=""; fi
ok() { GREEN=$((GREEN + 1)); say "${G}  OK  ${E} $1"; }
red() { RED=$((RED + 1)); say "${R} RED  ${E} $1. ${2:-Copy this line to Claude.}"; }
later() { LATER=$((LATER + 1)); say " later  $1. $2"; }

# The answer, or nothing at all when there is none. Never stops the list.
ask_google() { "$@" 2> /dev/null || true; }

# Whether the answer to the rest of the line holds the first word given.
answer_has() {
  local words=$1
  shift
  ask_google "$@" > "$WORK/answer"
  grep -q -- "$words" "$WORK/answer"
}

check_made() {
  local got missing="" name line billing
  say ""
  say "What is made"
  gcloud projects describe "$PROJECT" > /dev/null 2>&1 || { red "There is no project $PROJECT" "Run: bash live.sh make"; return 0; }
  export CLOUDSDK_CORE_PROJECT=$PROJECT
  billing=$(ask_google billing_account "$PROJECT")
  if [ -n "$billing" ]; then ok "The project is there and its bill is paid"; else red "No billing account pays for the project"; fi

  ask_google gcloud services list --enabled --project "$PROJECT" --format='value(config.name)' > "$WORK/on"
  for name in "${SERVICES[@]}"; do grep -qx "$name" "$WORK/on" || missing="$missing $name"; done
  if [ -z "$missing" ]; then ok "The parts of Google Cloud it uses are on"; else red "Not switched on:$missing" "Run: bash live.sh make"; fi
  if answer_has "\"$LINKS\"" gcloud logging sinks describe _Default --project "$PROJECT" --format=json; then ok "Addresses of personal links are left out of Google's request list"; else red "Addresses of personal links aren't left out of Google's request list" "Run: bash live.sh make"; fi

  if [ -n "$(ask_google find_budget "$billing")" ]; then ok "Google emails you about the bill"; else red "No email about the bill" "In Google Cloud: Billing, Budgets & alerts, Create budget, for the project $PROJECT."; fi

  got=$(ask_google gcloud sql instances describe "$DATABASE" --project "$PROJECT" --format='value[separator=" "](state,settings.backupConfiguration.enabled,settings.backupConfiguration.pointInTimeRecoveryEnabled,settings.deletionProtectionEnabled,settings.availabilityType)')
  case "$got" in
    "RUNNABLE True True True ZONAL") ok "The database runs, one machine, backed up every night, and can't be deleted by mistake" ;;
    "RUNNABLE True True True REGIONAL") ok "The database runs, two machines, backed up every night, and can't be deleted by mistake" ;;
    "") red "There is no database" "Run: bash live.sh make" ;;
    RUNNABLE*) red "The database runs, but its backups or its protection aren't right ($got)" ;;
    *) red "The database isn't running ($got)" ;;
  esac
  ask_google gcloud sql instances describe "$DATABASE" --project "$PROJECT" --format=json | tr -d '[:space:]' > "$WORK/database"
  if [ -n "$got" ]; then
    for line in ${DATABASE_FLAGS//,/ }; do
      grep -q "\"name\":\"${line%=*}\",\"value\":\"${line#*=}\"" "$WORK/database" || missing="$missing $line"
    done
    if [ -z "$missing" ]; then ok "The database takes $CONNECTIONS connections, and keeps people's details out of its log"; else red "The database's own settings lack:$missing"; fi
  fi
  if answer_has '^hicoach$' gcloud sql users list --instance="$DATABASE" --project "$PROJECT" --format='value(name)'; then ok "The server has its login for the database"; else red "The server has no login for the database" "Run: bash live.sh make"; fi

  missing=""
  for line in "${MADE[@]}" "live-google-maps-api-key 0"; do
    [ "$(key_state "${line% *}")" = ENABLED ] || missing="$missing ${line% *}"
  done
  if [ -z "$missing" ]; then ok "The keys this script makes are there"; else red "Missing keys:$missing" "Run: bash live.sh make"; fi
  if [ "$(key_state live-airwallex-client-id)$(key_state live-airwallex-api-key)" = ENABLEDENABLED ]; then ok "Airwallex's keys are there"; else later "No keys for Airwallex" "Run: bash live.sh keys. The first release needs them"; fi
  # Not stand_in: when Google doesn't answer, that says "no, it's the real one".
  if [ "$(key_state "$STANDS_IN")" = ENABLED ] && got=$(gcloud secrets describe "$STANDS_IN" --project "$PROJECT" --format='value(labels.waiting)' 2> /dev/null) && [ "$got" != yes ]; then ok "The webhook's key is there"; else later "The webhook's key is only a stand-in" "Run: bash live.sh keys webhook. The jobs can't be switched on without the real one"; fi
  if [ "$(key_state live-smtp-address)$(key_state live-smtp-username)$(key_state live-smtp-password)" = ENABLEDENABLEDENABLED ]; then ok "The email login is there"; else later "No email login" "Run: bash live.sh keys. The first release needs it"; fi

  if [ "$(key_state live-blocked-words)" = ENABLED ]; then ok "The list of offensive words is there"; else later "No list of offensive words" "Run: bash live.sh keys words, before the apps are sent to the stores. Without it the filter checks nothing"; fi

  missing=""
  for name in "${READS[@]}"; do
    [ -n "$(key_state "$name")" ] || continue
    answer_has "serviceAccount:$RUN_SA" gcloud secrets get-iam-policy "$name" --project "$PROJECT" --format=json || missing="$missing $name"
  done
  if [ -z "$missing" ]; then ok "The server may read its keys"; else red "The server may not read:$missing" "Run: bash live.sh keys, and press Enter at each question."; fi

  got=$(ask_google gcloud storage buckets describe "gs://$BUCKET" --format=json | tr -d '[:space:]')
  case "$got" in
    "") red "There is no place for photos and videos" "Run: bash live.sh make" ;;
    *'"public_access_prevention":"enforced"'*) ok "The place for photos and videos is there, and private" ;;
    *) red "The place for photos and videos isn't marked private" ;;
  esac
  got=$(ask_google gcloud storage buckets describe "gs://$ID_BUCKET" --format=json | tr -d '[:space:]')
  case "$got" in
    "") red "There is no place for the pictures of coaches' IDs" "Run: bash live.sh make" ;;
    *'"retentionDurationSeconds":"'[1-9]*) red "Google keeps deleted pictures of IDs for some days" "Run: gcloud storage buckets update gs://$ID_BUCKET --clear-soft-delete" ;;
    *'"public_access_prevention":"enforced"'*) ok "The place for the pictures of coaches' IDs is there, private, and keeps nothing that was deleted" ;;
    *) red "The place for the pictures of coaches' IDs isn't marked private" ;;
  esac
  missing=""
  answer_has "serviceAccount:$RUN_SA" gcloud storage buckets get-iam-policy "gs://$ID_BUCKET" --project "$PROJECT" --format=json || missing="yes"
  if [ -z "$missing" ]; then ok "The server may keep and show the pictures of IDs"; else red "The server may not keep the pictures of IDs" "Run: bash live.sh make"; fi
  missing=""
  answer_has "serviceAccount:$RUN_SA" gcloud storage buckets get-iam-policy "gs://$BUCKET" --project "$PROJECT" --format=json || missing="keep"
  answer_has "serviceAccount:$RUN_SA" gcloud iam service-accounts get-iam-policy "$RUN_SA" --project "$PROJECT" --format=json || missing="${missing:+$missing or }show"
  if [ -z "$missing" ]; then ok "The server may keep and show photos and videos"; else red "The server may not $missing photos and videos" "Run: bash live.sh make"; fi

  if answer_has "serviceAccount:$RUN_SA" gcloud projects get-iam-policy "$TEST_PROJECT" --format=json; then ok "The server may send notices to phones"; else red "The server may not send notices to phones" "Run: bash live.sh make"; fi
  if answer_has "HiCoach-v2.*refs/heads/main" gcloud iam service-accounts get-iam-policy "$DEPLOY_SA" --project "$PROJECT" --format=json; then ok "GitHub may release, from main only"; else red "GitHub may not release" "Run: bash live.sh make"; fi
}

key_state() { ask_google gcloud secrets versions describe latest --secret="$1" --project "$PROJECT" --format='value(state)'; }

ADDRESS="" ADDRESS6=""
check_door() {
  local got domain name value state rule kind step
  [ "$LOAD_BALANCER" = yes ] || return 0
  say ""
  say "The front door"
  ADDRESS=$(ask_google fixed_address)
  ADDRESS6=$(ask_google fixed_address -v6)
  if [ -z "$ADDRESS" ] || [ -z "$ADDRESS6" ]; then red "The front door hasn't both its fixed addresses" "Run: bash live.sh make"; return 0; fi
  state=""
  for rule in "$DOOR-https" "$DOOR-http"; do
    [ "$(ask_google gcloud compute forwarding-rules describe "$rule" --global --project "$PROJECT" --format='value(IPAddress)')" = "$ADDRESS" ] || state=missing
    [ "$(ask_google gcloud compute forwarding-rules describe "$rule-v6" --global --project "$PROJECT" --format='value(IPAddress)')" = "$ADDRESS6" ] || state=missing
  done
  if [ -z "$state" ]; then ok "The front door is made, at $ADDRESS and $ADDRESS6"; else red "The front door isn't finished" "Run: bash live.sh make"; fi

  for domain in "${DOMAINS[@]}"; do
    ask_google wanted_record "$domain" > "$WORK/record"
    name="" value=""
    read -r name value < "$WORK/record" || true
    if [ -z "$value" ]; then red "Google has no certificate record for $domain" "Run: bash live.sh make"; continue; fi
    got=$(ask_google dns "$name" CNAME)
    if [ "$got" = "$value" ]; then ok "GoDaddy: the CNAME ${name%.hicoach.app}"; elif [ -z "$got" ]; then later "GoDaddy: no CNAME ${name%.hicoach.app} yet" "That is step 2. A new record can take 10 minutes to show"; else red "GoDaddy: the CNAME ${name%.hicoach.app} is $got" "It must be $value"; fi
  done
  for name in api admin; do
    for kind in A AAAA; do
      value=$ADDRESS step=2
      [ "$kind" = A ] || { value=$ADDRESS6 step="4, item 7, after the first release"; }
      got=$(ask_google dns "$name.hicoach.app" "$kind")
      if [ "$got" = "$value" ]; then ok "GoDaddy: the $kind record $name"; elif [ -z "$got" ]; then later "GoDaddy: no $kind record $name yet" "That is step $step. A new record can take 10 minutes to show"; else red "GoDaddy: the $kind record $name is ${got//$'\n'/ and }" "It must be $value"; fi
    done
  done
  state=$(ask_google gcloud certificate-manager certificates describe "$DOOR" --project "$PROJECT" --format='value(managed.state)')
  case "$state" in
    ACTIVE) ok "The certificate is ready" ;;
    PROVISIONING) later "The certificate isn't ready" "It takes up to an hour once the four CNAME records are right" ;;
    *) red "The certificate is \"$state\"" ;;
  esac
}

# A page through the front door, before or after hicoach.app is moved to it: the code of the answer.
through_door() { curl -s -m 30 -o "$WORK/page" -w '%{http_code}' --resolve "$1:443:$ADDRESS" "https://$1$2" 2> /dev/null || true; }

# Which settings the web server has that it must not, or lacks: nothing when all is right.
wrong_settings() {
  python3 -c '
import json, sys
service = json.load(sys.stdin)
sets = {e["name"]: e.get("value") for e in service["spec"]["template"]["spec"]["containers"][0].get("env", [])}
never = ["HICOACH_STAGING", "SAMPLE_COACH_PASSWORD", "SOLID_QUEUE_IN_PUMA", "HICOACH_REHEARSAL_DATABASE", "REHEARSAL_SIGN_IN_CODE", "V1_KEEP_EMAILS", "AIRWALLEX_TEST_CARD_COUNTRIES"]
said = [name + " is set and must not be" for name in never if name in sets]
must = {"AIRWALLEX_LIVE": "1", "WEB_BASE_URL": "https://hicoach.app", "ADMIN_HOST": "admin.hicoach.app", "LOAD_BALANCER_IPS": sys.argv[1] + "," + sys.argv[2] + "/64"}
said += [name + " is not " + value for name, value in must.items() if sets.get(name) != value]
if service["metadata"].get("annotations", {}).get("run.googleapis.com/ingress") != "internal-and-cloud-load-balancing":
    said.append("its direct address is open")
print("; ".join(said))' "$ADDRESS" "$ADDRESS6"
}

# Whose address the server sees. Behind the door it must be the visitor's and not the door's own, or everybody shares
# one limit on sign-in tries. A page is opened from here with a word only this check knows, and looked up in the log.
seen_address() {
  local mark n
  mark=check$(openssl rand -hex 6)
  through_door api.hicoach.app "/explore?$mark=1" > /dev/null
  for n in 1 2 3 4 5 6; do
    gcloud logging read "resource.labels.service_name=\"$WEB\" AND textPayload:\"$mark\" AND textPayload:\"Started GET\"" --project "$PROJECT" --limit=1 --freshness=10m --format='value(textPayload)' 2> /dev/null |
      sed -n 's/.* for \([0-9a-fA-F.:]*\) at .*/\1/p' > "$WORK/seen"
    if [ -s "$WORK/seen" ]; then cat "$WORK/seen"; return 0; fi
    [ "$n" = 6 ] || sleep "$PAUSE"
  done
}

check_released() {
  local got wrong path wanted bad="" on=0 find=200 name
  say ""
  say "What is released"
  # The test site is told its app's own address, and only when it has one (.github/workflows/staging.yml).
  ask_google gcloud run services describe hicoach-backend-staging --region="$REGION" --project "$TEST_PROJECT" --format=json > "$WORK/answer"
  got=$(tr -d ' \n' < "$WORK/answer" | sed -n 's/.*"COACH_APP_URL","value":"\([^"]*\)".*/\1/p')
  if [ ! -s "$WORK/answer" ]; then
    red "Couldn't see where the test app is" "Check again in a few minutes."
  elif [[ $got == https://* && $got != *//coach.hicoach.app* && $got != *//hicoach-coach.web.app* ]]; then
    ok "The test app has an address of its own, so coach.hicoach.app is free for the live one"
  else
    later "The test app is still at coach.hicoach.app, where the live one goes on the night" "Do it in the week before: docs/deploy/staging.md, step 2, \"An address of its own\""
  fi
  ask_google gcloud run services describe "$WEB" --region="$REGION" --project "$PROJECT" --format=json > "$WORK/web"
  if [ ! -s "$WORK/web" ]; then later "The web server isn't released" "That is step 4"; return 0; fi
  wrong=$(wrong_settings < "$WORK/web") || wrong="they couldn't be read"
  if [ -z "$wrong" ]; then ok "The web server is there with the live settings, and none of the test site's"; else red "The web server's settings: $wrong"; fi
  if [ -z "$ADDRESS" ]; then return 0; fi
  got=$(through_door api.hicoach.app /up)
  if [ "$got" = 200 ]; then
    ok "It answers at api.hicoach.app"
  elif [ "$got" = 000 ]; then
    later "api.hicoach.app doesn't answer yet" "It can take 30 minutes after the certificate is ready"
    return 0
  else
    red "api.hicoach.app answers $got and not 200"
    return 0
  fi
  got=$(through_door admin.hicoach.app /sign_in)
  if [ "$got" = 200 ]; then ok "The admin panel answers at admin.hicoach.app"; else red "admin.hicoach.app answers $got and not 200"; fi

  if answer_has "$WORKER" gcloud run worker-pools list --region="$REGION" --project "$PROJECT" --format=json; then on=1; fi
  got=$(through_door api.hicoach.app /up/jobs)
  case "$on$got" in
    1200) ok "The jobs are ON: cards are charged and notices go out" ;;
    0503) ok "The jobs are OFF: no lesson is charged and no notice goes out. A booking within 6 days still holds a card" ;;
    1503) red "The jobs are switched on and aren't running" "If you switched them on less than 5 minutes ago, wait and check again." ;;
    0200) red "The jobs are switched off and still say they run" "If you switched them off less than 5 minutes ago, wait and check again." ;;
    *) red "Couldn't see whether the jobs run (the answer was $got)" ;;
  esac

  got=$(seen_address)
  if [ -z "$got" ]; then red "Couldn't see whose address the server counts by" "Check again in a few minutes."; elif [ "$got" = "$ADDRESS" ]; then red "The server takes every visitor for the front door itself, so all would share one limit"; else ok "The server sees each visitor's own address"; fi
  # Nothing here can come in by IPv6, so the log says it: a visitor counted by any address of the door's own /64.
  if [ -n "$(ask_google gcloud logging read "resource.labels.service_name=\"$WEB\" AND textPayload:\" for ${ADDRESS6%::}:\" AND textPayload:\"Started \"" --project "$PROJECT" --limit=1 --freshness=1h --format='value(textPayload)')" ]; then
    red "The server takes visitors who come by IPv6 for the front door itself, so they all share one limit" "At GoDaddy delete the AAAA records, and tell Claude."
  fi

  if explore_is closed; then find=404; fi
  for path in / /about /explore /home /account/close /assets/css/hicoach.css /.well-known/assetlinks.json /.well-known/apple-app-site-association; do
    wanted=200
    [ "$path" != /account/close ] || wanted=302   # signed out, it sends people to the Account page
    [ "$path" != /explore ] || wanted=$find
    got=$(through_door hicoach.app "$path")
    [ "$got" = "$wanted" ] || bad="$bad $path answers $got;"
    # Firebase makes these two files itself, and they must name the app, or links stop opening it.
    if [[ $got = 200 && $path = /.well-known/* ]] && ! grep -q com.app.hiCoach "$WORK/page"; then bad="$bad $path doesn't name the app;"; fi
  done
  if [ -z "$bad" ]; then ok "hicoach.app's website and student pages both work through the front door"; else red "Through the front door:$bad" "Don't move hicoach.app yet."; fi

  if [ "$find" = 404 ]; then later "\"Find a coach\" is closed on hicoach.app" "On the night: bash live.sh explore open"; else ok "\"Find a coach\" is open on hicoach.app"; fi

  # An AAAA record that leads elsewhere takes most phones there, whatever the A record says.
  for name in hicoach.app www.hicoach.app; do
    got="$(ask_google dns "$name" A) $(ask_google dns "$name" AAAA)"
    case "$got" in
      "$ADDRESS $ADDRESS6") ok "$name has moved to the front door" ;;
      "$ADDRESS ") later "$name has moved, and has no AAAA record yet" "That is step 5, item 4" ;;
      *"$ADDRESS"* | *"$ADDRESS6"*) red "$name is half moved: its A and AAAA records are ${got//$'\n'/ and }" "They must be $ADDRESS and $ADDRESS6. Not moving it now? Then delete its AAAA record." ;;
      *) later "$name hasn't moved" "That is step 5" ;;
    esac
  done
}

check_watched() {
  local got
  say ""
  say "What is watched"
  got=$(ask_google gcloud monitoring policies list --project "$PROJECT" --format='value(displayName)' | grep -c '^HiCoach' || true)
  if [ "${got:-0}" -ge 6 ]; then ok "All six alerts are there"; elif [ "${got:-0}" = 0 ]; then later "No alerts" "That is step 7"; else later "$got of the six alerts are there" "Run: bash live.sh watch, with the jobs on"; fi
  if answer_has "^$RESTORE\$" gcloud sql instances list --project "$PROJECT" --format='value(name)'; then red "The test copy of the database is still there, at about US\$1.80 a day" "Run: bash live.sh restore-done"; fi
}

check() {
  signed_in
  check_made
  check_door
  check_released
  check_watched
  say ""
  say "$GREEN right, $RED red, $LATER for later."
  if [ "$RED" = 0 ] && [ "$LATER" -gt 0 ]; then say "Nothing is wrong. A \"later\" line belongs to a step of docs/deploy/live.md you haven't come to yet."; fi
  if [ "$RED" -gt 0 ]; then
    SAID=1
    say "Something is red. Do what its line says. If it says nothing you can do, copy this list to Claude."
    return 1
  fi
}

# ---- ready ------------------------------------------------------------------

# The evening before the night the old app closes, or any day before it. The list of "check" with two differences: what
# "comes later" there is missing here, and "Find a coach" must be closed. Then what only the night needs, and what no
# command can see. An answer that doesn't come counts as missing. It changes nothing.
GITHUB_FILES=https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main
MISSING=() LOOKS=0
CLOSED="\"Find a coach\" is closed until the night"

is_ready() { GREEN=$((GREEN + 1)); say "ready    $1"; }
missing() { MISSING+=("$1. $2"); say "MISSING  $1. $2"; }
look() { LOOKS=$((LOOKS + 1)); say "look     $1"; }

ready() {
  # The words of "check", said in this list's way.
  ok() { case "$1" in *"is open on hicoach.app") missing "$1" "It is for after \"Go\": people who join now are deleted on the night. Run: bash live.sh explore closed" ;; *) is_ready "$1" ;; esac; }
  red() { missing "$1" "${2:-Copy this line to Claude.}"; }
  later() {
    case "$1" in
      *"is closed on hicoach.app") is_ready "$CLOSED" ;;
      *) missing "$1" "${2/#That is step/It is in docs/deploy/live.md, step}" ;;
    esac
  }
  signed_in
  check_made
  check_door
  check_released
  check_watched
  check_night
  only_you
  say ""
  say "$GREEN ready, ${#MISSING[@]} missing, $LOOKS only you can see."
  if [ "${#MISSING[@]}" -gt 0 ]; then
    say ""
    say "NOT READY. Missing:"
    printf '  - %s\n' "${MISSING[@]}"
    SAID=1
    return 1
  fi
  say "READY, once you have looked at the $LOOKS lines that start with \"look\". One of them isn't so? Then it isn't ready."
}

check_night() {
  local got name lacks="" age
  say ""
  say "What the night needs"
  got=$(ask_google gcloud sql backups list --instance="$DATABASE" --project "$PROJECT" --filter=status=SUCCESSFUL --sort-by=~endTime --limit=1 --format='value(endTime)')
  age=$(( ($(date +%s) - $(date -d "${got:-1970-01-01}" +%s 2> /dev/null || echo 0)) / 3600 ))
  if [ "$age" -lt 26 ]; then is_ready "The database's last backup that worked is $age hours old"; else missing "No backup of the last 26 hours that worked" "Google makes one each night at about 3 am. Tell Claude."; fi

  # What the version is on the night is typed by hand each time Live is pressed. Read as the release workflow reads it.
  got=$(live_version)
  if [[ $got =~ ^[0-9a-f]{40}$ ]]; then is_ready "The version that is live. Write it on paper: $got"; else missing "Couldn't read which version is live" "Copy it from GitHub: Actions, Live, the last green run, \"Version:\"."; fi

  for name in live-copy-private-key live-copy-public-key live-v1-reader-password live-v1-database-url; do
    [ "$(key_state "$name")" = ENABLED ] || lacks="$lacks $name"
  done
  if [ -z "$lacks" ]; then is_ready "The place for the old app's last copy is made"; else missing "The place for the old app's last copy isn't made ($lacks )" "Run: bash rehearsal.sh live setup, and send Claude the key it shows."; fi

  newest_script "${BASH_SOURCE[0]}" deploy/live/setup.sh live.sh
  newest_script rehearsal.sh deploy/rehearsal/setup.sh rehearsal.sh
}

live_version() {
  local live
  live=$(python3 -c '
import json, sys
serving = [t for t in json.load(sys.stdin)["status"]["traffic"] if t.get("percent")]
print(max(serving, key=lambda t: t["percent"])["revisionName"])' < "$WORK/web" 2> /dev/null) || return 0
  ask_google gcloud run revisions describe "$live" --project "$PROJECT" --region="$REGION" --format=json | python3 -c '
import json, sys
it = json.load(sys.stdin)
print(it["spec"]["containers"][0]["image"])
print(it["metadata"].get("annotations", {}).get("client.knative.dev/user-image", ""))' 2> /dev/null | sed -nE 's/^.*:([0-9a-f]{40})$/\1/p' | head -n 1 || true
}

# An older script can stop in the middle of the night (docs/deploy/cutover.md, "Have beside you on the night").
newest_script() {
  local file=$1 path=$2 name=$3
  if [ ! -s "$file" ]; then
    missing "There is no $name in this folder" "Get it: curl -fsSL $GITHUB_FILES/$path -o $name"
  elif ! curl -fsSL -m 30 "$GITHUB_FILES/$path" -o "$WORK/newest" 2> /dev/null || [ ! -s "$WORK/newest" ]; then
    look "Is $name today's? GitHub didn't give the newest to compare with. Get it again: docs/deploy/joshua-steps.md, \"Cloud Shell\"."
  elif cmp -s "$file" "$WORK/newest"; then
    is_ready "$name is the newest"
  else
    missing "$name isn't the newest" "Get it again: curl -fsSL $GITHUB_FILES/$path -o $name"
  fi
}

# What no command can see. docs/deploy/cutover.md, "Have beside you on the night", says where each comes from.
only_you() {
  say ""
  say "What only you can see. Each must be so"
  look "App Store Connect, HiCoach: the new version says \"Pending Developer Release\"."
  look "Google Play Console, HiCoach, Publishing overview: the new version is approved and waits for you to publish it."
  look "The announcement went out a week ago, by email and WhatsApp, with this night's date and hours in it."
  if [ "$(key_state live-v1-cards-list)" = ENABLED ]; then
    look "Airwallex's list of saved cards is there. \"The card moved\" went to the people in it, \"The card didn't move\" to the rest."
  else
    look "No list of saved cards was found here. The night can go on without it, if \"The card didn't move\" went to everybody."
  fi
  if answer_has . gcloud storage ls gs://hicoach-live-v1-files --project "$PROJECT"; then
    look "The coaches' photos and videos are copied, and the announcement says that they moved."
  else
    look "The coaches' photos and videos weren't found here. The night can go on without them, if the announcement says that coaches add them again."
  fi
  look "Whoever stops the old app is awake from the start, and you have their phone number. They tried \"the last look\" once."
  look "You know who opens the old app again if that person can't be reached, and have their phone number."
  look "A coach knows that you will ask them for a lesson and take it back, and you have your own sign-in for the old app, with a card in it."
  look "The last dress rehearsal ended with \"Every number passes.\""
  look "Airwallex said yes in writing, and one real card was held and let go."
  look "Amazon lets HiCoach send enough emails: ask Claude. At 200 a day most people get no sign-in code."
  look "Everything the old app still had open is settled: docs/deploy/cutover.md, \"Before the night\"."
  look "Claude has the key from \"bash rehearsal.sh live setup\"."
  look "On a phone with Wi-Fi off these open with no warning: hicoach.app/home, api.hicoach.app/up, admin.hicoach.app."
  look "Paper beside you, with the hours at which you call it off: docs/deploy/cutover.md, \"The hours of the night\"."
}

# ---- once it is released ----------------------------------------------------

run_task() {
  there gcloud run jobs describe "$TASK" --region="$REGION" --project "$PROJECT" || halt "Do the first release before this (docs/deploy/live.md, step 4)."
  gcloud run jobs execute "$TASK" --project "$PROJECT" --region="$REGION" --wait "$@"
}

staff() {
  need_project
  local email
  read -r -p "The person's @hicoach.app address: " email || true
  [[ $email =~ ^[A-Za-z0-9._+-]+@hicoach\.app$ ]] || halt "That isn't an address that ends in @hicoach.app. Nothing was changed."
  step "Putting $email on the staff list (about a minute)"
  run_task --args=admin:payout_approver --update-env-vars="EMAIL=$email" > /dev/null
  say "Done. They sign in with Google at https://admin.hicoach.app and may approve payouts."
}

reviewers() {
  need_project
  step "The stores' two sign-ins (about a minute)"
  run_task --args=reviewers:reset > /dev/null
  say "Done: coach@app-review.example and student@app-review.example."
  say "Their passwords: open https://console.cloud.google.com/security/secret-manager?project=$PROJECT, then"
  say "live-review-coach-password or live-review-student-password, the three dots beside the version, View secret value."
}

# ---- watch ------------------------------------------------------------------

find_uptime() { gcloud monitoring uptime list-configs --project "$PROJECT" --filter="displayName=\"$1\"" --format='value(name)'; }

uptime() {
  local name=$1 path=$2 found
  found=$(find_uptime "$name")
  [ -n "$found" ] ||
    gcloud monitoring uptime create "$name" --project "$PROJECT" --resource-type=uptime-url --resource-labels="host=api.hicoach.app,project_id=$PROJECT" \
      --protocol=https --path="$path" --period=1 --timeout=30 > /dev/null
  found=$(find_uptime "$name")
  [ -n "$found" ] || halt "The check \"$name\" was made and can't be found. Paste the command again in a minute."
  CHECK_ID=${found##*/}
}

# One alert: its name, then its condition and anything else, as JSON.
alert() {
  local found
  printf '{"displayName": "%s", "combiner": "OR", "notificationChannels": [%s], %s}\n' "$1" "$CHANNELS" "$2" > "$WORK/alert.json"
  python3 -m json.tool "$WORK/alert.json" > /dev/null || halt "The alert \"$1\" is written wrongly. Tell Claude."
  found=$(gcloud monitoring policies list --project "$PROJECT" --filter="displayName=\"$1\"" --format='value(name)')
  if [ -n "$found" ]; then
    gcloud monitoring policies update "$found" --project "$PROJECT" --set-notification-channels="$PLAIN_CHANNELS" > /dev/null
  else
    gcloud monitoring policies create --project "$PROJECT" --policy-from-file="$WORK/alert.json" > /dev/null
  fi
  say "$1"
}

down_alert() {
  alert "$1" '"conditions": [{"displayName": "No good answer", "conditionThreshold": {
    "filter": "resource.type = \"uptime_url\" AND metric.type = \"monitoring.googleapis.com/uptime_check/check_passed\" AND metric.labels.check_id = \"'"$CHECK_ID"'\"",
    "aggregations": [{"alignmentPeriod": "1200s", "perSeriesAligner": "ALIGN_NEXT_OLDER", "crossSeriesReducer": "REDUCE_COUNT_FALSE", "groupByFields": ["resource.label.*"]}],
    "comparison": "COMPARISON_GT", "thresholdValue": 1, "duration": "60s", "trigger": {"count": 1}}}]'
}

database_alert() {
  alert "$1" '"conditions": [{"displayName": "Above the limit", "conditionThreshold": {
    "filter": "resource.type = \"cloudsql_database\" AND resource.labels.database_id = \"'"$PROJECT:$DATABASE"'\" AND metric.type = \"cloudsql.googleapis.com/database/'"$2"'\"",
    "aggregations": [{"alignmentPeriod": "300s", "perSeriesAligner": "ALIGN_MEAN", "crossSeriesReducer": "REDUCE_SUM", "groupByFields": ["resource.label.database_id"]}],
    "comparison": "COMPARISON_GT", "thresholdValue": '"$3"', "duration": "'"$4"'", "trigger": {"count": 1}}}]'
}

channel() {
  local found
  found=$(gcloud beta monitoring channels list --project "$PROJECT" --filter="labels.email_address=\"$1\"" --format='value(name)')
  [ -n "$found" ] || gcloud beta monitoring channels create --project "$PROJECT" --display-name="$1" --type=email --channel-labels="email_address=$1" > /dev/null
}

watch() {
  need_project
  local email name CHECK_ID="" CHANNELS="" PLAIN_CHANNELS=""
  say "This makes six alerts that email you, and the person you name. It costs under US\$2 a month."
  for name in "Your email address" "A second person who can ring you (Enter for nobody)"; do
    read -r -p "$name: " email || true
    [ -n "$email" ] || continue
    [[ $email =~ ^[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+\.[A-Za-z]+$ ]] || halt "That isn't an email address. Nothing was made for it."
    channel "$email"
  done
  gcloud beta monitoring channels list --project "$PROJECT" --filter='type="email"' --format='value(name)' > "$WORK/channels"
  while read -r name; do CHANNELS="$CHANNELS,\"$name\"" PLAIN_CHANNELS="$PLAIN_CHANNELS,$name"; done < "$WORK/channels"
  CHANNELS=${CHANNELS#,} PLAIN_CHANNELS=${PLAIN_CHANNELS#,}
  [ -n "$CHANNELS" ] || halt "Nobody would be told. Run it again and type your address."

  step "The alerts"
  uptime "HiCoach site" /up
  down_alert "HiCoach: the site is down"
  alert "HiCoach: something failed" '"conditions": [{"displayName": "Error report", "conditionMatchedLog": {"filter": "textPayload:\"Error report:\""}}],
    "alertStrategy": {"notificationRateLimit": {"period": "3600s"}, "autoClose": "86400s"}'
  database_alert "HiCoach: the database has many connections" postgresql/num_backends 185 300s
  database_alert "HiCoach: the database's disk is filling" disk/utilization 0.8 300s
  database_alert "HiCoach: the database is very busy" cpu/utilization 0.9 900s
  ADDRESS=$(fixed_address)
  if [ "$(through_door api.hicoach.app /up/jobs)" = 200 ]; then
    uptime "HiCoach jobs" /up/jobs
    down_alert "HiCoach: the jobs have stopped"
    say ""
    say "Done. From now on you get an email within about 10 minutes of the jobs being switched off, also when you do it."
  else
    say ""
    say "Five of the six are made. The jobs are off, and the sixth would email you at once. Run this again when they are on."
  fi
}

# ---- a test restore ---------------------------------------------------------

restore_test() {
  need_project
  step "A copy of the database as it was an hour ago (10 to 15 minutes; about US\$1.80 a day until you delete it)"
  if there gcloud sql instances describe "$RESTORE" --project "$PROJECT"; then
    say "The copy is there already."
  else
    gcloud sql instances clone "$DATABASE" "$RESTORE" --project "$PROJECT" --point-in-time="$(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%SZ)" --async > /dev/null
  fi
  wait_for_database "$RESTORE"
  say "The copy runs, so the backup works. To look inside, and it must be deleted after: docs/deploy/live.md, step 8."
}

# Which database a server uses: "jobs hicoach-live-task" or "services hicoach-live-web".
# For the web server, that of each version visitors get, one on a line: after a release that didn't start it isn't the newest one.
database_of() {
  local kind=$1 name=$2 one serving
  if [ "$kind" = services ]; then
    kind=revisions
    serving=$(gcloud run services describe "$name" --region="$REGION" --project "$PROJECT" --format=json | python3 -c '
import json, sys
print("\n".join(t["revisionName"] for t in json.load(sys.stdin)["status"]["traffic"] if t.get("percent")))') || return 1
    [ -n "$serving" ] || return 1
  fi
  for one in ${serving:-$name}; do
    gcloud run "$kind" describe "$one" --region="$REGION" --project "$PROJECT" --format=json < /dev/null | grep -oE '"run.googleapis.com/cloudsql-instances": *"[^"]+"' | head -n 1 | cut -d '"' -f 4 || return 1
  done
}

restore_done() {
  need_project
  local kind thing uses
  if ! there gcloud sql instances describe "$RESTORE" --project "$PROJECT"; then say "The copy isn't there. Nothing to delete."; return 0; fi
  # HiCoach can be pointed at the copy, to try going back to an earlier time (docs/deploy/not-seen-yet.md).
  for kind in "jobs $TASK" "services $WEB"; do
    read -r kind thing <<< "$kind"
    there gcloud run "$kind" describe "$thing" --region="$REGION" --project "$PROJECT" || continue
    uses=$(database_of "$kind" "$thing") || uses=""
    [ -n "$uses" ] || halt "Couldn't see which database HiCoach uses. Nothing was deleted. Wait a minute and run it again."
    ! grep -qxF "$PROJECT:$REGION:$RESTORE" <<< "$uses" || halt "HiCoach uses this copy now, so it can't go. Delete the variable LIVE_CLOUD_SQL on GitHub, run the Live workflow until it is green, and paste this again. Nothing was deleted."
  done
  step "Deleting the copy $RESTORE, and only that"
  gcloud sql instances patch "$RESTORE" --project "$PROJECT" --no-deletion-protection > /dev/null
  gcloud sql instances delete "$RESTORE" --project "$PROJECT"
  say "Deleted. The live database wasn't touched."
}

# ---- the database went back (docs/deploy/bad-days.md, "The data is gone or wrong") ----

lost_hours() {
  need_project
  local at runs result=0 said named kind thing uses
  # The damaged database knows every payment of the lost hours, so asked about them it says that nothing is left.
  for kind in "jobs $TASK" "services $WEB"; do
    read -r kind thing <<< "$kind"
    uses=$(database_of "$kind" "$thing") || uses=""
    [ -n "$uses" ] || halt "Couldn't see which database HiCoach uses. Nothing was read. Wait a minute and run it again."
    ! grep -qxF "$PROJECT:$REGION:$DATABASE" <<< "$uses" || halt "HiCoach still uses the damaged database, $DATABASE. Do step 5 first (docs/deploy/bad-days.md): LIVE_CLOUD_SQL, then the release. Nothing was read."
  done
  say "HiCoach uses the database $uses."
  read -r -p "The time the database went back to, Singapore time (like 2026-12-24 14:05): " at || true
  # The same time read by a clock, so 14:65 or 31 November stops here.
  [ -n "$at" ] && [ "$(TZ=Asia/Singapore date -d "$at" '+%Y-%m-%d %H:%M' 2> /dev/null)" = "$at" ] || halt "That isn't a time like 2026-12-24 14:05. Nothing was read."
  step "Asking Airwallex what it did since $at (1 to 3 minutes). Nothing is changed"
  run_task --args=airwallex:lost_hours --update-env-vars="BACK_TO=$at" > /dev/null || result=$?
  runs=$(gcloud run jobs executions list --job "$TASK" --project "$PROJECT" --region="$REGION" --sort-by='~metadata.creationTimestamp' --limit=1 --format='value(metadata.name)') || runs=""
  # Its lines reach the log some seconds after it ends.
  sleep "$PAUSE"; sleep "$PAUSE"
  said=""
  [ -z "$runs" ] || said=$(gcloud logging read "resource.type=\"cloud_run_job\" AND labels.\"run.googleapis.com/execution_name\"=\"$runs\"" --project "$PROJECT" --order=asc --limit=2000 --format='value(textPayload)' | grep -v '^$') || true
  say "$said"
  # The last line says how many are named. No list, or half of one, must never read as "nothing to do".
  named=$(sed -nE 's/^(NOT YET|The payments are right|Nothing is left).* ([0-9]+) named\.$/\2/p' <<< "$said")
  if [ "$result" != 0 ] || [ "$named" != "$(grep -cE '^(CANCEL IT|GIVE BACK|HOLD BACK|LOOK AT IT|WAIT|TOO EARLY|MAKE KNOWN)' <<< "$said" || true)" ]; then
    halt "The list didn't come, or not all of it. That does NOT mean that nothing is left. Wait a minute and run it again. Twice the same: send Claude these lines. The jobs stay off."
  fi
}

# ---- take it away -----------------------------------------------------------

take_away() {
  signed_in
  local answer address address6="" number member
  gcloud projects describe "$PROJECT" > /dev/null 2>&1 || halt "Google shows no project $PROJECT to this sign-in, so nothing was deleted. If you know that it is there, wait a minute and try again: it goes on costing money until it is gone."
  export CLOUDSDK_CORE_PROJECT=$PROJECT
  # Once hicoach.app points here, deleting this takes the website down, and after the night it is the real HiCoach. So
  # only a clear "there is no address" skips the look: no answer from Google stops here ("there"), and so does an empty one.
  if there gcloud compute addresses describe "$DOOR" --global --project "$PROJECT"; then
    address=$(fixed_address)
    if there gcloud compute addresses describe "$DOOR-v6" --global --project "$PROJECT"; then
      address6=$(fixed_address -v6)
      [ -n "$address6" ] || address=""
    fi
    dns hicoach.app A > "$WORK/now" || true
    # That there is no AAAA record is a good answer. No answer isn't.
    dns hicoach.app AAAA > "$WORK/now6" || address=""
    if [ -z "$address" ] || [ ! -s "$WORK/now" ]; then halt "Couldn't see whether hicoach.app is served from here. Nothing was deleted. Wait a minute and try again."; fi
    if grep -qxF -e "$address" -e "${address6:-$address}" "$WORK/now" "$WORK/now6"; then
      halt "hicoach.app is served from here, so this would take HiCoach off the internet. Nothing was deleted. Tell Claude."
    fi
  fi
  read -r -p "This DELETES the live server and everything in it. Type DELETE HICOACH LIVE: " answer || true
  [ "$answer" = "DELETE HICOACH LIVE" ] || halt "Nothing was deleted."

  step "Taking back what it was allowed at the test site. The test site itself stays as it is"
  number=$(project_number "$PROJECT")
  # Any of these may never have been given.
  gcloud projects remove-iam-policy-binding "$TEST_PROJECT" --member="serviceAccount:$RUN_SA" --role=roles/firebasecloudmessaging.admin --condition=None > /dev/null 2>&1 || true
  for member in "$DEPLOY_SA" "service-$number@serverless-robot-prod.iam.gserviceaccount.com"; do
    gcloud artifacts repositories remove-iam-policy-binding hicoach --project "$TEST_PROJECT" --location="$REGION" --member="serviceAccount:$member" --role=roles/artifactregistry.reader > /dev/null 2>&1 || true
  done
  gcloud run services remove-iam-policy-binding hicoach-backend-staging --project "$TEST_PROJECT" --region="$REGION" --member="serviceAccount:$DEPLOY_SA" --role=roles/run.viewer > /dev/null 2>&1 || true

  step "Taking away the email about the bill"
  local billing budget
  billing=$(ask_google billing_account "$PROJECT")
  budget=$(ask_google find_budget "$billing")
  [ -z "$budget" ] || gcloud billing budgets delete "$budget" --billing-project="$TEST_PROJECT" > /dev/null 2>&1 || say "NOTE: it is still there. It costs nothing."

  # A project with a protected database can't be deleted whole.
  step "Deleting the live database, then its project with all the rest (some minutes)"
  local name
  gcloud sql instances list --project "$PROJECT" --format='value(name)' > "$WORK/databases"
  while read -r name; do
    [ -n "$name" ] || continue
    gcloud sql instances patch "$name" --project "$PROJECT" --no-deletion-protection > /dev/null < /dev/null
    gcloud sql instances delete "$name" --project "$PROJECT" < /dev/null
  done < "$WORK/databases"
  gcloud projects delete "$PROJECT"
  say ""
  say "Taken away. It costs nothing from today. By hand: the eight records at GoDaddy, and the webhook at Airwallex."
}

# PROJECT is a common name, and one left over from something else in this Cloud Shell would send "make" into the test
# site's project, and "take-away" would delete it with its databases, Firebase and the website.
case "$PROJECT" in
  hicoach-live | hicoach-live-?*) ;;
  *) halt "PROJECT is set to \"$PROJECT\" in this Cloud Shell, and that isn't the live server. Nothing was asked of Google, and nothing was changed. Type: unset PROJECT, press Enter, and paste the same command again." ;;
esac

case "${1:-}" in
  make) make ;;
  check) check ;;
  ready) ready ;;
  records) need_project; records ;;
  keys) keys "${2:-}" ;;
  staff) staff ;;
  reviewers) reviewers ;;
  explore) explore "${2:-}" ;;
  watch) watch ;;
  restore-test) restore_test ;;
  restore-done) restore_done ;;
  lost-hours) lost_hours ;;
  take-away) take_away ;;
  "") plan; say ""; say "Nothing was made. To make it: bash live.sh make" ;;
  *) halt "There is no command \"$1\". The commands are: make, check, ready, records, keys, staff, reviewers, explore, watch, restore-test, restore-done, lost-hours, take-away." ;;
esac
