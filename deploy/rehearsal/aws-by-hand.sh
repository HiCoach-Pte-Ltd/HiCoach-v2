#!/usr/bin/env bash
# =============================================================================
# The rehearsal copy of v1, the AWS side BY HAND: for Joshua in AWS CloudShell
# =============================================================================
# NOT RUN. Written 12 Dec 2026 without access to the AWS account. It passes "bash -n" and
# the shellcheck tool, and was tried against a stand-in for AWS and a made-up database on a
# developer machine. No command in it has been run on AWS.
#
# These are the AWS steps Joshua said on 12 Dec 2026 he would do himself from written steps
# (docs/migration/rehearsal-aws-steps.md, part 2). Part 1 of that page is the other way, where
# Claude does them with a limited login. That way waits for his confirmation.
#
#   bash aws-by-hand.sh look      read only: what is there, and whether this way can work
#   bash aws-by-hand.sh restore   make the temporary copy from the newest snapshot
#   bash aws-by-hand.sh dump      make the backup file, encrypt it, send it to Google Cloud
#   bash aws-by-hand.sh cleanup   delete the temporary copy and everything made for it
#   bash aws-by-hand.sh confirm   check the live database is as it was
#
# The live database is only ever read: its settings and its list of snapshots. Every command that
# creates, changes or deletes names "hicoach-rehearsal-temp" and nothing else, so it can't land on
# the live database. Restoring a snapshot always makes a new machine; AWS has no way to restore
# over an existing one.
#
# Different from Claude's way in one thing: the temporary copy gets a public address for about an
# hour, so that CloudShell can reach it. Its firewall lets in the one internet address this
# CloudShell uses. "dump" opens that way in and takes it back when it ends or stops. If CloudShell
# closes the session while dump runs, the way in stays until "cleanup", which deletes the firewall
# group and the copy. Other CloudShell users may share that address, so the firewall is not the
# lock. The locks are the new random password, which is never shown, and the encrypted connection,
# which checks that the other end is Amazon's database.
# =============================================================================
# The backticks inside the --query texts belong to the AWS query language, not to the shell.
# shellcheck disable=SC2016
set -euo pipefail

REGION=ap-southeast-1
TEMP=hicoach-rehearsal-temp
# Set once dump has read the upload line and is about to change the temporary copy.
DUMP_UNDER_WAY=0
LABEL=hicoach-rehearsal
FOLDER=$HOME/hicoach-rehearsal-temp
# Cloud SQL on the Google side runs this version. v1 must not be newer.
NEWEST_POSTGRES=17
# Above this the encrypted file may not fit in CloudShell's 1 GB of storage.
BIGGEST_DATABASE_MB=3000
export AWS_DEFAULT_REGION=$REGION AWS_PAGER=""

say() { printf '%s\n' "$*"; }
step() { printf '\n== %s\n' "$*"; }
halt() { printf '\nSTOPPED: %s\n' "$*" >&2; exit 1; }
have() { "$@" > /dev/null 2>&1; }

rds_text() { aws rds describe-db-instances --db-instance-identifier "$1" --query "$2" --output text; }
temp_exists() { have aws rds describe-db-instances --db-instance-identifier "$TEMP"; }

signed_in() {
  have aws sts get-caller-identity || halt "CloudShell isn't signed in to AWS. Close it and open it again from the AWS console."
  mkdir -p "$FOLDER"
  chmod 700 "$FOLDER"
}

live_name() {
  [ -s "$FOLDER/live-name" ] || halt "Run this first: bash aws-by-hand.sh look"
  local name
  name=$(cat "$FOLDER/live-name")
  [ "$name" != "$TEMP" ] || halt "The live database can't be the temporary copy. Tell Claude."
  printf '%s' "$name"
}

# A fingerprint of the live database's settings, without the two lines that change by themselves
# (the time of its newest backup, and its status while a nightly backup runs).
settings_fingerprint() {
  aws rds describe-db-instances --db-instance-identifier "$1" --output json | python3 -c '
import hashlib, json, sys
settings = json.load(sys.stdin)["DBInstances"][0]
for changing in ("LatestRestorableTime", "DBInstanceStatus"):
    settings.pop(changing, None)
print(hashlib.sha256(json.dumps(settings, sort_keys=True, default=str).encode()).hexdigest())'
}

