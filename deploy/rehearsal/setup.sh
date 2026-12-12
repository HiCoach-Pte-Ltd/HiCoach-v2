#!/usr/bin/env bash
# =============================================================================
# The rehearsal copy of v1 on Google Cloud: set-up, loading a copy, and clean-up
# =============================================================================
# Written 12 Dec 2026 without access to the Google Cloud project. "setup" was run for real by Joshua
# that day and finished. "load", "link", "site", "stop", "start" and "destroy" have NOT been run for
# real: they pass "bash -n" and the shellcheck tool, and the key pair, decrypt, convert and count
# steps were tried on a made-up database on a developer machine.
#
# For Joshua, in Google Cloud Shell (steps in docs/deploy/rehearsal.md):
#   bash rehearsal.sh setup     make everything, once (about 25 minutes; it is billed)
#   bash rehearsal.sh key       show the public half of the encryption key again
#   bash rehearsal.sh load      check, open and load an encrypted copy of v1 into the database v1_copy
#   bash rehearsal.sh link      by hand only: make the one-time upload link for the AWS steps
#   bash rehearsal.sh site      put the test site's newest code on the rehearsal site
#   bash rehearsal.sh stop      switch the database machine off between rehearsals
#   bash rehearsal.sh start     switch it on again
#   bash rehearsal.sh status    what exists, and the numbers Claude asks for
#   bash rehearsal.sh destroy   delete everything, after cutover (asks for a typed word)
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
# Not built yet (next pull requests): the GitHub button "Run the rehearsal import" and deploying
# this site from GitHub. Replacing every email and phone number is built into the import itself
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
RUN_SA=$RUN_SA_NAME@$PROJECT.iam.gserviceaccount.com
UPLOAD_SA=$UPLOAD_SA_NAME@$PROJECT.iam.gserviceaccount.com
KEY_NAME="HiCoach rehearsal copy"

SECRETS=(rehearsal-copy-private-key rehearsal-copy-public-key rehearsal-v1-reader-password
  rehearsal-v1-database-url rehearsal-v2-database-password rehearsal-secret-key-base
  rehearsal-devise-jwt-secret-key rehearsal-ar-primary-key rehearsal-ar-deterministic-key
  rehearsal-ar-key-derivation-salt)
# The ones the rehearsal site reads. It gets no other.
SITE_SECRETS=(rehearsal-v2-database-password rehearsal-secret-key-base rehearsal-devise-jwt-secret-key
  rehearsal-ar-primary-key rehearsal-ar-deterministic-key rehearsal-ar-key-derivation-salt)

BUCKET=""
WORK=""
PARTS=()
# 1 while Cloud SQL is reading the decrypted file: it must not be deleted under it.
IMPORTING=0

say() { printf '%s\n' "$*"; }
step() { printf '\n== %s\n' "$*"; }
halt() { printf '\nSTOPPED: %s\n' "$*" >&2; exit 1; }
have() { "$@" > /dev/null 2>&1; }

# A folder in memory for the key while it is used. It is wiped when the script ends, however it ends.
work_folder() {
  [ -n "$WORK" ] && return
  if [ -d /dev/shm ]; then WORK=$(mktemp -d /dev/shm/hicoach-rehearsal.XXXXXX); else WORK=$(mktemp -d); fi
  chmod 700 "$WORK"
}

tidy() {
  if [ -n "$WORK" ] && [ -d "$WORK" ]; then
    gpgconf --homedir "$WORK/gpg" --kill gpg-agent > /dev/null 2>&1 || true
    rm -rf "$WORK"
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
  BUCKET=hicoach-rehearsal-$number
}

need_tools() {
  local tool
  for tool in "$@"; do
    have command -v "$tool" || halt "This Cloud Shell has no '$tool'. Tell Claude, with the output of: bash rehearsal.sh status"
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
  if secret_exists rehearsal-copy-private-key && secret_exists rehearsal-copy-public-key; then
    say "The key pair is there already. It is not changed."
    return 0
  fi
  secret_exists rehearsal-copy-private-key &&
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
  [ -n "$print" ] || halt "Couldn't make the encryption key. Tell Claude, with the output of: bash rehearsal.sh status"
  gpg --homedir "$WORK/gpg" --batch --quiet --pinentry-mode loopback --passphrase '' \
    --quick-add-key "$print" cv25519 encr never 2> /dev/null
  gpg --homedir "$WORK/gpg" --batch --with-colons --list-keys 2> /dev/null | grep -q '^sub:' ||
    halt "Couldn't make the encrypting half of the key. Tell Claude, with the output of: bash rehearsal.sh status"
  gpg --homedir "$WORK/gpg" --batch --armor --pinentry-mode loopback --passphrase '' \
    --export-secret-keys | keep_new_secret rehearsal-copy-private-key
  gpg --homedir "$WORK/gpg" --batch --armor --export | keep_new_secret rehearsal-copy-public-key
  gpgconf --homedir "$WORK/gpg" --kill gpg-agent > /dev/null 2>&1 || true
  rm -rf "$WORK/gpg"
}

