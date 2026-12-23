# The live server: what it is, how it is made, how it is watched

**A draft (23 Dec 2026). Nothing here exists yet, and nothing here has been run.** Claude wrote it from the test site's
set-up (`staging.md`), its workflow, the `Dockerfile` and the code, without signing in to Google Cloud. Every
`gcloud` command and option below was looked up in Google's own command-line tool, so the names are right; that
Google accepts them together is not checked. Lines marked **(not checked)** come from memory or from a page Claude couldn't open.

`cutover.md` is the night itself. `joshua-steps.md`, O, is the stores. This page is the server both of them lean on.
What comes before and after it is in one table: `joshua-steps.md`, "The order, from today to the week after the move".

Never paste a password or a key into a chat, an email or the repository. The repository is public: anyone can read this page.

## In short

- The live server is a second, separate set of the same parts as the test site, in Singapore, in a Google Cloud
  project of its own, `hicoach-live`.
- It costs roughly US$130 to US$200 a month to start with. Google's Singapore price for the database couldn't be read.
- It runs exactly the code the test site runs. You start each release by hand and approve it.
- It is built and switched on **before** the stores review the app, with only the two reviewers' sign-ins on it.
  On cutover night it is emptied, then v1's data goes in ("How it can be both full and empty", below).
- Your own time is about 3 hours, in ten steps, plus the night. The steps don't have to be on one day:

  | Step | Your time | Who else it waits on |
  |---|---|---|
  | 1. Project and database | 20 minutes, mostly waiting | Nobody. **Costs start here** |
  | 2. Keys, bucket and accounts | 20 minutes | Airwallex, if the real account isn't approved yet |
  | 3. Google and Apple sign-in, Google Calendar | 20 minutes | Google's approval of the calendar takes days. The rest goes on without it |
  | 4. GitHub | 10 minutes | Claude, for the pull request that adds the workflow |
  | 5. Front door | 20 minutes | The certificate, up to an hour after the GoDaddy records |
  | 6. First release | 15 minutes | Nobody |
  | 7. hicoach.app moves | 10 minutes | The certificate from step 5 |
  | 8. Jobs, reviewers, wallets | 20 minutes | Airwallex, for Apple Pay and Google Pay on hicoach.app. Amazon, if your email account there is still limited to test addresses |
  | 9. Watching | 15 minutes | Nobody |
  | 10. A test restore | 30 minutes, mostly waiting | Nobody |

- Something started and not wanted after all: "Taking it away again" has one paste for everything.
- What Claude still has to build before the night is in "Not built yet".
- The eight questions below need your answer first.

## Questions for Joshua

1. **A project of its own, `hicoach-live`?** Recommended: yes ("Why a project of its own").
2. **A load balancer, about US$18 a month, so hicoach.app can serve both the website and the student pages?** Recommended: yes. The other
   way is to put the student pages on an address of their own, which you decided against ("not `student.hicoach.app/home`").
3. **One database machine, or a second one that takes over by itself if the first fails?** The second doubles the database's cost, about
   US$50 more a month. Without it, a failed machine means the site is down until Google restarts it. Recommended: one to start, two once coaches
   depend on it daily.
4. **Is about US$130 to US$200 a month right, with an alert at US$250?**
5. **Who gets the alerts, besides you?** Recommended: one more person who can call you.
6. **hicoach.app moves before the stores' reviews, so a stranger could join early and be deleted on the night. Is that all right?**
   Recommended: yes, with the check that counts them first. No page links there until the night.
7. **Real card payments on during the stores' reviews?** Recommended: yes, so the reviewers see the app people will get. Nobody but them has a sign-in
   with lessons.
8. **Backups reach back 14 days, but to an exact second only for the last 7**, the most this kind of database allows. `docs/data-retention.md`
   says "14 days (point-in-time recovery inside that)". Is that all right? Recommended: yes. All 14 days to the second needs Google's
   dearer edition.

## What is made

| Part | What it is | Size to start with | US$ a month |
|---|---|---|---|
| Web server | Cloud Run service `hicoach-live-web`: the app's API, the student pages, the admin panel | 1 processor and 1 GB each; 1 always on, up to 4 when busy | 13 when quiet, up to 70 for one that is busy all day; the extra ones only while they run |
| Jobs worker | Cloud Run worker pool `hicoach-live-jobs`: charges, holds, payouts, notices, calendars | 1, always on, 1 processor and 2 GB | 36 |
| Database | Cloud SQL `hicoach-live`, PostgreSQL 17 | 1 processor of its own, 3.75 GB of memory, 20 GB of disk that grows by itself | 53 at Google's Iowa price. **Singapore: not checked**, and dearer |
| Backups | Daily, kept 14 days, and a way back to any second of the last 7 days | | Under 10 (a guess: it grows with the data) |
| Front door | A Google load balancer with one fixed address and one certificate | 2 rules | 18, plus about 2 US cents for each GB |
| Files | Cloud Storage bucket `hicoach-live-media`: photos, videos, chat files | | 2 US cents for each GB kept, 12 for each GB looked at |
| Keys | Secret Manager | 15 to 20 | About 1 |
| Watching | Uptime checks, alerts and logs | | 0, inside Google's free amounts |
| Email | Amazon SES, already set up for the test site | | Not checked |
| Push | Firebase, already set up | | 0 |

