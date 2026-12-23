#!/usr/bin/env bash
# Tries six things on Airwallex's test site, with the test server's own code and test keys, and prints what came out
# (docs/deploy/joshua-steps.md, C2). Run it in Google's Cloud Shell: bash airwallex-checks.sh
# It never reaches the live site: every name below is the test server's. It makes one Cloud Run job, runs it and takes it
# away. The keys go from Secret Manager to that job, and are never on this screen.
set -euo pipefail

PROJECT=hicoach-app
REGION=asia-southeast1
SERVICE=hicoach-backend-staging
JOB=hicoach-staging-airwallex-checks
CLOUD_SQL=$PROJECT:$REGION:hicoach-staging

echo "Finding the test server's version ..."
IMAGE=$(gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" --format 'value(spec.template.spec.containers[0].image)')

take_away() { gcloud run jobs delete "$JOB" --project "$PROJECT" --region "$REGION" --quiet > /dev/null 2>&1 || true; }
trap take_away EXIT

echo "Running the checks, about 2 minutes ..."
gcloud run jobs deploy "$JOB" --project "$PROJECT" --region "$REGION" --image "$IMAGE" --command ./bin/rails --args airwallex:checks \
  --service-account "hicoach-staging-run@$PROJECT.iam.gserviceaccount.com" --set-cloudsql-instances "$CLOUD_SQL" \
  --max-retries 0 --task-timeout 10m --memory 1Gi --set-env-vars "HICOACH_STAGING=1,DATABASE_HOST=/cloudsql/$CLOUD_SQL" \
  --set-secrets "HICOACH_DATABASE_PASSWORD=staging-database-password:latest,SECRET_KEY_BASE=staging-secret-key-base:latest,DEVISE_JWT_SECRET_KEY=staging-devise-jwt-secret-key:latest,ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=staging-ar-primary-key:latest,ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=staging-ar-deterministic-key:latest,ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=staging-ar-key-derivation-salt:latest,AIRWALLEX_CLIENT_ID=staging-airwallex-client-id:latest,AIRWALLEX_API_KEY=staging-airwallex-api-key:latest" \
  --quiet > /dev/null 2>&1 || { echo "The job couldn't be made. Tell Claude."; exit 1; }
RUN=$(gcloud run jobs execute "$JOB" --project "$PROJECT" --region "$REGION" --wait --format 'value(metadata.name)' 2> /dev/null || true)
[ -n "$RUN" ] || RUN=$(gcloud run jobs executions list --job "$JOB" --project "$PROJECT" --region "$REGION" --limit 1 --format 'value(metadata.name)')

# What it said reaches Google's log some seconds after it ends.
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
  SAID=$(gcloud logging read "resource.type=\"cloud_run_job\" AND labels.\"run.googleapis.com/execution_name\"=\"$RUN\"" \
    --project "$PROJECT" --order=asc --limit 500 --format 'value(textPayload)' 2> /dev/null || true)
  if grep -qE '^ *(All [0-9] are right|Not right yet|Not run)' <<< "$SAID"; then
    echo
    # Its own lines only: the server's start-up says things too.
    grep -E '^ *([0-9]\. |Should come|Came out|Not |right$|tell Claude|For Claude|All [0-9])' <<< "$SAID"
    exit 0
  fi
  sleep "${PAUSE:-10}"
done
echo "It ended without an answer. Send Claude this line and the last lines below."
tail -n 5 <<< "$SAID"
exit 1