key_check() {
  work_folder
  mkdir -p "$WORK/look"
  chmod 700 "$WORK/look"
  read_secret rehearsal-copy-public-key |
    gpg --homedir "$WORK/look" --batch --with-colons --show-keys --fingerprint 2> /dev/null |
    awk -F: '$1 == "fpr" { print $10; exit }'
}

show_public_key() {
  say ""
  say "The public half of the encryption key. It is not a secret: it can only lock a file."
  say "Copy everything from the BEGIN line to the END line and paste it to Claude."
  say ""
  read_secret rehearsal-copy-public-key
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
  instance_exists || halt "The database machine isn't there. Run: bash rehearsal.sh setup"
  if [ "$(instance_field state)" != "RUNNABLE" ] || [ "$(instance_field settings.activationPolicy)" != "ALWAYS" ]; then
    halt "The database machine is switched off. Run: bash rehearsal.sh start"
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

  # Cloud SQL's own account may read the bucket, so it can load a file from it.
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
  step "The database $V1_DATABASE and the two logins"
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
  random_secret rehearsal-v1-reader-password 24
  random_secret rehearsal-v2-database-password 24

  # Each login gets the password kept above, so running this again never changes it.
  local password address
  password=$(read_secret rehearsal-v1-reader-password) || password=""
  [ -n "$password" ] || halt "Couldn't read the import's password from Secret Manager."
  gcloud sql users set-password "$V1_ROLE" --instance="$INSTANCE" --project "$PROJECT" \
    --password="$password" > /dev/null 2>&1 ||
    halt "Couldn't give $V1_ROLE its password. It can't sign in until that works. Tell Claude."
  # Where the import will find the copy. Stored whole because the import reads one setting,
  # V1_DATABASE_URL. Stored again only when the machine's address has changed.
  address=$(private_address)
  if ! secret_exists rehearsal-v1-database-url; then
    printf 'postgres://%s:%s@%s/%s' "$V1_ROLE" "$password" "$address" "$V1_DATABASE" |
      keep_new_secret rehearsal-v1-database-url
  elif ! read_secret rehearsal-v1-database-url | grep -q "@$address/"; then
    printf 'postgres://%s:%s@%s/%s' "$V1_ROLE" "$password" "$address" "$V1_DATABASE" |
      gcloud secrets versions add rehearsal-v1-database-url --project "$PROJECT" --data-file=- > /dev/null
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
  # PLACEHOLDER (next pull request, "Run the rehearsal import"): the account that runs the import
  # is given rehearsal-v1-database-url there. The rehearsal site itself never gets it. Whatever
  # runs the import must carry the site's HICOACH_REHEARSAL_DATABASE too, and takes the keep list
  # (V1_KEEP_EMAILS) from a secret of its own, never from this script or the repository.
}

