#!/usr/bin/env bash
# =============================================================================
# The rehearsal copy of v1 on Google Cloud: set-up, loading a copy, and clean-up
# =============================================================================
# Written 12 Dec 2026 without access to the Google Cloud project. "setup" was run for real by Joshua
# that day and finished. "load", "link", "site", "stop", "start" and "destroy" have NOT been run for
# real: they pass "bash -n" and the shellcheck tool, and the key pair, decrypt, convert and count
# steps were tried on a made-up database on a developer machine.
# "import" (added 21 Dec 2026) has NOT been run for real: it passes "bash -n" and shellcheck only.
# "counts" (added 17 Dec 2026) has NOT been run for real either: its queries were run through psql 16
# against an empty database and against one made-up table, which checks their wording, not their answers.
#
# For Joshua, in Google Cloud Shell (steps in docs/deploy/rehearsal.md):
#   bash rehearsal.sh setup     make everything, once (about 25 minutes; it is billed)
#   bash rehearsal.sh key       show the public half of the encryption key again
#   bash rehearsal.sh load      check, open and load an encrypted copy of v1 into the database v1_copy
#   bash rehearsal.sh link      by hand only: make the one-time upload link for the AWS steps
#   bash rehearsal.sh site      put the test site's newest code on the rehearsal site
#   bash rehearsal.sh open      show the sign-in code and open the way to the rehearsal site, until Ctrl and C
#   bash rehearsal.sh import X  run one step of the v1 import on the rehearsal site's database, where X is
#                               dry | write | fill-dry | fill | check | credit | cards | files | statements-dry | empty (docs/deploy/rehearsal.md,
#                               "Running the import")
#   bash rehearsal.sh stop      switch the database machine off between rehearsals
#   bash rehearsal.sh start     switch it on again
#   bash rehearsal.sh status    what exists, and the numbers Claude asks for
#   bash rehearsal.sh counts    run the 57 count queries of docs/migration/v1-findings.md, section 8,
#                               on v1_copy (switches the machine on if it is off)
#   bash rehearsal.sh destroy   delete everything, after cutover (asks for a typed word)
#
# For cutover night, the same steps on the LIVE server (docs/deploy/live.md, "The night"). Added 23 Dec 2026, NOT run
# for real; tried on Claude's machine against a stand-in for Google Cloud, with a made-up v1:
#   bash rehearsal.sh live setup      the bucket, the key pair and the read-only login, in the live project
#   bash rehearsal.sh live key        show the public half of its encryption key
#   bash rehearsal.sh live load       load v1's last copy beside the live database, as a second one named v1_copy
#   bash rehearsal.sh live import X   X is empty | dry | write | fill-dry | fill | check | credit | cards | cards-dry | cards-write |
#                                     files | files-dry | files-write | statements-dry | statements-write, on the live database
#   bash rehearsal.sh live cards-list FILE   keep Airwallex's list of moved cards, uploaded to Cloud Shell as FILE
#   bash rehearsal.sh live cards-lookup      ask Airwallex about each card in that list; writes nothing
#   bash rehearsal.sh live status     what exists
#   bash rehearsal.sh live remove     delete the copy, its login, its keys and the bucket (asks for a typed word)
# Without "live" as the first word this script never touches the live project.
#
# What it makes, all in Singapore (asia-southeast1), all named "rehearsal":
#   - a private bucket for the encrypted backup file. Google deletes anything left in it after
#     about 3 days (it can be a day late)
#   - an encryption key pair: the private half only in Secret Manager, the public half printed
#   - a private network, and the Cloud SQL machine hicoach-rehearsal with no public address
#   - the database v1_copy, the login v1_reader that can only read it, and the login v2_rehearsal
#   - the Cloud Run site hicoach-backend-rehearsal: sign-in with Google Cloud needed, no keys for
#     email, payments, calendars, maps or weather, no timed jobs, and no way out to the internet
#
# Safe to run again: what exists is kept, and no password or key is ever changed or shown.
# The test site (hicoach-backend-staging, hicoach-staging) is only read, for the name of its image.
#
# Not built yet (next pull requests): deploying this site from GitHub. The import is run from here
# ("import", 21 Dec 2026), not from a GitHub button: no account outside Google Cloud is given a way to
# start something that reads the copy. Replacing every email and phone number is built into the import itself
# (backend/app/services/import/v1/contact_scrub.rb); the site's part is the setting
# HICOACH_REHEARSAL_DATABASE, added 12 Dec 2026 and not yet run for real.
# =============================================================================
set -euo pipefail

# gcloud keeps a log of every command it runs, with its arguments, in a folder on Cloud Shell's
# disk. Some arguments here are passwords and the signed upload link, so the log is off for
# everything this script runs. (While a command runs, its arguments can also be seen in the list of
# running programs, by the same Cloud Shell user only.)
export CLOUDSDK_CORE_DISABLE_FILE_LOGGING=1

PROJECT=${PROJECT:-hicoach-app}
REGION=asia-southeast1
INSTANCE=hicoach-rehearsal
SERVICE=hicoach-backend-rehearsal
STAGING_SERVICE=hicoach-backend-staging
NETWORK=hicoach-rehearsal
SUBNET=hicoach-rehearsal
SUBNET_RANGE=10.80.0.0/24
SQL_RANGE=hicoach-rehearsal-sql
V1_DATABASE=v1_copy
V1_ROLE=v1_reader
# Keep this name exactly (Import::V1::ContactScrub::DATABASE): on a deployed site the scrub runs in
# no other database. The import refuses to write into any database with "rehearsal" in its name
# unless it also replaces every contact, and it replaces contacts only in the database named here.
V2_DATABASE=v2_rehearsal
V2_ROLE=v2_rehearsal
# v1's PostgreSQL must not be newer than this. The AWS steps check it before a copy is made.
POSTGRES=17
RUN_SA_NAME=hicoach-rehearsal-run
UPLOAD_SA_NAME=hicoach-rehearsal-upload
IMPORT_SA_NAME=hicoach-rehearsal-import
IMPORT_JOB=hicoach-rehearsal-import
# Optional: up to 5 addresses the import leaves as they are (V1_KEEP_EMAILS). Made by hand, never here.
KEEP_SECRET=rehearsal-keep-emails
# What Joshua types to sign in to the rehearsal site (backend/app/services/rehearsal_site.rb). Only the site reads it.
SIGN_IN_CODE=rehearsal-sign-in-code
RUN_SA=$RUN_SA_NAME@$PROJECT.iam.gserviceaccount.com
IMPORT_SA=$IMPORT_SA_NAME@$PROJECT.iam.gserviceaccount.com
UPLOAD_SA=$UPLOAD_SA_NAME@$PROJECT.iam.gserviceaccount.com
KEY_NAME="HiCoach rehearsal copy"

PRIVATE_KEY=rehearsal-copy-private-key
PUBLIC_KEY=rehearsal-copy-public-key
READER_PASSWORD=rehearsal-v1-reader-password
V1_URL=rehearsal-v1-database-url
SECRETS=("$PRIVATE_KEY" "$PUBLIC_KEY" "$READER_PASSWORD"
  "$V1_URL" rehearsal-v2-database-password rehearsal-secret-key-base
  rehearsal-devise-jwt-secret-key rehearsal-ar-primary-key rehearsal-ar-deterministic-key
  rehearsal-ar-key-derivation-salt "$SIGN_IN_CODE")
# The ones the rehearsal site and the import read. The site also gets SIGN_IN_CODE, and no other.
SITE_SECRETS=(rehearsal-v2-database-password rehearsal-secret-key-base rehearsal-devise-jwt-secret-key
  rehearsal-ar-primary-key rehearsal-ar-deterministic-key rehearsal-ar-key-derivation-salt)

# How the messages below name the command, and the place it works on.
ME="bash rehearsal.sh"
SITE_NAME="Rehearsal site"
BUCKET_NAME=hicoach-rehearsal
LIVE=0

# The same names on the live server (docs/deploy/live.md). Its database machine has backups and other data on it, so
# only the commands listed under "live" at the end of this file may run there.
use_live() {
  LIVE=1
  ME="bash rehearsal.sh live"
  SITE_NAME="Live server"
  PROJECT=hicoach-live
  BUCKET_NAME=hicoach-live-v1
  INSTANCE=hicoach-live
  SERVICE=hicoach-live-web
  WORKER=hicoach-live-jobs
  IMPORT_SA_NAME=hicoach-live-import
  IMPORT_JOB=hicoach-live-import
  FILES_JOB=hicoach-live-files
  LOOKUP_JOB=hicoach-live-cards-lookup
  IMPORT_SA=$IMPORT_SA_NAME@$PROJECT.iam.gserviceaccount.com
  KEY_NAME="HiCoach live copy"
  PRIVATE_KEY=live-copy-private-key
  PUBLIC_KEY=live-copy-public-key
  READER_PASSWORD=live-v1-reader-password
  V1_URL=live-v1-database-url
  CARDS_LIST=live-v1-cards-list
  AIRWALLEX_KEYS=(live-airwallex-client-id live-airwallex-api-key)
  # The copies of v1's photos and videos (docs/deploy/joshua-steps.md, R), and where v2 keeps its own.
  FILES_BUCKET=hicoach-live-v1-files
  MEDIA_BUCKET=hicoach-live-media
  # The pictures of coaches' IDs (deploy/live/setup.sh), which emptying deletes too.
  ID_BUCKET=hicoach-live-ids
  # What each coach earned in the old app, a PDF each (docs/deploy/cutover.md, "Each coach's statement").
  STATEMENTS_BUCKET=hicoach-live-v1-statements
  STATEMENTS_JOB=hicoach-live-statements
  RUN_SA=hicoach-live-run@$PROJECT.iam.gserviceaccount.com
  # What this makes here. The live server's own secrets are only read, never made or deleted.
  SECRETS=("$PRIVATE_KEY" "$PUBLIC_KEY" "$READER_PASSWORD" "$V1_URL" "$CARDS_LIST")
  SITE_SECRETS=(live-database-password live-secret-key-base live-devise-jwt-secret-key live-ar-primary-key
    live-ar-deterministic-key live-ar-key-derivation-salt)
  CLOUD_SQL=$PROJECT:$REGION:$INSTANCE
}

BUCKET=""
WORK=""
PARTS=()
# 1 while Cloud SQL is reading the decrypted file: it must not be deleted under it.
IMPORTING=0
# 1 once the script has said why it ends.
SAID=0

say() { printf '%s\n' "$*"; }
step() { printf '\n== %s\n' "$*"; }
halt() { printf '\nSTOPPED: %s\n' "$*" >&2; SAID=1; exit 1; }
have() { "$@" > /dev/null 2>&1; }

# A folder in memory for the key while it is used. It is wiped when the script ends, however it ends.
work_folder() {
  [ -n "$WORK" ] && return
  if [ -d /dev/shm ]; then WORK=$(mktemp -d /dev/shm/hicoach-rehearsal.XXXXXX); else WORK=$(mktemp -d); fi
  chmod 700 "$WORK"
}

tidy() {
  local code=${1:-$?}
  if [ -n "$WORK" ] && [ -d "$WORK" ]; then
    gpgconf --homedir "$WORK/gpg" --kill gpg-agent > /dev/null 2>&1 || true
    rm -rf "$WORK"
  fi
  # A command of Google's that failed without a word would leave Joshua with a screen that just ends.
  if [ "$code" -ne 0 ] && [ "$SAID" = 0 ]; then
    SAID=1
    printf '\nSTOPPED: this ended before it was done. Run the same command again. The second time: send Claude the last ten lines.\n' >&2
  fi
  return 0
}
trap tidy EXIT

start_up() {
  have gcloud projects describe "$PROJECT" ||
    halt "Can't see the project $PROJECT. Are you signed in to Cloud Shell as the project's owner?"
  gcloud config set project "$PROJECT" --quiet > /dev/null 2>&1
  local number
  number=$(gcloud projects describe "$PROJECT" --format='value(projectNumber)')
  [ -n "$number" ] || halt "Couldn't read the project's number."
  # The project's number makes the bucket's name one nobody else has. It is not a secret.
  BUCKET=$BUCKET_NAME-$number
}

need_tools() {
  local tool
  for tool in "$@"; do
    have command -v "$tool" || halt "This Cloud Shell has no '$tool'. Tell Claude, with the output of: $ME status"
  done
}

# pg_restore must be at least as new as the pg_dump that made the backup, and that pg_dump is as new
# as v1's PostgreSQL (17, read 12 Dec 2026). Cloud Shell comes with an older one (16 that day) and
# forgets installed packages when its session ends. So each run that needs pg_restore looks for
# version $POSTGRES, installs it when it isn't there, and puts it first for the rest of the run.
pg_restore_major() { pg_restore --version 2> /dev/null | grep -oE '[0-9]+' | head -1; }

install_restore() {
  local package=postgresql-client-$POSTGRES
  export DEBIAN_FRONTEND=noninteractive
  have sudo -n apt-get install -y "$package" && return 0
  have sudo -n apt-get update
  have sudo -n apt-get install -y "$package" && return 0
  # PostgreSQL's own package list, added by the script its common package brings.
  have sudo -n /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y
  have sudo -n apt-get install -y "$package"
}

need_restore() {
  local folder=/usr/lib/postgresql/$POSTGRES/bin major
  major=$(pg_restore_major || true)
  if [ ! -x "$folder/pg_restore" ] && [ "${major:-0}" -lt "$POSTGRES" ]; then
    step "Getting pg_restore $POSTGRES (this Cloud Shell has version ${major:-none}; about a minute)"
    install_restore || true
  fi
  [ -x "$folder/pg_restore" ] && PATH=$folder:$PATH
  major=$(pg_restore_major || true)
  [ "${major:-0}" -ge "$POSTGRES" ] ||
    halt "Couldn't get pg_restore $POSTGRES in this Cloud Shell (it has version ${major:-none}). Nothing was loaded or changed. Tell Claude, with the last lines of: sudo apt-get install -y postgresql-client-$POSTGRES"
}

# gcloud commands typed before this script (the test site's set-up, for one) were logged with their
# arguments. This says so if a password or a signed link is in those logs. It shows none of it.
old_logs_warning() {
  local folder count
  folder=$(gcloud info --format='value(logs.logs_dir)' 2> /dev/null || true)
  [ -n "$folder" ] || folder=${CLOUDSDK_CONFIG:-$HOME/.config/gcloud}/logs
  [ -d "$folder" ] || return 0
  # grep ends with 1 when no log holds such a line. That is the usual case, not an error.
  count=$({ grep -rlisE -e '--password|x-goog-signature=' "$folder" 2> /dev/null || true; } | wc -l)
  [ "$count" -gt 0 ] || return 0
  say ""
  say "NOTE: $count of gcloud's older log files on this Cloud Shell hold a password or a signed link"
  say "from a command typed earlier. This script did not write them and adds nothing to them."
  say "To delete all of gcloud's old logs, which nothing needs: rm -r \"$folder\""
}

# ---- secrets ----------------------------------------------------------------

secret_exists() { have gcloud secrets describe "$1" --project "$PROJECT"; }

# Stores what it is sent, unless the secret is there already. So running again changes no key.
# The value arrives on a pipe and is never shown.
keep_new_secret() {
  if secret_exists "$1"; then cat > /dev/null; return 0; fi
  gcloud secrets create "$1" --project "$PROJECT" --replication-policy=user-managed \
    --locations="$REGION" --data-file=- > /dev/null
  say "Stored the secret $1."
}

read_secret() { gcloud secrets versions access latest --secret="$1" --project "$PROJECT"; }

random_secret() { openssl rand -hex "$2" | tr -d '\n' | keep_new_secret "$1"; }

# ---- the pieces of setup ----------------------------------------------------

enable_services() {
  step "Switching on the Google Cloud services this needs"
  gcloud services enable run.googleapis.com sqladmin.googleapis.com secretmanager.googleapis.com \
    iamcredentials.googleapis.com storage.googleapis.com compute.googleapis.com \
    servicenetworking.googleapis.com --project "$PROJECT"
}