default_network() {
  aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text
}

default_subnets() {
  aws ec2 describe-subnets --filters "Name=vpc-id,Values=$1" Name=default-for-az,Values=true \
    --query 'Subnets[].SubnetId' --output text
}

# Whether a subnet's traffic can leave to the internet: its own route table, or the network's main one.
subnet_is_public() {
  local gateway
  gateway=$(aws ec2 describe-route-tables --filters "Name=association.subnet-id,Values=$2" \
    --query 'RouteTables[0].Routes[?DestinationCidrBlock==`0.0.0.0/0`].GatewayId | [0]' --output text)
  if [ "$gateway" = "None" ] || [ -z "$gateway" ]; then
    gateway=$(aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$1" Name=association.main,Values=true \
      --query 'RouteTables[0].Routes[?DestinationCidrBlock==`0.0.0.0/0`].GatewayId | [0]' --output text)
  fi
  [[ $gateway == igw-* ]]
}

firewall_group() {
  aws ec2 describe-security-groups --filters "Name=group-name,Values=$TEMP" \
    --query 'SecurityGroups[0].GroupId' --output text
}

# The rules of the temporary firewall group that let traffic in.
way_in_rules() {
  aws ec2 describe-security-group-rules --filters "Name=group-id,Values=$1" \
    --query 'SecurityGroupRules[?!IsEgress].SecurityGroupRuleId' --output text
}

# ---- look: reads only -------------------------------------------------------

look() {
  signed_in
  rm -f "$FOLDER/live-name"
  step "Looking only. Nothing is created or changed"
  local names count live version major network subnets subnet snapshot free
  names=$(aws rds describe-db-instances \
    --query 'DBInstances[?Engine==`postgres` && !starts_with(DBInstanceIdentifier, `hicoach-rehearsal`)].DBInstanceIdentifier' \
    --output text)
  count=$(wc -w <<< "$names")
  if [ -n "${LIVE:-}" ]; then
    # The whole name must match: "hicoach" is not "hicoach-prod".
    tr -s '[:space:]' '\n' <<< "$names" | grep -qxF -- "$LIVE" || halt "There is no PostgreSQL database named as you typed in Singapore."
    live=$LIVE
  elif [ "$count" -eq 1 ]; then
    live=$names
  elif [ "$count" -eq 0 ]; then
    halt "No PostgreSQL database found in Singapore (ap-southeast-1). Is this the right AWS account? Tell Claude."
  else
    halt "There are $count PostgreSQL databases here. Tell Claude the number. Don't guess which is live."
  fi
  version=$(rds_text "$live" 'DBInstances[0].EngineVersion')
  major=${version%%.*}
  say "The live database: status $(rds_text "$live" 'DBInstances[0].DBInstanceStatus'), PostgreSQL $version,"
  say "  $(rds_text "$live" 'DBInstances[0].AllocatedStorage') GB of storage, machine size $(rds_text "$live" 'DBInstances[0].DBInstanceClass')."
  [ "$major" -le "$NEWEST_POSTGRES" ] ||
    halt "v1 runs PostgreSQL $major, newer than the $NEWEST_POSTGRES the Google side was made with. Tell Claude."

  snapshot=$(aws rds describe-db-snapshots --db-instance-identifier "$live" \
    --query 'reverse(sort_by(DBSnapshots[?Status==`available`], &SnapshotCreateTime))[0].[SnapshotCreateTime, SnapshotType]' \
    --output text)
  if [ -z "$snapshot" ] || [ "$snapshot" = "None" ]; then halt "The live database has no finished snapshot. Tell Claude."; fi
  say "Its newest snapshot (time in UTC, kind): $snapshot"

  network=$(default_network)
  [[ $network == vpc-* ]] || halt "This account has no default network in Singapore, so the by-hand way can't work here. Tell Claude."
  subnets=$(default_subnets "$network")
  [ "$(wc -w <<< "$subnets")" -ge 2 ] || halt "The default network has fewer than 2 default subnets. Tell Claude."
  for subnet in $subnets; do
    subnet_is_public "$network" "$subnet" || halt "A default subnet has no way out to the internet. Tell Claude."
  done
  [ "$(aws ec2 describe-vpc-attribute --vpc-id "$network" --attribute enableDnsHostnames \
    --query EnableDnsHostnames.Value --output text | tr '[:upper:]' '[:lower:]')" = "true" ] ||
    halt "The default network doesn't give machines names. Tell Claude."
  say "The default network can hold the temporary copy."

  free=$(df -Pm "$HOME" | awk 'NR == 2 { print $4 }')
  say "Free storage in CloudShell: $free MB."
  have command -v gpg || halt "This CloudShell has no gpg. Tell Claude."
  # Amazon Linux 2023's gnupg2-minimal refuses --trust-model, which dump uses (seen 17 Dec 2026 on the
  # helper machine; CloudShell runs the same system), so the full gnupg2 takes its place.
  if rpm -q gnupg2-minimal > /dev/null 2>&1; then
    sudo dnf swap -y gnupg2-minimal gnupg2-full > /dev/null ||
      halt "Couldn't install the full gpg (gnupg2-full). Tell Claude."
  fi
  # Kept only once every check above has passed. The other steps refuse to run without it.
  settings_fingerprint "$live" > "$FOLDER/live-before"
  printf '%s' "$live" > "$FOLDER/live-name"
  aws rds describe-db-instances --query 'length(DBInstances)' --output text > "$FOLDER/count-before"

  step "Numbers for Claude (no names, no addresses)"
  say "PostgreSQL version of v1: $version"
  say "Storage of v1: $(rds_text "$live" 'DBInstances[0].AllocatedStorage') GB"
  say "pg_dump here: $(pg_dump --version 2> /dev/null || echo none)"
  say "Free storage here: $free MB"
  say ""
  say "Look found nothing in the way. Next: bash aws-by-hand.sh restore"
}

# ---- restore: a new machine from the newest snapshot -------------------------

restore() {
  signed_in
  local live snapshot network subnets group
  local -a subnet_list=()
  live=$(live_name)
  temp_exists && halt "A temporary copy named $TEMP is there already. Go on with dump, or run cleanup first."
  rm -f "$FOLDER/cleanup-finished"
  step "Making the temporary copy $TEMP from the newest snapshot"
  snapshot=$(aws rds describe-db-snapshots --db-instance-identifier "$live" \
    --query 'reverse(sort_by(DBSnapshots[?Status==`available`], &SnapshotCreateTime))[0].DBSnapshotIdentifier' \
    --output text)
  if [ -z "$snapshot" ] || [ "$snapshot" = "None" ]; then halt "No finished snapshot found."; fi
  network=$(default_network)
  [[ $network == vpc-* ]] || halt "No default network. Run look again."
  subnets=$(default_subnets "$network")

  # A new firewall group with no way in yet. The dump step lets this CloudShell in, and only it.
  group=$(firewall_group)
  if [[ $group != sg-* ]]; then
    group=$(aws ec2 create-security-group --group-name "$TEMP" --vpc-id "$network" \
      --description "Temporary, for the rehearsal copy of the database. Safe to delete." \
      --tag-specifications "ResourceType=security-group,Tags=[{Key=Project,Value=$LABEL}]" \
      --query GroupId --output text)
  fi
  if ! have aws rds describe-db-subnet-groups --db-subnet-group-name "$TEMP"; then
    read -r -a subnet_list <<< "$subnets"
    aws rds create-db-subnet-group --db-subnet-group-name "$TEMP" \
      --db-subnet-group-description "Temporary, for the rehearsal copy. Safe to delete." \
      --subnet-ids "${subnet_list[@]}" --tags "Key=Project,Value=$LABEL" > /dev/null
  fi

  # No parameter group is named, so the copy gets PostgreSQL's plain settings and none of v1's own
  # (a timed job set up inside v1's database settings can't start in the copy). New labels are
  # given, so v1's labels are not copied onto it.
  aws rds restore-db-instance-from-db-snapshot --db-instance-identifier "$TEMP" \
    --db-snapshot-identifier "$snapshot" --db-instance-class db.t3.small --storage-type gp3 \
    --db-subnet-group-name "$TEMP" --vpc-security-group-ids "$group" --publicly-accessible \
    --no-multi-az --no-deletion-protection --no-auto-minor-version-upgrade \
    --tags "Key=Project,Value=$LABEL" > /dev/null
  say "AWS is building it. This takes 10 to 30 minutes. Keep this tab in front and press Enter now and then."
  # AWS's own "wait" gives up after 30 minutes with an error of its own. This asks every 30 seconds
  # for up to 45 minutes and ends with a plain line either way.
  local status tries=0
  while :; do
    status=$(rds_text "$TEMP" 'DBInstances[0].DBInstanceStatus' 2> /dev/null || echo unknown)
    case "$status" in
      available) break ;;
      failed | incompatible-* | inaccessible-* | storage-full)
        halt "AWS couldn't build the temporary copy (its status is '$status'). Run cleanup and tell Claude the status." ;;
    esac
    tries=$((tries + 1))
    [ "$tries" -lt 90 ] || halt "The temporary copy wasn't ready after 45 minutes (its status is '$status'). Run cleanup and tell Claude."
    [ $((tries % 10)) -ne 0 ] || say "Still building, $((tries / 2)) minutes so far..."
    sleep 30
  done
  say "The temporary copy is ready: $status."
  say "Next: get the upload line from Google Cloud Shell, then run: bash aws-by-hand.sh dump"
}

