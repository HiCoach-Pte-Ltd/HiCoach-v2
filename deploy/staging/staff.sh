#!/usr/bin/env bash
# Shows who is on the test site's staff list, and adds the one address that is typed, after a yes
# (docs/deploy/not-seen-yet.md, "Ten minutes on the test site"). Run it in Google's Cloud Shell: bash staff.sh
# It never reaches the live site: every name below is the test server's.
set -euo pipefail

PROJECT=hicoach-app
REGION=asia-southeast1
JOB=hicoach-staging-sample-week # made by each release of the test site; it does what --args says, this once

# task NAME [SETTING]: runs one of the test server's own commands and prints its answer, the line that names the staff list.
task() {
  local run said
  run=$(gcloud run jobs execute "$JOB" --project "$PROJECT" --region "$REGION" --wait --args="$1" ${2:+--update-env-vars="$2"} --format 'value(metadata.name)' 2> /dev/null) || return 1
  # What it said reaches Google's log some seconds after it ends.
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    said=$(gcloud logging read "resource.type=\"cloud_run_job\" AND labels.\"run.googleapis.com/execution_name\"=\"$run\"" \
      --project "$PROJECT" --order=asc --limit 100 --format 'value(textPayload)' 2> /dev/null | grep -m 1 'staff list' || true)
    [ -z "$said" ] || { echo "$said"; return 0; }
    sleep "${PAUSE:-10}"
  done
  return 1
}

echo "Reading the test site's staff list, about a minute ..."
task admin:staff || { echo "STOPPED: the list couldn't be read. Nothing was changed. Tell Claude."; exit 1; }
read -r -p "The @hicoach.app address to add, or only Enter to change nothing: " who || true
[ -n "$who" ] || { echo "Nothing was changed."; exit 0; }
[[ $who =~ ^[A-Za-z0-9._+-]+@hicoach\.app$ ]] || { echo "That isn't one @hicoach.app address. Nothing was changed."; exit 1; }
read -r -p "Add $who, who may then see everything on the TEST site and approve its payouts? Type yes: " sure || true
[ "$sure" = yes ] || { echo "Nothing was changed."; exit 0; }
task admin:payout_approver "EMAIL=$who" || { echo "It gave no answer. Run this again: the list says whether $who is on it."; exit 1; }