make_bucket() {
  step "The private bucket for the encrypted backup file"
  if have gcloud storage buckets describe "gs://$BUCKET"; then
    say "The bucket is there already."
  else
    # --soft-delete-duration=0: a deleted file is gone at once, not kept for 7 days.
    gcloud storage buckets create "gs://$BUCKET" --project "$PROJECT" --location="$REGION" \
      --uniform-bucket-level-access --public-access-prevention --soft-delete-duration=0
  fi
  # A backstop: anything still in the bucket after 3 days is deleted by Google. Google runs that
  # clean-up once a day, so it can take a day longer.
  work_folder
  printf '%s\n' '{"rule": [{"action": {"type": "Delete"}, "condition": {"age": 3}}]}' > "$WORK/lifecycle.json"
  gcloud storage buckets update "gs://$BUCKET" --lifecycle-file="$WORK/lifecycle.json" > /dev/null

  # The live way has no upload link by hand.
  [ "$LIVE" = 0 ] || return 0

  # by hand only: the account whose name signs the one-time upload link. It may add a file to the
  # bucket and nothing else: it can't read, list or delete.
  have gcloud iam service-accounts describe "$UPLOAD_SA" --project "$PROJECT" ||
    gcloud iam service-accounts create "$UPLOAD_SA_NAME" --project "$PROJECT" \
      --display-name="Rehearsal: signs the one-time upload link"
  gcloud storage buckets add-iam-policy-binding "gs://$BUCKET" \
    --member="serviceAccount:$UPLOAD_SA" --role=roles/storage.objectCreator > /dev/null
  local me
  me=$(gcloud config get-value account 2> /dev/null)
  gcloud iam service-accounts add-iam-policy-binding "$UPLOAD_SA" --project "$PROJECT" \
    --member="user:$me" --role=roles/iam.serviceAccountTokenCreator > /dev/null
}

# The key pair that guards the backup file on its way here. The file is encrypted on AWS with the
# public half, which can only lock. Only the private half can open it, and that never leaves
# Secret Manager except into this script's memory while a copy is loaded.
# gpg is used because Amazon Linux 2023 and Cloud Shell both come with it. The preference list
# keeps the file in the older, widely read format, so a gpg from 2017 on can open it. Tried with
# gpg 2.4.4 only.
make_key_pair() {
  step "The encryption key pair"
  if secret_exists "$PRIVATE_KEY" && secret_exists "$PUBLIC_KEY"; then
    say "The key pair is there already. It is not changed."
    return 0
  fi
  secret_exists "$PRIVATE_KEY" &&
    halt "The private half exists without its public half. Tell Claude; don't delete anything."
  work_folder
  mkdir -m 700 "$WORK/gpg"
  # An ed25519 key that signs, with a cv25519 key under it that encrypts. Both are named here, so
  # the key is the same kind whatever gpg version Cloud Shell has.
  local print
  gpg --homedir "$WORK/gpg" --batch --quiet --pinentry-mode loopback --passphrase '' \
    --default-preference-list "AES256 SHA512 Uncompressed" \
    --quick-generate-key "$KEY_NAME" ed25519 cert,sign never 2> /dev/null
  print=$(gpg --homedir "$WORK/gpg" --batch --with-colons --list-keys 2> /dev/null |
    awk -F: '$1 == "fpr" { print $10; exit }')
  [ -n "$print" ] || halt "Couldn't make the encryption key. Tell Claude, with the output of: $ME status"
  gpg --homedir "$WORK/gpg" --batch --quiet --pinentry-mode loopback --passphrase '' \
    --quick-add-key "$print" cv25519 encr never 2> /dev/null
  gpg --homedir "$WORK/gpg" --batch --with-colons --list-keys 2> /dev/null | grep -q '^sub:' ||
    halt "Couldn't make the encrypting half of the key. Tell Claude, with the output of: $ME status"
  gpg --homedir "$WORK/gpg" --batch --armor --pinentry-mode loopback --passphrase '' \
    --export-secret-keys | keep_new_secret "$PRIVATE_KEY"
  gpg --homedir "$WORK/gpg" --batch --armor --export | keep_new_secret "$PUBLIC_KEY"
  gpgconf --homedir "$WORK/gpg" --kill gpg-agent > /dev/null 2>&1 || true
  rm -rf "$WORK/gpg"
}

key_check() {
  work_folder
  mkdir -p "$WORK/look"
  chmod 700 "$WORK/look"
  read_secret "$PUBLIC_KEY" |
    gpg --homedir "$WORK/look" --batch --with-colons --show-keys --fingerprint 2> /dev/null |
    awk -F: '$1 == "fpr" { print $10; exit }'
}

show_public_key() {
  say ""
  say "The public half of the encryption key. It is not a secret: it can only lock a file."
  say "Copy everything from the BEGIN line to the END line and paste it to Claude."
  say ""
  read_secret "$PUBLIC_KEY"
  say ""
  say "Key check: $(key_check)"
}

make_network() {
  step "The private network the database and the rehearsal site sit on"
  have gcloud compute networks describe "$NETWORK" --project "$PROJECT" ||
    gcloud compute networks create "$NETWORK" --project "$PROJECT" --subnet-mode=custom
  have gcloud compute networks subnets describe "$SUBNET" --region "$REGION" --project "$PROJECT" ||
    gcloud compute networks subnets create "$SUBNET" --project "$PROJECT" --network="$NETWORK" \
      --region="$REGION" --range="$SUBNET_RANGE"
  # The addresses Cloud SQL may use inside this network, and the link that lets it.
  have gcloud compute addresses describe "$SQL_RANGE" --global --project "$PROJECT" ||
    gcloud compute addresses create "$SQL_RANGE" --project "$PROJECT" --global \
      --purpose=VPC_PEERING --prefix-length=24 --network="$NETWORK"
  if gcloud services vpc-peerings list --network="$NETWORK" --project "$PROJECT" 2> /dev/null |
    grep -q servicenetworking; then
    say "The link to Cloud SQL is there already."
  else
    gcloud services vpc-peerings connect --project "$PROJECT" --network="$NETWORK" \
      --service=servicenetworking.googleapis.com --ranges="$SQL_RANGE"
  fi
}

instance_exists() { have gcloud sql instances describe "$INSTANCE" --project "$PROJECT"; }

instance_field() { gcloud sql instances describe "$INSTANCE" --project "$PROJECT" --format="value($1)"; }

# The machine's address inside the private network. It has no other.
private_address() {
  local found
  found=$(gcloud sql instances describe "$INSTANCE" --project "$PROJECT" --format=json 2> /dev/null | python3 -c '
import json, sys
try:
    addresses = json.load(sys.stdin).get("ipAddresses") or []
except ValueError:
    sys.exit(1)
if not addresses or any(a.get("type") != "PRIVATE" or not a.get("ipAddress") for a in addresses):
    sys.exit(1)
print(addresses[0]["ipAddress"])' 2> /dev/null) ||
    halt "The database machine has no address yet, or has one that is not private. If it was only just made, wait 10 minutes and run setup again. Otherwise tell Claude."
  printf '%s' "$found"
}

need_running() {
  instance_exists || halt "The database machine isn't there. $([ "$LIVE" = 1 ] && echo "It is made in docs/deploy/live.md, step 1." || echo "Run: $ME setup")"
  if [ "$(instance_field state)" != "RUNNABLE" ] || [ "$(instance_field settings.activationPolicy)" != "ALWAYS" ]; then
    halt "The database machine is switched off. $([ "$LIVE" = 1 ] && echo "Tell Claude: the live one is never switched off." || echo "Run: bash rehearsal.sh start")"
  fi
}

make_database_machine() {
  step "The database machine $INSTANCE (this is the slow part, about 15 minutes)"
  if instance_exists; then
    say "The machine is there already."
  else
    # The smallest machine, as the test site's. No public address, connections encrypted, no
    # backups (a rehearsal copy is made again from v1, never restored from here), and it can't be
    # deleted by mistake. --no-final-backup and --no-retain-backups-on-delete: when it is deleted
    # after cutover, Google keeps no backup of the real data behind.
    gcloud sql instances create "$INSTANCE" --project "$PROJECT" \
      --database-version="POSTGRES_$POSTGRES" --edition=ENTERPRISE --tier=db-f1-micro \
      --region="$REGION" --storage-size=10 --storage-auto-increase \
      --network="projects/$PROJECT/global/networks/$NETWORK" --no-assign-ip \
      --ssl-mode=ENCRYPTED_ONLY --no-backup --no-final-backup --no-retain-backups-on-delete \
      --deletion-protection --database-flags=max_connections=100
  fi
  private_address > /dev/null
  let_machine_read_bucket
}

# Cloud SQL's own account may read the bucket, so it can load a file from it.
let_machine_read_bucket() {
  local sql_account
  sql_account=$(instance_field serviceAccountEmailAddress)
  gcloud storage buckets add-iam-policy-binding "gs://$BUCKET" \
    --member="serviceAccount:$sql_account" --role=roles/storage.objectViewer > /dev/null
}

# Runs a small SQL file on the machine through Cloud SQL's own import. Nothing else can reach a
# machine with no public address from Cloud Shell. The file holds no password and no data.
run_sql() {
  local database=$1 object="gs://$BUCKET/sql/$2.sql"
  gcloud storage cp - "$object" --quiet 2> /dev/null
  gcloud sql import sql "$INSTANCE" "$object" --project "$PROJECT" --database="$database" \
    --user=postgres --quiet
  gcloud storage rm "$object" --quiet 2> /dev/null
}

make_databases_and_logins() {
  if [ "$LIVE" = 1 ]; then step "The database $V1_DATABASE and its read-only login"; else step "The database $V1_DATABASE and the two logins"; fi
  need_running
  have gcloud sql databases describe "$V1_DATABASE" --instance="$INSTANCE" --project "$PROJECT" ||
    gcloud sql databases create "$V1_DATABASE" --instance="$INSTANCE" --project "$PROJECT"

  # The import's login. It is made by SQL, so it is an ordinary login with no rights of its own.
  # `load` gives it the right to read the copy's tables and no right to change them: that is what
  # makes it read-only. Its sessions also start read-only, which is a habit and not a lock.
  run_sql postgres role <<SQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$V1_ROLE') THEN
    CREATE ROLE $V1_ROLE LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE;
  END IF;
END
\$\$;
ALTER ROLE $V1_ROLE SET default_transaction_read_only = on;
SQL
  random_secret "$READER_PASSWORD" 24
  [ "$LIVE" = 1 ] || random_secret rehearsal-v2-database-password 24

  # Each login gets the password kept above, so running this again never changes it.
  local password address
  password=$(read_secret "$READER_PASSWORD") || password=""
  [ -n "$password" ] || halt "Couldn't read the import's password from Secret Manager."
  gcloud sql users set-password "$V1_ROLE" --instance="$INSTANCE" --project "$PROJECT" \
    --password="$password" > /dev/null 2>&1 ||
    halt "Couldn't give $V1_ROLE its password. It can't sign in until that works. Tell Claude."
  # Where the import will find the copy. Stored whole because the import reads one setting,
  # V1_DATABASE_URL. Stored again only when the machine's address has changed.
  if [ "$LIVE" = 1 ]; then
    # The live server reaches its machine through Cloud Run's own link, a file and not an address, so it never changes.
    # Rails refuses an address with a login and no machine name, so the login goes at the end.
    printf 'postgres:///%s?host=/cloudsql/%s&username=%s&password=%s' "$V1_DATABASE" "$CLOUD_SQL" "$V1_ROLE" "$password" |
      keep_new_secret "$V1_URL"
    unset password
    return 0
  fi
  address=$(private_address) || { SAID=1; exit 1; }
  if ! secret_exists "$V1_URL"; then
    printf 'postgres://%s:%s@%s/%s' "$V1_ROLE" "$password" "$address" "$V1_DATABASE" |
      keep_new_secret "$V1_URL"
  elif ! read_secret "$V1_URL" | grep -q "@$address/"; then
    printf 'postgres://%s:%s@%s/%s' "$V1_ROLE" "$password" "$address" "$V1_DATABASE" |
      gcloud secrets versions add "$V1_URL" --project "$PROJECT" --data-file=- > /dev/null
  fi

  # The rehearsal site's login, made as the test site's is. The site makes its own databases
  # ($V2_DATABASE and three small ones Rails keeps beside it) the first time it starts.
  password=$(read_secret rehearsal-v2-database-password) || password=""
  [ -n "$password" ] || halt "Couldn't read the site's database password from Secret Manager."
  if gcloud sql users list --instance="$INSTANCE" --project "$PROJECT" --format='value(name)' |
    grep -qx "$V2_ROLE"; then
    gcloud sql users set-password "$V2_ROLE" --instance="$INSTANCE" --project "$PROJECT" \
      --password="$password" > /dev/null
  else
    gcloud sql users create "$V2_ROLE" --instance="$INSTANCE" --project "$PROJECT" \
      --password="$password" > /dev/null
  fi
  unset password
}

make_site_account() {
  step "The account the rehearsal site runs as, and its own keys"
  random_secret rehearsal-secret-key-base 64
  random_secret rehearsal-devise-jwt-secret-key 64
  random_secret rehearsal-ar-primary-key 16
  random_secret rehearsal-ar-deterministic-key 16
  random_secret rehearsal-ar-key-derivation-salt 16
  have gcloud iam service-accounts describe "$RUN_SA" --project "$PROJECT" ||
    gcloud iam service-accounts create "$RUN_SA_NAME" --project "$PROJECT" \
      --display-name="Rehearsal backend"
  local secret
  for secret in "${SITE_SECRETS[@]}"; do
    gcloud secrets add-iam-policy-binding "$secret" --project "$PROJECT" \
      --member="serviceAccount:$RUN_SA" --role=roles/secretmanager.secretAccessor > /dev/null
  done
  # The rehearsal site itself never gets rehearsal-v1-database-url: only the import's own account
  # does (make_import_account).
}

# ---- running the import -----------------------------------------------------

# The import runs as an account of its own. It reads what the site reads, plus the one secret the
# site never gets: where the copy of v1 is. The keep list is read only when its secret exists.
make_import_account() {
  have gcloud iam service-accounts describe "$IMPORT_SA" --project "$PROJECT" ||
    gcloud iam service-accounts create "$IMPORT_SA_NAME" --project "$PROJECT" \
      --display-name="$([ "$LIVE" = 1 ] && echo "Live import" || echo "Rehearsal import")"
  local secret
  for secret in "${SITE_SECRETS[@]}" "$V1_URL"; do
    gcloud secrets add-iam-policy-binding "$secret" --project "$PROJECT" \
      --member="serviceAccount:$IMPORT_SA" --role=roles/secretmanager.secretAccessor > /dev/null
  done
  if secret_exists "$KEEP_SECRET"; then
    gcloud secrets add-iam-policy-binding "$KEEP_SECRET" --project "$PROJECT" \
      --member="serviceAccount:$IMPORT_SA" --role=roles/secretmanager.secretAccessor > /dev/null
  fi
}

# One step of the import, as a Cloud Run job on the rehearsal site's own image and private network:
# the same code the site runs, the same database, no way out to the internet, no timed jobs.
#   dry       bin/rails db:prepare v1:import            counts only, nothing written
#   write     the same with WRITE=1                     writes, and replaces every contact
#   fill-dry  bin/rails v1:fill_forward                 counts only
#   fill      the same with WRITE=1
#   check     bin/rails v1:check                        the go or no-go numbers; writes nothing
#   credit    bin/rails v1:credit_left                  whose credit in v1 didn't move, by id; writes nothing
#   cards     bin/rails v1:cards_expected               who should have a saved card in v2; writes nothing
#   files     bin/rails v1:files                         the names of the photos and videos to copy; writes nothing
#   statements-dry   bin/rails v1:coach_statements       what coaches earned in v1, in counts, and the payments to look up; writes nothing
#   empty     bin/rails db:schema:load                  empties the rehearsal v2, for another try
# What the job prints is counts, v1 and v2 ids, never a name or an address (backend/lib/tasks/
# v1_import.rake), and this shows it. HICOACH_REHEARSAL_DATABASE is what makes the import replace
# every contact: without it the import refuses to write here.
run_import() {
  local what=${1:-} tasks write=0 typed
  case "$what" in
    dry) tasks="db:prepare,v1:import" ;;
    write) tasks="db:prepare,v1:import"; write=1 ;;
    fill-dry) tasks="v1:fill_forward" ;;
    fill) tasks="v1:fill_forward"; write=1 ;;
    check) tasks="v1:check" ;;
    credit) tasks="v1:credit_left" ;;
    cards) tasks="v1:cards_expected" ;;
    files) tasks="v1:files" ;;
    statements-dry) tasks="v1:coach_statements" ;;
    empty) tasks="db:schema:load" ;;
    *) halt "Use: bash rehearsal.sh import dry | write | fill-dry | fill | check | credit | cards | files | statements-dry | empty" ;;
  esac
  step "The v1 import on the rehearsal site: $what"
  need_running
  one_at_a_time "$IMPORT_JOB"
  if [ "$what" = empty ]; then
    say "This empties the rehearsal site's own database, $V2_DATABASE: everything an import wrote there."
    say "It does not touch $V1_DATABASE, the test site, the live v2 or anything on AWS."
    read -r -p "Type $V2_DATABASE to empty it, or anything else to stop: " typed
    [ "$typed" = "$V2_DATABASE" ] || halt "Nothing was emptied."
  elif [ "$write" = 1 ]; then
    read -r -p "This writes to the rehearsal site's database. Type yes to go on: " typed
    [ "$typed" = "yes" ] || halt "Nothing was written."
  fi

  local image address settings secrets
  image=$(gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" \
    --format='value(spec.template.spec.containers[0].image)' 2> /dev/null || true)
  [ -n "$image" ] || halt "The rehearsal site isn't there, so there is no code to run. Run: bash rehearsal.sh site"
  make_import_account
  address=$(private_address) || { SAID=1; exit 1; }
  settings="DATABASE_URL=postgres://$V2_ROLE@$address/$V2_DATABASE"
  settings="$settings|CACHE_DATABASE_URL=postgres://$V2_ROLE@$address/${V2_DATABASE}_cache"
  settings="$settings|QUEUE_DATABASE_URL=postgres://$V2_ROLE@$address/${V2_DATABASE}_queue"
  settings="$settings|CABLE_DATABASE_URL=postgres://$V2_ROLE@$address/${V2_DATABASE}_cable"
  settings="$settings|HICOACH_REHEARSAL_DATABASE=$V2_DATABASE"
  [ "$write" = 1 ] && settings="$settings|WRITE=1"
  # Rails refuses to load a schema over a production database unless told to.
  [ "$what" = empty ] && settings="$settings|DISABLE_DATABASE_ENVIRONMENT_CHECK=1"
  secrets="HICOACH_DATABASE_PASSWORD=rehearsal-v2-database-password:latest,SECRET_KEY_BASE=rehearsal-secret-key-base:latest,DEVISE_JWT_SECRET_KEY=rehearsal-devise-jwt-secret-key:latest,ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=rehearsal-ar-primary-key:latest,ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=rehearsal-ar-deterministic-key:latest,ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=rehearsal-ar-key-derivation-salt:latest"
  if [ "$what" != empty ]; then
    secrets="$secrets,V1_DATABASE_URL=$V1_URL:latest"
    secret_exists "$KEEP_SECRET" && secrets="$secrets,V1_KEEP_EMAILS=$KEEP_SECRET:latest"
  fi

  gcloud run jobs deploy "$IMPORT_JOB" --project "$PROJECT" --region "$REGION" \
    --image "$image" --command ./bin/rails --args "$tasks" --service-account "$IMPORT_SA" \
    --network "$NETWORK" --subnet "$SUBNET" --vpc-egress all-traffic \
    --max-retries 0 --task-timeout 30m --memory 2Gi \
    --set-env-vars "^|^$settings" --set-secrets "$secrets" --quiet > /dev/null
  run_import_job "$what"
}