# ---- dump: the backup file, encrypted, sent to Google Cloud -------------------

# The line from Google Cloud Shell holds three things: the version of pg_restore there, the
# one-time upload link, and the public half of the encryption key.
read_ticket() {
  local ticket
  say "Paste the line from Google Cloud Shell that starts HICOACH1. and press Enter. It doesn't show."
  read -r -s ticket
  ticket=${ticket//[[:space:]]/}
  [[ $ticket == HICOACH1.* ]] ||
    halt "That isn't the line (it starts HICOACH1.). Nothing was changed. Run dump again and paste the line."
  # Decoded in memory. The line holds the signed upload address, which is never written to disk here.
  ticket=$(printf '%s' "${ticket#HICOACH1.}" | base64 -d 2> /dev/null | tr -d '\0') || ticket=""
  RESTORE_MAJOR=$(printf '%s\n' "$ticket" | sed -n 1p)
  UPLOAD_LINK=$(printf '%s\n' "$ticket" | sed -n 2p)
  if ! [[ $RESTORE_MAJOR =~ ^[0-9]+$ ]] || ! [[ $UPLOAD_LINK =~ ^https://[a-z0-9.-]+\.storage\.googleapis\.com/ ]]; then
    halt "The line didn't arrive whole. Nothing was changed. Copy all of it and run dump again."
  fi
  printf '%s\n' "$ticket" | sed -n '3,$p' > "$FOLDER/public-key.asc"
  unset ticket
  local check typed
  mkdir -p "$FOLDER/gpg"
  chmod 700 "$FOLDER/gpg"
  check=$(gpg --homedir "$FOLDER/gpg" --batch --with-colons --show-keys --fingerprint "$FOLDER/public-key.asc" 2> /dev/null |
    awk -F: '$1 == "fpr" { print $10; exit }') || check=""
  [ -n "$check" ] || halt "The key in the line can't be read. Nothing was changed. Copy all of it and run dump again."
  say "Key check: $check"
  read -r -p "Is that the same Key check Google Cloud Shell printed? Type yes or no: " typed
  [ "$typed" = "yes" ] || halt "The keys differ, so nothing was encrypted or sent. Run cleanup and tell Claude."
}

# pg_dump must be at least as new as v1's PostgreSQL and no newer than pg_restore on the Google side.
# A newer pg_dump reads an older database, so the one installed is the Google side's version (17 at
# most). Amazon Linux may not offer the tools of an old version such as 13 or 14 at all.
right_pg_dump() {
  local server_major=$1 have_major want=$RESTORE_MAJOR
  [ "$want" -le "$NEWEST_POSTGRES" ] || want=$NEWEST_POSTGRES
  [ "$want" -ge "$server_major" ] ||
    halt "v1 runs PostgreSQL $server_major and pg_restore in Google Cloud Shell is version $RESTORE_MAJOR, which is too old to read its backup. Tell Claude those two numbers."
  have_major=$(pg_dump --version 2> /dev/null | grep -oE '[0-9]+' | head -1 || true)
  if [ -z "$have_major" ] || [ "$have_major" -lt "$server_major" ] || [ "$have_major" -gt "$RESTORE_MAJOR" ]; then
    say "Installing the PostgreSQL $want tools in CloudShell (this asks nothing)..."
    sudo dnf install -y --allowerasing "postgresql$want" > /dev/null ||
      halt "Couldn't install the PostgreSQL $want tools. Tell Claude, with the pg_dump version from look."
    have_major=$(pg_dump --version | grep -oE '[0-9]+' | head -1)
  fi
  if [ "$have_major" -lt "$server_major" ] || [ "$have_major" -gt "$RESTORE_MAJOR" ]; then
    halt "pg_dump here is version $have_major; it must be from $server_major to $RESTORE_MAJOR. Tell Claude those three numbers."
  fi
}

# Runs when dump ends or stops: the files made here are removed. Once dump has got past the upload
# line, the way in on port 5432 is also taken back, and cleanup is always next, because the
# temporary copy is still there and still costs. Before that point dump has changed nothing, and
# the line that stopped it says what to do. It can't run if CloudShell closes the session:
# cleanup takes the way in back then.
close_way_in() {
  rm -f "$FOLDER/v1.dump.gpg" "$FOLDER/public-key.asc" "$FOLDER/ticket"
  [ "$DUMP_UNDER_WAY" = 1 ] || return 0
  local group rule left="?"
  group=$(firewall_group 2> /dev/null || true)
  if [[ $group == sg-* ]]; then
    for rule in $(way_in_rules "$group" 2> /dev/null || true); do
      aws ec2 revoke-security-group-ingress --group-id "$group" --security-group-rule-ids "$rule" > /dev/null 2>&1 || true
    done
    # Counted again afterwards, so the line below says what is true and not what was tried.
    left=$(aws ec2 describe-security-group-rules --filters "Name=group-id,Values=$group" \
      --query 'length(SecurityGroupRules[?!IsEgress])' --output text 2> /dev/null || echo "?")
  fi
  say ""
  if [ "$left" = "0" ]; then
    say "The way in to the temporary copy is closed again."
  else
    say "Couldn't check that the way in to the temporary copy is closed. Cleanup deletes it: run it now."
  fi
  say "Next: bash aws-by-hand.sh cleanup"
}

dump() {
  signed_in
  live_name > /dev/null
  temp_exists || halt "There is no temporary copy. Run: bash aws-by-hand.sh restore"
  [ "$(rds_text "$TEMP" 'DBInstances[0].DBInstanceStatus')" = "available" ] ||
    halt "The temporary copy isn't ready yet. Wait 5 minutes and try again."
  local version address group host port user database size_mb file started pending tries rule
  version=$(rds_text "$TEMP" 'DBInstances[0].EngineVersion')
  trap close_way_in EXIT
  read_ticket
  DUMP_UNDER_WAY=1
  right_pg_dump "${version%%.*}"

  step "Giving the temporary copy a new password of its own"
  # Made here, kept in this window's memory, never shown. It changes nothing on the live database,
  # whose password is not known here and not needed.
  PGPASSWORD=$(openssl rand -hex 24)
  export PGPASSWORD
  aws rds modify-db-instance --db-instance-identifier "$TEMP" --master-user-password "$PGPASSWORD" \
    --backup-retention-period 0 --apply-immediately > /dev/null
  tries=0
  while :; do
    sleep 20
    pending=$(rds_text "$TEMP" 'DBInstances[0].PendingModifiedValues.MasterUserPassword')
    if [ "$pending" = "None" ] && [ "$(rds_text "$TEMP" 'DBInstances[0].DBInstanceStatus')" = "available" ]; then break; fi
    tries=$((tries + 1))
    [ "$tries" -lt 60 ] || halt "The new password didn't take in 20 minutes. Nothing was copied. Run cleanup and tell Claude."
  done

  # The firewall lets in the one address this CloudShell uses. Others may share that address, so
  # the password and the checked, encrypted connection below are what keep the copy shut.
  step "Opening the way in for the address this CloudShell uses"
  group=$(firewall_group)
  [[ $group == sg-* ]] || halt "The temporary firewall group is missing. Run cleanup, then restore."
  address=$(curl --fail --silent --show-error https://checkip.amazonaws.com | tr -d '[:space:]')
  [[ $address =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || halt "Couldn't read this CloudShell's address."
  for rule in $(way_in_rules "$group"); do
    aws ec2 revoke-security-group-ingress --group-id "$group" --security-group-rule-ids "$rule" > /dev/null
  done
  aws ec2 authorize-security-group-ingress --group-id "$group" --protocol tcp --port 5432 \
    --cidr "$address/32" > /dev/null

  host=$(rds_text "$TEMP" 'DBInstances[0].Endpoint.Address')
  port=$(rds_text "$TEMP" 'DBInstances[0].Endpoint.Port')
  user=$(rds_text "$TEMP" 'DBInstances[0].MasterUsername')
  # The connection is encrypted, and the copy must prove it is an Amazon database.
  curl --fail --silent --show-error https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem \
    -o "$FOLDER/amazon-ca.pem"
  export PGHOST=$host PGPORT=$port PGUSER=$user PGSSLMODE=verify-full PGSSLROOTCERT=$FOLDER/amazon-ca.pem PGCONNECT_TIMEOUT=15
  tries=0
  until have psql -d postgres -Atc 'select 1'; do
    tries=$((tries + 1))
    [ "$tries" -lt 20 ] || halt "Can't reach the temporary copy after 5 minutes of trying. Nothing was copied. Run cleanup and tell Claude."
    sleep 15
  done
  database=$(psql -d postgres -Atc "select datname from pg_database where not datistemplate and datname not in ('postgres', 'rdsadmin')")
  [ "$(wc -w <<< "$database")" -eq 1 ] ||
    halt "Expected one database in the copy and found $(wc -w <<< "$database"). Nothing was copied. Run cleanup and tell Claude the number."
  size_mb=$(psql -d "$database" -Atc 'select pg_database_size(current_database()) / 1048576')
  [ "$size_mb" -le "$BIGGEST_DATABASE_MB" ] ||
    halt "The database is $size_mb MB, too big to do by hand in CloudShell. Run cleanup and tell Claude the number."

  step "Making the backup file and encrypting it (the database is $size_mb MB)"
  # pg_dump only reads. Each table is read under the lightest lock there is, and this is a copy.
  # The file is encrypted as it is written: only the locked form ever touches CloudShell's disk.
  file=$FOLDER/v1.dump.gpg
  started=$SECONDS
  pg_dump --format=custom --no-owner --no-acl --dbname="$database" |
    gpg --homedir "$FOLDER/gpg" --batch --yes --trust-model always --compress-algo none \
      --recipient-file "$FOLDER/public-key.asc" --encrypt --output "$file" ||
    halt "Making the backup file failed, so nothing was sent. Run cleanup and tell Claude."
  local seconds=$((SECONDS - started))
  unset PGPASSWORD

  step "Sending the encrypted file straight to the private bucket on Google Cloud"
  curl --fail --silent --show-error --proto '=https' --tlsv1.2 --upload-file "$file" \
    -H "content-type: application/octet-stream" -H "x-goog-if-generation-match: 0" "$UPLOAD_LINK" > /dev/null ||
    halt "The upload failed. No file from this run was saved on Google Cloud. Run cleanup and tell Claude. To try again afterwards, start from restore."

  step "Sent. Numbers for Claude (no names, no addresses)"
  say "PostgreSQL version of v1: $version"
  say "pg_dump used: $(pg_dump --version)"
  say "Database size: $size_mb MB"
  say "Encrypted file: $(stat -c %s "$file") bytes"
  say "pg_dump took: $((seconds / 60)) min $((seconds % 60)) s"
}

# ---- cleanup and confirm ----------------------------------------------------

cleanup() {
  signed_in
  live_name > /dev/null
  step "Deleting the temporary copy $TEMP and what was made for it. Nothing else"
  if temp_exists; then
    # No last snapshot is kept of the copy, and its own backups go with it. The live database's
    # snapshots and backups are not named here and are not touched.
    aws rds delete-db-instance --db-instance-identifier "$TEMP" --skip-final-snapshot \
      --delete-automated-backups > /dev/null 2>&1 || true
    say "AWS is deleting it. This takes 5 to 10 minutes. Keep this tab in front and press Enter now and then."
    local waited=0
    while temp_exists; do
      waited=$((waited + 1))
      [ "$waited" -lt 60 ] || halt "The temporary copy is still being deleted after 30 minutes. Run cleanup again in 10 minutes."
      sleep 30
    done
  fi
  have aws rds describe-db-subnet-groups --db-subnet-group-name "$TEMP" &&
    aws rds delete-db-subnet-group --db-subnet-group-name "$TEMP"
  local group tries=0
  group=$(firewall_group)
  if [[ $group == sg-* ]]; then
    # AWS lets go of the group a little after the machine is gone.
    until have aws ec2 delete-security-group --group-id "$group"; do
      tries=$((tries + 1))
      [ "$tries" -lt 20 ] || halt "The firewall group $TEMP couldn't be deleted yet. Run cleanup again in 10 minutes."
      sleep 30
    done
  fi
  rm -rf "$FOLDER/v1.dump.gpg" "$FOLDER/public-key.asc" "$FOLDER/ticket" "$FOLDER/amazon-ca.pem" "$FOLDER/gpg"

  step "Checking nothing temporary is left"
  temp_exists && halt "The temporary copy is still there. Run cleanup again."
  # Every backup and snapshot in Singapore is listed and the copy's are picked out by name. Asking
  # AWS for the deleted copy's by name can answer "not found", which would read as one being left.
  local left
  left=$(aws rds describe-db-instance-automated-backups \
    --query "length(DBInstanceAutomatedBackups[?DBInstanceIdentifier==\`$TEMP\`])" --output text) ||
    halt "Couldn't list the backups to check none is left. Run cleanup again."
  [ "$left" = "0" ] || halt "A backup of the temporary copy is left ($left). Tell Claude."
  left=$(aws rds describe-db-snapshots \
    --query "length(DBSnapshots[?DBInstanceIdentifier==\`$TEMP\`])" --output text) ||
    halt "Couldn't list the snapshots to check none is left. Run cleanup again."
  [ "$left" = "0" ] || halt "A snapshot of the temporary copy is left ($left). Tell Claude."
  [[ $(firewall_group) != sg-* ]] || halt "The firewall group is still there. Run cleanup again."
  # Confirm refuses to run without this, so it can't say "nothing is left" after a cleanup that stopped.
  : > "$FOLDER/cleanup-finished"
  say "Gone: the temporary copy, its backups, its subnet group, its firewall group, and the files here."
  say "Next: bash aws-by-hand.sh confirm"
}

confirm() {
  signed_in
  local live status
  live=$(live_name)
  [ -s "$FOLDER/live-before" ] || halt "Run look first."
  [ -e "$FOLDER/cleanup-finished" ] || halt "Cleanup hasn't finished. Run: bash aws-by-hand.sh cleanup"
  step "Checking the live database is as it was"
  status=$(rds_text "$live" 'DBInstances[0].DBInstanceStatus')
  say "Status now: $status"
  [ "$(settings_fingerprint "$live")" = "$(cat "$FOLDER/live-before")" ] ||
    halt "The live database's settings differ from when look ran. That may be someone else's change. Tell Claude now."
  [ "$(aws rds describe-db-instances --query 'length(DBInstances)' --output text)" = "$(cat "$FOLDER/count-before")" ] ||
    halt "The number of databases differs from when look ran. Run cleanup again, then tell Claude."
  [ "$status" = "available" ] || [ "$status" = "backing-up" ] ||
    halt "The live database's status is '$status'. Tell Claude now."
  rm -rf "$FOLDER"
  say "The live database's settings are exactly as they were, and nothing temporary is left."
}

case "${1:-}" in
  look) look ;;
  restore) restore ;;
  dump) dump ;;
  cleanup) cleanup ;;
  confirm) confirm ;;
  *)
    say "Use: bash aws-by-hand.sh look | restore | dump | cleanup | confirm"
    say "The steps are in docs/migration/rehearsal-aws-steps.md, part 2."
    exit 1
    ;;
esac