# The rehearsal site: the same image the test site runs, with almost every setting left out.
#   --no-allow-unauthenticated   only a Google account with the right on this service gets in
#   --vpc-egress all-traffic     everything it sends goes into the private network, which has no
#                                way out to the internet. It reaches the database and nothing else:
#                                no mail server, no Airwallex, no Google, no weather.
#   no SOLID_QUEUE_IN_PUMA       no timed jobs and no job workers (backend/config/puma.rb)
#   no HICOACH_STAGING           the sample week can't be loaded into it
#   no SMTP_*, AIRWALLEX_*, GOOGLE_CALENDAR_*, GOOGLE_MAPS_API_KEY,
#   DATA_GOV_SG_API_KEY, MEDIA_BUCKET, GOOGLE_*/APPLE_* client ids, WEB_BASE_URL, CORS_ORIGINS
#   HICOACH_REHEARSAL_DATABASE   the name of its own database. It is how the import knows this is
#                                the rehearsal, where every contact is replaced. No other site has it.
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
  address=$(private_address)
  urls="DATABASE_URL=postgres://$V2_ROLE@$address/$V2_DATABASE"
  urls="$urls|CACHE_DATABASE_URL=postgres://$V2_ROLE@$address/${V2_DATABASE}_cache"
  urls="$urls|QUEUE_DATABASE_URL=postgres://$V2_ROLE@$address/${V2_DATABASE}_queue"
  urls="$urls|CABLE_DATABASE_URL=postgres://$V2_ROLE@$address/${V2_DATABASE}_cable"
  urls="$urls|HICOACH_REHEARSAL_DATABASE=$V2_DATABASE"
  gcloud run deploy "$SERVICE" --project "$PROJECT" --region "$REGION" \
    --image "$image" --args=./bin/rails,server --service-account "$RUN_SA" \
    --network "$NETWORK" --subnet "$SUBNET" --vpc-egress all-traffic \
    --no-allow-unauthenticated --min-instances 0 --max-instances 1 --memory 1Gi --cpu 1 \
    --set-env-vars "^|^$urls" \
    --set-secrets "HICOACH_DATABASE_PASSWORD=rehearsal-v2-database-password:latest,SECRET_KEY_BASE=rehearsal-secret-key-base:latest,DEVISE_JWT_SECRET_KEY=rehearsal-devise-jwt-secret-key:latest,ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=rehearsal-ar-primary-key:latest,ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=rehearsal-ar-deterministic-key:latest,ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=rehearsal-ar-key-derivation-salt:latest" \
    --quiet
  local me
  me=$(gcloud config get-value account 2> /dev/null)
  gcloud run services add-iam-policy-binding "$SERVICE" --project "$PROJECT" --region "$REGION" \
    --member="user:$me" --role=roles/run.invoker > /dev/null
  # PLACEHOLDER (next pull request): deploying this site from GitHub.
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
  if [ "$IMPORTING" = 1 ]; then
    printf '\nThe opened file was left in the private bucket because Cloud SQL may still be reading it.\nRun load again in 10 minutes: it deletes that file once Cloud SQL has finished.\n' >&2
  else
    gcloud storage rm "gs://$BUCKET/decrypted/v1.sql.gz" --quiet > /dev/null 2>&1 || true
  fi
  tidy
}

load_copy() {
  need_tools gpg curl gzip awk sha256sum python3
  need_restore
  need_running
  secret_exists rehearsal-copy-private-key || halt "There is no key pair yet. Run: bash rehearsal.sh setup"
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
  say "If the file was uploaded by hand with an upload link: just press Enter."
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
  read_secret rehearsal-copy-private-key | gpg --homedir "$WORK/gpg" --batch --quiet --import 2> /dev/null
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

  step "Loading it into $V1_DATABASE (the copy from the last rehearsal is replaced)"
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
  secret_exists rehearsal-copy-public-key || halt "There is no key pair yet. Run: bash rehearsal.sh setup"
  local encrypted="gs://$BUCKET/incoming/v1.dump.gpg" url restore_major
  # The AWS side must not use a pg_dump newer than the pg_restore here, so it is told the version.
  restore_major=$(pg_restore_major)
  # The link only works while no file is there. An upload that already arrived is only removed
  # when asked.
  local there typed
  there=$(object_size "$encrypted" || true)
  if [ -n "$there" ]; then
    say "An encrypted file from an earlier upload is already in the bucket ($there bytes)."
    say "To load it, stop here and run: bash rehearsal.sh load"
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
  printf 'HICOACH1.%s\n' "$(printf '%s\n%s\n%s\n' "$restore_major" "$url" "$(read_secret rehearsal-copy-public-key)" | base64 -w0)"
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
    say "Rehearsal site $SERVICE: made"
  else
    say "Rehearsal site $SERVICE: not made"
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
  gcloud sql instances patch "$INSTANCE" --project "$PROJECT" --activation-policy="$1" --quiet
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

case "${1:-}" in
  setup) start_up; set_up ;;
  key) start_up; need_tools gpg; show_public_key ;;
  load) start_up; load_copy ;;
  link) start_up; upload_link ;;
  site) start_up; deploy_site ;;
  stop) start_up; switch_machine NEVER ;;
  start) start_up; switch_machine ALWAYS ;;
  status) start_up; show_status ;;
  destroy) start_up; destroy_everything ;;
  *)
    say "Use: bash rehearsal.sh setup | key | load | link | site | stop | start | status | destroy"
    say "The steps are in docs/deploy/rehearsal.md."
    exit 1
    ;;
esac