# A step goes on at Google when Cloud Shell closes, and two people can start one each. The job is shared, so a second step
# waits until the first has ended.
one_at_a_time() {
  local running
  running=$(gcloud run jobs executions list --job "$1" --project "$PROJECT" --region "$REGION" \
    --format='value(metadata.name,status.runningCount)' 2> /dev/null | awk '$2 > 0 { print $1; exit }' || true)
  [ -z "$running" ] ||
    halt "A step is still running at Google ($running): somebody else started one, or a window closed before it ended. Wait 5 minutes and run this again. Nothing was changed."
}

# Runs the job once and shows what it printed.
run_import_job() {
  local what=$1 started ended result=0 execution
  started=$(date +%s)
  gcloud run jobs execute "$IMPORT_JOB" --project "$PROJECT" --region "$REGION" --wait --quiet > /dev/null 2>&1 || result=$?
  ended=$(date +%s)
  execution=$(gcloud run jobs executions list --job "$IMPORT_JOB" --project "$PROJECT" --region "$REGION" \
    --sort-by='~metadata.creationTimestamp' --limit 1 --format='value(metadata.name)' 2> /dev/null || true)
  # The job's lines reach the log a few seconds after it ends. The app prints no address; Google's own lines about the
  # statements' folder could name a file, which is a coach's.
  sleep 15
  say ""
  if [ -n "$execution" ]; then
    gcloud logging read "resource.type=\"cloud_run_job\" AND resource.labels.job_name=\"$IMPORT_JOB\" AND labels.\"run.googleapis.com/execution_name\"=\"$execution\"" \
      --project "$PROJECT" --order=asc --limit 2000 --format='value(textPayload)' 2> /dev/null | sed -E 's/[^[:space:]"/]+(@|%40)[^[:space:]"]+/(address left out)/g' | grep -v '^$' || true
  fi
  say ""
  say "Step: $what. It took $((ended - started)) seconds. Send Claude everything between the two blank lines, and this line."
  if [ "$result" != 0 ]; then
    say "The step ended with an error. For check, that means a number failed (a line starting NO)."
    say "If nothing is printed above, wait a minute and tell Claude: the lines may not have reached the log yet."
    SAID=1
    return 1
  fi
}

# One step of the import on the live server (docs/deploy/live.md, "The night"): the code the live web server runs, on the
# live database, as an account of its own. It is given no key for email, push, maps or calendars, and Airwallex's only
# for the moved cards, which it asks Airwallex about. No contact is replaced: these are the real people.
#   empty       bin/rails v1:empty           empties v2, only when nothing unexpected is there (Import::V1::Emptying). A
#                                            backup is made first. What it named is given back once each was looked at:
#                                            empty rows=42 people=1 settled=int_a,int_b
#   cards-dry, cards-write   bin/rails v1:cards    the moved cards, from the list kept by cards-list. Asks Airwallex about
#                                            each, and writes only those it may charge
#   files-dry, files-write   bin/rails v1:files    coaches' photos and videos, from the bucket of copies
#   statements-dry, statements-write   bin/rails v1:coach_statements    a PDF for each coach of what they earned in v1, into a
#                                            private bucket. Reads v1's copy only, and nobody is sent one
# The rest are the rehearsal's steps, by the same names. The cards, the files and the statements can also wait for a later
# day, so those steps run with the jobs on too.
run_live_import() {
  local what=${1:-} money=0 people=0 settled="" given tasks write=0 word=yes warning="" typed workers
  local -a folder=()
  case "$what" in
    empty) tasks="v1:empty"; word="EMPTY LIVE"; warning="This DELETES everything in the live v2. It is only for cutover night, before the import." ;;
    dry) tasks="v1:import" ;;
    write) tasks="v1:import"; write=1; word="WRITE LIVE"; warning="This writes v1's people, lessons and credit into the live v2." ;;
    fill-dry) tasks="v1:fill_forward" ;;
    fill) tasks="v1:fill_forward"; write=1; word="WRITE LIVE"; warning="This books the moved weekly lessons in the live v2." ;;
    check) tasks="v1:check" ;;
    credit) tasks="v1:credit_left" ;;
    cards) tasks="v1:cards_expected" ;;
    cards-dry) tasks="v1:cards" ;;
    cards-write) tasks="v1:cards"; write=1; word="WRITE LIVE"; warning="This gives people in the live v2 the cards in Airwallex's list. The jobs then charge those cards." ;;
    files | files-dry) tasks="v1:files" ;;
    files-write) tasks="v1:files"; write=1; word="WRITE LIVE"; warning="This puts coaches' photos and videos in the live v2, for everyone to see." ;;
    statements-dry) tasks="v1:coach_statements" ;;
    statements-write) tasks="v1:coach_statements"; write=1; word="WRITE STATEMENTS"; warning="This writes a PDF for each coach, with their name and what they earned, into the private folder gs://$STATEMENTS_BUCKET. PDFs from an earlier time are deleted first. Nobody is sent one." ;;
    *) halt "Use: $ME import empty | dry | write | fill-dry | fill | check | credit | cards | cards-dry | cards-write | files | files-dry | files-write | statements-dry | statements-write" ;;
  esac
  for given in "${@:2}"; do
    if [ "$what" = empty ] && [[ $given =~ ^rows=([0-9]+)$ ]]; then money=${BASH_REMATCH[1]}
    elif [ "$what" = empty ] && [[ $given =~ ^people=([0-9]+)$ ]]; then people=${BASH_REMATCH[1]}
    elif [ "$what" = empty ] && [[ $given =~ ^settled=([A-Za-z0-9_,-]+)$ ]]; then settled=${BASH_REMATCH[1]}
    else halt "Not understood: $given. After 'empty' can come rows=42, people=1 and settled=int_a,int_b, with no spaces inside. Nothing was changed."; fi
  done
  step "The v1 import on the LIVE server: $what"
  need_running
  case "$what" in
    files-*) one_at_a_time "$FILES_JOB" ;;
    statements-write) one_at_a_time "$STATEMENTS_JOB" ;;
    *) one_at_a_time "$IMPORT_JOB" ;;
  esac
  # With the jobs on, imported lessons would be charged and people told before the check has passed.
  if [[ $what != cards* && $what != files* && $what != statements* ]]; then
    workers=$(gcloud run worker-pools list --project "$PROJECT" --region "$REGION" --format=json 2> /dev/null) ||
      halt "Couldn't see whether the jobs are off. Nothing was changed. Tell Claude."
    if grep -q "$WORKER" <<< "$workers"; then
      halt "The jobs are on. Switch them off first (docs/deploy/live.md, 'The night'). Nothing was changed."
    fi
  fi
  secret_exists "$V1_URL" || halt "There is no place for v1's copy yet. Run: $ME setup. Nothing was changed."
  if [[ $what == cards-* ]]; then need_cards_list; fi
  if [[ $what == files-* ]]; then
    have gcloud storage buckets describe "gs://$FILES_BUCKET" ||
      halt "The copies of v1's photos and videos aren't there (gs://$FILES_BUCKET). The steps are in docs/deploy/joshua-steps.md, R. Nothing was changed."
  fi
  if [ -n "$warning" ]; then
    say "$warning"
    read -r -p "Type $word to go on, or anything else to stop: " typed
    [ "$typed" = "$word" ] || halt "Nothing was changed."
  fi

  local image settings secrets secret
  image=$(gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" \
    --format='value(spec.template.spec.containers[0].image)' 2> /dev/null || true)
  [ -n "$image" ] || halt "The live server isn't there, so there is no code to run. Tell Claude."
  make_import_account
  gcloud projects add-iam-policy-binding "$PROJECT" --member="serviceAccount:$IMPORT_SA" \
    --role=roles/cloudsql.client --condition=None > /dev/null
  if [ "$what" = empty ]; then
    say "Making a backup first (a few minutes)."
    gcloud sql backups create --instance="$INSTANCE" --project "$PROJECT" --description="before emptying" --quiet > /dev/null 2>&1 ||
      halt "The backup didn't work, so nothing was emptied. Tell Claude."
  fi
  settings="DATABASE_HOST=/cloudsql/$CLOUD_SQL|MONEY_ROWS=$money|PEOPLE=$people|SETTLED=$settled"
  [ "$write" = 1 ] && settings="$settings|WRITE=1"
  if [ "$what" = empty ] && have gcloud storage buckets describe "gs://$ID_BUCKET"; then
    # This role can delete a file and can't open one: the job never needs to see an ID.
    gcloud storage buckets add-iam-policy-binding "gs://$ID_BUCKET" \
      --member="serviceAccount:$IMPORT_SA" --role=roles/storage.legacyBucketWriter > /dev/null
    settings="$settings|ID_BUCKET=$ID_BUCKET|MEDIA_SIGNER=$RUN_SA"
  fi
  secrets="HICOACH_DATABASE_PASSWORD=live-database-password:latest,SECRET_KEY_BASE=live-secret-key-base:latest,DEVISE_JWT_SECRET_KEY=live-devise-jwt-secret-key:latest,ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=live-ar-primary-key:latest,ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=live-ar-deterministic-key:latest,ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=live-ar-key-derivation-salt:latest"
  secrets="$secrets,V1_DATABASE_URL=$V1_URL:latest"
  if [[ $what == cards-* ]]; then
    may_read_cards_list "$IMPORT_SA"
    for secret in "${AIRWALLEX_KEYS[@]}"; do
      gcloud secrets add-iam-policy-binding "$secret" --project "$PROJECT" \
        --member="serviceAccount:$IMPORT_SA" --role=roles/secretmanager.secretAccessor > /dev/null
    done
    settings="$settings|AIRWALLEX_LIVE=1|V1_CARDS_LIST=/v1-cards/list.csv"
    secrets="$secrets,AIRWALLEX_CLIENT_ID=${AIRWALLEX_KEYS[0]}:latest,AIRWALLEX_API_KEY=${AIRWALLEX_KEYS[1]}:latest"
    secrets="$secrets,/v1-cards/list.csv=$CARDS_LIST:latest"
  fi
  if [[ $what == files-* ]]; then
    # The copies are a folder of the job's, which it can only read. A job of its own, so no other step has that folder.
    IMPORT_JOB=$FILES_JOB
    folder=(--add-volume "name=v1-files,type=cloud-storage,bucket=$FILES_BUCKET,readonly=true"
      --add-volume-mount "volume=v1-files,mount-path=/v1-files")
    settings="$settings|V1_FILES_DIR=/v1-files|MEDIA_BUCKET=$MEDIA_BUCKET|MEDIA_SIGNER=$RUN_SA"
    gcloud storage buckets add-iam-policy-binding "gs://$FILES_BUCKET" \
      --member="serviceAccount:$IMPORT_SA" --role=roles/storage.objectViewer > /dev/null
    gcloud storage buckets add-iam-policy-binding "gs://$MEDIA_BUCKET" \
      --member="serviceAccount:$IMPORT_SA" --role=roles/storage.objectUser > /dev/null
  fi
  if [ "$what" = statements-write ]; then
    make_statements_folder
    # A job of its own, so no other step has that folder. The code runs as user 1000 (backend/Dockerfile), so the folder is theirs.
    IMPORT_JOB=$STATEMENTS_JOB
    folder=(--add-volume "name=v1-statements,type=cloud-storage,bucket=$STATEMENTS_BUCKET,mount-options=uid=1000;gid=1000"
      --add-volume-mount "volume=v1-statements,mount-path=/v1-statements")
    settings="$settings|V1_STATEMENTS_DIR=/v1-statements"
  fi
  gcloud run jobs deploy "$IMPORT_JOB" --project "$PROJECT" --region "$REGION" \
    --image "$image" --command ./bin/rails --args "$tasks" --service-account "$IMPORT_SA" \
    --set-cloudsql-instances "$CLOUD_SQL" --max-retries 0 --task-timeout 30m --memory 2Gi \
    ${folder[@]+"${folder[@]}"} --set-env-vars "^|^$settings" --set-secrets "$secrets" --quiet > /dev/null
  run_import_job "$what"
  if [ "$what" = statements-write ]; then
    say "The PDFs: https://console.cloud.google.com/storage/browser/$STATEMENTS_BUCKET?project=$PROJECT"
    say "Google deletes them there after 30 days."
  fi
}

# The private folder for the coaches' statements, empty. They hold real names and money, and each file's name is the
# coach's address. A coach who gets none this time mustn't keep the one from before.
make_statements_folder() {
  local there
  if have gcloud storage buckets describe "gs://$STATEMENTS_BUCKET"; then
    # Of an empty folder gcloud says "One or more URLs matched no objects." (its own code, version of 24 Dec 2026).
    if there=$(gcloud storage ls "gs://$STATEMENTS_BUCKET/**" 2>&1); then
      gcloud storage rm "gs://$STATEMENTS_BUCKET/**" --quiet > /dev/null 2>&1 ||
        halt "The PDFs from an earlier time couldn't be deleted, so no new ones were made. Tell Claude."
    elif [[ $there != *"matched no objects"* ]]; then
      halt "Couldn't see whether PDFs from an earlier time are still there, so no new ones were made. Run it again."
    fi
  else
    gcloud storage buckets create "gs://$STATEMENTS_BUCKET" --project "$PROJECT" --location="$REGION" \
      --uniform-bucket-level-access --public-access-prevention --soft-delete-duration=0
  fi
  work_folder
  printf '%s\n' '{"rule": [{"action": {"type": "Delete"}, "condition": {"age": 30}}]}' > "$WORK/statements.json"
  gcloud storage buckets update "gs://$STATEMENTS_BUCKET" --lifecycle-file="$WORK/statements.json" > /dev/null
  gcloud storage buckets add-iam-policy-binding "gs://$STATEMENTS_BUCKET" \
    --member="serviceAccount:$IMPORT_SA" --role=roles/storage.objectUser > /dev/null
}

