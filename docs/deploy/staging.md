# Staging: the test backend and coach.hicoach.app

Written 7 Dec 2026. Decided the same day: the coach app is published at coach.hicoach.app on Firebase
Hosting, connected to a test backend with made-up data, for Joshua and testers only until cutover.

## What runs where

| Part | Where | Notes |
| --- | --- | --- |
| Coach app in the browser | Firebase Hosting, site `hicoach-coach` in the `hicoach-app` project, at coach.hicoach.app | Published by `.github/workflows/staging.yml` on every push to `main`; a pull request that changes the app gets a preview address when it has the label `preview` (add it on the pull request's page, under Labels; the address is in the run's summary) |
| Test backend | Cloud Run service `hicoach-backend-staging`, Singapore (`asia-southeast1`) | Switches off when idle, so the first tap after a quiet spell takes a few seconds. One copy at most, with the processor on the whole time it is awake, so timed jobs run on time (11 Dec 2026) |
| Test database | Cloud SQL for PostgreSQL, instance `hicoach-staging`, the smallest machine | Holds made-up data only: the sample week for daniel@example.sg. Takes up to 100 connections (set 11 Dec 2026; see below) |
| Keys and passwords | Secret Manager, names starting `staging-` | Made inside Google Cloud by the script below; nobody copies them anywhere |

When a file in `.github/workflows/` changes on `main`, an open pull request gets it with its next push, whatever that
push holds. **Re-run** starts the old checks again, with the old file (both tried 23 Dec 2026).

Cost, roughly: the smallest Cloud SQL machine is the only part that runs all the time, about US$10 a
month in Singapore (check Billing in the console after the first week). Artifact Registry and
Firebase Hosting stay within or close to their free allowances for a test server.