Where the prices come from: Google's pages for
[Cloud Run](https://cloud.google.com/run/pricing), [Cloud SQL](https://cloud.google.com/sql/pricing),
[load balancing](https://cloud.google.com/vpc/network-pricing), [storage](https://cloud.google.com/storage/pricing),
[Secret Manager](https://cloud.google.com/secret-manager/pricing) and
[monitoring](https://cloud.google.com/stackdriver/pricing), read on 23 Dec 2026, for a month of 730 hours, before the free
amounts. The pages show Claude one price and not Singapore's own. For Cloud Run, Singapore was about 20% more on 11 Dec
(`staging.md`). To see the exact figure: `https://cloud.google.com/products/calculator`, region **Singapore**.
A chat kept open counts as a request that never ends, so long open chats keep a web server at its busy price instead of its
quiet one. That is a reading of Google's price page, not measured.

### Why a project of its own

The test site is in the project `hicoach-app`. The live server goes in a new one, `hicoach-live`, because:

- the test site's account may reach **every** database in its project (`roles/cloudsql.client`), and GitHub's test deploy
  may change every Cloud Run service in it. In a separate project neither can touch live data by mistake;
- the bill, the logs and the alerts are the live site's only;
- it costs nothing extra: Google charges for the parts, not for the project.

These stay in `hicoach-app`, because the store apps and Google's approval are tied to it: Firebase (push, the website,
coach.hicoach.app), the Google sign-in clients and the Google Calendar client.

### Why a load balancer

One address, hicoach.app, has to serve two things: the website (Firebase Hosting) and the student pages (the server),
including each coach's own page such as hicoach.app/daniel-reyes. `website/README.md` planned to let Firebase pass the
student pages on. Reading the code, that would break them:

- Firebase passes on only one cookie, named `__session`. The student pages keep the sign-in in another, so nobody
  could stay signed in. The count of visitors for a coach's Stats has a second one, which would be lost.
- Firebase gives up on a request after 60 seconds, and an open chat is one long request. Whether it carries
  live connections at all isn't checked. Nor is whether it can pass pages on to Singapore: no page Claude could read lists it.
- The server would see Firebase's address for every visitor. The limits on sign-in tries count by address.

The load balancer passes everything through unchanged. The website stays on Firebase and is published as today.

| Address | Goes to | Changes when |
|---|---|---|
| `api.hicoach.app` | The server: the phone apps, coach.hicoach.app, Airwallex's messages | Step 5, new address |
| `admin.hicoach.app` | The server: the admin panel | Step 5, new address |
| `hicoach.app`, the website's own pages (`/`, `/about`, `/roadmap`, `/investors`, `/support`, `/privacy`, `/terms`, `/get`, `/sign-in`), its pictures and styles, and the two files that let links open the app | Firebase, as today | Step 7 |
| `hicoach.app`, everything else: `/explore`, `/home`, `/account`, lesson and package links, chats, coaches' own pages | The server | Step 7 |
| `www.hicoach.app` | Sends people to `hicoach.app` | Step 7 |
| `coach.hicoach.app` | Firebase. Today it is the test site's app | After the go on the night (`cutover.md`, step 10) |

A new page on the website has to be added to the load balancer's list as well (step 5), or the server answers "not found".

## What must differ from the test site

| | Test site | Live |
|---|---|---|
| Sample people | Daniel, Lisa and the others | None. `HICOACH_STAGING` and `SAMPLE_COACH_PASSWORD` are never set, and without the first the sample week refuses to load |
| The rehearsal's replacing of emails and phone numbers | The rehearsal site only | None. `HICOACH_REHEARSAL_DATABASE` and `V1_KEEP_EMAILS` are never set: with the first set, the import would replace every real person's email address |
| "Test" banner | There isn't one in the code | Nothing to remove. Crash reports are marked "production" by themselves |
| Payments | Airwallex's sandbox, and test cards from the US | The real account: `AIRWALLEX_LIVE=1`. `AIRWALLEX_TEST_CARD_COUNTRIES` is not set (and is ignored with the live keys) |
| When nobody uses it | Switches off | One web server always on, and the jobs worker always on |
| Web servers | 1 at most | 1 to 4 |
| Jobs | Inside the web server | On their own worker. `SOLID_QUEUE_IN_PUMA` is not set |
| Admin panel | `/admin` on the test address | `admin.hicoach.app`, with nothing after it (`ADMIN_HOST`) |
| Direct address (`….run.app`) | Open | Closed: only the load balancer reaches the server |
| Release | By itself after each merge | By hand, with your approval |

### Is the code safe with more than one web server?

Claude read the code for this on 23 Dec 2026. No load test has been done.

| What | With several servers |
|---|---|
| Sign-in tries, codes and page limits | Safe: counted in the database, not in one server's memory |
| Open chats | Safe: messages between servers go through the database |
| Photos and files | Safe: they go straight to the bucket. Nothing is kept on a server |
| Timed jobs | Safe: the database lets each run be queued once, even while an old and a new worker overlap for a moment |
| **Starting after a database change** | **Not safe by itself.** Each server prepares the database when it starts. Claude tried two at once: the second stops with an error. The live workflow prepares the database once, before any server starts |
| **Whose address a visitor has** | **Not safe by itself.** Behind a load balancer every visitor would count as one, and the limits would shut everybody out together. Fixed by the setting `LOAD_BALANCER_IPS` (pull request #840) |
| Connections to the database | A server can take up to 20, the worker up to 80. Four servers and the worker, twice over during a release, is 320 at the very most; in use it is far fewer. The database is set to allow 200, with an alert at 150 |

Jobs worker: **exactly one**. None, and no lesson is charged and no notice goes out. More than one isn't needed: this one
can take 3 jobs at a time, and `JOB_CONCURRENCY` raises that.

## Every setting and key

Compared with every setting the code reads (`backend/app`, `config`, `lib`, `db/seeds`), 23 Dec 2026.

**Keys, in Secret Manager of `hicoach-live`.** "Made" means the paste in step 2 makes it and nobody ever sees it.

| Name in Secret Manager | The setting it fills | Where its value comes from |
|---|---|---|
| `live-database-password` | `HICOACH_DATABASE_PASSWORD` | Made |
| `live-secret-key-base` | `SECRET_KEY_BASE` | Made |
| `live-devise-jwt-secret-key` | `DEVISE_JWT_SECRET_KEY` | Made |
| `live-ar-primary-key`, `live-ar-deterministic-key`, `live-ar-key-derivation-salt` | `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `…_DETERMINISTIC_KEY`, `…_KEY_DERIVATION_SALT` | Made. **Never change or delete these three**: bank details and calendar connections can't be read without them |
| `live-google-maps-api-key` | `GOOGLE_MAPS_API_KEY` | Made: a new key, only for place search and travel distance |
| `live-airwallex-client-id`, `live-airwallex-api-key` | `AIRWALLEX_CLIENT_ID`, `AIRWALLEX_API_KEY` | You: the real Airwallex account. `joshua-steps.md`, U, has the six boxes to tick |
| `live-airwallex-webhook-secret` | `AIRWALLEX_WEBHOOK_SECRET` | You: the real account's webhook (step 2) |
| `live-smtp-address`, `live-smtp-username`, `live-smtp-password` | `SMTP_ADDRESS`, `SMTP_USERNAME`, `SMTP_PASSWORD` | You: Amazon SES, a second login of its own (`staging.md`, step 10, C) |
| `live-review-coach-password`, `live-review-student-password` | `REVIEW_COACH_PASSWORD`, `REVIEW_STUDENT_PASSWORD` | You: two new passwords (`joshua-steps.md`, O, item 3). Only the one-off job reads them |
| `live-google-calendar-client-id`, `live-google-calendar-client-secret` | `GOOGLE_CALENDAR_CLIENT_ID`, `GOOGLE_CALENDAR_CLIENT_SECRET` | You: a new client in `hicoach-app` (step 3). Can wait: without it the Google Calendar row isn't shown |
| `live-apple-sign-in-key` | `APPLE_SIGN_IN_KEY` | You: `joshua-steps.md`, P. Can wait: accounts still close without it |
| `live-blocked-words` | `BLOCKED_WORDS` | You: the list of offensive words you approved, one on each line. Can wait: without it no word is blocked. It isn't in this repository, which is public |
| `live-v1-database-url` | `V1_DATABASE_URL` | Cutover night only, then deleted ("The night") |

`DATA_GOV_SG_API_KEY` (the weather) is optional and left out: the weather service answers without a key.

**Settings that aren't secret**, as variables of the GitHub environment `live` (step 4) or fixed in the workflow.

| Setting | Live value |
|---|---|
| `DATABASE_HOST` | `/cloudsql/hicoach-live:asia-southeast1:hicoach-live` |
| `WEB_BASE_URL` | `https://hicoach.app` |
| `ADMIN_HOST` | `admin.hicoach.app` |
| `REPORTS_EMAIL` | Left out, unless the reports should go somewhere else than hello@hicoach.app. When a chat, a coach's profile or a review is reported, HiCoach emails it, at most every 15 minutes, with no names. The test site sends none |
| `CORS_ORIGINS` | `https://coach.hicoach.app,https://hicoach-coach.web.app` |
| `LOAD_BALANCER_IPS` | The fixed address from step 5 |
| `AIRWALLEX_LIVE` | `1` |
| `AIRWALLEX_APPLE_PAY`, `AIRWALLEX_GOOGLE_PAY`, `AIRWALLEX_PAYNOW` | `0` until each is set up in the real account (step 8), then `1` |
| `MEDIA_BUCKET`, `MEDIA_SIGNER` | `hicoach-live-media`, and the server's own account |
| `FCM_PROJECT` | `hicoach-app` if that is the live app's Firebase project (the value of `STAGING_FCM_PROJECT`) |
| `GOOGLE_CLIENT_IDS`, `GOOGLE_WEB_CLIENT_ID` | The live web client, plus the app's Android and iPhone ones (step 3) |
| `APPLE_CLIENT_IDS`, `APPLE_WEB_CLIENT_ID` | `com.app.hiCoach` and the Services ID; the Services ID |
| `APPLE_TEAM_ID`, `APPLE_SIGN_IN_KEY_ID` | With `live-apple-sign-in-key` |
| `SENTRY_DSN` | The same as the test site's, once the privacy policy says so (`joshua-steps.md`, N) |

Left alone, because the code's own value is right: `COACH_APP_URL`, `EMAIL_FROM`, `SMTP_PORT`, `STAFF_GOOGLE_DOMAIN`,
`RAILS_LOG_LEVEL`, `RAILS_MAX_THREADS`, `JOB_CONCURRENCY`, `WEB_CONCURRENCY`.

## The order

| When | What | Steps |
|---|---|---|
| Weeks before | Make it, release to it with the jobs off, open its new addresses, look round | 1 to 6 |
| Before sending the app to the stores | hicoach.app moves, jobs on, reviewers' sign-ins made, wallets, watching, a test restore | 7 to 10 |
| The stores' reviews | It stays on. Don't empty it | `joshua-steps.md`, O |
| Both stores have approved, release held | Announce the night a week ahead | `cutover.md` |
| The night | Jobs off, check for strangers, empty, import, check, jobs on, reviewers again, release | `cutover.md`, with the pastes below |

### How it can be both full and empty

The reviewers need people and lessons on the live server before the stores approve. The import needs it empty. Both are true
because they are at different times:

1. For the reviews the server holds only Coach Sample and Student Sample, the staff list, and anything the reviewers did.
2. **Don't fix the night's date until both stores have approved**, with the release held. After that no reviewer needs to sign in.
3. The night starts by switching the jobs off and emptying the server. The import then runs into an empty one.
4. After the import and its check, `reviewers:reset` makes the two sign-ins again, for the next review.

**A stranger could sign up in between.** From step 7 the student pages are open at hicoach.app, and nothing links to them,
but anyone who types the address can join with Google or Apple. The emptying would delete their account, and a card
payment of theirs would be real money. So the night has a check that counts them first, and you stop if it isn't 0.

**The emptying also clears what staff typed**: the staff list, a changed fee, promo codes, banners and the oldest app version.
Put those in after the import, not before. The old app's 2 banners don't move either: add the ones you still want under **Banners**, which asks
for the picture, what it says and its dates.

## Step by step

Each paste goes in **Cloud Shell**: open `https://shell.cloud.google.com`, signed in as the owner of `hicoach-app`. Paste a whole
block and press Enter. If it says "Authorize", press it. If something stops with an error, copy the last ten lines to Claude and
wait. Claude can't do these: they need your sign-in, start costs, or handle keys only you may see.

### 1. Make the project and the database (20 minutes, mostly waiting; costs start here)

```sh
(
set -euo pipefail
gcloud projects create hicoach-live --name="HiCoach live" || echo "It is there already, carrying on."
BILLING=$(gcloud billing projects describe hicoach-app --format='value(billingAccountName)')
gcloud billing projects link hicoach-live --billing-account="${BILLING#billingAccounts/}"
gcloud config set project hicoach-live

gcloud services enable run.googleapis.com sqladmin.googleapis.com secretmanager.googleapis.com \
  iamcredentials.googleapis.com storage.googleapis.com compute.googleapis.com certificatemanager.googleapis.com \
  apikeys.googleapis.com places.googleapis.com routes.googleapis.com fcm.googleapis.com \
  monitoring.googleapis.com logging.googleapis.com

gcloud sql instances create hicoach-live --database-version=POSTGRES_17 --edition=ENTERPRISE \
  --tier=db-custom-1-3840 --region=asia-southeast1 --availability-type=zonal \
  --storage-size=20 --storage-auto-increase --database-flags=max_connections=200 \
  --backup-start-time=19:00 --retained-backups-count=14 \
  --enable-point-in-time-recovery --retained-transaction-log-days=7 \
  --maintenance-window-day=TUE --maintenance-window-hour=19 --deletion-protection
echo "Step 1 is done."
)
```

**What you should see:** about 10 to 15 minutes of waiting, a table with `hicoach-live` and `RUNNABLE`, then "Step 1 is done."

**Stop if** it says the project name is taken (it must be new in all of Google): tell Claude, as other lines here use it.

19:00 is 3 am in Singapore: Google writes these times in UTC. The backup is daily; Google's own maintenance is on Wednesdays
from 3 am. Going back to a point in time reaches 7 days, the most this kind of database allows; a daily backup reaches 14.

**To undo it:** "Taking it away again". Forgotten, it costs about US$60 a month or more, nearly all of it the database, from this minute and
whether anyone uses it or not.

### 2. The keys, the bucket and the accounts (20 minutes)

First, in the **real** Airwallex account (not the sandbox), have ready:

- the **Client ID** and **API key**, made as in `joshua-steps.md`, U. It says which six boxes to tick: Airwallex no longer makes a key that
  may do everything, and a forgotten box stops cards or payouts;
- a webhook, made as in `staging.md`, step 9, with the address `https://api.hicoach.app/webhooks/airwallex` and the same
  events. Copy its **secret key**. The address doesn't answer yet; if Airwallex refuses it for that, do this after step 5 **(not checked)**.

And an Amazon SES login made for the live site (`staging.md`, step 10, C), and two new passwords for the reviewers.

The paste asks for each. Nothing shows while you paste.

```sh
(
set -euo pipefail
P=hicoach-live; REGION=asia-southeast1; BUCKET=hicoach-live-media
RUN_SA=hicoach-live-run@$P.iam.gserviceaccount.com
gcloud config set project $P

have() { gcloud secrets describe "$1" --project $P > /dev/null 2>&1; }
make() { have "$1" || printf %s "$2" | gcloud secrets create "$1" --project $P --data-file=- --replication-policy=user-managed --locations=$REGION; }
ask() {
  have "$1" && { echo "$1: kept already."; return; }
  local v; read -r -s -p "$2: " v; echo; v=$(printf %s "$v" | tr -d '[:space:]')
  [ -n "$v" ] || { echo "Nothing pasted. Run this block again."; exit 1; }
  make "$1" "$v"
}

make live-database-password "$(openssl rand -hex 24)"
make live-secret-key-base "$(openssl rand -hex 64)"
make live-devise-jwt-secret-key "$(openssl rand -hex 64)"
make live-ar-primary-key "$(openssl rand -hex 16)"
make live-ar-deterministic-key "$(openssl rand -hex 16)"
make live-ar-key-derivation-salt "$(openssl rand -hex 16)"
make live-smtp-address email-smtp.ap-southeast-1.amazonaws.com
ask live-airwallex-client-id "The real Airwallex Client ID"
ask live-airwallex-api-key "The real Airwallex API key"
ask live-airwallex-webhook-secret "The real Airwallex webhook secret key"
ask live-smtp-username "The live SMTP user name"
ask live-smtp-password "The live SMTP password"
ask live-review-coach-password "A new password for the reviewers' coach"
ask live-review-student-password "A new password for the reviewers' student"

if ! have live-google-maps-api-key; then
  gcloud services api-keys create --project $P --key-id=hicoach-live-server --display-name="HiCoach live server" \
    --api-target=service=places.googleapis.com --api-target=service=routes.googleapis.com > /dev/null 2>&1 || true
  make live-google-maps-api-key "$(gcloud services api-keys get-key-string hicoach-live-server --project $P --format='value(keyString)')"
fi

DB=$(gcloud secrets versions access latest --secret=live-database-password --project $P)
gcloud sql users create hicoach --instance=hicoach-live --project $P --password="$DB"
unset DB

# the account the live server runs as
gcloud iam service-accounts create hicoach-live-run --project $P --display-name="Live server" || true
gcloud projects add-iam-policy-binding $P --member="serviceAccount:$RUN_SA" --role=roles/cloudsql.client --condition=None > /dev/null
for s in $(gcloud secrets list --project $P --format='value(name)' | grep '^live-'); do
  gcloud secrets add-iam-policy-binding "$s" --project $P --member="serviceAccount:$RUN_SA" --role=roles/secretmanager.secretAccessor > /dev/null
done

# the files' bucket: private, in Singapore
gcloud storage buckets create gs://$BUCKET --project $P --location=$REGION --uniform-bucket-level-access --public-access-prevention || true
cat > /tmp/live-cors.json <<'JSON'
[{"origin": ["https://hicoach.app", "https://coach.hicoach.app", "https://hicoach-coach.web.app"],
  "method": ["PUT", "GET"],
  "responseHeader": ["Content-Type", "x-goog-content-length-range", "x-goog-if-generation-match"],
  "maxAgeSeconds": 3600}]
JSON
gcloud storage buckets update gs://$BUCKET --cors-file=/tmp/live-cors.json
gcloud storage buckets add-iam-policy-binding gs://$BUCKET --member="serviceAccount:$RUN_SA" --role=roles/storage.objectAdmin > /dev/null
gcloud iam service-accounts add-iam-policy-binding $RUN_SA --project $P --member="serviceAccount:$RUN_SA" --role=roles/iam.serviceAccountTokenCreator > /dev/null

# it may send push through the app's Firebase project, and do nothing else there
gcloud projects add-iam-policy-binding hicoach-app --member="serviceAccount:$RUN_SA" --role=roles/firebasecloudmessaging.admin --condition=None > /dev/null

# the account GitHub releases with, and only from the environment "live" (step 4)
DEPLOY_SA=github-live-deploy@$P.iam.gserviceaccount.com
gcloud iam service-accounts create github-live-deploy --project $P --display-name="GitHub: live release" || true
gcloud projects add-iam-policy-binding $P --member="serviceAccount:$DEPLOY_SA" --role=roles/run.admin --condition=None > /dev/null
gcloud iam service-accounts add-iam-policy-binding $RUN_SA --project $P --member="serviceAccount:$DEPLOY_SA" --role=roles/iam.serviceAccountUser > /dev/null
POOL=projects/$(gcloud projects describe hicoach-app --format='value(projectNumber)')/locations/global/workloadIdentityPools/github
gcloud iam service-accounts add-iam-policy-binding $DEPLOY_SA --project $P --role=roles/iam.workloadIdentityUser \
  --member="principal://iam.googleapis.com/$POOL/subject/repo:HiCoach-Pte-Ltd/HiCoach-v2:environment:live" > /dev/null

# the live server runs the very image the test site runs: both may read it, and see which one it is
AGENT=service-$(gcloud projects describe $P --format='value(projectNumber)')@serverless-robot-prod.iam.gserviceaccount.com
for m in $DEPLOY_SA $AGENT; do
  gcloud artifacts repositories add-iam-policy-binding hicoach --project hicoach-app --location=$REGION --member="serviceAccount:$m" --role=roles/artifactregistry.reader > /dev/null
done
gcloud run services add-iam-policy-binding hicoach-backend-staging --project hicoach-app --region=$REGION --member="serviceAccount:$DEPLOY_SA" --role=roles/run.viewer > /dev/null
echo "Step 2 is done."; gcloud secrets list --project $P --format='value(name)'
)
```

**What you should see:** "Step 2 is done." and a list of 15 names that start with `live-`. It is safe to run again: a key that is
there is never changed.

**Stop if** the list is shorter, or the last line isn't there.

**To undo it:** "Taking it away again". It also takes back the four things this paste allows in `hicoach-app`. Delete the webhook in
Airwallex and the login in Amazon by hand. Forgotten, it costs about US$1 a month for the keys. The empty bucket costs nothing.

### 3. Sign-in with Google and Apple, and Google Calendar (20 minutes)

In `https://console.cloud.google.com`, project **`hicoach-app`** (not the new one): **APIs & Services → Credentials → Create
credentials → OAuth client ID**, type **Web application**, twice.

1. Name `HiCoach live pages`. **Authorized JavaScript origins**: `https://hicoach.app`, `https://admin.hicoach.app` and
   `https://coach.hicoach.app`. No redirect address. Copy the client ID.
2. Name `HiCoach live calendar`. **Authorized redirect URIs**: `https://hicoach.app/calendar/google/return`. Copy the client ID
   and secret. The rest is `staging.md`, step 11, including Google's approval, which takes days. It can come later.

Apple, at `https://developer.apple.com/account` → **Certificates, Identifiers & Profiles → Identifiers**: open HiCoach's
Services ID → **Sign in with Apple → Configure**, and add:

- domains `hicoach.app`, `api.hicoach.app` and `coach.hicoach.app`;
- return addresses `https://hicoach.app/auth/apple` (the student pages),
  `https://api.hicoach.app/api/v1/sessions/apple/callback` (Android) and `https://coach.hicoach.app/` (the coach app in the
  browser, with its last `/`).

**Add, don't replace**: the test site's addresses and v1's stay. In the same place, under **Services → Sign in with Apple for
Email Communication**, check that `hicoach.app` is registered as a sender. Without it, codes to Apple's private addresses don't arrive.
The clicks, and how to try it, are in `joshua-steps.md`, V.

### 4. Tell GitHub (10 minutes)

1. The HiCoach-v2 repository → **Settings → Environments → New environment**, name `live`.
2. Tick **Required reviewers** and add yourself. Under **Deployment branches and tags** choose **Selected branches** and add `main`.
   Now nothing goes live without your press, and only from `main`.

   **This works only while the repository is public.** On GitHub's Free, Pro and Team plans, "Required reviewers" is for public repositories
   only (GitHub's own documentation, read through a search on 23 Dec 2026, not opened). You decided on 23 Dec 2026 to make it private
   before the live server opens. Once you have, skip steps 1 and 2 here and tell Claude: the workflow then uses "If the repository is private", the second draft at the end of this page.
3. In the same page, **Environment variables → Add**:

   | Name | Value |
   |---|---|
   | `LIVE_GOOGLE_CLIENT_IDS` | The new web client ID, then the app's Android and iPhone ones, with commas (copy them from `STAGING_GOOGLE_CLIENT_IDS`) |
   | `LIVE_GOOGLE_WEB_CLIENT_ID` | The new web client ID |
   | `LIVE_APPLE_CLIENT_IDS`, `LIVE_APPLE_WEB_CLIENT_ID` | The same as the `STAGING_` ones |
   | `LIVE_FCM_PROJECT` | The same as `STAGING_FCM_PROJECT` |
   | `LIVE_LOAD_BALANCER_IPS` | From step 5 |
   | `LIVE_REPORTS_EMAIL` | Only if the emails about reported people should go somewhere else than hello@hicoach.app. **Somebody must read that mailbox every day**: it is how HiCoach hears of a report. For two people, put a comma between them |

4. Tell Claude. The workflow file (the draft at the end of this page) is added by a pull request then, not before.

### 5. The front door (20 minutes, then up to an hour of waiting)

The first paste makes the fixed address and asks for the certificate.

```sh
(
set -euo pipefail
P=hicoach-live; gcloud config set project $P
gcloud compute addresses create hicoach-live --global --ip-version=IPV4 || true
for d in hicoach.app api.hicoach.app admin.hicoach.app www.hicoach.app; do
  gcloud certificate-manager dns-authorizations create "auth-${d//./-}" --domain="$d" || true
done
gcloud certificate-manager certificates create hicoach-live \
  --domains=hicoach.app,www.hicoach.app,api.hicoach.app,admin.hicoach.app \
  --dns-authorizations=auth-hicoach-app,auth-www-hicoach-app,auth-api-hicoach-app,auth-admin-hicoach-app || true
echo; echo "The fixed address: $(gcloud compute addresses describe hicoach-live --global --format='value(address)')"
echo "Add these records:"
gcloud certificate-manager dns-authorizations list --format='table(dnsResourceRecord.name, dnsResourceRecord.type, dnsResourceRecord.data)'
)
```

At **GoDaddy → My Products → hicoach.app → DNS → Add new record**:

1. The four **CNAME** records it printed. Leave `.hicoach.app.` off the end of each name: GoDaddy adds it.
2. An **A** record, name `api`, value the fixed address, TTL 600 seconds.
3. An **A** record, name `admin`, the same.

**Only add. Don't touch `@` or `www` yet**: those are the website, and they move in step 7.

Put the fixed address in GitHub as `LIVE_LOAD_BALANCER_IPS` (step 4). Then the second paste builds the door itself:

```sh
(
set -euo pipefail
P=hicoach-live; REGION=asia-southeast1; SITE=hicoach-app.web.app; gcloud config set project $P

# the server
gcloud compute network-endpoint-groups create hicoach-live-web --region=$REGION --network-endpoint-type=serverless --cloud-run-service=hicoach-live-web
gcloud compute backend-services create hicoach-live-web --global --load-balancing-scheme=EXTERNAL_MANAGED --protocol=HTTPS
gcloud compute backend-services add-backend hicoach-live-web --global --network-endpoint-group=hicoach-live-web --network-endpoint-group-region=$REGION

# the website, on Firebase
gcloud compute network-endpoint-groups create hicoach-website --global --network-endpoint-type=internet-fqdn-port
gcloud compute network-endpoint-groups update hicoach-website --global --add-endpoint="fqdn=$SITE,port=443"
gcloud compute backend-services create hicoach-website --global --load-balancing-scheme=EXTERNAL_MANAGED --protocol=HTTPS --custom-request-header="Host: $SITE"
gcloud compute backend-services add-backend hicoach-website --global --network-endpoint-group=hicoach-website --global-network-endpoint-group

# who gets what
cat > /tmp/live-map.yaml <<YAML
name: hicoach-live
defaultService: projects/$P/global/backendServices/hicoach-live-web
hostRules:
- hosts: ["hicoach.app"]
  pathMatcher: site
- hosts: ["www.hicoach.app"]
  pathMatcher: www
pathMatchers:
- name: site
  defaultService: projects/$P/global/backendServices/hicoach-live-web
  pathRules:
  - service: projects/$P/global/backendServices/hicoach-website
    paths:
    - "/"
    - "/index.html"
    - "/about"
    - "/about.html"
    - "/roadmap"
    - "/roadmap.html"
    - "/investors"
    - "/investors.html"
    - "/support"
    - "/support.html"
    - "/privacy"
    - "/privacy.html"
    - "/terms"
    - "/terms.html"
    - "/get"
    - "/get.html"
    - "/sign-in"
    - "/sign-in.html"
    - "/share.jpg"
    - "/assets/css/*"
    - "/assets/fonts/*"
    - "/assets/img/*"
    - "/assets/js/*"
    - "/assets/kit/*"
    - "/assets/screens/*"
    - "/.well-known/apple-app-site-association"
    - "/.well-known/assetlinks.json"
- name: www
  defaultUrlRedirect:
    hostRedirect: hicoach.app
    httpsRedirect: true
    redirectResponseCode: MOVED_PERMANENTLY_DEFAULT
    stripQuery: false
YAML
gcloud compute url-maps import hicoach-live --global --source=/tmp/live-map.yaml --quiet
cat > /tmp/live-http.yaml <<YAML
name: hicoach-live-http
defaultUrlRedirect:
  httpsRedirect: true
  redirectResponseCode: MOVED_PERMANENTLY_DEFAULT
  stripQuery: false
YAML
gcloud compute url-maps import hicoach-live-http --global --source=/tmp/live-http.yaml --quiet

gcloud certificate-manager maps create hicoach-live
for d in hicoach.app www.hicoach.app api.hicoach.app admin.hicoach.app; do
  gcloud certificate-manager maps entries create "entry-${d//./-}" --map=hicoach-live --certificates=hicoach-live --hostname="$d"
done
gcloud compute target-https-proxies create hicoach-live --global --url-map=hicoach-live --certificate-map=hicoach-live
gcloud compute target-http-proxies create hicoach-live-http --global --url-map=hicoach-live-http
gcloud compute forwarding-rules create hicoach-live-https --global --load-balancing-scheme=EXTERNAL_MANAGED --address=hicoach-live --target-https-proxy=hicoach-live --ports=443
gcloud compute forwarding-rules create hicoach-live-http --global --load-balancing-scheme=EXTERNAL_MANAGED --address=hicoach-live --target-http-proxy=hicoach-live-http --ports=80
echo "Step 5 is done."; gcloud certificate-manager certificates describe hicoach-live --format='value(managed.state)'
)
```

**What you should see:** "Step 5 is done." and `ACTIVE`, or `PROVISIONING` for up to an hour after the records are added.

**Stop if** it is still `PROVISIONING` after 2 hours: send Claude a picture of GoDaddy's record list.

The website's own pictures and the server's styles both live under `/assets/`. They don't clash today: the website's are all in
the six folders listed, the server's are in none. A seventh folder on the website has to be added here.

**To undo the first paste:** delete the four CNAME records and the `api` and `admin` records at GoDaddy, then "Taking it away again".
Forgotten, the address on its own costs about US$7 a month while nothing uses it **(not checked)**.

**To undo the second paste:** this stops its cost at once. The rest of the front door is free while it waits **(not checked)**.

```sh
gcloud compute forwarding-rules delete hicoach-live-https hicoach-live-http --global --project hicoach-live
```

To bring it back, run the two `forwarding-rules create` lines of the second paste. Forgotten, it costs US$18 a month.
**After step 7, never delete it before hicoach.app's records are back as they were**: the website goes through it.

### 6. The first release (15 minutes)

1. GitHub → **Actions → Live → Run workflow**, on `main`. Leave **Which version** empty. **The jobs**: `off`. Leave the last box
   unticked. Press **Run workflow**, then **Review deployments → live → Approve and deploy**.
2. **What you should see:** a green run. Its summary names the version it put live.
3. Open `https://api.hicoach.app/up`: a plain green page. Open `https://api.hicoach.app/up/jobs`: "Jobs are not running.", which is right for now.
4. Put yourself on the staff list, with your own address in place of `YOU@hicoach.app`:

   ```sh
   gcloud run jobs execute hicoach-live-task --project hicoach-live --region asia-southeast1 --wait \
     --args=admin:payout_approver --update-env-vars=EMAIL=YOU@hicoach.app
   ```

5. Open `https://admin.hicoach.app` and sign in with your HiCoach Google account. You should see an empty chat list.
6. **The visitor's address.** Search "what is my IP" on the same computer. Then `https://console.cloud.google.com`, project
   `hicoach-live` → **Logs Explorer**, search `"Started GET"` and press **Run query**. The newest line has `for` and then an address.
   It must be **yours**. **Stop if** it is the fixed address from step 5: everybody would share one limit. Tell Claude.

**To undo it:** the paste below takes the web server away; running the workflow again makes it again. The data stays in the database. Take a person off
the staff list in the admin panel, **Staff**. Forgotten, the web server costs US$13 a month when quiet.

```sh
gcloud run services delete hicoach-live-web --project hicoach-live --region asia-southeast1
```

### 7. hicoach.app moves to the front door (10 minutes; visitors see nothing)

Do this once the certificate says `ACTIVE`, before the app goes to the stores: their forms need `https://hicoach.app/account/close`
to open, and links inside the app lead to hicoach.app. v1's app talks to its own server, not this address **(not checked: ask Claude to look for
`hicoach.app` in v1 first)**.

1. Test it before moving anything. In Cloud Shell:

   ```sh
   IP=$(gcloud compute addresses describe hicoach-live --global --project hicoach-live --format='value(address)')
   for p in / /about /explore /home /account/close /assets/css/hicoach.css /.well-known/assetlinks.json /.well-known/apple-app-site-association; do
     curl -s -o /dev/null -w "%{http_code}  $p\n" --resolve "hicoach.app:443:$IP" "https://hicoach.app$p"
   done
   ```

   **What you should see:** `200` on every line but `/account/close`, which says `302` (signed out, it sends you to the Account page). **Stop if** any says something else: nothing has moved yet, so nothing is broken.
2. In GoDaddy, take a picture of the whole record list. That picture is the way back.
3. Change the **A** record named `@` to the fixed address, TTL 600. If there are two, change one and delete the other. If there is an
   **AAAA** record named `@`, delete it. Change `www` to an **A** record with the fixed address.
   **Leave every MX and TXT record, and `coach`, as they are**: MX is HiCoach's email.
4. After 15 minutes open `https://hicoach.app` (the website), `https://hicoach.app/explore` (Find a coach, empty) and
   `https://hicoach.app/home` (sign-in), on a phone with Wi-Fi off as well.

**To undo it:** put the records back as in the picture. It takes about 10 minutes to reach everyone.

Claude then changes the website's "Sign in" link from the test site to `/home`, on the night and not before.

### 8. Jobs on, the reviewers' sign-ins, and the wallets (20 minutes)

1. **Actions → Live → Run workflow**, **The jobs**: `on`. Approve. The run waits until `https://api.hicoach.app/up/jobs` says "Jobs are running."
2. Make the two sign-ins:

   ```sh
   gcloud run jobs execute hicoach-live-task --project hicoach-live --region asia-southeast1 --wait --args=reviewers:reset
   ```

   **What you should see:** "has successfully completed". Then sign in on your phone, with the build for the stores, as each of the two.
3. Email: use "Forgot password?" with your own address on the live site **after** you have joined it, and see the code arrive.
4. Apple Pay and Google Pay on hicoach.app: `staging.md`, steps 13 and 14, in the **real** Airwallex account. Tell
   Claude after each one: its file or its switch is a pull request. PayNow: `joshua-steps.md`, W. Cards work without all three.

Codemagic, for the build that goes to the stores: `API_BASE_URL` is `https://api.hicoach.app` and `APPLE_REDIRECT_URI` is
`https://api.hicoach.app/api/v1/sessions/apple/callback`.

**To undo it:** run the workflow with the jobs `off`. Forgotten, the jobs worker costs US$36 a month, and on the live server it charges cards and
sends notices to whoever is there. The two sign-ins cost nothing, and the night's emptying removes them.

### 9. Watching it (15 minutes)

In `https://console.cloud.google.com`, project `hicoach-live`. The button names are from memory **(not checked)**.

1. **Monitoring → Alerting → Edit notification channels → Email → Add new**: your address, and a second person's.
2. **Monitoring → Uptime checks → Create uptime check**, twice. Protocol HTTPS, resource type URL, host `api.hicoach.app`, every 1 minute,
   path `/up` for the first and `/up/jobs` for the second. On the last page tick **Create an alert** and choose the channels.
3. **Logs Explorer**, search `"Error report:"`, then **Create log alert**. Name `HiCoach error`, at most one email an hour.
4. **Monitoring → Alerting → Create policy**, three times: Cloud SQL **PostgreSQL connections** above 150; Cloud SQL **disk utilization**
   above 80%; Cloud SQL **CPU utilization** above 90% for 15 minutes.
5. **Billing → Budgets & alerts → Create budget** for the project `hicoach-live`: US$250 a month, email at 50%, 90% and 100%. It only tells you; it doesn't stop anything.

| If this happens | You are told by | Within about |
|---|---|---|
| The site is down | The `/up` check | 2 to 5 minutes |
| The jobs stop: no charges, no notices | The `/up/jobs` check | 10 minutes |
| Something fails while the site carries on | The error alert. Copy the line to Claude (`joshua-steps.md`, L, with the project `hicoach-live`) | A minute, then hourly |
| Money stops moving: a payout for 3 days, a refund for 7, or a lesson or class not settled a day after it ended | The error alert, once for each ("Money that has stopped moving") | The next morning, 9:13 am |
| A lesson is still on with no money held after its deadline | The error alert, once for each lesson | Under 2 hours |
| Airwallex's messages are refused, for example because its webhook's secret changed | The error alert ("Airwallex's messages are refused") | An hour |
| Somebody reports a chat, a coach or a review | An email to hello@hicoach.app, with a link (`docs/staff-handbook.md`, section 8) | 15 minutes |
| Airwallex moved other money than HiCoach has, also one cent | The error alert ("Airwallex and HiCoach differ"), at most one a day | Two mornings later, 9:43 am |
| The app or a page crashes | Sentry, once it is on (`joshua-steps.md`, N) | A minute |

What to do then, and what never to do: `bad-days.md`.

To see the alerts work: with the jobs `on`, run the workflow with the jobs `off`. An email should come within 10 minutes. Then turn them `on` again.

### 10. A test restore (30 minutes, once now and then twice a year)

A backup nobody has restored is only a hope. This makes a copy beside the live database and never touches it. Put a time from
earlier today in the second line, in UTC (Singapore minus 8 hours):

```sh
gcloud sql instances clone hicoach-live hicoach-restore-test --project hicoach-live \
  --point-in-time='2027-01-15T02:00:00Z'
```

Then **Cloud SQL → hicoach-restore-test → Cloud SQL Studio**, database `hicoach_production`, user `hicoach`, and run
`SELECT count(*) FROM users;`. **What you should see:** the number of people there were at that time (2 before the cutover). The
password is in Secret Manager, `live-database-password`; close the page after. Then delete the copy, which costs money while it is there:

```sh
gcloud sql instances patch hicoach-restore-test --project hicoach-live --no-deletion-protection --quiet
gcloud sql instances delete hicoach-restore-test --project hicoach-live
```

Read the name twice before you press `y`: it must say `hicoach-restore-test`.

**That delete is the undo.** Forgotten, the copy costs as much as the live database, about US$1.80 a day or US$55 a month, and it holds everybody's
details. To check that none is left: `gcloud sql instances list --project hicoach-live` shows only `hicoach-live`.

## The night: the pastes for the live server

These go with `cutover.md`. Do them only when Claude has read the last dress rehearsal.

**Step 3, jobs off.** Run the workflow with the jobs `off`. `https://api.hicoach.app/up/jobs` must say "Jobs are not running."

**Get the script.** In Cloud Shell. It is the rehearsal's own script, with `live` as the first word. If the first line says 404, the repository is
private: get it the way `rehearsal.md` says.

```sh
curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/rehearsal/setup.sh -o rehearsal.sh
bash rehearsal.sh live setup
```

This makes a private bucket, a key pair and a read-only login in the live project. It can be done the day before. **What you should see:** a block that starts
`BEGIN PGP PUBLIC KEY BLOCK`. Paste it to Claude: it can only lock a file, not open one.

**Step 4, v1's last copy.** The AWS side is `rehearsal.md`, "Loading a copy of v1", with this key instead of the rehearsal's. Then:

```sh
bash rehearsal.sh live load
```

**What you should see:** "Loaded." and a list of counts. **Stop if** it says STOPPED.

**Step 5, empty it.** This deletes everything on the live server. It is for the night, before the import, and never after.

```sh
bash rehearsal.sh live import empty
```

It asks you to type `EMPTY LIVE`, makes a backup, and then checks before it deletes. It refuses, with nothing deleted, when:

- the jobs are on. If they were cut off rather than stopped, it can say so for up to 5 minutes more: wait and run it again;
- anybody is there besides the reviewers, the staff list and people an earlier try brought from v1. It gives the admin page of each;
- there is any payment, saved card, bank account or payout. It names each payment that is still held, taken or sent at Airwallex.

What to do with each is in `cutover.md`, "If it is a no-go", step 3. Once that is done, and Claude has read it, run it again with what it
named, for example:

```sh
bash rehearsal.sh live import empty rows=42 people=1 settled=int_a,int_b
```

A payment goes through by its own id only, never by a number.

**What you should see:** "v2 is empty." Then put yourself on the staff list again, with your own address:

```sh
gcloud run jobs execute hicoach-live-task --project hicoach-live --region asia-southeast1 --wait \
  --args=admin:payout_approver --update-env-vars=EMAIL=YOU@hicoach.app
```

**Steps 6 to 8, the import, the cards and the check.** One at a time, each only after Claude has read what the one before printed:

```sh
bash rehearsal.sh live import dry
```

```sh
bash rehearsal.sh live import write
```

```sh
bash rehearsal.sh live import fill-dry
```

```sh
bash rehearsal.sh live import fill
```

Then the saved cards, if Airwallex's list is in Google Cloud (`joshua-steps.md`, Q, step 5). Without it, leave these two out:

```sh
bash rehearsal.sh live import cards-dry
```

```sh
bash rehearsal.sh live import cards-write
```

```sh
bash rehearsal.sh live import check
```

`write`, `fill` and `cards-write` ask you to type `WRITE LIVE`. The last one must end "Every number passes."

**Step 9b, photos and videos**, if the copies are in Google Cloud (`joshua-steps.md`, R):

```sh
bash rehearsal.sh live import files-dry
```

```sh
bash rehearsal.sh live import files-write
```

The cards and the files may also be done on a later day, with the jobs on. The other steps refuse then.

**Take v1's copy away, once nothing more has to come from it.** After it no card, photo or video can be moved. So wait for the
second list of cards and for the photos. After a no-go do it straight away. It deletes Airwallex's list too, so before the next try run
`cards-list` again:

```sh
bash rehearsal.sh live remove
```

It prints the one line that deletes the copies of v1's photos and videos, if they are still there.

**To undo each of these:**

| Paste | How to undo it | If you forget it |
|---|---|---|
| `live setup` | `live remove` | Cents a month |
| `live load` | `live remove` | Cents a month, but it is a second copy of everybody's details, so don't leave it. After `remove`, the database's own backups still hold it for up to 14 days |
| `import empty` | The backup it made just before, with Claude beside you. It puts the whole database back as it was | The backup costs cents |
| `import write`, `import fill` | Before the go only: `import empty` | Nothing extra |
| `cards-list` | Run it again with the right file; `live remove` deletes it | Cents a month. Whoever has it and HiCoach's keys could charge those cards, so don't leave it |
| `cards-lookup` | Nothing to undo: it only asks | Nothing |
| `import cards-write` | Before the go only: `import empty` with what it names | Nothing extra |
| `import files-write` | Nothing takes them out in one go. A coach changes their own photo or video in the app | Cents a month in storage |

After the go nothing here can be undone without losing what people did since.

**Step 9, go.** First the old app's holds (`cutover.md`, step 9). Its timed jobs stay until the morning after the release. Then run the workflow with the jobs `on`. The first emails go out within 5 minutes. `https://api.hicoach.app/up/jobs` must say "Jobs are running." Then the reviewers' two sign-ins, if a
store may still look at the app:

```sh
gcloud run jobs execute hicoach-live-task --project hicoach-live --region asia-southeast1 --wait --args=reviewers:reset
```

**Step 10, coach.hicoach.app.** Run the workflow with **Publish coach.hicoach.app** ticked. First the test app needs its own address (`staging.md`, step 2, "An address of its own").

## Making everybody update the app

**App versions** in the admin panel does it, with one box for iPhones and one for Android phones: `joshua-steps.md`, K (2 minutes).

| When | What to do |
|---|---|
| A normal new version | Nothing. Phones that update by themselves follow over days, and the server goes on answering the older app |
| A part doesn't work in the older app, but there is a way round it | **The line on top of the app** says so. Nobody is stopped |
| The older app does harm (a wrong amount, a lost message), or Claude says the server can't answer it any more | Raise **Oldest version allowed** in each box |

Raise it only once the new version is in that store **for everyone**. Before that, people are told to get a version they can't. Clearing the box undoes it.
It works only for v2's own versions, not for the old app.

## Going back to the version before

**The site broke after a release (5 minutes).** GitHub → **Actions → Live**: open the last good run and copy the version from its
summary (40 letters and numbers). Then **Run workflow**, paste it in **Which version**, leave the jobs as they are, and approve. The server and
the jobs both go back.

**Faster, web pages only:** `https://console.cloud.google.com` → **Cloud Run → hicoach-live-web → Revisions**, the three dots beside the one
before → **Manage traffic → 100%** **(not checked)**. Do the full way after: the jobs still run the new version until then.

**What doesn't go back:** the database. A change that adds something does no harm to the older version. One that removes or renames
something can, so Claude says so in the pull request, and that one is released in two parts.

**The apps don't go back either.** After cutover night, tick **Publish coach.hicoach.app** too, and never go back past the version the app in the stores was built
from: `releases.md`, "Going back to an older server".

**When not to go back.** A version can also start to keep something the one before can't read. From the release that keeps money Airwallex took
early as credit (pull request #899), the older version breaks once one student has such credit: their Home doesn't open, and once some of it is
used, **the job that charges lessons stops at that lesson and the ones after it aren't charged**. So don't go back past that release (`bad-days.md`, "A release goes wrong",
names the oldest version that is safe). Leave the new version
running, tell Claude what is wrong, and release a fix. If you did go back, release the newer version again: the lessons that waited are then charged.

**Data was damaged, not the site.** Tell Claude first. Going back to a point in time makes a new database beside the old one (step 10's
command, with another name) and the server is then pointed at it. Everything written after that time is lost, and card payments made
after it stay taken at Airwallex, so it is the last thing to try and never done alone.

## Taking it away again

**Only before the night.** After it, this would delete the real HiCoach. If hicoach.app has moved (step 7), first put GoDaddy's records back as in your
picture and wait an hour, or the website goes down.

```sh
(
set -uo pipefail
P=hicoach-live; REGION=asia-southeast1
read -r -p "This DELETES the live server and everything in it. Type DELETE HICOACH LIVE: " A
[ "$A" = "DELETE HICOACH LIVE" ] || { echo "Nothing was done."; exit 1; }
RUN=serviceAccount:hicoach-live-run@$P.iam.gserviceaccount.com
DEPLOY=serviceAccount:github-live-deploy@$P.iam.gserviceaccount.com
AGENT=serviceAccount:service-$(gcloud projects describe $P --format='value(projectNumber)')@serverless-robot-prod.iam.gserviceaccount.com
# what it was allowed to do in hicoach-app
gcloud projects remove-iam-policy-binding hicoach-app --member="$RUN" --role=roles/firebasecloudmessaging.admin --condition=None > /dev/null
for m in "$DEPLOY" "$AGENT"; do
  gcloud artifacts repositories remove-iam-policy-binding hicoach --project hicoach-app --location=$REGION --member="$m" --role=roles/artifactregistry.reader > /dev/null
done
gcloud run services remove-iam-policy-binding hicoach-backend-staging --project hicoach-app --region=$REGION --member="$DEPLOY" --role=roles/run.viewer > /dev/null
# the database, then the project with all the rest
gcloud sql instances patch hicoach-live --project $P --no-deletion-protection --quiet
gcloud sql instances delete hicoach-live --project $P
gcloud projects delete $P
)
```

It asks `y` twice, for the database and for the project. A line that says something isn't there is fine when that step was never done. Then delete by hand: the GoDaddy records,
the environment `live` in GitHub, the two clients in `hicoach-app` (step 3), the webhook in Airwallex and the login in Amazon.

Costs stop the same day. Google keeps a deleted project's name for 30 days, so making it again sooner means bringing the old one back
(`gcloud projects undelete hicoach-live`), without its database **(not checked)**.

## Not built yet

1. **coach.hicoach.app.** The test site publishes there after every merge. Before the live app goes there, the test app needs an address of its
   own, or the next merge puts it back in front of real coaches. It is built and waits for you: `staging.md`, step 2, "An address of its own".
2. **The workflow itself**, from the drafts below. It needs steps 1 to 4 first.
3. **One dress rehearsal of the whole night** on the empty live server, before the real one.

Built for this on 23 Dec 2026: whether the jobs are running (`/up/jobs`, #839), the visitor's address behind the load balancer (#840), an
emptying that refuses when somebody or money is there (#846), v1's last copy on the live server (#854), and the saved cards, photos and videos
there. The last three were tried on Claude's machine with a made-up v1 and a stand-in for Google Cloud, not on Google Cloud.

## The workflow, a draft

**Not in `.github/workflows/`, so it can't run.** It is started by hand only: there is no `push` in it. It takes the version the test site is
running, prepares the database once, then changes the web server and the jobs worker, in that order.

```yaml
name: Live

on:
  workflow_dispatch:
    inputs:
      version:
        description: "Which version: empty for what the test site runs now, or an earlier run's 40 letters and numbers"
        type: string
        default: ""
      jobs:
        description: "The jobs: charges, payouts, notices"
        type: choice
        options: ["as they are", "on", "off"]
        default: "as they are"
      coach_app:
        description: "Publish coach.hicoach.app against the live server (only after the go on cutover night)"
        type: boolean
        default: false

permissions:
  contents: read

concurrency:
  group: live
  cancel-in-progress: false

env:
  PROJECT: hicoach-live
  REGION: asia-southeast1
  WEB: hicoach-live-web
  WORKER: hicoach-live-jobs
  TASK: hicoach-live-task
  IMAGE: asia-southeast1-docker.pkg.dev/hicoach-app/hicoach/backend
  RUN_ACCOUNT: hicoach-live-run@hicoach-live.iam.gserviceaccount.com
  CLOUD_SQL: ${{ vars.LIVE_CLOUD_SQL || 'hicoach-live:asia-southeast1:hicoach-live' }}

jobs:
  backend:
    name: Release the live server
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    environment: live   # waits for Joshua's approval
    timeout-minutes: 30
    permissions:
      contents: read
      id-token: write
    outputs:
      version: ${{ steps.version.outputs.version }}
    steps:
      - name: Sign in to Google Cloud (no stored key)
        uses: google-github-actions/auth@v3
        with:
          workload_identity_provider: ${{ vars.GCP_WORKLOAD_IDENTITY_PROVIDER }}
          service_account: github-live-deploy@hicoach-live.iam.gserviceaccount.com

      - name: Set up the Google Cloud command line
        uses: google-github-actions/setup-gcloud@v3

      - name: Which version
        id: version
        env:
          ASKED: ${{ inputs.version }}
        run: |
          version="$ASKED"
          if [ -z "$version" ]; then
            image=$(gcloud run services describe hicoach-backend-staging --project hicoach-app --region "$REGION" --format json \
              | jq -r 'select(.status.latestCreatedRevisionName == .status.latestReadyRevisionName) | .spec.template.spec.containers[0].image')
            version=${image##*:}
          fi
          [[ "$version" =~ ^[0-9a-f]{40}$ ]] || { echo "::error::No version to release: the test site is in the middle of a release, or what was typed isn't 40 letters and numbers."; exit 1; }
          echo "version=$version" >> "$GITHUB_OUTPUT"
          echo "Version: $version" >> "$GITHUB_STEP_SUMMARY"

      # The settings are separated by "|", because some hold commas or an "@".
      - name: The settings
        env:
          GOOGLE_CLIENT_IDS: ${{ vars.LIVE_GOOGLE_CLIENT_IDS }}
          GOOGLE_WEB_CLIENT_ID: ${{ vars.LIVE_GOOGLE_WEB_CLIENT_ID }}
          APPLE_CLIENT_IDS: ${{ vars.LIVE_APPLE_CLIENT_IDS }}
          APPLE_WEB_CLIENT_ID: ${{ vars.LIVE_APPLE_WEB_CLIENT_ID }}
          FCM_PROJECT: ${{ vars.LIVE_FCM_PROJECT }}
          REPORTS_EMAIL: ${{ vars.LIVE_REPORTS_EMAIL }}
          LOAD_BALANCER_IPS: ${{ vars.LIVE_LOAD_BALANCER_IPS }}
          APPLE_PAY: ${{ vars.LIVE_APPLE_PAY || '0' }}
          GOOGLE_PAY: ${{ vars.LIVE_GOOGLE_PAY || '0' }}
          PAYNOW: ${{ vars.LIVE_PAYNOW || '0' }}
          SENTRY_DSN: ${{ vars.LIVE_SENTRY_DSN }}
          GOOGLE_CALENDAR: ${{ vars.LIVE_GOOGLE_CALENDAR }}
          BLOCKED_WORDS: ${{ vars.LIVE_BLOCKED_WORDS }}
          APPLE_TEAM_ID: ${{ vars.LIVE_APPLE_TEAM_ID }}
          APPLE_SIGN_IN_KEY_ID: ${{ vars.LIVE_APPLE_SIGN_IN_KEY_ID }}
        run: |
          for name in GOOGLE_CLIENT_IDS GOOGLE_WEB_CLIENT_ID APPLE_CLIENT_IDS APPLE_WEB_CLIENT_ID FCM_PROJECT LOAD_BALANCER_IPS; do
            [ -n "${!name}" ] || { echo "::error::LIVE_$name is empty. Add it to the environment \"live\" (docs/deploy/live.md, step 4)."; exit 1; }
          done
          settings="^|^DATABASE_HOST=/cloudsql/$CLOUD_SQL|WEB_BASE_URL=https://hicoach.app|ADMIN_HOST=admin.hicoach.app"
          settings="$settings|CORS_ORIGINS=https://coach.hicoach.app,https://hicoach-coach.web.app|LOAD_BALANCER_IPS=$LOAD_BALANCER_IPS"
          settings="$settings|GOOGLE_CLIENT_IDS=$GOOGLE_CLIENT_IDS|GOOGLE_WEB_CLIENT_ID=$GOOGLE_WEB_CLIENT_ID"
          settings="$settings|APPLE_CLIENT_IDS=$APPLE_CLIENT_IDS|APPLE_WEB_CLIENT_ID=$APPLE_WEB_CLIENT_ID"
          settings="$settings|MEDIA_BUCKET=hicoach-live-media|MEDIA_SIGNER=$RUN_ACCOUNT|FCM_PROJECT=$FCM_PROJECT"
          settings="$settings|AIRWALLEX_LIVE=1|AIRWALLEX_APPLE_PAY=$APPLE_PAY|AIRWALLEX_GOOGLE_PAY=$GOOGLE_PAY|AIRWALLEX_PAYNOW=$PAYNOW"
          [ -z "$SENTRY_DSN" ] || settings="$settings|SENTRY_DSN=$SENTRY_DSN"
          [ -z "$REPORTS_EMAIL" ] || settings="$settings|REPORTS_EMAIL=$REPORTS_EMAIL"
          secrets="HICOACH_DATABASE_PASSWORD=live-database-password:latest,SECRET_KEY_BASE=live-secret-key-base:latest"
          secrets="$secrets,DEVISE_JWT_SECRET_KEY=live-devise-jwt-secret-key:latest"
          secrets="$secrets,ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=live-ar-primary-key:latest"
          secrets="$secrets,ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=live-ar-deterministic-key:latest"
          secrets="$secrets,ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=live-ar-key-derivation-salt:latest"
          secrets="$secrets,GOOGLE_MAPS_API_KEY=live-google-maps-api-key:latest"
          secrets="$secrets,AIRWALLEX_CLIENT_ID=live-airwallex-client-id:latest,AIRWALLEX_API_KEY=live-airwallex-api-key:latest"
          secrets="$secrets,AIRWALLEX_WEBHOOK_SECRET=live-airwallex-webhook-secret:latest"
          secrets="$secrets,SMTP_ADDRESS=live-smtp-address:latest,SMTP_USERNAME=live-smtp-username:latest,SMTP_PASSWORD=live-smtp-password:latest"
          if [ "$GOOGLE_CALENDAR" = "1" ]; then
            secrets="$secrets,GOOGLE_CALENDAR_CLIENT_ID=live-google-calendar-client-id:latest,GOOGLE_CALENDAR_CLIENT_SECRET=live-google-calendar-client-secret:latest"
          fi
          [ "$BLOCKED_WORDS" != "1" ] || secrets="$secrets,BLOCKED_WORDS=live-blocked-words:latest"
          if [ -n "$APPLE_SIGN_IN_KEY_ID" ]; then
            settings="$settings|APPLE_TEAM_ID=$APPLE_TEAM_ID|APPLE_SIGN_IN_KEY_ID=$APPLE_SIGN_IN_KEY_ID"
            secrets="$secrets,APPLE_SIGN_IN_KEY=live-apple-sign-in-key:latest"
          fi
          echo "SETTINGS=$settings" >> "$GITHUB_ENV"
          echo "SECRETS=$secrets" >> "$GITHUB_ENV"

      # Once, before any server starts: two servers changing the database at the same moment stop each other.
      # The same job, with other words, is what docs/deploy/live.md runs by hand (the staff list, the reviewers).
      - name: Prepare the database
        env:
          VERSION: ${{ steps.version.outputs.version }}
        run: |
          gcloud run jobs deploy "$TASK" --project "$PROJECT" --region "$REGION" \
            --image "$IMAGE:$VERSION" --command ./bin/rails --args db:prepare \
            --service-account "$RUN_ACCOUNT" --set-cloudsql-instances "$CLOUD_SQL" \
            --max-retries 0 --task-timeout 30m --memory 2Gi --cpu 1 \
            --set-env-vars "$SETTINGS" \
            --set-secrets "$SECRETS,REVIEW_COACH_PASSWORD=live-review-coach-password:latest,REVIEW_STUDENT_PASSWORD=live-review-student-password:latest" \
            --execute-now --wait --quiet

      - name: The web server
        env:
          VERSION: ${{ steps.version.outputs.version }}
        run: |
          gcloud run deploy "$WEB" --project "$PROJECT" --region "$REGION" \
            --image "$IMAGE:$VERSION" --args=./bin/rails,server \
            --service-account "$RUN_ACCOUNT" --set-cloudsql-instances "$CLOUD_SQL" \
            --allow-unauthenticated --ingress internal-and-cloud-load-balancing \
            --min-instances 1 --max-instances 4 --memory 1Gi --cpu 1 --timeout 3600 --cpu-throttling --cpu-boost \
            --set-env-vars "$SETTINGS" --set-secrets "$SECRETS" --quiet
          # After someone sent visitors to an older revision by hand, a release would otherwise get none.
          gcloud run services update-traffic "$WEB" --project "$PROJECT" --region "$REGION" --to-latest --quiet

      # "off" takes the worker away: what is waiting stays in the database, and "on" makes the worker again.
      - name: The jobs worker
        env:
          VERSION: ${{ steps.version.outputs.version }}
          JOBS: ${{ inputs.jobs }}
        run: |
          there=0
          if gcloud run worker-pools list --project "$PROJECT" --region "$REGION" --format 'value(metadata.name)' > pools.txt; then
            grep -qx "$WORKER" pools.txt && there=1
          else
            echo "::error::Couldn't see whether the jobs worker is there."; exit 1
          fi
          if [ "$JOBS" = "off" ]; then
            [ "$there" = 0 ] || gcloud run worker-pools delete "$WORKER" --project "$PROJECT" --region "$REGION" --quiet
            echo "Jobs: OFF. No lesson is charged and no notice goes out." >> "$GITHUB_STEP_SUMMARY"; exit 0
          fi
          if [ "$JOBS" != "on" ] && [ "$there" = 0 ]; then
            echo "Jobs: still OFF." >> "$GITHUB_STEP_SUMMARY"; exit 0
          fi
          gcloud run worker-pools deploy "$WORKER" --project "$PROJECT" --region "$REGION" \
            --image "$IMAGE:$VERSION" --args=./bin/jobs --instances 1 \
            --service-account "$RUN_ACCOUNT" --set-cloudsql-instances "$CLOUD_SQL" --memory 2Gi --cpu 1 \
            --set-env-vars "$SETTINGS" --set-secrets "$SECRETS" --quiet
          for _ in $(seq 1 30); do
            curl -fsS -m 20 https://api.hicoach.app/up/jobs && { echo "Jobs: on, and running." >> "$GITHUB_STEP_SUMMARY"; exit 0; }
            sleep 10
          done
          echo "::error::The jobs worker was released, but https://api.hicoach.app/up/jobs doesn't say it is running."; exit 1

  coach-app:
    name: Publish coach.hicoach.app
    needs: backend
    if: inputs.coach_app
    runs-on: ubuntu-latest
    environment: live
    timeout-minutes: 20
    permissions:
      contents: read
      id-token: write
    defaults:
      run:
        working-directory: mobile
    steps:
      - name: Check out the same version
        uses: actions/checkout@v7
        with:
          ref: ${{ needs.backend.outputs.version }}

      - name: Sign in to Google Cloud (no stored key)
        uses: google-github-actions/auth@v3
        with:
          workload_identity_provider: ${{ vars.GCP_WORKLOAD_IDENTITY_PROVIDER }}
          service_account: ${{ vars.GCP_DEPLOY_SERVICE_ACCOUNT }}

      - name: Set up Flutter (same version as codemagic.yaml)
        uses: subosito/flutter-action@v2
        with:
          flutter-version: 3.50.1
          channel: stable
          cache: true

      - name: Build the coach app for the browser
        run: |
          flutter pub get
          flutter build web --release --dart-define=API_BASE_URL=https://api.hicoach.app --dart-define=STUDENTS_ON_WEBSITE=true \
            --dart-define=GOOGLE_CLIENT_ID=${{ vars.LIVE_GOOGLE_WEB_CLIENT_ID }} \
            --dart-define=APPLE_SERVICE_ID=${{ vars.LIVE_APPLE_WEB_CLIENT_ID }}

      - name: Set up Node.js for the Firebase CLI
        uses: actions/setup-node@v7
        with:
          node-version: "22"

      - name: Publish
        run: npx --yes firebase-tools@15.38.1 deploy --only hosting --project hicoach-app --non-interactive
```

### If the repository is private

The second draft. "Required reviewers" doesn't work then, so three other things have to be true at once: it runs from `main`, the words
`RELEASE LIVE` were typed, and the GitHub user who pressed the button is the one named in a repository variable, `LIVE_RELEASER`. If that
variable is missing, nobody can release. A run that doesn't pass shows as "skipped", and nothing has happened.

Everything else is the first draft. Four changes:

1. Under `inputs:`, one more:

   ```yaml
         confirm:
           description: "Type RELEASE LIVE"
           type: string
           required: true
   ```

2. In the job `backend`, this `if:` in place of the first draft's. `triggering_actor` is whoever pressed "Re-run", so nobody else can repeat your run:

   ```yaml
       if: >-
         github.ref == 'refs/heads/main' && inputs.confirm == 'RELEASE LIVE' &&
         github.actor == vars.LIVE_RELEASER && github.triggering_actor == vars.LIVE_RELEASER
   ```

3. Take the line `environment: live` out of both jobs. The `LIVE_` names of step 4 are then added under **Settings → Secrets and variables → Actions →
   Variables**. `coach-app` needs no `if:` of its own for this: it waits for `backend`, and is skipped with it.
4. Google must accept `main` and not the environment. Without this change, any branch that names the environment could release:

   ```sh
   (
   set -euo pipefail
   P=hicoach-live; SA=github-live-deploy@$P.iam.gserviceaccount.com
   POOL=projects/$(gcloud projects describe hicoach-app --format='value(projectNumber)')/locations/global/workloadIdentityPools/github
   WHO=principal://iam.googleapis.com/$POOL/subject/repo:HiCoach-Pte-Ltd/HiCoach-v2
   gcloud iam service-accounts add-iam-policy-binding $SA --project $P --role=roles/iam.workloadIdentityUser --member="$WHO:ref:refs/heads/main" > /dev/null
   gcloud iam service-accounts remove-iam-policy-binding $SA --project $P --role=roles/iam.workloadIdentityUser --member="$WHO:environment:live" > /dev/null
   echo "Only main can release now."
   )
   ```

   To undo it, swap the words `add` and `remove`. It costs nothing.

**It is weaker than the first draft.** It stops a slip and another person's press. It doesn't stop somebody who can change `main`, because the check is
in a file on `main`. So `main` needs a rule that changes come by pull request (**Settings → Rules**), which on a private repository needs a paid plan **(not checked)**.