# Airwallex's list of moved cards (docs/deploy/joshua-steps.md, Q) is kept as a secret: it holds no card number, but
# whoever has it and HiCoach's keys could charge the cards. A newer list takes the place of the one before.
keep_cards_list() {
  local file=${1:-} size
  [ -n "$file" ] || halt "Say which file, for example: $ME cards-list ~/list.csv. Nothing was kept."
  [ -s "$file" ] || halt "There is no file called $file, or it is empty. Nothing was kept."
  size=$(wc -c < "$file")
  [ "$size" -le 65536 ] || halt "The file is bigger than Secret Manager takes (64 KB). Nothing was kept. Tell Claude."
  if secret_exists "$CARDS_LIST"; then
    gcloud secrets versions add "$CARDS_LIST" --project "$PROJECT" --data-file=- < "$file" > /dev/null
  else
    keep_new_secret "$CARDS_LIST" < "$file"
  fi
  say "The list is kept, with $(grep -c . "$file" || true) line(s), the headings among them. Now delete it here: rm $file"
}

need_cards_list() {
  secret_exists "$CARDS_LIST" || halt "Airwallex's list isn't here yet. Upload it to Cloud Shell and run: $ME cards-list FILE. Nothing was changed."
}

may_read_cards_list() {
  gcloud secrets add-iam-policy-binding "$CARDS_LIST" --project "$PROJECT" \
    --member="serviceAccount:$1" --role=roles/secretmanager.secretAccessor > /dev/null
}