The test backend is billed for the time it is awake, not only while it answers the app (Decided,
Joshua, 11 Dec 2026), because timed jobs barely ran between requests. In Singapore that is
US$0.0000216 per vCPU-second and US$0.0000024 per GiB-second, about 9 US cents an hour for its
1 vCPU and 1 GiB; Google's free allowance each month (240,000 vCPU-seconds and 450,000 GiB-seconds)
covers roughly the first 60 hours ([Cloud Run pricing](https://cloud.google.com/run/pricing), read
11 Dec 2026). It still switches off after 15 idle minutes. Billed by request, as before, the same
hour cost about 13 US cents while the app was open, since an open app keeps asking.

The test database takes up to 100 connections, not the 25 the smallest machine starts with (Decided,
Joshua, 11 Dec 2026). After each release the old and new copies of the server run side by side for
a while, and after several merges close together three or four copies were alive at once. They
asked for more than 25 connections between them, and the database refused: on 10 Dec a new release
could not start for that reason. The limit was raised on the running database with
`gcloud sql instances patch hicoach-staging --database-flags=max_connections=100`, which restarts
it (about 35 seconds); the setup script below sets it from the start.

## One-time setup (Joshua, about 20 minutes)

The project needs billing turned on (Firebase calls this the Blaze plan), because Cloud Run and Cloud SQL
are paid services.

### 1. Run the script in Cloud Shell

Open console.cloud.google.com, pick the `hicoach-app` project, and click the Cloud Shell icon (a `>_`
at the top right). Paste the whole block and press Enter. It asks for one thing: the password you want
for the sample coach login, daniel@example.sg (it doesn't show while you type). Use a new password, not
one you use anywhere else. Creating the database takes about 10 minutes.

```sh
PROJECT=hicoach-app
REGION=asia-southeast1
REPO=HiCoach-Pte-Ltd/HiCoach-v2
NUM=$(gcloud projects describe $PROJECT --format='value(projectNumber)')
RUN_SA=hicoach-staging-run@$PROJECT.iam.gserviceaccount.com
DEPLOY_SA=github-staging-deploy@$PROJECT.iam.gserviceaccount.com
gcloud config set project $PROJECT

read -s -p "Password for the sample coach daniel@example.sg: " SAMPLE_PASSWORD; echo

gcloud services enable run.googleapis.com sqladmin.googleapis.com artifactregistry.googleapis.com \
  secretmanager.googleapis.com iamcredentials.googleapis.com

# where the backend's images are kept
gcloud artifacts repositories create hicoach --repository-format=docker --location=$REGION

# the test database: the smallest machine, 10 GB, growing if needed
gcloud sql instances create hicoach-staging --database-version=POSTGRES_17 --edition=ENTERPRISE \
  --tier=db-f1-micro --region=$REGION --storage-size=10 --storage-auto-increase \
  --database-flags=max_connections=100

# the keys, made here and kept in Secret Manager
add_secret() { printf %s "$2" | gcloud secrets create "$1" --data-file=- --replication-policy=automatic; }
add_secret staging-database-password "$(openssl rand -hex 24)"
add_secret staging-secret-key-base "$(openssl rand -hex 64)"
add_secret staging-devise-jwt-secret-key "$(openssl rand -hex 64)"
add_secret staging-ar-primary-key "$(openssl rand -hex 16)"
add_secret staging-ar-deterministic-key "$(openssl rand -hex 16)"
add_secret staging-ar-key-derivation-salt "$(openssl rand -hex 16)"
add_secret staging-sample-coach-password "$SAMPLE_PASSWORD"

# the database user gets the password kept above, so running this again never changes it
DB_PASSWORD=$(gcloud secrets versions access latest --secret=staging-database-password) && [ -n "$DB_PASSWORD" ] &&
  gcloud sql users create hicoach --instance=hicoach-staging --password="$DB_PASSWORD"
unset DB_PASSWORD SAMPLE_PASSWORD

# the account the test backend runs as: it may reach the database and read the staging keys
gcloud iam service-accounts create hicoach-staging-run --display-name="Staging backend"
gcloud projects add-iam-policy-binding $PROJECT --member="serviceAccount:$RUN_SA" \
  --role=roles/cloudsql.client --condition=None
for s in staging-database-password staging-secret-key-base staging-devise-jwt-secret-key \
  staging-ar-primary-key staging-ar-deterministic-key staging-ar-key-derivation-salt \
  staging-sample-coach-password; do
  gcloud secrets add-iam-policy-binding $s --member="serviceAccount:$RUN_SA" \
    --role=roles/secretmanager.secretAccessor
done

# the account GitHub deploys as: it may store images and deploy to Cloud Run, as the account above
gcloud iam service-accounts create github-staging-deploy --display-name="GitHub: staging deploy"
for role in roles/run.admin roles/artifactregistry.writer; do
  gcloud projects add-iam-policy-binding $PROJECT --member="serviceAccount:$DEPLOY_SA" --role=$role --condition=None
done
gcloud iam service-accounts add-iam-policy-binding $RUN_SA --member="serviceAccount:$DEPLOY_SA" \
  --role=roles/iam.serviceAccountUser
# GitHub's sign-in, already set up for the website, may use this account too (this repository only)
gcloud iam service-accounts add-iam-policy-binding $DEPLOY_SA --role=roles/iam.workloadIdentityUser \
  --member="principalSet://iam.googleapis.com/projects/$NUM/locations/global/workloadIdentityPools/github/attribute.repository/$REPO"

echo "Done. In GitHub, add the variable STAGING_DEPLOY_SERVICE_ACCOUNT = $DEPLOY_SA"
```

If a line fails with "already exists", that part was done before; the rest still runs. Running the block
again keeps every password and key as it was, including the sample coach's: a new one typed then is not
saved.

If the backend's log says `password authentication failed for user "hicoach"`, the database and the saved
password no longer match. (On 11 Dec an older version of this block was run a second time: it gave the
database a new password and could not save it, so the test backend was down until the saved one was put
back.) This puts the saved one back, in Cloud Shell:

```sh
P=$(gcloud secrets versions access latest --secret=staging-database-password --project=hicoach-app) && [ -n "$P" ] &&
  gcloud sql users set-password hicoach --instance=hicoach-staging --project=hicoach-app --password="$P"; unset P
```

### 2. Add the coach site in Firebase

1. Open console.firebase.google.com, pick `hicoach-app`, then **Hosting** in the menu.
2. Scroll to the bottom and click **Add another site**. Site ID: `hicoach-coach`. (If Firebase says the
   name is taken, tell Claude the one you picked; `mobile/firebase.json` has to match.)
3. Open the new site and click **Add custom domain**: `coach.hicoach.app`. Firebase shows one or two DNS
   records. Add them where hicoach.app's DNS is managed (the same place the website's records were
   added). Firebase checks them and issues the HTTPS certificate, which can take up to a day.

**An address of its own, before the live app takes coach.hicoach.app** (10 minutes; built 23 Dec 2026, not switched on). Do it in the week
before cutover night, and tell the testers the new address. Until the last step nothing changes.

1. Firebase → `hicoach-app` → **Hosting** → **Add another site**. Site ID: `hicoach-coach-test`, or another that is free. It costs nothing, and its
   address is `https://hicoach-coach-test.web.app`. No domain is needed.
2. In the bucket's paste in step 5 below, add the address to the list beside `https://coach.hicoach.app`, and paste it again. Photos can't be sent otherwise.
3. GitHub → **Settings → Secrets and variables → Actions → Variables**: name `STAGING_COACH_SITE`, value the site ID. Then **Actions → Staging → Run workflow**.

**What you should see:** the run's summary gives the new address, and it opens the test app. coach.hicoach.app keeps the last test version until the live app
is published there. **To undo it:** delete the variable and run the workflow again.

### 3. Tell GitHub, and start it

1. On github.com, open the HiCoach-v2 repository: **Settings → Secrets and variables → Actions →
   Variables → New repository variable**. Name: `STAGING_DEPLOY_SERVICE_ACCOUNT`. Value: the account the
   script printed (`github-staging-deploy@hicoach-app.iam.gserviceaccount.com`). It is not a secret.
2. Open **Actions → Staging → Run workflow** (on `main`). The first run takes about 15 minutes: it builds
   the backend, prepares the database, loads the sample week and publishes the coach app.

Then open coach.hicoach.app (or hicoach-coach.web.app until the certificate is ready) and sign in with
email as daniel@example.sg and the password you chose. For the student side, sign in as
lisa.moh@example.sg with the same password.

### 4. Sign-in on the student pages (when you want to test lesson links as a new student)

New students sign up with Google or Apple only. Each needs a client id for the web, which is not a
secret: it goes into GitHub variables, like step 3.

**Google (about 5 minutes)**

1. console.cloud.google.com, project `hicoach-app`: **APIs & Services → Credentials → Create credentials
   → OAuth client ID**. Type: **Web application**. Name: `HiCoach student pages (staging)`.
2. Under **Authorized JavaScript origins** add the test backend's address, as the Staging run's summary
   shows it (`https://hicoach-backend-staging-….asia-southeast1.run.app`). Leave redirect URIs empty.
3. Copy the client id (ends in `.apps.googleusercontent.com`). In GitHub add two variables:
   `STAGING_GOOGLE_WEB_CLIENT_ID` = that id, and `STAGING_GOOGLE_CLIENT_IDS` = that id plus the app's
   Android and iOS client ids, separated by commas (the app's sign-in needs those).

**Apple (about 10 minutes, at developer.apple.com)**

1. **Certificates, Identifiers & Profiles → Identifiers**: open the Services ID the Android app already
   uses for Sign in with Apple (or make one), and under **Sign in with Apple → Configure** add the test
   backend's domain (without `https://`) and the return URL `https://<test backend address>/auth/apple`.
2. In GitHub add `STAGING_APPLE_WEB_CLIENT_ID` = that Services ID, and `STAGING_APPLE_CLIENT_IDS` =
   `com.app.hiCoach,<the Services ID>`.

Then run **Actions → Staging → Run workflow**; the buttons appear on the link pages. If the run's summary
warns that links point at another address, add `STAGING_WEB_BASE_URL` with the address it names.

### 5. Photo and video uploads (when you want to test a coach adding them)

Coaches' photos and showcase videos are kept in a private Cloud Storage bucket. The app sends each
file straight to the bucket through a link the backend signs, which lasts 15 minutes; students see
them through links that last a few hours. Until this step is done, adding a photo or video says
"Uploads aren't working right now".

Open Cloud Shell as in step 1, paste this block and press Enter (about a minute):

```sh
PROJECT=hicoach-app
REGION=asia-southeast1
BUCKET=hicoach-staging-media
RUN_SA=hicoach-staging-run@$PROJECT.iam.gserviceaccount.com
gcloud config set project $PROJECT
gcloud services enable storage.googleapis.com iamcredentials.googleapis.com

# the bucket: private, in Singapore
gcloud storage buckets create gs://$BUCKET --location=$REGION   --uniform-bucket-level-access --public-access-prevention

# let the coach app in a browser, and the students' pages, send files to it and show them (the phone
# apps don't need this; Cloud Storage takes whole addresses only, so a pull request's preview site
# can't upload). The last address is the test backend's, WEB_BASE_URL in .github/workflows/staging.yml.
cat > /tmp/cors.json <<'JSON'
[{"origin": ["https://coach.hicoach.app", "https://hicoach-coach.web.app",
              "https://hicoach-backend-staging-139369729295.asia-southeast1.run.app"],
  "method": ["PUT", "GET"],
  "responseHeader": ["Content-Type", "x-goog-content-length-range", "x-goog-if-generation-match"],
  "maxAgeSeconds": 3600}]
JSON
gcloud storage buckets update gs://$BUCKET --cors-file=/tmp/cors.json

# the backend may read, write and delete files in it, and sign links as itself
gcloud storage buckets add-iam-policy-binding gs://$BUCKET   --member=serviceAccount:$RUN_SA --role=roles/storage.objectAdmin
gcloud iam service-accounts add-iam-policy-binding $RUN_SA   --member=serviceAccount:$RUN_SA --role=roles/iam.serviceAccountTokenCreator

echo "Done. In GitHub, add the variable STAGING_MEDIA_BUCKET = $BUCKET"
```

If it says the bucket name is taken, change `BUCKET=` to another name (for example
`hicoach-staging-media-2`) and paste it again. Then in GitHub add the variable `STAGING_MEDIA_BUCKET`
with the bucket's name, as in step 3, and run **Actions → Staging → Run workflow**.

**If the bucket was made before 21 Dec 2026**, paste the block below once: it adds
`x-goog-if-generation-match`, which an upload link that refuses to replace a file sends. Joshua did
this for the test site on 21 Dec 2026. Made before 11 Dec 2026, students' pages can't send files to it at all yet (photos and PDFs on
a disagreement). Open Cloud Shell and paste this once; change `BUCKET=` if yours has another name:

```sh
BUCKET=hicoach-staging-media
cat > /tmp/cors.json <<'JSON'
[{"origin": ["https://coach.hicoach.app", "https://hicoach-coach.web.app",
              "https://hicoach-backend-staging-139369729295.asia-southeast1.run.app"],
  "method": ["PUT", "GET"],
  "responseHeader": ["Content-Type", "x-goog-content-length-range", "x-goog-if-generation-match"],
  "maxAgeSeconds": 3600}]
JSON
gcloud storage buckets update gs://$BUCKET --cors-file=/tmp/cors.json
```

Production's bucket needs the same, with the website's address.

### 6. The OpenWeather key (no longer needed)

Not needed since 12 Dec 2026: the forecast on lesson cards comes from NEA, which needs no key, and the test backend no longer reads `OPENWEATHER_API_KEY`.
To delete the stored key, run `gcloud secrets delete staging-openweather-api-key --project hicoach-app` in Cloud Shell, then delete the key on OpenWeather's **My API keys** page.

### 7. Airwallex test keys (for adding a card on the student pages)

Until this is done, payments are off on the test site: lesson links are confirmed without a card.
These are **test** keys. They can only use Airwallex's test cards and can't move real money.

Get the keys:

1. Sign in to Airwallex's test environment (Airwallex calls it the sandbox). It is separate from
   HiCoach's real Airwallex account. If HiCoach has no sandbox account yet, create one yourself at
   `https://www.sandbox.airwallex.com/global/signup`; Airwallex says it is ready straight away.
2. In the sandbox, open **Account → Developer → API keys** (Airwallex's pages also call the first
   step **Settings**). Create a key if there is none, with one account and the six boxes in `joshua-steps.md`, U. You need two values: the **Client ID** and the
   **API key**.
3. Don't paste either into a chat, an email or the repository.

Store them in Google Cloud. Open Cloud Shell as in step 1, paste this block and press Enter. It asks
for each value, which doesn't show while you paste it:

```sh
PROJECT=hicoach-app
RUN_SA=hicoach-staging-run@$PROJECT.iam.gserviceaccount.com
gcloud config set project $PROJECT
unset AWX_ID AWX_KEY
read -r -s -p "Paste the sandbox Client ID and press Enter: " AWX_ID; echo
read -r -s -p "Paste the sandbox API key and press Enter: " AWX_KEY; echo

# the keys, kept in Secret Manager: made the first time, given a new version when they are already there
store() {
  if gcloud secrets describe "$1" >/dev/null 2>&1; then
    printf %s "$2" | gcloud secrets versions add "$1" --data-file=-
  else
    printf %s "$2" | gcloud secrets create "$1" --data-file=- --replication-policy=automatic
  fi
}
store staging-airwallex-client-id "$AWX_ID"
store staging-airwallex-api-key "$AWX_KEY"
unset AWX_ID AWX_KEY

# the test backend may read them
for s in staging-airwallex-client-id staging-airwallex-api-key; do
  gcloud secrets add-iam-policy-binding $s --member="serviceAccount:$RUN_SA" --role=roles/secretmanager.secretAccessor
done

echo "Done."
```

Then tell GitHub the keys are there: in the HiCoach-v2 repository, **Settings → Secrets and variables →
Actions → Variables → New repository variable**, name `STAGING_AIRWALLEX`, value `1`. It is not a
secret; it only says the keys exist. Run the "Staging" workflow again (or merge anything) and the test
backend starts with payments on.

Add the variable only after the block has run. With the variable set and no keys stored, the test
backend can't start.

HiCoach only takes cards issued in Singapore, but every one of Airwallex's test cards is issued
somewhere else. So the test site also takes test cards issued in the United States (the setting
`AIRWALLEX_TEST_CARD_COUNTRIES` in `.github/workflows/staging.yml`). The live site never does. To
see the refusal a student with an overseas card gets, add the test card `3569 5999 9909 7585`
(issued in Thailand).

To try it: open a lesson link as a student, choose **Add a card to confirm**, and use one of
[Airwallex's test cards](https://www.airwallex.com/docs/payments/test-and-go-live/test-card-numbers):
`4035 5010 0000 0008` is always accepted, and `4012 0003 0000 0088` asks for the bank's code first
(type `1234`). Any later expiry date and any 3 digits on the back work. Never type a real card on the
test site.

If a key ever leaks, or you make a new one in the sandbox (the old one stops working at once), paste the
block above again: it stores the new values as new versions. The test backend reads a key when it
starts, so it uses the new one from its next start: after it has been idle, or after the "Staging"
workflow runs (any merge to the backend runs it). The live app gets its own keys at cutover.

### 8. The Google Maps key (for picking a lesson's place)

Done by Joshua on 8 Dec 2026. Kept here in case it has to be done again.

A lesson's place is picked from Google's suggestions, so it has a map position (spec, "Lesson places
from Google Maps, 8 Dec 2026"). The backend asks Google; the app never holds a key. v2 has its own key,
"HiCoach v2 server". It is not the live app's key, "HiCoach Maps": that one sits inside an app people
download, and its limits are set for the phone apps, so it is left alone.

Open Cloud Shell as in step 1, paste this block and press Enter. It makes the key, lets it use only
place search (Places API) and travel distance (Routes API), and copies it straight into Secret Manager.
The key is never shown, so there is nothing to copy or paste:

```sh
PROJECT=hicoach-app
RUN_SA=hicoach-staging-run@$PROJECT.iam.gserviceaccount.com
gcloud config set project $PROJECT

# switch on the Google services the backend will ask: place search and travel distance
gcloud services enable apikeys.googleapis.com places.googleapis.com routes.googleapis.com

# a new key for v2's backend only, allowed to use just those two services
gcloud services api-keys create --key-id=hicoach-v2-server --display-name="HiCoach v2 server" \
  --api-target=service=places.googleapis.com --api-target=service=routes.googleapis.com \
  > /dev/null 2>&1 || echo "Could not create the key"

# copy the key straight into Secret Manager, without showing it
gcloud services api-keys get-key-string hicoach-v2-server --format="value(keyString)" | tr -d '\n' \
  | gcloud secrets create staging-google-maps-api-key --data-file=- --replication-policy=automatic

# the test backend may read it
gcloud secrets add-iam-policy-binding staging-google-maps-api-key \
  --member="serviceAccount:$RUN_SA" --role=roles/secretmanager.secretAccessor

# the check: this should list one version marked "enabled"
gcloud secrets versions list staging-google-maps-api-key
```

If the key ever leaks, open console.cloud.google.com, project `hicoach-app`: **APIs & Services →
Credentials**, open "HiCoach v2 server" and click **Regenerate key**. Then store the new one, typed in
Cloud Shell and not in a chat:
`gcloud services api-keys get-key-string hicoach-v2-server --format="value(keyString)" | tr -d '\n' | gcloud secrets versions add staging-google-maps-api-key --data-file=-`
and run **Actions → Staging → Run workflow** so the backend picks it up. The live app gets its own key
at cutover.

### 9. Airwallex's messages (so a change at Airwallex reaches HiCoach)

Do this after step 7. Until it is done everything still works; HiCoach just isn't told when
something changes on Airwallex's side, for example a hold a bank dropped early.

Tell Airwallex where to send its messages (Airwallex calls them webhooks):

1. In the Airwallex sandbox, open **Developer → Webhooks** and choose **New subscription**. If it asks for a name, type `HiCoach test backend`: the name is only a label for you, and HiCoach never reads it.
2. For the address, type the test backend's address (the Staging run's summary shows it) followed by
   `/webhooks/airwallex`, which today is `https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/webhooks/airwallex` (the address `.github/workflows/staging.yml` uses unless `STAGING_WEB_BASE_URL` is set).
3. Pick the newest API version offered.
4. Tick these events: under PaymentIntent, **requires_capture**, **requires_customer_action**,
   **succeeded** and **cancelled**; under PaymentConsent, **disabled**; under PaymentDispute (a
   student disputing a charge with their bank), every event; and under Transfer (a payout to a
   coach), every event.
5. Save. Airwallex then shows the subscription's **secret key**. Don't paste it into a chat, an
   email or the repository.

Store the secret in Google Cloud. Open Cloud Shell as in step 1, paste this block and press Enter:

```sh
(
PROJECT=hicoach-app
RUN_SA=hicoach-staging-run@$PROJECT.iam.gserviceaccount.com
gcloud config set project $PROJECT
unset AWX_HOOK
read -r -s -p "Paste the webhook secret key and press Enter: " AWX_HOOK; echo

# the secret, kept in Secret Manager
printf %s "$AWX_HOOK" | gcloud secrets create staging-airwallex-webhook-secret --data-file=- --replication-policy=automatic
unset AWX_HOOK

# the test backend may read it
gcloud secrets add-iam-policy-binding staging-airwallex-webhook-secret --member="serviceAccount:$RUN_SA" --role=roles/secretmanager.secretAccessor

echo "Done."
)
```

Then add a repository variable in GitHub as in step 7, name `STAGING_AIRWALLEX_WEBHOOK`, value `1`,
and run the "Staging" workflow again. Add the variable only after the block has run.

To try it: in the sandbox's webhook page, send a test event to the subscription. Airwallex signs a
test event with a different key, so the test backend answers it with 400; that still shows the
address is reached. A real hold on a lesson, made through a lesson link, is the full test.

### 10. Email (for the reminder and price emails students get)

Until this is done, the test site sends no email at all. HiCoach emails a student when a lesson, class
or package needs them (their bank wants to approve a payment, a payment didn't go through, it isn't paid
for) or their coach's price changes, and each of those ends with "I no longer want to receive reminders".

The mail is sent by Amazon SES, Amazon's service for sending email. Checked against Amazon's guides on
11 Dec 2026, but not tried yet, so a button may be worded a little differently.

**A. Tell Amazon the domain is yours (10 minutes, then a wait)**

1. Sign in at console.aws.amazon.com (a new AWS account needs a payment card). At the top right, choose the
   region **Asia Pacific (Singapore)**. Everything below belongs to one region, so check it says
   Singapore each time you come back.
2. Open **Amazon SES**. If it shows a "Get started" guide, leave it and use the menu on the left:
   **Configuration → Identities → Create identity**.
3. Choose **Domain** and type `hicoach.app`, without www. Leave everything else as it is, with "Use a custom
   MAIL FROM domain" not ticked, and choose **Create identity**.
4. On the page that opens, under **Authentication**, open **Publish DNS records**. Add the three **CNAME**
   records where hicoach.app's records are kept, the same place as the record for coach.hicoach.app:
   - Copy each name and value exactly, with its `_domainkey`.
   - Many places add `.hicoach.app` to the name by themselves. There, leave it off the end of the name, or
     it becomes `….hicoach.app.hicoach.app` and Amazon never finds it.
   - At Cloudflare, set each to "DNS only" (the grey cloud).
   - Only add. Don't change or delete the records already there: HiCoach's own @hicoach.app mail uses them.
5. Look for a record named `_dmarc`. If there is none, add one: type **TXT**, name `_dmarc`, value
   `v=DMARC1; p=none;`. It helps Gmail and others trust the mail. If there is one, leave it.
6. Wait until SES shows `hicoach.app` as **Verified**: often minutes, at most 72 hours.

**B. Let Amazon send to you, and ask to send to everyone**

1. **Identities → Create identity → Email address**: type your own address, then click the link Amazon
   emails you (it works for 24 hours). Until Amazon agrees to step 2, mail only reaches addresses verified
   this way, at most 200 a day. Anyone else testing needs theirs added too.
2. **Account dashboard → View Get set up page → Request production access**. Choose **Transactional**, website
   `https://hicoach.app`, and tick the acknowledgement. Amazon first answers within 96 hours. You can go on
   without waiting; the answer is only needed before real students get email.

**C. Get the mail login**

1. **SMTP settings → Create SMTP credentials**. If Amazon offers a choice, don't take **Mail Manager**, even
   though it says recommended: its login is for another mail server. Take the other one, which makes an
   **IAM user**.
2. Keep the suggested user name, choose **Create user**, then **Show** under the password. Keep this page open
   until part D is done: Amazon shows the password only once. The user name to use is the **SMTP user name**,
   20 capital letters and numbers, not the IAM user name.
3. Don't paste either into a chat, an email or the repository. If you download the file, delete it afterwards.

**D. Test it and store it**

Open Cloud Shell as in step 1, paste this whole block and press Enter. It asks for the two values (they
don't show while you paste them) and your own address from part B. It sends you a test email first, and
stores the values only if Amazon takes it. It is safe to run again, for example with a new password.

```sh
(
set -eo pipefail
PROJECT=hicoach-app
RUN_SA=hicoach-staging-run@$PROJECT.iam.gserviceaccount.com
SMTP_HOST=email-smtp.ap-southeast-1.amazonaws.com

read -r -s -p "Paste the SMTP user name and press Enter: " SMTP_USER; echo
read -r -s -p "Paste the SMTP password and press Enter: " SMTP_PASS; echo
read -r -p "Your own email address, verified at Amazon: " SEND_TO
SMTP_USER=${SMTP_USER//[[:space:]]/}; SMTP_PASS=${SMTP_PASS//[[:space:]]/}; SEND_TO=${SEND_TO//[[:space:]]/}
if ! [[ $SMTP_USER =~ ^[A-Z0-9]{20}$ ]]; then
  echo "STOPPED, nothing stored: the SMTP user name is 20 capital letters and numbers. See part C."; exit 1
fi

export SMTP_HOST SMTP_USER SMTP_PASS SEND_TO
python3 - <<'PY'
import os, smtplib, ssl, sys
from email.message import EmailMessage
mail = EmailMessage()
mail["From"], mail["To"] = "HiCoach <no-reply@hicoach.app>", os.environ["SEND_TO"]
mail["Subject"] = "HiCoach test email"
mail.set_content("Amazon SES works. HiCoach can send email.")
try:
    with smtplib.SMTP(os.environ["SMTP_HOST"], 587, timeout=30) as server:
        server.starttls(context=ssl.create_default_context())
        server.login(os.environ["SMTP_USER"], os.environ["SMTP_PASS"])
        server.send_message(mail)
except smtplib.SMTPAuthenticationError:
    sys.exit("STOPPED, nothing stored: Amazon refused the login. Check both values, and that they were made in Singapore.")
except Exception as error:
    sys.exit(f"STOPPED, nothing stored. Amazon said: {error}")
print("Amazon took the test email.")
PY

# kept in Secret Manager; run again, it adds a newer version. The test backend may read it.
keep() {
  gcloud secrets describe "$1" --project=$PROJECT > /dev/null 2>&1 ||
    gcloud secrets create "$1" --project=$PROJECT --replication-policy=automatic
  printf %s "$2" | gcloud secrets versions add "$1" --project=$PROJECT --data-file=-
  gcloud secrets add-iam-policy-binding "$1" --project=$PROJECT --member="serviceAccount:$RUN_SA" \
    --role=roles/secretmanager.secretAccessor > /dev/null
}
keep staging-smtp-address "$SMTP_HOST"
keep staging-smtp-username "$SMTP_USER"
keep staging-smtp-password "$SMTP_PASS"
echo "ALL STORED. Check your inbox, then do part E."
)
```

Go on only when it ends with "ALL STORED" and the test email is in your inbox (look in spam too). If it stops:

| It says | What to do |
| --- | --- |
| the SMTP user name is 20 capital letters… | The wrong name was pasted, or the login is a Mail Manager one. Part C again |
| Amazon refused the login | A value was cut short, or it was made in another region. Part C again, in Singapore |
| Email address is not verified | The message names the address. `no-reply@hicoach.app`: part A isn't finished. Yours: part B, step 1 |
| timed out | Try again. If it keeps happening, show Claude the message |

**E. Switch it on**

1. In the HiCoach-v2 repository: **Settings → Secrets and variables → Actions → Variables → New repository
   variable**, name `STAGING_EMAIL`, value `1`. Use the **Variables** tab, not Secrets. Add it only after "ALL
   STORED": with the variable set and nothing stored, the test backend can't be released.
2. **Actions → Staging → Run workflow**, and wait for it to turn green. If "Deploy the test backend" fails,
   delete the variable and run it again: the test site goes on as before, without email.
3. After running part D again later, run the Staging workflow again too. It reads the values only then.

What to expect on the test site:

- The sample students (addresses ending `@example.sg`) are never emailed. Those addresses are made up, and
  Amazon can stop an account that sends to too many addresses that don't exist.
- To get a real reminder yourself, sign in as a student with your own address, which needs step 4 first.
- Links in the emails open the test site, not hicoach.app, until v2 is live.

Production needs its own copies of the three values at cutover, and Amazon's yes from part B.

### 11. Google Calendar (so a coach can connect theirs)

Until this is done, the coach app doesn't show the Google Calendar row in Settings. Everything here is
in the Google Cloud console (`https://console.cloud.google.com`), signed in as the owner of the
`hicoach-app` project, with `hicoach-app` chosen at the top.

1. **Switch the Calendar API on.** Search the top bar for **Google Calendar API**, open it and press
   **Enable**.
2. **Check HiCoach's details.** Open **Google Auth Platform → Branding**. Check the app name is
   HiCoach, and that it has a logo, a support email, the home page `https://hicoach.app`, the privacy
   policy `https://hicoach.app/privacy`, the terms `https://hicoach.app/terms`, and `hicoach.app` under
   authorised domains. Save any change.
3. **Add the three calendar permissions.** Open **Data access → Add or remove scopes**. Under
   "Manually add scopes", paste these three lines, press **Add to table**, then **Update** and **Save**:

   ```
   https://www.googleapis.com/auth/calendar.calendarlist.readonly
   https://www.googleapis.com/auth/calendar.freebusy
   https://www.googleapis.com/auth/calendar.app.created
   ```

4. **Make the key.** Open **Clients → Create client**. Choose **Web application** and name it
   `HiCoach calendar (test)`. Under **Authorised redirect URIs**, add the test backend's address
   followed by `/calendar/google/return`:
   `https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/calendar/google/return`.
   Press **Create**. Google shows a **Client ID** and a **Client secret**: keep that window open for
   the next step, and don't paste either into a chat, an email or the repository.

Store them in Google Cloud. Open Cloud Shell as in step 1, paste this block and press Enter. It asks
for the two values, which don't show while you paste them:

```sh
(
PROJECT=hicoach-app
RUN_SA=hicoach-staging-run@$PROJECT.iam.gserviceaccount.com
read -r -s -p "Paste the Client ID and press Enter: " GCAL_ID; echo
read -r -s -p "Paste the Client secret and press Enter: " GCAL_SECRET; echo

# the key, kept in Secret Manager, for the test backend to read. Pasted again, the newer one counts
keep() {
  gcloud secrets describe "$1" --project $PROJECT > /dev/null 2>&1 ||
    gcloud secrets create "$1" --project $PROJECT --replication-policy=automatic
  gcloud secrets versions add "$1" --project $PROJECT --data-file=- &&
  gcloud secrets add-iam-policy-binding "$1" --project $PROJECT --member="serviceAccount:$RUN_SA" \
    --role=roles/secretmanager.secretAccessor > /dev/null
}
printf %s "$GCAL_ID" | keep staging-google-calendar-client-id &&
printf %s "$GCAL_SECRET" | keep staging-google-calendar-client-secret &&
echo "Done."
)
```

Then tell GitHub the key is there: in the HiCoach-v2 repository, **Settings → Secrets and variables →
Actions → Variables → New repository variable**, name `STAGING_GOOGLE_CALENDAR`, value `1`. Run the
"Staging" workflow again (or merge anything). Add the variable only after the block has run: with the
variable set and nothing stored, the test backend can't start.

To try it: in the coach app, open **Settings → Google Calendar**. Daniel starts as connected to a made-up account: press
**Disconnect**, then **Connect Google Calendar**.

**Before Google approves HiCoach**, Google shows a "Google hasn't verified this app" warning on its
page (choose **Advanced**, then **Go to HiCoach**). How many people can connect depends on
**Audience** in the Google Auth Platform:

- **In production** (likely, because Google sign-in already uses it): anyone can connect, but at most
  100 Google accounts in all, ever, before Google approves HiCoach. Keep testing to a few accounts.
- **Testing**: only the accounts listed there as test users, and each connection stops working after 7
  days (connect again).

**Asking Google to approve HiCoach:** `google-calendar-approval.md` has the text, the script for the video
and when to send it. This key is taken out of the project before that.

### 12. Push to phones (so the test backend's pushes reach Firebase)

Until this is done, the test backend sends no push: each one is recorded only, and the admin panel's
"Phone notices" on a coach's or student's page says "Recorded only". After it, the test backend sends
through Firebase Cloud Messaging, signed in as the account it already runs as (`hicoach-staging-run`).
No key is made, downloaded or copied. Firebase Cloud Messaging is free.

1. **Find the Firebase project's ID.** Open the Firebase console (`https://console.firebase.google.com`),
   signed in as the owner, and open the project the live HiCoach app uses. Press the gear next to
   **Project overview**, then **Project settings**. On the **General** tab, copy **Project ID** (lower
   case letters, digits and hyphens; not the project's name). It is not a secret.
2. **Run this in Cloud Shell.** Open Cloud Shell as in step 1, paste this block and press Enter. It asks
   for the Project ID.

```sh
RUN_SA=hicoach-staging-run@hicoach-app.iam.gserviceaccount.com
read -r -p "Paste the Firebase Project ID and press Enter: " FCM_PROJECT

# switch on Firebase Cloud Messaging's API in the Firebase project, and in the test backend's own
# project, whose account makes the calls (both free)
gcloud services enable fcm.googleapis.com --project "$FCM_PROJECT"
gcloud services enable fcm.googleapis.com --project hicoach-app

# the test backend may send push through that project, and do nothing else there
gcloud projects add-iam-policy-binding "$FCM_PROJECT" --member="serviceAccount:$RUN_SA" \
  --role=roles/firebasecloudmessaging.admin --condition=None

echo "Done. In GitHub, add the variable STAGING_FCM_PROJECT = $FCM_PROJECT"
```

   The role is the one the Google Cloud console calls "Firebase Cloud Messaging API Admin".

3. **Tell GitHub.** In the HiCoach-v2 repository, **Settings → Secrets and variables → Actions →
   Variables → New repository variable**, name `STAGING_FCM_PROJECT`, value the Project ID the block
   printed. Use the **Variables** tab, not Secrets. Run the "Staging" workflow again (or merge anything).

To check it without a phone: record a made-up phone for Lisa through `POST /api/v1/devices`, then have
Daniel ask Lisa to move a lesson. Lisa's page in the admin panel then shows the push under "Phone
notices" as **Failed**, with Firebase's answer (a made-up token is refused as unregistered or not
valid), and the phone is gone from her list. That proves the test backend reaches Firebase. **Failed**
with `403 PERMISSION_DENIED` and a message that the API "has not been used" or "is disabled" means an
API above isn't switched on; any other `403 PERMISSION_DENIED` means the role is missing. A real phone needs the Codemagic test build and the Firebase values in
`codemagic.yaml`.

At cutover the live backend's account gets the same role; that is part of the cutover plan.

### 13. Apple Pay (on the student pages in a browser)

Apple Pay works on a web address only after Airwallex has registered that address with Apple, which reads a
small file from it first. The file isn't a secret. The iPhone app needs its own set-up (a Merchant ID and a
certificate in Apple's developer account) and isn't part of this.

1. **Joshua: get the file (done 22 Dec 2026).** In the Airwallex sandbox (`https://www.sandbox.airwallex.com`),
   open **Payments → Settings → Payment methods → Apple Pay** and press **Add domain**. Press **Download** and
   send the file to Claude. Stop there: adding the domain fails until step 2 is done.
2. **Claude: put it up (done 22 Dec 2026).** Save it unchanged as `backend/config/apple_pay_domain_file` and merge. After the
   Staging run, `/.well-known/apple-developer-merchantid-domain-association` on the test backend answers with it.
3. **Joshua: register the address (done 22 Dec 2026).** Press **Add domain** again, type
   `hicoach-backend-staging-139369729295.asia-southeast1.run.app` (the page puts in the `https://`) and press
   **Add**. It then shows under **Web domains**.
4. **Claude: switch it on (done 22 Dec 2026).** Set `AIRWALLEX_APPLE_PAY` to `"1"` in `.github/workflows/staging.yml` and merge.
5. **Joshua: do step 3 on the account the test site uses.** The sandbox organisation has two accounts, and Apple Pay
   is set up on each one separately. The test site uses **HICOACH PTE. LTD.** (made 10 Dec 2026): Airwallex's record of
   a sample student there dates from 11 Dec. The address was first added to **Joshua Tan** (made 21 Dec), so Airwallex
   didn't offer Apple Pay to the test site and answered "you have not registered your web domain". API keys are listed
   for the whole organisation, so a matching Client ID doesn't say which account a key uses.
   1. Click the up and down arrows beside the company name, top left, and choose the **HICOACH PTE. LTD.** account. The
      lower part of the left menu must show that name, not Joshua Tan.
   2. In that lower part, open **Payments → Payment methods**. Activate **Apple Pay** if it isn't, then add the address
      as in step 3. The file is already on the test site.
   3. Claude then checks that Airwallex offers Apple Pay to the test site, before the try in step 6.
6. **Joshua: try it, on an iPhone with a Singapore card in its Wallet.** Airwallex tests Apple Pay with a real card
   and HiCoach's test keys; it doesn't support Apple's own test cards
   ([Airwallex's page](https://www.airwallex.com/docs/payments/test-and-go-live/test-card-numbers)). The test keys
   can't move real money, and Airwallex swaps the card for a test card. This and Google Pay (step 14) are the only
   exceptions to step 7's "Never type a real card on the test site": the card is picked in Apple Pay and never typed.
   1. In Safari, open `https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/account/card` and sign
      in as lisa.moh@example.sg.
   2. Press **Add a card** (**Use a different card** if Lisa has one). Press the Apple Pay button above the card
      boxes and approve it. The page then shows "Apple Pay (Visa ending ...)", or the card's own brand.
   3. Open `/daniel-reyes` on the same address. Choose **30 min** and a time less than 6 days away, and send the
      request. S$40 is held at once.
   4. In the Airwallex sandbox, open **Payments → Payment activity** and the newest payment, for S$40. It must be
      waiting to be captured (held), not paid.

The live site needs steps 1 to 5 again for `hicoach.app`, in the real Airwallex account, whose file may be a
different one. Airwallex's page also says the address must be in the business information it holds for HiCoach.

### 14. Google Pay (on the student pages in a browser)

On for the test site since 23 Dec 2026, when Joshua activated it. Joshua tried it that day: saving the card was S$0.00,
and the S$35.00 of a lesson 2 days away was held and not taken. Airwallex shows Google Pay only once it is switched on in
the account the site uses and the site's address is added there
([Airwallex's page](https://www.airwallex.com/docs/payments/payment-methods/global/google-paytm/web-checkout)). There is
no file to put up, unlike Apple Pay. The Android app is not part of this.

Airwallex's pages say what to switch on but show no pictures, and Claude can't sign in there, so a button may be named a
little differently from the names below. If one isn't there, send Claude a screenshot of the page.

1. **Joshua: switch Google Pay on in Airwallex's test system (5 minutes, on a computer).**
   1. Open `https://www.sandbox.airwallex.com` and sign in.
   2. Click the up and down arrows beside the company name, top left, and choose **HICOACH PTE. LTD.**, the account the
      test site uses. The lower part of the left menu must show that name, not Joshua Tan (step 13, item 5, says why).
   3. In that lower part, open **Payments → Payment methods** (Airwallex's own page calls it **Payments → Settings**).
   4. Find **Google Pay** and press **Activate** or **Enable**. If Airwallex shows Google's terms, read them and accept
      them.
   5. If Google Pay has a list of web domains, press **Add domain**, type
      `hicoach-backend-staging-139369729295.asia-southeast1.run.app` and press **Add**. If there is no list, skip this.
   6. Tell Claude "Google Pay is on in the sandbox", with a screenshot of the Google Pay row.
2. **Joshua: nothing in Google's own console.** Airwallex registers with Google for HiCoach, and its page says the
   Google Pay Business Console "is optional for web"
   ([Airwallex's page](https://www.airwallex.com/docs/payments/integration-options/web-checkout/save-and-reuse-payment-details)).
   Only if Airwallex asks for it, or Google's sheet says the merchant isn't registered on the live site:
   1. Open `https://pay.google.com/business/console` with the HiCoach Google account and fill in the business profile.
   2. Open **Google Pay API**, find **Integrate with your website** and press **Add website**.
   3. Type `hicoach.app`, choose **Gateway** as the integration type, and add the screenshots it lists (Claude makes
      them from the test site).
   4. Press **Save**, then **Submit for approval**. Google answers by email.
3. **Claude: switch it on.** Set `AIRWALLEX_GOOGLE_PAY` to `"1"` in `.github/workflows/staging.yml` and merge.
4. **Joshua: try it, in Chrome on a computer or an Android phone, with a Google account that has a card in Google Pay.**
   You pick a card in Google's sheet and never type one. The test keys can't move real money, and Airwallex swaps the
   card for a test card
   ([Airwallex's page](https://www.airwallex.com/docs/payments/test-and-go-live/test-card-numbers)).
   1. First, once: open `https://groups.google.com/g/googlepay-test-mode-stub-data`, signed in to the same Google account,
      and press **Join group**. Airwallex asks for this before any test and says many tries without it can block the
      account
      ([Airwallex's page](https://www.airwallex.com/docs/payments/payment-methods/global/google-paytm/web-checkout)).
   2. Open `https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/account/card` and sign in as
      lisa.moh@example.sg.
   3. Press **Add a card** (**Use a different card** if Lisa has one). The button above the card boxes must read "Pay
      with Google Pay". Press it, choose a Visa and approve it. In test mode Google's sheet can list Google's sample
      cards in place of your own: a sample Visa is fine. The page then shows "Google Pay (Visa ending ...)". If it says
      HiCoach only takes cards issued in Singapore, send Claude a screenshot.
   4. Only if the sheet lists your own cards, and one is from a bank outside Singapore and the United States: it should be
      greyed out. If it isn't, tell Claude, and don't choose it: Airwallex swaps it for an American test card, which the
      test site takes. The live site checks the card's own country and refuses it. With sample cards this can't be
      checked here.
   5. Open `/daniel-reyes` on the same address. Choose **30 min** and a time less than 6 days away, and send the
      request. S$40 is held at once.
   6. In the Airwallex sandbox, open **Payments → Payment activity** and the newest payment, for S$40. It must be
      waiting to be captured (held), not paid.

The live site needs step 1 again for `hicoach.app`, in the real Airwallex account at `https://www.airwallex.com/app`, and
`AIRWALLEX_GOOGLE_PAY=1` on the live backend after it.

### 15. PayNow (for packages, on the student pages)

On for the test site since 23 Dec 2026, when Joshua activated it. Item 3 is what to check before it goes on for the
live site. Tried that day in a browser, as Lisa, S$750 twice:

- The code shows, and runs out after 10 minutes. Airwallex's test system pays it by itself within about 14 seconds, with
  nobody scanning it, so every code opened there buys the package.
- Both were paid after the page or the code was closed. The next press found the first payment, gave the package once
  and opened no second code.
- Not tried: the page turning to "Your package is bought" while it stays open, a code that runs out or is cancelled
  while unpaid (the test system pays it first), and a refund.

1. **Joshua: activate it.** In the Airwallex sandbox, in the lower part for **HICOACH PTE. LTD.** (step 13, 5), open
   **Payments → Payment methods** and activate **PayNow**.
2. **Claude: switch it on for the test site.** Add `AIRWALLEX_PAYNOW: "1"` beside `AIRWALLEX_APPLE_PAY` in
   `.github/workflows/staging.yml`, and `|AIRWALLEX_PAYNOW=$AIRWALLEX_PAYNOW` in its `--set-env-vars`, and merge.
3. **Try it**, as Lisa on Daniel's package page. Check that:
   - the code shows after "Pay with PayNow", and paying it in the sandbox shows "Your package is bought";
   - closing the page after paying still gives the credit (Airwallex's message, or the hourly check);
   - "Not now" and then "Pay by card" while a code is open works. If the page says the last code is still open,
     Airwallex doesn't cancel an open PayNow code: note how long it takes until it does;
   - a code left until it runs out can be replaced with "Get a new code";
   - a refund of part of the payment goes through.

The live site needs step 1 again in the real Airwallex account, and `AIRWALLEX_PAYNOW=1` on the live backend after it.

## Afterwards

- Every merge to `main` that changes the backend or the app publishes again by itself.
- A merge that changes only the app publishes the coach app and leaves the test backend running, so nobody's page waits
  for a restart. After changing a GitHub variable or a stored secret, restart it by hand: **Actions → Staging → Run
  workflow**.
- The sample week is dated from the week it was loaded, so it goes stale. To start it again from this
  week: **Actions → Staging → Run workflow**, tick "Reload the sample week". Anything you changed while
  testing as daniel@example.sg is replaced.
- Lesson links open on the test backend's own address (`.../l/K7QM4-XP2RD`) until cutover. A student
  with an email-and-password account can sign in and confirm there now; new students need Google or
  Apple, below. Picking a time on a coach's booking page comes with slice 7.
- At cutover the coach app is published against the live backend instead; that is part of the cutover
  plan, not this page.