# Asks Airwallex about each card in the list (bin/rails v1:cards_lookup). It runs as the live server's own account,
# which has Airwallex's keys already, and is given no way to any database. It can run on any day, with the jobs on.
look_up_cards() {
  local image secrets
  step "Asking Airwallex about each card in its list. Nothing is written"
  need_cards_list
  image=$(gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" \
    --format='value(spec.template.spec.containers[0].image)' 2> /dev/null || true)
  [ -n "$image" ] || halt "The live server isn't there, so there is no code to run. Tell Claude."
  may_read_cards_list "$RUN_SA"
  secrets="SECRET_KEY_BASE=live-secret-key-base:latest,DEVISE_JWT_SECRET_KEY=live-devise-jwt-secret-key:latest"
  secrets="$secrets,AIRWALLEX_CLIENT_ID=${AIRWALLEX_KEYS[0]}:latest,AIRWALLEX_API_KEY=${AIRWALLEX_KEYS[1]}:latest"
  secrets="$secrets,/v1-cards/list.csv=$CARDS_LIST:latest"
  IMPORT_JOB=$LOOKUP_JOB
  gcloud run jobs deploy "$IMPORT_JOB" --project "$PROJECT" --region "$REGION" \
    --image "$image" --command ./bin/rails --args v1:cards_lookup --service-account "$RUN_SA" \
    --max-retries 0 --task-timeout 30m --memory 2Gi \
    --set-env-vars "^|^AIRWALLEX_LIVE=1|V1_CARDS_LIST=/v1-cards/list.csv" --set-secrets "$secrets" --quiet > /dev/null
  run_import_job cards-lookup
}

set_up_live() {
  need_tools gpg openssl python3 base64
  step "This makes a place for v1's last copy beside the LIVE database, in project $PROJECT"
  say "It copies no data and costs almost nothing. It takes about 5 minutes."
  local typed
  read -r -p "Type yes to go on: " typed
  [ "$typed" = "yes" ] || halt "Nothing was made."
  need_running
  make_bucket
  make_key_pair
  let_machine_read_bucket
  make_databases_and_logins
  show_public_key
  say ""
  say "Done. To take it away again: $ME remove"
}

# After the check has passed, and when a night is given up. The live database itself isn't touched.
remove_live_copy() {
  step "Delete v1's copy from the LIVE database machine"
  say "This deletes the database $V1_DATABASE, its login $V1_ROLE, its secrets, Airwallex's list, the import's jobs and the bucket."
  say "It does not touch HiCoach's live database, its backups, or anything on AWS."
  say "After it, no more cards, photos or videos can be moved from v1, and no coach's statement can be made. If any are still to come, wait."
  local typed secret job
  read -r -p "Type $V1_DATABASE to delete it, or anything else to stop: " typed
  [ "$typed" = "$V1_DATABASE" ] || halt "Nothing was deleted."
  for job in "$IMPORT_JOB" "$FILES_JOB" "$LOOKUP_JOB" "$STATEMENTS_JOB"; do
    gcloud run jobs delete "$job" --project "$PROJECT" --region "$REGION" --quiet || true
  done
  gcloud sql databases delete "$V1_DATABASE" --instance="$INSTANCE" --project "$PROJECT" --quiet || true
  gcloud sql users delete "$V1_ROLE" --instance="$INSTANCE" --project "$PROJECT" --quiet || true
  gcloud storage rm -r "gs://$BUCKET" --quiet || true
  for secret in "${SECRETS[@]}"; do
    gcloud secrets delete "$secret" --project "$PROJECT" --quiet || true
  done
  gcloud iam service-accounts delete "$IMPORT_SA" --project "$PROJECT" --quiet || true
  if have gcloud sql databases describe "$V1_DATABASE" --instance="$INSTANCE" --project "$PROJECT"; then
    halt "The copy is still there. Tell Claude."
  fi
  say ""
  say "The copy is gone. Lines above that say 'not found' are things that were already gone."
  say "The live database's backups hold it for up to 14 more days, then Google deletes them."
  if have gcloud storage buckets describe "gs://$FILES_BUCKET"; then
    say "The copies of v1's photos and videos are still there. To delete them: gcloud storage rm -r gs://$FILES_BUCKET"
  fi
  if have gcloud storage buckets describe "gs://$STATEMENTS_BUCKET"; then
    say "The coaches' statements are still there. Once each coach has theirs: gcloud storage rm -r gs://$STATEMENTS_BUCKET"
  fi
}

# The rehearsal site: the same image the test site runs, with almost every setting left out.
#   --no-allow-unauthenticated   only a Google account with the right on this service gets in
#   --vpc-egress all-traffic     everything it sends goes into the private network, which has no
#                                way out to the internet. It reaches the database and nothing else:
#                                no mail server, no Airwallex, no Google, no weather.
#   no SOLID_QUEUE_IN_PUMA       no timed jobs and no job workers (backend/config/puma.rb)
#   no HICOACH_STAGING           the sample week can't be loaded into it
#   no SMTP_*, AIRWALLEX_*, GOOGLE_CALENDAR_*, GOOGLE_MAPS_API_KEY,
#   DATA_GOV_SG_API_KEY, MEDIA_BUCKET, GOOGLE_*/APPLE_* client ids, CORS_ORIGINS
#   WEB_BASE_URL                 an address that leads nowhere, so that no link here opens the real hicoach.app
#   HICOACH_REHEARSAL_DATABASE   the name of its own database. It is how the import knows this is
#                                the rehearsal, where every contact is replaced. No other site has it.
#   REHEARSAL_SIGN_IN_CODE       what is typed to sign in ("open", below). Without it nobody can.
# The four addresses below carry no password; Rails takes it from HICOACH_DATABASE_PASSWORD.
deploy_site() {
  step "The rehearsal site $SERVICE"
  need_running
  local image address urls
  image=$(gcloud run services describe "$STAGING_SERVICE" --project "$PROJECT" --region "$REGION" \
    --format='value(spec.template.spec.containers[0].image)' 2> /dev/null || true)
  if [ -z "$image" ]; then
    say "SKIPPED: couldn't read the test site's image, so the rehearsal site was not made."
    say "Everything else is ready. Tell Claude, then run: bash rehearsal.sh site"
    return 0
  fi
  address=$(private_address) || { SAID=1; exit 1; }
  random_secret "$SIGN_IN_CODE" 8
  gcloud secrets add-iam-policy-binding "$SIGN_IN_CODE" --project "$PROJECT" \
    --member="serviceAccount:$RUN_SA" --role=roles/secretmanager.secretAccessor > /dev/null
  urls="DATABASE_URL=postgres://$V2_ROLE@$address/$V2_DATABASE"
  urls="$urls|CACHE_DATABASE_URL=postgres://$V2_ROLE@$address/${V2_DATABASE}_cache"
  urls="$urls|QUEUE_DATABASE_URL=postgres://$V2_ROLE@$address/${V2_DATABASE}_queue"
  urls="$urls|CABLE_DATABASE_URL=postgres://$V2_ROLE@$address/${V2_DATABASE}_cable"
  urls="$urls|HICOACH_REHEARSAL_DATABASE=$V2_DATABASE|WEB_BASE_URL=https://rehearsal.invalid"
  gcloud run deploy "$SERVICE" --project "$PROJECT" --region "$REGION" \
    --image "$image" --args=./bin/rails,server --service-account "$RUN_SA" \
    --network "$NETWORK" --subnet "$SUBNET" --vpc-egress all-traffic \
    --no-allow-unauthenticated --min-instances 0 --max-instances 1 --memory 1Gi --cpu 1 \
    --set-env-vars "^|^$urls" \
    --set-secrets "HICOACH_DATABASE_PASSWORD=rehearsal-v2-database-password:latest,SECRET_KEY_BASE=rehearsal-secret-key-base:latest,DEVISE_JWT_SECRET_KEY=rehearsal-devise-jwt-secret-key:latest,ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=rehearsal-ar-primary-key:latest,ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=rehearsal-ar-deterministic-key:latest,ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=rehearsal-ar-key-derivation-salt:latest,REHEARSAL_SIGN_IN_CODE=$SIGN_IN_CODE:latest" \
    --quiet
  local me
  me=$(gcloud config get-value account 2> /dev/null)
  gcloud run services add-iam-policy-binding "$SERVICE" --project "$PROJECT" --region "$REGION" \
    --member="user:$me" --role=roles/run.invoker > /dev/null
  # PLACEHOLDER (next pull request): deploying this site from GitHub.
}

# The way to the site from Cloud Shell, which Google keeps open only for the account signed in here. The code is shown to
# that person alone: nothing here is kept in a log. It leaves the screen once it is copied, so what is copied from this
# window later, to send to Claude, can't hold it.
open_site() {
  need_running
  secret_exists "$SIGN_IN_CODE" || halt "The rehearsal site has no sign-in yet. Run: bash rehearsal.sh site"
  local code
  code=$(read_secret "$SIGN_IN_CODE")
  step "The rehearsal site"
  say "Your sign-in code. Copy it, and don't send it to anybody, Claude included:"
  say "$code"
  if [ -t 0 ] && [ -t 1 ]; then
    read -r -p "Press Enter once you have copied it. " || true
    printf '\033[2A\033[J' # the code's line and this one
    say "(The code is off the screen. To see it again, run this again.)"
  fi
  say ""
  say "1. Wait for the line that says it proxies to the site. If it asks to install something, type y."
  say "2. Press Web Preview at the top right of Cloud Shell, then Preview on port 8080."
  say "3. In the new tab, paste the code and press Sign in."
  say "To stop, press Ctrl and C here."
  say ""
  SAID=1 # stopping it that way is no fault
  gcloud run services proxy "$SERVICE" --project "$PROJECT" --region "$REGION" --port 8080
}

# ---- loading a copy ---------------------------------------------------------

# Reads the SQL on its way to the bucket and counts each table's rows. It writes only table names
# and numbers to the counts file, never a row. It also leaves out the two lines newer pg_restore
# releases write for the psql tool ("\restrict" and "\unrestrict"; they came with the updates of
# August 2025, 16.10 and 17.6 among them), which Cloud SQL's import may not know. Inside a table's
# rows nothing is left out: a row can begin with the same letters.
write_counter() {
  cat > "$WORK/count.awk" <<'AWK'
!copying && /^\\(un)?restrict / { next }
!copying && /^COPY .* FROM stdin;$/ { copying = 1; table = $2; rows[table] = 0; order[++tables] = table; print; next }
copying && $0 == "\\." { copying = 0; print; next }
copying { rows[table]++ }
{ print }
END { for (i = 1; i <= tables; i++) printf "%s %d\n", order[i], rows[order[i]] > counts }
AWK
}

# Straight from Amazon into the private bucket. Nothing is written to Cloud Shell's disk.
download() {
  curl --fail --silent --show-error --proto '=https' --tlsv1.2 "$1" |
    gcloud storage cp - "$2" --quiet 2> /dev/null
}

# The download addresses out of what was pasted, into PICKED. The paste doesn't show, and a copy out
# of a chat can change a long web address on the way (on 12 Dec 2026 two tries arrived changed), so
# Claude gives the addresses as a block of short lines of letters and digits (base64), which a copy
# doesn't touch. Plain addresses are read too. Either way each address is taken from "https://" up
# to the 64 characters of its signature, anything else is dropped, and an address whose end is
# missing stops the load here, before Amazon is asked for anything.
pick_addresses() {
  local text started amp='&' decoded
  # Only characters that show are kept: a copy can carry ones that don't.
  text=$(LC_ALL=C tr -cd '\041-\176' <<< "$1")
  if [[ $text != *https://* ]]; then
    decoded=$(tr -cd 'A-Za-z0-9+/=' <<< "$text" | base64 -d 2> /dev/null | LC_ALL=C tr -cd '\041-\176' || true)
    [[ $decoded != *https://* ]] || text=$decoded
  fi
  # "&amp;" and "&" are how some copies write "&". The plain "&" is kept in a variable because
  # bash reads a bare one in a replacement as "what was matched".
  text=${text//&amp;/"$amp"}
  text=${text//\\u0026/"$amp"}
  PICKED=()
  mapfile -t PICKED < <(grep -oE 'https://[A-Za-z0-9.-]+/[A-Za-z0-9._/-]+\?[A-Za-z0-9%&=._/-]*X-Amz-Signature=[0-9a-f]{64}' <<< "$text" || true)
  started=$(grep -o 'https://' <<< "$text" | wc -l || true)
  [ "$started" -gt 0 ] ||
    halt "What was pasted holds no download address. Nothing was done. Copy the whole block Claude gave you with the copy button and run load again. Send Claude this line. $(what_arrived "$1")"
  [ "${#PICKED[@]}" -eq "$started" ] ||
    halt "$started address(es) were pasted but only ${#PICKED[@]} came through whole: part of one is missing or changed. Nothing was done. Copy the whole block again with the copy button and run load again. Send Claude this line. $(what_arrived "$1")"
}

# What a paste was made of, in numbers only, so Claude can tell how it was changed on the way.
# Nothing of the paste itself is shown.
what_arrived() {
  local shown
  shown=$(LC_ALL=C tr -cd '\041-\176' <<< "$1")
  printf 'What arrived: %s characters, %s that do not show, %s address start(s), %s signature(s), %s "&", %s "%%", %s "?", %s dots in a row.' \
    "${#1}" "$((${#1} - ${#shown}))" \
    "$(grep -o 'https://' <<< "$shown" | wc -l || true)" \
    "$(grep -oE 'X-Amz-Signature=[0-9a-f]{64}' <<< "$shown" | wc -l || true)" \
    "$(tr -cd '&' <<< "$shown" | wc -c)" "$(tr -cd '%' <<< "$shown" | wc -c)" "$(tr -cd '?' <<< "$shown" | wc -c)" \
    "$(grep -o '\.\.\.' <<< "$shown" | wc -l || true)"
}

# The encrypted file arrives in parts, each with its own one-hour download address, and a small
# status file that lists every part's size and fingerprint (sha256). The lines read from it:
#   exit <step> <code>              every code must be 0: the copy finished cleanly on AWS
#   part <file name> <bytes> <sha256>
# Any other line is ignored. Every part is checked against its line before anything is opened.
fetch_parts() {
  local address path name status_address="" entry bytes sum got number=0 code why
  local -A part_address=()
  local -a listed=()
  for address in "$@"; do
    [[ $address =~ ^https://[A-Za-z0-9.-]+\.amazonaws\.com/ ]] ||
      halt "One of the lines isn't an Amazon download address (https://...amazonaws.com/...). Nothing was done."
    path=${address%%\?*}
    name=${path##*/}
    [[ $name =~ ^[A-Za-z0-9._-]+$ ]] || halt "One of the addresses has a file name this doesn't expect. Nothing was done."
    if [ "$name" = status.txt ]; then status_address=$address; else part_address[$name]=$address; fi
  done
  [ -n "$status_address" ] || halt "The address of status.txt is missing. Paste every line Claude gave you."

  # Without --fail, so Amazon's reason for a refusal can be read: the name of the error, never data.
  code=$(curl --silent --show-error --proto '=https' --tlsv1.2 --max-filesize 100000 \
    -o "$WORK/status.txt" -w '%{http_code}' "$status_address") || code=000
  if [ "$code" != 200 ]; then
    why=$(grep -oE '<Code>[A-Za-z]+</Code>' "$WORK/status.txt" 2> /dev/null | head -1 | sed 's/<[^>]*>//g' || true)
    rm -f "$WORK/status.txt"
    case "$why" in
      SignatureDoesNotMatch)
        halt "Amazon says an address changed on the way here: a character was added or went missing in the paste. Nothing was done. Copy the lines again with the copy button and run load again." ;;
      AccessDenied | ExpiredToken)
        halt "Amazon refused the status file: the addresses have most likely run out (they work for one hour). Nothing was done. Ask Claude for new ones." ;;
      *)
        halt "Couldn't download the status file (Amazon answered ${code}${why:+, $why}). Nothing was done. Send Claude this line." ;;
    esac
  fi
  grep -q '^exit ' "$WORK/status.txt" || halt "The status file doesn't say how the copy ended. Tell Claude."
  if grep '^exit ' "$WORK/status.txt" | grep -qv ' 0$'; then
    halt "The status file says the copy did not finish cleanly on AWS. Nothing was loaded. Tell Claude."
  fi
  mapfile -t listed < <(awk '$1 == "part" { print $2, $3, $4 }' "$WORK/status.txt")
  [ "${#listed[@]}" -gt 0 ] || halt "The status file lists no parts. Tell Claude."
  [ "${#listed[@]}" -eq "${#part_address[@]}" ] ||
    halt "The status file lists ${#listed[@]} part(s) but ${#part_address[@]} part address(es) were pasted. Paste every line."

  gcloud storage rm "gs://$BUCKET/incoming/**" --quiet > /dev/null 2>&1 || true
  PARTS=()
  for entry in "${listed[@]}"; do
    read -r name bytes sum <<< "$entry"
    number=$((number + 1))
    [[ $name =~ ^[A-Za-z0-9._-]+$ && $bytes =~ ^[0-9]+$ && $sum =~ ^[0-9a-f]{64}$ ]] ||
      halt "A line of the status file isn't as expected. Tell Claude."
    [ -n "${part_address[$name]:-}" ] || halt "There is no address for part $number. Paste every line."
    download "${part_address[$name]}" "gs://$BUCKET/incoming/$name" ||
      halt "Part $number didn't download. The addresses work for one hour: ask Claude for new ones."
    # The check is made on what is now in the bucket, not on what passed by.
    got=$(gcloud storage cat "gs://$BUCKET/incoming/$name" | sha256sum | cut -d' ' -f1)
    if [ "$got" != "$sum" ] || [ "$(object_size "gs://$BUCKET/incoming/$name")" != "$bytes" ]; then
      halt "Part $number did not arrive whole (its size or fingerprint is wrong). Nothing was loaded. Ask Claude for new addresses and run load again."
    fi
    PARTS+=("gs://$BUCKET/incoming/$name")
    say "Part $number of ${#listed[@]} arrived and matches its fingerprint."
  done
}

object_size() { gcloud storage objects describe "$1" --format='value(size)' 2> /dev/null; }

# The parts one after another, in order, as one stream.
stream_parts() {
  local part
  for part in "${PARTS[@]}"; do gcloud storage cat "$part"; done
}

# The name of a load Cloud SQL has not finished, if there is one.
running_import() {
  gcloud sql operations list --instance="$INSTANCE" --project "$PROJECT" --limit=20 \
    --format='value(name,operationType,status)' 2> /dev/null |
    awk '$2 == "IMPORT" && $3 != "DONE" { print $1; exit }'
}

# Why a load failed, in a form that is safe to show and to send: Cloud SQL's kind of error and the
# start of the line where PostgreSQL's own error begins (the first line, if it names none), up to
# the first quote mark or bracket. PostgreSQL puts a
# value from the data inside quotes or brackets, and a quoted value can run over several lines or
# hold a quote mark itself, so everything from the first one on is dropped, not only matched pairs.
# The lines after the first (DETAIL, CONTEXT) hold the row it stopped at and are never shown.
# Nothing is written to disk. Prints nothing when the load went well.
load_problem() {
  gcloud sql operations describe "$1" --project "$PROJECT" --format=json 2> /dev/null | python3 -c '
import json, re, sys
try:
    operation = json.load(sys.stdin)
except ValueError:
    print("its result could not be read")
    sys.exit()
errors = (operation.get("error") or {}).get("errors") or []
if not errors:
    sys.exit()
kind = re.sub(r"[^A-Za-z0-9_ ]", "", str(errors[0].get("code") or ""))[:40] or "unknown"
message = str(errors[0].get("message") or "")
found = re.search(r"\b(ERROR|FATAL|PANIC):", message)
line = (message[found.start():].splitlines() if found else message.splitlines() or [""])[0]
line = re.split(r"\b(DETAIL|CONTEXT|HINT|QUERY|STATEMENT|WHERE|LINE|COPY)\b", line)[0]
line = re.split(r"[\"\x27\x60(\[{<]", line)[0]
line = re.sub(r"\S+@\S+|\d{5,}", "...", line)
line = re.sub(r"[^A-Za-z0-9 :_.,-]", "", line).strip()[:120]
print("kind %s: %s" % (kind, line) if line else "kind %s" % kind)'
}

# Runs when load ends, however it ends. The decrypted file is deleted, unless Cloud SQL may still
# be reading it: then it stays, and the next load deletes it once Cloud SQL has finished.
load_exit() {
  local code=$?
  if [ "$IMPORTING" = 1 ]; then
    printf '\nThe opened file was left in the private bucket because Cloud SQL may still be reading it.\nRun load again in 10 minutes: it deletes that file once Cloud SQL has finished.\n' >&2
  else
    gcloud storage rm "gs://$BUCKET/decrypted/v1.sql.gz" --quiet > /dev/null 2>&1 || true
  fi
  tidy "$code"
}

load_copy() {
  need_tools gpg curl gzip awk sha256sum python3
  need_restore
  need_running
  secret_exists "$PRIVATE_KEY" || halt "There is no key pair yet. Run: $ME setup"
  one_at_a_time "$IMPORT_JOB"
  local plain="gs://$BUCKET/decrypted/v1.sql.gz" by_hand="gs://$BUCKET/incoming/v1.dump.gpg"
  local line part size=0 started=$SECONDS operation ended problem pasted="" lines=0
  local -a addresses=()
  PARTS=()
  work_folder
  [ -z "$(running_import)" ] ||
    halt "Cloud SQL is still loading the file from an earlier load. Nothing was started or deleted. Wait 10 minutes and run load again."
  # A decrypted file left by a load that was cut off. Cloud SQL is not reading it any more.
  gcloud storage rm "$plain" --quiet > /dev/null 2>&1 || true

  step "The encrypted backup file"
  say "If Claude gave you a block of download addresses: paste all of it at once (it doesn't show,"
  say "but each line is counted as it lands), then press Enter until this moves on."
  [ "$LIVE" = 1 ] || say "If the file was uploaded by hand with an upload link: just press Enter."
  while IFS= read -r -s line; do
    line=${line//[[:space:]]/}
    [ -n "$line" ] || break
    pasted+=$line
    lines=$((lines + 1))
    printf '\r  %s line(s) received. Press Enter once more after the last one. ' "$lines"
  done
  [ "$lines" -eq 0 ] || say ""
  if [ -n "$pasted" ]; then
    pick_addresses "$pasted"
    unset pasted
    addresses=("${PICKED[@]}")
    say "Got ${#addresses[@]} address(es). Copying the encrypted parts into the private bucket..."
    fetch_parts "${addresses[@]}"
    unset addresses PICKED
  else
    [ -n "$(object_size "$by_hand")" ] || halt "There is no encrypted file in the bucket. Nothing was loaded."
    PARTS=("$by_hand")
  fi
  for part in "${PARTS[@]}"; do size=$((size + $(object_size "$part"))); done
  [ "$size" -gt 0 ] || halt "The encrypted file is empty. Nothing was loaded."

  step "Opening it with the private key and turning it into SQL"
  mkdir -m 700 "$WORK/gpg"
  read_secret "$PRIVATE_KEY" | gpg --homedir "$WORK/gpg" --batch --quiet --import 2> /dev/null
  write_counter
  # If anything from here on fails, the decrypted copy is deleted before the script ends.
  trap load_exit EXIT
  # Decrypted in memory and sent on as it is read: it is never written to Cloud Shell's disk.
  # pg_restore only rewrites the backup as SQL here. Cloud SQL loads it in the next step, because
  # nothing in Cloud Shell can reach a database machine that has no public address.
  # --no-comments leaves out notes on tables and extensions, which the import doesn't use.
  stream_parts |
    gpg --homedir "$WORK/gpg" --batch --quiet --decrypt |
    pg_restore --no-owner --no-acl --no-comments -f - |
    awk -v counts="$WORK/counts.txt" -f "$WORK/count.awk" |
    gzip |
    gcloud storage cp - "$plain" --quiet 2> /dev/null ||
    halt "Couldn't open or convert the file. If a line above says 'unsupported version', this Cloud Shell's pg_restore is older than the pg_dump that made the file: tell Claude. The encrypted file is still in the bucket; nothing was loaded."
  gpgconf --homedir "$WORK/gpg" --kill gpg-agent > /dev/null 2>&1 || true
  rm -rf "$WORK/gpg"

  step "Loading it into $V1_DATABASE (the copy from the last $([ "$LIVE" = 1 ] && echo try || echo rehearsal) is replaced)"
  if have gcloud sql databases describe "$V1_DATABASE" --instance="$INSTANCE" --project "$PROJECT"; then
    gcloud sql databases delete "$V1_DATABASE" --instance="$INSTANCE" --project "$PROJECT" --quiet
  fi
  gcloud sql databases create "$V1_DATABASE" --instance="$INSTANCE" --project "$PROJECT"
  # gcloud gives up waiting for a load after 10 minutes, though Cloud SQL carries on. So the load
  # is started without waiting, and then waited for with no time limit. Nothing Cloud SQL says
  # about the load is shown as it is: its error can quote a row (see load_problem).
  IMPORTING=1
  operation=$(gcloud sql import sql "$INSTANCE" "$plain" --project "$PROJECT" --database="$V1_DATABASE" \
    --user=postgres --async --quiet --format='value(name)' 2> /dev/null) || operation=""
  [ -n "$operation" ] || operation=$(running_import)
  if [ -z "$operation" ]; then
    IMPORTING=0
    halt "Cloud SQL didn't take the file, so nothing was loaded. $V1_DATABASE is empty. The encrypted file is still in the bucket. Tell Claude."
  fi
  say "Cloud SQL is loading it. A big copy can take an hour. Leave this window open and press Enter now and then."
  gcloud sql operations wait "$operation" --project "$PROJECT" --timeout=unlimited > /dev/null 2>&1 || true
  ended=$(gcloud sql operations describe "$operation" --project "$PROJECT" --format='value(status)' 2> /dev/null || true)
  [ "$ended" = "DONE" ] ||
    halt "Lost touch with Cloud SQL while it was loading. The load may still be going on. $V1_DATABASE is not ready: don't use it."
  IMPORTING=0
  problem=$(load_problem "$operation")
  [ -z "$problem" ] ||
    halt "Cloud SQL couldn't load the file ($problem). $V1_DATABASE may be half filled: don't use it. The encrypted file is still in the bucket. Send Claude this STOPPED line and nothing else."

  # The import's login may read every table of the copy, and nothing else.
  run_sql "$V1_DATABASE" grants <<SQL
GRANT CONNECT ON DATABASE $V1_DATABASE TO $V1_ROLE;
DO \$\$
DECLARE name text;
BEGIN
  FOR name IN SELECT nspname FROM pg_namespace
    WHERE nspname NOT LIKE 'pg\_%' AND nspname <> 'information_schema' LOOP
    EXECUTE format('GRANT USAGE ON SCHEMA %I TO $V1_ROLE', name);
    EXECUTE format('GRANT SELECT ON ALL TABLES IN SCHEMA %I TO $V1_ROLE', name);
    EXECUTE format('GRANT SELECT ON ALL SEQUENCES IN SCHEMA %I TO $V1_ROLE', name);
  END LOOP;
END
\$\$;
SQL

  step "Deleting the file"
  gcloud storage rm "$plain" --quiet 2> /dev/null
  gcloud storage rm "gs://$BUCKET/incoming/**" --quiet 2> /dev/null
  trap tidy EXIT

  step "Loaded. These are counts only; send them to Claude"
  say "Tables: $(wc -l < "$WORK/counts.txt")"
  say "Rows in all: $(awk '{ total += $2 } END { print total + 0 }' "$WORK/counts.txt")"
  say "Rows per table:"
  sed 's/^/  /' "$WORK/counts.txt"
  say "Encrypted file: $size bytes in ${#PARTS[@]} part(s)"
  say "Time taken: $(((SECONDS - started) / 60)) min $(((SECONDS - started) % 60)) s"
  say "The encrypted file and the decrypted copy are deleted from the bucket."
}

# by hand only: a link that lets AWS CloudShell put one file into the bucket, once, within 3 hours.
upload_link() {
  need_tools gpg base64
  need_restore
  secret_exists "$PUBLIC_KEY" || halt "There is no key pair yet. Run: $ME setup"
  local encrypted="gs://$BUCKET/incoming/v1.dump.gpg" url restore_major
  # The AWS side must not use a pg_dump newer than the pg_restore here, so it is told the version.
  restore_major=$(pg_restore_major)
  # The link only works while no file is there. An upload that already arrived is only removed
  # when asked.
  local there typed
  there=$(object_size "$encrypted" || true)
  if [ -n "$there" ]; then
    say "An encrypted file from an earlier upload is already in the bucket ($there bytes)."
    say "To load it, stop here and run: $ME load"
    read -r -p "Type replace to delete it and make a new link, or anything else to keep it: " typed
    [ "$typed" = "replace" ] || halt "The file was kept and no link was made."
    gcloud storage rm "$encrypted" --quiet > /dev/null 2>&1 || true
  fi
  work_folder
  url=$(gcloud storage sign-url "$encrypted" --http-verb=PUT --duration=3h --region="$REGION" \
    --headers=content-type=application/octet-stream,x-goog-if-generation-match=0 \
    --impersonate-service-account="$UPLOAD_SA" --format='value(signed_url)' 2> "$WORK/sign.txt") ||
    { cat "$WORK/sign.txt" >&2; halt "Couldn't make the link. If setup has only just finished, wait 2 minutes and try again."; }
  [[ $url == https://* ]] || halt "Couldn't make the link. Tell Claude."
  say ""
  say "Copy the whole line below, from HICOACH1. to its end. It works once, for 3 hours."
  say "Paste it only into AWS CloudShell when the AWS steps ask for it. Not into a chat."
  say ""
  printf 'HICOACH1.%s\n' "$(printf '%s\n%s\n%s\n' "$restore_major" "$url" "$(read_secret "$PUBLIC_KEY")" | base64 -w0)"
  say ""
  say "Key check: $(key_check)"
}

# ---- between rehearsals, and the end -----------------------------------------

show_status() {
  step "What exists (no secrets are shown)"
  if instance_exists; then
    say "Database machine $INSTANCE: $(instance_field state), switched $(instance_field settings.activationPolicy | sed 's/ALWAYS/on/; s/NEVER/off/'), $(instance_field databaseVersion)"
  else
    say "Database machine $INSTANCE: not made"
  fi
  if have gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION"; then
    say "$SITE_NAME $SERVICE: made"
  else
    say "$SITE_NAME $SERVICE: not made"
  fi
  if have gcloud storage buckets describe "gs://$BUCKET"; then
    say "Bucket: made, holding $(gcloud storage ls "gs://$BUCKET/**" 2> /dev/null | wc -l) file(s)"
  else
    say "Bucket: not made"
  fi
  local secret count=0
  for secret in "${SECRETS[@]}"; do
    if secret_exists "$secret"; then count=$((count + 1)); fi
  done
  say "Secrets: $count of ${#SECRETS[@]} stored"
  local loading=""
  if instance_exists; then loading=$(running_import); fi
  if [ -n "$loading" ]; then
    say "Cloud SQL is loading a file right now. Wait for it before running load again."
  fi
  # Left only when a load lost touch with Cloud SQL, or its window closed, while Cloud SQL was
  # still reading the file. It is the copy with the lock taken off, so it is named here.
  if [ -n "$(object_size "gs://$BUCKET/decrypted/v1.sql.gz")" ]; then
    say ""
    say "NOTE: an opened (decrypted) copy of the data is still in the private bucket: decrypted/v1.sql.gz"
    if [ -n "$loading" ]; then
      say "Cloud SQL is reading it. Leave it. The next load deletes it once Cloud SQL has finished."
    else
      say "Nothing is reading it now. The next load deletes it before it does anything else. To delete it"
      say "now without loading: gcloud storage rm gs://$BUCKET/decrypted/v1.sql.gz"
    fi
    say "If it is left, Google deletes it about 3 days after it was made."
  fi
  step "Numbers for Claude"
  say "pg_restore here: $(pg_restore --version 2> /dev/null || echo none)"
  say "pg_restore $POSTGRES: $([ -x "/usr/lib/postgresql/$POSTGRES/bin/pg_restore" ] && echo here || echo "not here yet; load and link get it by themselves")"
  say "gpg here: $(gpg --version 2> /dev/null | head -1 || echo none)"
  say "Cloud SQL's PostgreSQL: $POSTGRES"
  old_logs_warning
}

switch_machine() {
  instance_exists || halt "The database machine isn't there."
  # gcloud gives up waiting after about 10 minutes, and switching on took 11 (17 Dec 2026), so the
  # change is sent without waiting and then waited for with no time limit.
  local operation
  operation=$(gcloud sql instances patch "$INSTANCE" --project "$PROJECT" --activation-policy="$1" --quiet --async \
    --format='value(name)')
  [ -n "$operation" ] && gcloud sql operations wait "$operation" --project "$PROJECT" --timeout=unlimited > /dev/null
  if [ "$1" = NEVER ]; then
    say "The database machine is off. Only its storage is billed now. The rehearsal site can't work until: bash rehearsal.sh start"
  else
    say "The database machine is on."
  fi
}

destroy_everything() {
  step "Delete the rehearsal copy and everything this script made"
  say "This deletes: the rehearsal site, the database machine $INSTANCE with $V1_DATABASE and"
  say "$V2_DATABASE on it, the bucket, the key pair and the rehearsal secrets, and the private network."
  say "It does not touch the test site, the live v2 or anything on AWS."
  local typed secret
  read -r -p "Type $INSTANCE to delete it all, or anything else to stop: " typed
  [ "$typed" = "$INSTANCE" ] || halt "Nothing was deleted."

  gcloud run services delete "$SERVICE" --project "$PROJECT" --region "$REGION" --quiet || true
  gcloud run jobs delete "$IMPORT_JOB" --project "$PROJECT" --region "$REGION" --quiet || true
  if instance_exists; then
    # Said again here for a machine made before these two were part of setup: no backup of the
    # real data is kept once the machine is deleted.
    gcloud sql instances patch "$INSTANCE" --project "$PROJECT" --no-deletion-protection \
      --no-final-backup --no-retain-backups-on-delete --quiet
    gcloud sql instances delete "$INSTANCE" --project "$PROJECT" --quiet
  fi
  gcloud storage rm -r "gs://$BUCKET" --quiet || true
  for secret in "${SECRETS[@]}"; do
    gcloud secrets delete "$secret" --project "$PROJECT" --quiet || true
  done
  gcloud iam service-accounts delete "$RUN_SA" --project "$PROJECT" --quiet || true
  gcloud iam service-accounts delete "$UPLOAD_SA" --project "$PROJECT" --quiet || true
  gcloud iam service-accounts delete "$IMPORT_SA" --project "$PROJECT" --quiet || true
  gcloud secrets delete "$KEEP_SECRET" --project "$PROJECT" --quiet || true
  # Google can hold the link to Cloud SQL for some days after the machine is gone. The network
  # costs nothing; if these four fail, run destroy again a week later.
  gcloud services vpc-peerings delete --project "$PROJECT" --network="$NETWORK" \
    --service=servicenetworking.googleapis.com --quiet || true
  gcloud compute addresses delete "$SQL_RANGE" --project "$PROJECT" --global --quiet || true
  gcloud compute networks subnets delete "$SUBNET" --project "$PROJECT" --region "$REGION" --quiet || true
  gcloud compute networks delete "$NETWORK" --project "$PROJECT" --quiet || true
  say ""
  say "Done. Lines above that say 'not found' are things that were already gone."
  say "Lines that say a network part is 'in use': run destroy again in a week. It costs nothing meanwhile."
}

set_up() {
  need_tools gpg openssl python3 base64
  step "This makes the rehearsal copy's home on Google Cloud, in project $PROJECT"
  say "It creates things that are billed: about US\$15 to US\$25 a month while they exist"
  say "(docs/migration/rehearsal-copy-plan.md, section 5). It copies no data. It takes about 25 minutes."
  local typed
  read -r -p "Type yes to go on: " typed
  [ "$typed" = "yes" ] || halt "Nothing was made."
  enable_services
  make_bucket
  make_key_pair
  make_network
  make_database_machine
  make_databases_and_logins
  make_site_account
  deploy_site
  show_status
  show_public_key
  say ""
  say "Set-up is finished. No password or private key was shown, and none needs copying."
  say "To open the rehearsal site: docs/deploy/rehearsal.md, 'Opening the rehearsal site'."
}

# ---- the counts of docs/migration/v1-findings.md, section 8 ------------------

# Nothing in Cloud Shell can reach a database machine with no public address, so psql can't be used
# here. Cloud SQL's own export runs each query instead and writes its answer as a small file to the
# private bucket, where this script reads it and deletes it. An export takes only a SELECT, and the
# program below refuses any query that isn't one. Cloud SQL runs it as its own login, not v1_reader,
# and with no time limit: the copy is small (47,157 rows on 12 Dec 2026).
# Each query's answer comes back as JSON written in hex digits, so no quote mark or comma inside a
# value can upset the file.
counts_program() {
  cat <<'PY'
import csv, json, os, re, sys

EXPECTED = 57

def queries(path):
    found, current = [], None
    for line in open(path, encoding="utf-8"):
        line = line.rstrip("\n")
        heading = re.match(r"-- (8\.\d+)\b ?(.*)", line)
        if heading:
            current = {"number": heading.group(1), "title": " ".join(heading.group(2).split()),
                       "statements": [], "lines": []}
            found.append(current)
            continue
        if not line.strip() or line.lstrip().startswith("--"):
            continue
        current["lines"].append(line)
        if line.rstrip().endswith(";"):
            current["statements"].append("\n".join(current["lines"]).rstrip().rstrip(";"))
            current["lines"] = []
    # The two kept in the private notes are a heading with no query.
    found = [q for q in found if q["statements"]]
    for q in found:
        if q["lines"]:
            sys.exit("Query %s does not end with a semicolon." % q["number"])
        for statement in q["statements"]:
            if not re.match(r"\s*SELECT\b", statement, re.IGNORECASE):
                sys.exit("Query %s holds something other than a SELECT. Nothing was sent." % q["number"])
    if len(found) != EXPECTED:
        sys.exit("Found %d queries, not %d. Nothing was sent." % (len(found), EXPECTED))
    return found

def one_select(q):
    parts = ["(SELECT coalesce(json_agg(counts_row), '[]'::json) FROM (\n%s\n) AS counts_row)" % s
             for s in q["statements"]]
    return ("SELECT '%s' AS query, encode(convert_to(json_build_array(\n%s\n)::text, 'UTF8'), 'hex') AS result"
            % (q["number"], ",\n".join(parts)))

def build(folder):
    found = queries(os.path.join(folder, "counts.sql"))
    os.makedirs(os.path.join(folder, "q"), exist_ok=True)
    with open(os.path.join(folder, "all.query"), "w") as f:
        f.write("\nUNION ALL\n".join(one_select(q) for q in found))
    with open(os.path.join(folder, "numbers"), "w") as f:
        for q in found:
            f.write(q["number"] + "\n")
            with open(os.path.join(folder, "q", q["number"] + ".query"), "w") as g:
                g.write(one_select(q))

def shown(value):
    if value is None:
        return "NULL"
    if value is True or value is False:
        return str(value).lower()
    return str(value)

def show(folder):
    found = queries(os.path.join(folder, "counts.sql"))
    answers = {}
    results = os.path.join(folder, "results")
    for name in sorted(os.listdir(results)):
        with open(os.path.join(results, name), newline="", encoding="utf-8") as f:
            for row in csv.reader(f):
                if len(row) == 2:
                    answers[row[0]] = json.loads(bytes.fromhex(row[1]).decode("utf-8"),
                                                 object_pairs_hook=lambda pairs: pairs)
    for q in found:
        print("\n== %s %s" % (q["number"], q["title"]))
        if q["number"] not in answers:
            error = os.path.join(folder, "errors", q["number"])
            why = open(error).read().strip() if os.path.exists(error) else "no answer came back"
            print("NOT ANSWERED: " + why)
            continue
        for index, rows in enumerate(answers[q["number"]]):
            if index:
                print()
            if not rows:
                print("(no rows)")
                continue
            print(" | ".join(name for name, _ in rows[0]))
            for row in rows:
                print(" | ".join(shown(value) for _, value in row))
    print("\nAnswered: %d of %d queries." % (sum(q["number"] in answers for q in found), len(found)))

{"build": build, "show": show}[sys.argv[1]](sys.argv[2])
PY
}

# Cloud SQL's own account writes the answers into the private bucket, so it may write there. Google
# can take a minute to apply a new right, so the first time it is given, this waits.
allow_export() {
  local sql_account
  sql_account=$(instance_field serviceAccountEmailAddress)
  if gcloud storage buckets get-iam-policy "gs://$BUCKET" --format=json 2> /dev/null | python3 -c '
import json, sys
policy = json.load(sys.stdin)
member = "serviceAccount:" + sys.argv[1]
sys.exit(0 if any(b.get("role") == "roles/storage.objectAdmin" and member in b.get("members", [])
                  for b in policy.get("bindings", [])) else 1)' "$sql_account" 2> /dev/null; then
    return 0
  fi
  gcloud storage buckets add-iam-policy-binding "gs://$BUCKET" \
    --member="serviceAccount:$sql_account" --role=roles/storage.objectAdmin > /dev/null
  say "Cloud SQL may now write its answers into the private bucket. Waiting a minute for Google to apply that."
  sleep 60
}

# One request to Cloud SQL: runs the query in the file $2 and keeps its answer as results/$1.csv,
# or the reason it failed as errors/$1. The reason is cut down as a failed load's is (load_problem).
export_counts() {
  local name=$1 object="gs://$BUCKET/counts/$1.csv" operation ended problem
  operation=$(gcloud sql export csv "$INSTANCE" "$object" --project "$PROJECT" --database="$V1_DATABASE" \
    --query="$(cat "$2")" --async --quiet --format='value(name)' 2> "$WORK/export-said.txt") || operation=""
  if [ -z "$operation" ]; then
    # gcloud's own words: about the request, which holds only the query. No data was read.
    printf 'Cloud SQL did not take the request: %s\n' "$(tail -1 "$WORK/export-said.txt" | cut -c1-200)" > "$WORK/errors/$name"
    return 1
  fi
  gcloud sql operations wait "$operation" --project "$PROJECT" --timeout=unlimited > /dev/null 2>&1 || true
  ended=$(gcloud sql operations describe "$operation" --project "$PROJECT" --format='value(status)' 2> /dev/null || true)
  if [ "$ended" != "DONE" ]; then
    printf 'lost touch with Cloud SQL while it ran\n' > "$WORK/errors/$name"
    return 1
  fi
  problem=$(load_problem "$operation")
  if [ -n "$problem" ]; then
    printf 'Cloud SQL could not run it (%s)\n' "$problem" > "$WORK/errors/$name"
    return 1
  fi
  gcloud storage cat "$object" > "$WORK/results/$name.csv" 2> /dev/null || {
    printf 'the answer file could not be read\n' > "$WORK/errors/$name"
    return 1
  }
}

run_counts() {
  need_tools python3
  instance_exists || halt "The database machine isn't there. Run: bash rehearsal.sh setup"
  if [ "$(instance_field settings.activationPolicy)" != "ALWAYS" ]; then
    step "Switching the database machine on (about 11 minutes)"
    switch_machine ALWAYS
  fi
  local tries=0
  until [ "$(instance_field state)" = "RUNNABLE" ]; do
    tries=$((tries + 1))
    [ "$tries" -le 180 ] || halt "The database machine didn't come on within 30 minutes. Run: bash rehearsal.sh status, and tell Claude."
    sleep 10
  done
  [ -z "$(running_import)" ] ||
    halt "Cloud SQL is loading a copy right now. Wait for it to finish, then run counts again."
  have gcloud sql databases describe "$V1_DATABASE" --instance="$INSTANCE" --project "$PROJECT" ||
    halt "There is no $V1_DATABASE on the machine. Run: bash rehearsal.sh load"

  work_folder
  mkdir -p "$WORK/results" "$WORK/errors"
  counts_sql > "$WORK/counts.sql"
  python3 -c "$(counts_program)" build "$WORK" || halt "The queries in this script couldn't be read. Nothing was sent. Tell Claude."
  allow_export
  gcloud storage rm "gs://$BUCKET/counts/**" --quiet > /dev/null 2>&1 || true

  step "Asking Cloud SQL for the counts, all in one request (a minute or two)"
  local number asked=0 total out
  total=$(wc -l < "$WORK/numbers")
  if ! export_counts all "$WORK/all.query"; then
    say "As one request: $(cat "$WORK/errors/all")"
    say "So each query now goes on its own. That takes about a minute per query, $total in all."
    say "Leave this window open and press Enter now and then."
    while read -r number; do
      export_counts "$number" "$WORK/q/$number.query" < /dev/null || true
      asked=$((asked + 1))
      printf '\r  %s of %s asked. ' "$asked" "$total"
    done < "$WORK/numbers"
    say ""
  fi
  gcloud storage rm "gs://$BUCKET/counts/**" --quiet > /dev/null 2>&1 || true

  out="$HOME/v1-counts-$(TZ=Asia/Singapore date +%Y-%m-%d-%H%M).txt"
  step "The counts (queries 8.1 to 8.59 of docs/migration/v1-findings.md)"
  {
    say "From $V1_DATABASE on $INSTANCE, $(TZ=Asia/Singapore date '+%d %b %Y %H:%M') Singapore time."
    python3 -c "$(counts_program)" show "$WORK"
  } | tee "$out" || halt "Couldn't show the answers. Tell Claude, with the lines above."
  say ""
  say "Saved in Cloud Shell too: $out"
  say ""
  say "Paste everything above to Claude. It holds counts only, no names or contact details."
  say "When you're done, switch the database machine off: bash rehearsal.sh stop"
}

# The queries exactly as in docs/migration/v1-findings.md, section 8. Change both together.
counts_sql() {
  cat <<'V1_COUNTS_SQL'
-- 8.1 Size of every table without scanning (planner estimates) and its disk size
SELECT c.relname AS table_name, c.reltuples::bigint AS approx_rows,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS size
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public' AND c.relkind = 'r' ORDER BY c.reltuples DESC;

-- 8.2 Users by state
SELECT count(*) AS users,
       count(*) FILTER (WHERE deleted_at IS NOT NULL) AS deleted,
       count(*) FILTER (WHERE deactivate_at IS NOT NULL) AS deactivated,
       count(*) FILTER (WHERE active IS NOT TRUE) AS inactive,
       count(*) FILTER (WHERE confirmed_at IS NULL) AS never_confirmed,
       count(*) FILTER (WHERE coalesce(first_name,'') = '' AND coalesce(last_name,'') = '') AS no_name,
       count(*) FILTER (WHERE google_uid IS NOT NULL) AS with_google,
       count(*) FILTER (WHERE apple_uid IS NOT NULL) AS with_apple,
       count(*) FILTER (WHERE facebook_uid IS NOT NULL) AS with_facebook,
       min(created_at)::date AS first_signup, max(created_at)::date AS last_signup
FROM users;

-- 8.3 Users by role, and users with no role
SELECT coalesce(r.name, '(no role)') AS role, count(DISTINCT u.id) AS users
FROM users u LEFT JOIN users_roles ur ON ur.user_id = u.id LEFT JOIN roles r ON r.id = ur.role_id
GROUP BY 1;

-- 8.4 Would v2's unique indexes reject anything? (emails differing only by case, repeated social IDs)
SELECT 'email_case' AS what, count(*) AS groups FROM (SELECT 1 FROM users GROUP BY lower(email) HAVING count(*) > 1) x
UNION ALL SELECT 'google_uid', count(*) FROM (SELECT 1 FROM users WHERE google_uid IS NOT NULL GROUP BY google_uid HAVING count(*) > 1) x
UNION ALL SELECT 'apple_uid', count(*) FROM (SELECT 1 FROM users WHERE apple_uid IS NOT NULL GROUP BY apple_uid HAVING count(*) > 1) x;

-- 8.5 Profiles per user: duplicates, both kinds, none
SELECT count(*) FILTER (WHERE c > 1) AS users_with_2plus_coach_rows,
       count(*) FILTER (WHERE s > 1) AS users_with_2plus_student_rows,
       count(*) FILTER (WHERE c >= 1 AND s >= 1) AS users_with_both,
       count(*) FILTER (WHERE c = 0 AND s = 0) AS users_with_neither
FROM (SELECT u.id, (SELECT count(*) FROM coaches WHERE user_id = u.id) AS c,
                   (SELECT count(*) FROM students WHERE user_id = u.id) AS s FROM users u) x;

-- 8.6 Coaches: states and gaps
SELECT count(*) AS coaches,
       count(*) FILTER (WHERE deleted_at IS NOT NULL) AS deleted,
       count(*) FILTER (WHERE hidden_from_search) AS hidden,
       count(*) FILTER (WHERE verified) AS verified,
       count(*) FILTER (WHERE hourly_rate IS NULL OR hourly_rate <= 0) AS no_rate,
       count(*) FILTER (WHERE hourly_rate <> round(hourly_rate, 0)) AS rate_with_cents,
       count(*) FILTER (WHERE demerit_points > 0) AS with_penalty_points,
       count(*) FILTER (WHERE coalesce(phone_number,'') = '') AS no_phone,
       min(hourly_rate) AS min_rate, max(hourly_rate) AS max_rate
FROM coaches;

-- 8.7 Students: states and gaps; phone country codes (codes only; anything that is not a short code is
--     grouped as 'other', because the column is free text and could hold a whole number)
SELECT count(*) AS students, count(*) FILTER (WHERE deleted_at IS NOT NULL) AS deleted,
       count(*) FILTER (WHERE dob IS NULL) AS no_dob,
       count(*) FILTER (WHERE dob > current_date - interval '18 years') AS under_18,
       count(*) FILTER (WHERE coalesce(phone_number,'') = '') AS no_phone
FROM students;
SELECT CASE WHEN phone_code ~ '^\+?[0-9]{1,4}$' THEN phone_code ELSE 'other' END AS code, count(*)
FROM students GROUP BY 1 ORDER BY 2 DESC;

-- 8.8 Seed or test accounts on the company's own domain (count only). The private notes name a few
--     developer test addresses; whoever runs this counts those too and does not write them down here.
SELECT count(*) FROM users WHERE email ILIKE '%@hicoach.com';

-- 8.9 Time zones users have saved (free text from the phone, so unusual values are grouped as 'other')
SELECT CASE WHEN time_zone ~ '^[A-Za-z_]+/[A-Za-z_]+$|^[+-][0-9]{2}:[0-9]{2}$|^UTC$' THEN time_zone ELSE 'other' END AS zone,
       count(*) FROM users GROUP BY 1 ORDER BY 2 DESC;

-- 8.10 Weekly lessons: how many, in what state
SELECT status, "interval", (deleted_at IS NOT NULL) AS soft_deleted, count(*),
       min(next_time) AS earliest_next, max(next_time) AS latest_next
FROM recurring_lessons GROUP BY 1, 2, 3 ORDER BY 4 DESC;

-- 8.11 Live weekly lessons: shape of the stored times. next_time_in_past includes lessons booked for
--      later today; 8.57 counts the ones v1 has stopped booking for good.
SELECT jsonb_array_length(recurrence_times) AS slots, count(*),
       count(*) FILTER (WHERE next_time < now()) AS next_time_in_past,
       count(*) FILTER (WHERE next_time > now() + interval '8 days') AS next_time_over_a_week_away,
       count(*) FILTER (WHERE demerit_points > 0) AS with_strikes
FROM recurring_lessons WHERE status = 'processing' AND deleted_at IS NULL GROUP BY 1 ORDER BY 1;

-- 8.12 Live weekly lessons that start before 08:00 Singapore time (UTC weekday differs), and ones whose
--      times cross 00:00 UTC, which v1 could not re-book (section 4, fault 1). Corrected after the
--      second reading: a slot that ends at exactly 00:00 UTC counts too.
SELECT count(*) FILTER (WHERE extract(hour FROM next_time) >= 16) AS start_before_8am_sgt,
       count(*) FILTER (WHERE EXISTS (
         SELECT 1 FROM jsonb_array_elements(recurrence_times) t
         WHERE t->>'start_time' < (recurrence_times->0->>'start_time')
            OR t->>'end_time' = '00:00'
            OR t->>'end_time' < t->>'start_time')) AS crosses_utc_midnight
FROM recurring_lessons WHERE status = 'processing' AND deleted_at IS NULL;

-- 8.13 Live weekly lessons: Singapore weekday and start hour spread (sanity check of the conversion)
SELECT extract(isodow FROM next_time AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore') AS sgt_weekday,
       extract(hour FROM next_time AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore') AS sgt_hour, count(*)
FROM recurring_lessons WHERE status = 'processing' AND deleted_at IS NULL GROUP BY 1, 2 ORDER BY 1, 2;

-- 8.14 Live weekly lessons with a problem partner or no history
SELECT count(*) FILTER (WHERE c.deleted_at IS NOT NULL OR cu.deleted_at IS NOT NULL OR cu.deactivate_at IS NOT NULL) AS coach_gone,
       count(*) FILTER (WHERE s.deleted_at IS NOT NULL OR su.deleted_at IS NOT NULL OR su.deactivate_at IS NOT NULL) AS student_gone,
       count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM recurring_lesson_items i WHERE i.recurring_lesson_id = r.id)) AS no_items
FROM recurring_lessons r
JOIN coaches c ON c.id = r.coach_id JOIN users cu ON cu.id = c.user_id
JOIN students s ON s.id = r.student_id JOIN users su ON su.id = s.user_id
WHERE r.status = 'processing' AND r.deleted_at IS NULL;

-- 8.15 Live weekly lessons whose first booking was never accepted (still waiting, or cancelled) and
--      that have no later paid occurrence
SELECT fb.status AS first_booking_status, count(*)
FROM recurring_lessons r
JOIN LATERAL (SELECT b.status, i.id FROM recurring_lesson_items i JOIN bookings b ON b.id = i.booking_id
              WHERE i.recurring_lesson_id = r.id ORDER BY i.created_at LIMIT 1) fb ON true
WHERE r.status = 'processing' AND r.deleted_at IS NULL
  AND NOT EXISTS (SELECT 1 FROM recurring_lesson_items i2 JOIN bookings b2 ON b2.id = i2.booking_id
                  WHERE i2.recurring_lesson_id = r.id AND i2.id <> fb.id AND b2.status IN ('upcoming','completed'))
GROUP BY 1;

-- 8.16 Same student, same coach, more than one live weekly lesson (fine if different days; shows scale)
SELECT n AS live_series_per_pair, count(*) FROM (
  SELECT count(*) AS n FROM recurring_lessons WHERE status = 'processing' AND deleted_at IS NULL
  GROUP BY coach_id, student_id) x GROUP BY 1 ORDER BY 1;

-- 8.17 Occurrence records
SELECT status, (booking_id IS NULL) AS no_booking, count(*) FROM recurring_lesson_items GROUP BY 1, 2;
SELECT count(*) AS bookings_linked_twice FROM (SELECT 1 FROM recurring_lesson_items WHERE booking_id IS NOT NULL
  GROUP BY booking_id HAVING count(*) > 1) x;

-- 8.18 Is this week's occurrence already a booking? (how far ahead v1 really has bookings)
SELECT count(*) AS live_series,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM recurring_lesson_items i JOIN bookings b ON b.id = i.booking_id
                 WHERE i.recurring_lesson_id = r.id AND b.status = 'upcoming' AND b.start_at > now())) AS with_an_upcoming_booking
FROM recurring_lessons r WHERE r.status = 'processing' AND r.deleted_at IS NULL;

-- 8.19 Bookings by kind, status and how paid
SELECT CASE WHEN lesson_package_id IS NOT NULL THEN 'package purchase'
            WHEN weekly_repeat THEN 'weekly lesson' ELSE 'one-off lesson' END AS kind,
       status, payment_type, (deleted_at IS NOT NULL) AS soft_deleted, count(*),
       min(created_at)::date AS first, max(created_at)::date AS last
FROM bookings GROUP BY 1, 2, 3, 4 ORDER BY 1, 5 DESC;

-- 8.20 Open lessons at this moment (what cutover has to carry live)
SELECT status, payment_type, count(*),
       count(*) FILTER (WHERE payment_intent_id IS NOT NULL) AS with_stripe_intent,
       min(start_at) AS earliest, max(start_at) AS latest
FROM bookings
WHERE lesson_package_id IS NULL AND deleted_at IS NULL
  AND status IN ('waiting_for_confirmation','upcoming','cancellation_pending') GROUP BY 1, 2;

-- 8.21 Booking gaps
SELECT count(*) FILTER (WHERE start_at IS NULL) AS no_start,
       count(*) FILTER (WHERE sub_total = 0) AS zero_price,
       count(*) FILTER (WHERE status = 'booked' AND created_at < now() - interval '1 day') AS stale_unpaid_checkouts,
       count(*) FILTER (WHERE status = 'upcoming' AND start_at < now() - interval '1 day') AS upcoming_but_in_past,
       count(*) FILTER (WHERE status = 'cancelled' AND (cancelled_at IS NULL OR cancelled_user_id IS NULL)) AS cancelled_without_details,
       count(*) FILTER (WHERE coalesce(promotion_code,'') <> '') AS used_promo,
       count(*) FILTER (WHERE wait_refund) AS waiting_refund,
       count(*) FILTER (WHERE is_full_capture) AS charged_in_full_after_late_cancel,
       count(*) FILTER (WHERE short_id IS NULL) AS no_short_id
FROM bookings;

-- 8.22 Shapes of the refund text. A dollar amount means "would have been refunded"; it is also written
--      when nothing was charged. Read it together with is_refund and a refund row.
SELECT CASE WHEN refund_amount IS NULL OR refund_amount = '' THEN '(empty)'
            WHEN refund_amount ~ '^\$' THEN 'dollar amount'
            WHEN refund_amount ~ '(hour|minute)' THEN 'hours and minutes'
            WHEN refund_amount IN ('No Refund','No Charge','No Credits') THEN refund_amount
            ELSE 'other' END AS shape, status, payment_type, count(*)
FROM bookings GROUP BY 1, 2, 3 ORDER BY 4 DESC;

-- 8.23 (kept in the private notes: counts the unpaid credit of section 5, money fault 4)

-- 8.24 Bookings with no lines, lessons with no address copy                       (scans booking_items once)
SELECT count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM booking_items i WHERE i.booking_id = b.id)) AS no_items,
       count(*) FILTER (WHERE lesson_package_id IS NULL AND NOT EXISTS
           (SELECT 1 FROM locations l WHERE l.locationable_type = 'Booking' AND l.locationable_id = b.id)) AS lesson_without_location
FROM bookings b;

-- 8.25 Booking lines by type, and lines whose slot no longer exists               (scans booking_items once)
SELECT i.bookable_type, count(*),
       count(*) FILTER (WHERE i.bookable_type = 'LessonSession' AND s.id IS NULL) AS slot_gone,
       count(*) FILTER (WHERE i.metadata IS NULL) AS no_snapshot,
       count(*) FILTER (WHERE i.bookable_type = 'LessonSession' AND i.duration_minutes NOT IN (60)) AS not_60_minutes
FROM booking_items i LEFT JOIN lesson_sessions s ON i.bookable_type = 'LessonSession' AND s.id = i.bookable_id
GROUP BY 1;

-- 8.26 Lesson lengths (minutes per lesson booking)                                 (scans booking_items once)
SELECT total_minutes, count(*) FROM (
  SELECT sum(i.duration_minutes) AS total_minutes FROM booking_items i
  JOIN bookings b ON b.id = i.booking_id WHERE b.lesson_package_id IS NULL GROUP BY b.id) x
GROUP BY 1 ORDER BY 2 DESC LIMIT 30;

-- 8.27 Wallets: how many, live or expired, and bad values
SELECT count(*) AS wallets,
       count(*) FILTER (WHERE expired_at > now()) AS live,
       count(*) FILTER (WHERE expired_at IS NULL) AS no_expiry,
       count(*) FILTER (WHERE available_credits IS NULL) AS null_balance,
       count(*) FILTER (WHERE available_credits < 0) AS negative,
       count(*) FILTER (WHERE available_credits > total_credits) AS more_than_total,
       count(*) FILTER (WHERE available_credits > 0 AND expired_at > now()) AS live_with_credit,
       count(*) FILTER (WHERE (available_credits * 60)::numeric % 30 <> 0) AS not_half_hour_steps,
       round(sum(available_credits) FILTER (WHERE expired_at > now())::numeric, 2) AS live_hours_total,
       min(expired_at)::date AS earliest_expiry, max(expired_at)::date AS latest_expiry
FROM wallets;

-- 8.28 More than one wallet for the same student and coach
SELECT n AS wallets_per_pair, count(*) FROM (SELECT count(*) AS n FROM wallets GROUP BY student_id, coach_id) x
GROUP BY 1 ORDER BY 1;

-- 8.29 Live credit whose coach is gone or hidden
SELECT count(*) AS wallets, round(sum(w.available_credits)::numeric, 2) AS hours
FROM wallets w JOIN coaches c ON c.id = w.coach_id JOIN users u ON u.id = c.user_id
WHERE w.expired_at > now() AND w.available_credits > 0
  AND (c.deleted_at IS NOT NULL OR c.hidden_from_search OR u.deleted_at IS NOT NULL OR u.deactivate_at IS NOT NULL);

-- 8.30 Credit already taken by open credit lessons (to add back per the rule in section 3)
SELECT count(DISTINCT b.id) AS open_credit_lessons, round(sum(i.credits)::numeric, 2) AS hours_taken,
       count(DISTINCT b.id) FILTER (WHERE NOT EXISTS (SELECT 1 FROM wallets w
              WHERE w.student_id = b.student_id AND w.coach_id = b.coach_id)) AS lessons_with_no_wallet
FROM bookings b JOIN booking_items i ON i.booking_id = b.id
WHERE b.payment_type = 'credit' AND b.deleted_at IS NULL
  AND b.status IN ('waiting_for_confirmation','upcoming','cancellation_pending');

-- 8.31 Packages on sale
SELECT status, (deleted_at IS NOT NULL) AS soft_deleted, count(*),
       count(*) FILTER (WHERE credits IS NULL OR credits <= 0) AS bad_hours,
       count(*) FILTER (WHERE credits < 2 OR credits > 100) AS outside_v2_range_2_to_100,
       min(credits) AS min_hours, max(credits) AS max_hours,
       count(*) FILTER (WHERE coalesce(discount_rate, 0) > 0) AS discounted
FROM lesson_packages GROUP BY 1, 2;

-- 8.32 Payment records by type and status, with totals in cents
--      The first rehearsal (17 Dec 2026) found a column here that v1 does not have, so the less
--      certain columns are read by name through to_jsonb, which gives NULL for a missing one, and
--      the second query lists the columns the table really has.
SELECT p.transaction_type, p.status, to_jsonb(p)->>'currency' AS currency, count(*),
       sum(p.amount) AS cents,
       count(*) FILTER (WHERE p.payment_intent_id IS NULL) AS no_intent,
       count(*) FILTER (WHERE to_jsonb(p)->>'charge_id' IS NULL) AS no_charge_id,
       count(*) FILTER (WHERE to_jsonb(p)->>'stripe_transfer_id' IS NOT NULL) AS has_transfer_id,
       min(p.created_at)::date AS first, max(p.created_at)::date AS last
FROM payment_transactions p GROUP BY 1, 2, 3 ORDER BY 1, 2;
SELECT string_agg(column_name, ' ' ORDER BY ordinal_position) AS columns
FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'payment_transactions';

-- 8.33 Money still owed to coaches, and charges with no transfer or refund yet
SELECT count(*) AS pending_transfers, sum(amount) AS cents
FROM payment_transactions WHERE transaction_type = 'transferred_to_coach' AND status = 'pending';
SELECT count(*) AS captured_without_child, sum(p.amount) AS cents FROM payment_transactions p
WHERE p.transaction_type = 'captured' AND p.status = 'succeeded'
  AND NOT EXISTS (SELECT 1 FROM payment_transactions c WHERE c.parent_transaction_id = p.id);

-- 8.34 Payment records pointing at nothing
SELECT count(*) FILTER (WHERE b.id IS NULL) AS booking_gone,
       count(*) FILTER (WHERE p.parent_transaction_id IS NOT NULL AND par.id IS NULL) AS parent_gone
FROM payment_transactions p
LEFT JOIN bookings b ON p.payable_type = 'Booking' AND b.id = p.payable_id
LEFT JOIN payment_transactions par ON par.id = p.parent_transaction_id;

-- 8.35 Open Stripe holds (to cancel and re-hold at cutover)
SELECT count(*), min(b.start_at) AS earliest, max(b.start_at) AS latest
FROM bookings b JOIN payment_transactions t ON t.payment_intent_id = b.payment_intent_id
WHERE t.status = 'requires_capture' AND b.status = 'upcoming' AND b.start_at > now();

-- 8.36 Saved cards
SELECT provider, active, is_default, count(*) AS cards, count(DISTINCT user_id) AS users,
       count(*) FILTER (WHERE expiry_month BETWEEN 1 AND 12 AND expiry_year >= 2000
                          AND make_date(expiry_year, expiry_month, 1) < date_trunc('month', now())) AS expired,
       count(*) FILTER (WHERE NOT (expiry_month BETWEEN 1 AND 12) OR expiry_year < 2000) AS odd_expiry
FROM payment_methods GROUP BY 1, 2, 3;
SELECT cards_per_user, count(*) FROM (SELECT count(*) AS cards_per_user FROM payment_methods WHERE active GROUP BY user_id) x GROUP BY 1 ORDER BY 1;
SELECT count(*) AS users_with_2plus_default FROM (SELECT 1 FROM payment_methods WHERE active AND is_default GROUP BY user_id HAVING count(*) > 1) x;

-- 8.37 Stripe links per user
SELECT count(*) AS rows, count(DISTINCT user_id) AS users,
       count(*) FILTER (WHERE customer_id IS NOT NULL) AS with_customer,
       count(*) FILTER (WHERE account_id IS NOT NULL) AS with_coach_account,
       count(*) FILTER (WHERE stripe_connected) AS connected,
       count(*) FILTER (WHERE payouts_enabled) AS payouts_enabled,
       count(*) FILTER (WHERE last_4 IS NOT NULL) AS with_old_card_fields
FROM stripe_credentials;
SELECT kyc_status, count(*) FROM stripe_credentials WHERE account_id IS NOT NULL GROUP BY 1;
SELECT 'customer' AS what, count(*) FROM (SELECT 1 FROM stripe_credentials WHERE customer_id IS NOT NULL GROUP BY customer_id HAVING count(*) > 1) x
UNION ALL SELECT 'account', count(*) FROM (SELECT 1 FROM stripe_credentials WHERE account_id IS NOT NULL GROUP BY account_id HAVING count(*) > 1) x;

-- 8.38 Cards with no Stripe customer on record, and students with open card lessons but no usable card
SELECT count(*) FROM payment_methods pm
WHERE NOT EXISTS (SELECT 1 FROM stripe_credentials sc WHERE sc.user_id = pm.user_id AND sc.customer_id IS NOT NULL);
SELECT count(DISTINCT s.user_id) FROM bookings b JOIN students s ON s.id = b.student_id
WHERE b.payment_type = 'card' AND b.status IN ('waiting_for_confirmation','upcoming') AND b.start_at > now()
  AND NOT EXISTS (SELECT 1 FROM payment_methods pm WHERE pm.user_id = s.user_id AND pm.active);

-- 8.39 Coaches with open lessons or live weekly lessons but no working Stripe account
--      (they are owed money through a route that is closing)
SELECT count(DISTINCT c.id) FROM coaches c
WHERE EXISTS (SELECT 1 FROM bookings b WHERE b.coach_id = c.id AND b.status = 'upcoming' AND b.start_at > now())
  AND NOT EXISTS (SELECT 1 FROM stripe_credentials sc WHERE sc.user_id = c.user_id AND sc.account_id IS NOT NULL AND sc.payouts_enabled);

-- 8.40 Availability: which mode, and how the stored hours are spread (checks the UTC reading)
SELECT same_time_everyday, buffer_time_minutes, count(*) FROM schedules GROUP BY 1, 2 ORDER BY 3 DESC;
SELECT weekday, extract(hour FROM start_time) AS utc_start_hour, count(*) FROM weekly_availabilities GROUP BY 1, 2 ORDER BY 1, 2;
SELECT count(*) AS coaches_without_schedule FROM coaches c WHERE NOT EXISTS (SELECT 1 FROM schedules s WHERE s.coach_id = c.id);
SELECT count(*) AS coaches_with_2plus_schedules FROM (SELECT 1 FROM schedules GROUP BY coach_id HAVING count(*) > 1) x;

-- 8.41 Blocked dates and special hours
SELECT unavailable,
       CASE WHEN time_zone ~ '^[A-Za-z_]+/[A-Za-z_]+$|^[+-][0-9]{2}:[0-9]{2}$|^UTC$' THEN time_zone ELSE 'other' END AS zone,
       count(*), count(*) FILTER (WHERE date >= current_date) AS in_future
FROM specific_date_availabilities GROUP BY 1, 2 ORDER BY 3 DESC;

-- 8.42 Calendar slots by status (uses no index; lesson_sessions may be the biggest table, run once)
SELECT status, (deleted_at IS NOT NULL) AS soft_deleted, count(*),
       count(*) FILTER (WHERE start_time > now()) AS in_future
FROM lesson_sessions GROUP BY 1, 2 ORDER BY 3 DESC;

-- 8.43 Chats: how many people per thread, and threads that include an admin
SELECT people, count(*) AS threads FROM (SELECT count(*) AS people FROM participants GROUP BY conversation_id) x GROUP BY 1 ORDER BY 1;
SELECT count(DISTINCT p.conversation_id) AS threads_with_admin
FROM participants p JOIN users_roles ur ON ur.user_id = p.user_id JOIN roles r ON r.id = ur.role_id WHERE r.name = 'admin';
SELECT count(*) AS coach_student_pairs_with_2plus_threads FROM (
  SELECT 1 FROM (SELECT conversation_id, min(user_id::text) AS a, max(user_id::text) AS b FROM participants
                 GROUP BY conversation_id HAVING count(*) = 2) t GROUP BY a, b HAVING count(*) > 1) x;

-- 8.44 Messages                                                                    (scans messages once)
SELECT count(*) AS messages, count(*) FILTER (WHERE coalesce(content,'') = '') AS no_text,
       count(*) FILTER (WHERE length(content) > 2000) AS over_v2_limit_of_2000,
       min(created_at)::date AS first, max(created_at)::date AS last,
       count(*) FILTER (WHERE created_at > now() - interval '2 years') AS within_2_years
FROM messages;

-- 8.45 Files: what kind, how many, how big
SELECT a.record_type, a.name, count(*) AS files, pg_size_pretty(sum(b.byte_size)) AS total_size,
       count(*) FILTER (WHERE b.metadata LIKE '%robohash%') AS auto_avatars
FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = a.blob_id GROUP BY 1, 2 ORDER BY sum(b.byte_size) DESC;
SELECT service_name, count(*), pg_size_pretty(sum(byte_size)) FROM active_storage_blobs GROUP BY 1;
SELECT count(*) AS blobs_not_attached FROM active_storage_blobs b
WHERE NOT EXISTS (SELECT 1 FROM active_storage_attachments a WHERE a.blob_id = b.id);
SELECT count(*) AS users_with_2plus_avatars FROM (SELECT 1 FROM active_storage_attachments
  WHERE record_type = 'User' AND name = 'avatar' GROUP BY record_id HAVING count(*) > 1) x;

-- 8.46 Reviews
SELECT reviewable_type, sourceable_type, rating, count(*) FROM reviews GROUP BY 1, 2, 3 ORDER BY 1, 2, 3;
SELECT count(*) AS reviews_of_missing_coach FROM reviews r
LEFT JOIN coaches c ON r.reviewable_type = 'Coach' AND c.id = r.reviewable_id WHERE c.id IS NULL;

-- 8.47 Favourites, penalty events, promo codes, hot slots
SELECT favoritable_type, count(*), count(DISTINCT user_id) AS users FROM favorites GROUP BY 1;
SELECT reason, count(*), count(*) FILTER (WHERE created_at > now() - interval '30 days') AS last_30_days FROM demerits GROUP BY 1;
SELECT active, (expires_at > now()) AS not_expired, count(*), sum(used_count) AS uses FROM promotions GROUP BY 1, 2;
SELECT count(*) AS promo_usage_rows FROM promotion_usages;
SELECT count(*) AS banners, count(*) FILTER (WHERE active) AS active FROM promotion_banners;
SELECT status, count(*), count(*) FILTER (WHERE expires_at > now()) AS still_open FROM hot_slots GROUP BY 1;

-- 8.48 Addresses
SELECT locationable_type, count(*), count(*) FILTER (WHERE latitude IS NULL OR longitude IS NULL) AS no_position,
       count(*) FILTER (WHERE coalesce(display_name,'') = '' AND coalesce(address,'') = '') AS no_text,
       count(*) FILTER (WHERE upper(coalesce(country_code,'SG')) <> 'SG') AS outside_sg
FROM locations GROUP BY 1;

-- 8.49 Tables expected to be empty or tiny
SELECT 'disputes' AS t, count(*) FROM disputes UNION ALL SELECT 'dispute_messages', count(*) FROM dispute_messages
UNION ALL SELECT 'dispute_actions', count(*) FROM dispute_actions
UNION ALL SELECT 'action_text_rich_texts', count(*) FROM action_text_rich_texts
UNION ALL SELECT 'active_storage_variant_records', count(*) FROM active_storage_variant_records
UNION ALL SELECT 'cancellation_requests_pending', count(*) FROM cancellation_requests WHERE status = 'pending'
UNION ALL SELECT 'categories', count(*) FROM categories UNION ALL SELECT 'experiences', count(*) FROM experiences
UNION ALL SELECT 'achievements', count(*) FROM achievements;
SELECT categorizable_type, count(*) FROM categorizations GROUP BY 1;

-- 8.50 Platform settings: the numbers only (fee, late-cancel hours, payout rhythm) and duplicate keys
SELECT key, value FROM platform_settings WHERE key IN ('commission_rate','platform_fee_percentage','late_policy','payout_schedule');
SELECT key, count(*) FROM platform_settings GROUP BY 1 HAVING count(*) > 1;

-- 8.51 Fee actually charged over time (did the rate change?)
SELECT tax_percentage, count(*), min(created_at)::date AS first, max(created_at)::date AS last
FROM bookings WHERE payment_type = 'card' GROUP BY 1 ORDER BY 3;

-- 8.52 Notifications and push tokens (size only)          (scans notifications once; may be a big table)
SELECT type, count(*) FROM notifications GROUP BY 1 ORDER BY 2 DESC;
SELECT platform, count(*), count(DISTINCT user_id) AS users FROM notification_tokens GROUP BY 1;

-- 8.53 Any status values the code does not know
SELECT 'bookings' AS t, status, count(*) FROM bookings WHERE status NOT IN
  ('booked','upcoming','refunded','completed','cancelled','cancellation_pending','waiting_for_confirmation')
  OR status IS NULL GROUP BY 2
UNION ALL SELECT 'payment_transactions', status, count(*) FROM payment_transactions WHERE status NOT IN
  ('requires_capture','pending','succeeded','failed','processed') OR status IS NULL GROUP BY 2
UNION ALL SELECT 'recurring_lessons', status, count(*) FROM recurring_lessons WHERE status NOT IN ('processing','cancelled') OR status IS NULL GROUP BY 2;

-- 8.54 Weekly bookings with no occurrence record (section 4, fault 4)
SELECT b.status, count(*) FROM bookings b
WHERE b.weekly_repeat AND b.lesson_package_id IS NULL
  AND NOT EXISTS (SELECT 1 FROM recurring_lesson_items i WHERE i.booking_id = b.id)
GROUP BY 1;

-- 8.55 (kept in the private notes: counts coach pay for uncharged lessons, section 5, money fault 4)

-- 8.56 Bookings flagged "waiting for refund", by status (section 5, money fault 3). The cancelled ones
--      are students who were probably charged and not refunded; check each in Stripe.
SELECT status, is_refund, count(*) FROM bookings WHERE wait_refund GROUP BY 1, 2;

-- 8.57 Weekly lessons v1 has stopped booking: still "live" but next_time is before today (section 4, fault 2)
SELECT count(*) AS stopped_in_v1, min(next_time)::date AS oldest
FROM recurring_lessons
WHERE status = 'processing' AND deleted_at IS NULL AND next_time < date_trunc('day', now());

-- 8.58 Live weekly lessons more than 3 weeks old with no week booked in the last 3 weeks
SELECT count(*) FROM recurring_lessons r
WHERE r.status = 'processing' AND r.deleted_at IS NULL AND r.created_at < now() - interval '21 days'
  AND NOT EXISTS (SELECT 1 FROM recurring_lesson_items i
                  WHERE i.recurring_lesson_id = r.id AND i.created_at > now() - interval '21 days');

-- 8.59 Students who pay by card but hold credit with the same coach (question 9.5):
--      open card lessons, then live weekly lessons whose first booking was by card
SELECT count(DISTINCT (b.student_id, b.coach_id)) AS pairs, count(DISTINCT b.id) AS open_card_lessons
FROM bookings b JOIN wallets w ON w.student_id = b.student_id AND w.coach_id = b.coach_id
WHERE b.payment_type = 'card' AND b.lesson_package_id IS NULL AND b.deleted_at IS NULL
  AND b.status IN ('waiting_for_confirmation','upcoming') AND b.start_at > now()
  AND w.available_credits > 0 AND w.expired_at > now();
SELECT count(*) AS card_weekly_lessons_with_credit FROM recurring_lessons r
JOIN wallets w ON w.student_id = r.student_id AND w.coach_id = r.coach_id
JOIN LATERAL (SELECT b.payment_type FROM recurring_lesson_items i JOIN bookings b ON b.id = i.booking_id
              WHERE i.recurring_lesson_id = r.id ORDER BY i.created_at LIMIT 1) f ON true
WHERE r.status = 'processing' AND r.deleted_at IS NULL AND f.payment_type = 'card'
  AND w.available_credits > 0 AND w.expired_at > now();
V1_COUNTS_SQL
}

if [ "${1:-}" = live ]; then
  use_live
  case "${2:-}" in
    setup) start_up; set_up_live ;;
    key) start_up; need_tools gpg; show_public_key ;;
    load) start_up; load_copy ;;
    import) start_up; run_live_import "${@:3}" ;;
    cards-list) start_up; keep_cards_list "${3:-}" ;;
    cards-lookup) start_up; look_up_cards ;;
    status) start_up; show_status ;;
    remove) start_up; remove_live_copy ;;
    *) halt "Use: $ME setup | key | load | import | cards-list | cards-lookup | status | remove. The steps are in docs/deploy/live.md. Nothing was done." ;;
  esac
  exit
fi

[ "$PROJECT" != hicoach-live ] || halt "The rehearsal never runs in the live project. For cutover night: bash rehearsal.sh live. Nothing was done."

case "${1:-}" in
  setup) start_up; set_up ;;
  key) start_up; need_tools gpg; show_public_key ;;
  load) start_up; load_copy ;;
  link) start_up; upload_link ;;
  site) start_up; deploy_site ;;
  open) start_up; open_site ;;
  import) start_up; run_import "${2:-}" ;;
  stop) start_up; switch_machine NEVER ;;
  start) start_up; switch_machine ALWAYS ;;
  status) start_up; show_status ;;
  counts) start_up; run_counts ;;
  destroy) start_up; destroy_everything ;;
  *)
    say "Use: bash rehearsal.sh setup | key | load | link | site | open | import | stop | start | status | counts | destroy"
    say "The steps are in docs/deploy/rehearsal.md."
    SAID=1
    exit 1
    ;;
esac
