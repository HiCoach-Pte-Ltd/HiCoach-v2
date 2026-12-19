# What only Joshua can do, in the shortest order (16 Dec 2026)

Claude can't sign in to Google Cloud, Firebase, Apple's developer account, App Store Connect or Airwallex, so
these steps are Joshua's. Everything else on the roadmap's "Things only Joshua can do" list is either done or
handed to Claude. Since 16 Dec 2026, Claude can use Codemagic itself (a Codemagic API token is saved in the
Default cloud environment): it fills the `hicoach_app_config` group, starts test builds and reads their logs.

Each step says what it unblocks. Do them in any order; the first three are the ones most things wait on.

## 0. AWS: switch the rehearsal key back on (2 minutes)

Done 17 Dec 2026: the second copy was loaded, and the key is inactive again. Next time, the same steps.

AWS console → IAM → Users → `hicoach-rehearsal-claude` → Security credentials → Access keys. If the key shows
**Inactive**: Actions → **Activate**. If there is no key, make one (`docs/migration/rehearsal-aws-steps.md`,
part 1, steps 1.19 to 1.22) and put its two values in the Claude environment "HiCoach Testing" (step 2 of
that page). Then tell Claude: it starts a session there, looks at v1's settings without changing anything,
and waits for your "go" in that session. After the load, step 10 makes the key inactive again.

## 1. Apple developer account: four ticks (5 minutes)

Done 16 Dec 2026.

developer.apple.com → Account → Certificates, IDs & Profiles → Identifiers → `com.app.hiCoach`. Tick
**Sign In with Apple**, **Associated Domains**, **Push Notifications** and **Time Sensitive Notifications**
(some may already be on), then **Save**, and confirm the dialog about profiles.

Unblocks the iPhone test build: the app asks for all four, and Apple refuses to sign it until the App ID
has them. Then tell Claude; it starts the build. (Claude's test build of 16 Dec 2026: everything passed,
the Android build included, up to "Build iOS app (IPA)", which failed after signing was set up, as on 14 Dec.
Codemagic keeps no logs or files of a failed build that its API can read, so the cause is inferred: the
signing profile comes from the App ID, and Associated Domains and Time Sensitive Notifications were added
to the app after the App ID was last changed.)

## 1b. Renew the signing profile Codemagic keeps (5 minutes)

Found 16 Dec 2026 from the iOS build's log: `Provisioning profile "hicoach_app_store_profile" doesn't include
the Time Sensitive Notifications capability`. The profile was made before the ticks in step 1.

1. developer.apple.com → Certificates, IDs & Profiles → **Profiles** → `hicoach_app_store_profile` (it now shows
   Invalid) → **Edit** → **Save** → **Download**.
2. Codemagic → Teams → **Code signing identities** → **iOS provisioning profiles**: delete the old
   `hicoach_app_store_profile` and upload the downloaded file with the same reference name (or press **Fetch
   profiles**, which gets it from Apple through the App Store Connect key).

Then tell Claude; it starts the build.

## 1c. Google Play: the full-screen notice declaration (5 minutes)

Found 16 Dec 2026: the first Android upload reached Google Play, then Play refused the internal release:
"You must let us know whether your app uses any full-screen intent permissions". Play Console → HiCoach →
**App content** (Policy) → **Full-screen intent**: say the app uses it for the coach's lesson-request alarm,
and that HiCoach is not a calling or alarm-clock app. On Android 14 and later the coach is then asked to allow
the alarm.

18 Dec 2026: Joshua uploaded that same bundle (2.0.0, version code 25) by hand and released it to internal
testers; Play took it without asking for this declaration, and App content had no full-screen form to fill.
If a later Codemagic upload is refused with the same words again, the form should then be under App content
→ Need attention.

## 2. Firebase: six values into Codemagic (10 minutes)

Done 16 Dec 2026.

Firebase console → the project the live app uses → gear → **Project settings**.
- **General**: copy **Project ID** and **Project number**.
- Same page, **Your apps**: the Android app `com.app.hiCoach` and the iPhone app `com.app.hiCoach` each show an
  **App ID**. Each app's config file (google-services.json / GoogleService-Info.plist) shows its **API key**
  (`current_key` / `API_KEY`). Copy the values only; don't upload the files anywhere.

In Codemagic → Teams → Global variables and secrets → group `hicoach_app_config`, add
`FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID` (the project number), `FIREBASE_ANDROID_API_KEY`,
`FIREBASE_ANDROID_APP_ID`, `FIREBASE_IOS_API_KEY`, `FIREBASE_IOS_APP_ID`. These are not secret (they ship
inside every copy of the app), so you can instead paste the six values to Claude and it adds them.

While you are in **Project settings → Cloud Messaging**: under Apple app configuration, if there is an
**APNs Authentication Key**, nothing to do. If there is only a certificate, or nothing, make a key in the
Apple developer account (Keys → +, tick Apple Push Notifications service) and upload it here.

Unblocks push notifications on the test build.

## 3. Google Cloud: one paste in Cloud Shell (5 minutes)

Done 16 Dec 2026.

console.cloud.google.com, project `hicoach-app`, the **>_** button at the top right. Paste this and press
Enter. It asks for the Firebase Project ID from step 2.

```sh
PROJECT=hicoach-app
REGION=asia-southeast1
BUCKET=hicoach-staging-media
RUN_SA=hicoach-staging-run@$PROJECT.iam.gserviceaccount.com
gcloud config set project $PROJECT
read -r -p "Paste the Firebase Project ID and press Enter: " FCM_PROJECT

# Photo and video uploads on the test site (staging.md, step 5)
gcloud services enable storage.googleapis.com iamcredentials.googleapis.com
gcloud storage buckets create gs://$BUCKET --location=$REGION --uniform-bucket-level-access --public-access-prevention
cat > /tmp/cors.json <<'JSON'
[{"origin": ["https://coach.hicoach.app", "https://hicoach-coach.web.app",
              "https://hicoach-backend-staging-139369729295.asia-southeast1.run.app"],
  "method": ["PUT", "GET"],
  "responseHeader": ["Content-Type", "x-goog-content-length-range"],
  "maxAgeSeconds": 3600}]
JSON
gcloud storage buckets update gs://$BUCKET --cors-file=/tmp/cors.json
gcloud storage buckets add-iam-policy-binding gs://$BUCKET --member=serviceAccount:$RUN_SA --role=roles/storage.objectAdmin
gcloud iam service-accounts add-iam-policy-binding $RUN_SA --member=serviceAccount:$RUN_SA --role=roles/iam.serviceAccountTokenCreator

# Push from the test site through Firebase (staging.md, step 12)
gcloud services enable fcm.googleapis.com --project "$FCM_PROJECT"
gcloud services enable fcm.googleapis.com --project $PROJECT
gcloud projects add-iam-policy-binding "$FCM_PROJECT" --member="serviceAccount:$RUN_SA" \
  --role=roles/firebasecloudmessaging.admin --condition=None

# Google Calendar (staging.md, step 11, part 1)
gcloud services enable calendar-json.googleapis.com

echo "Done. Bucket: $BUCKET  Firebase project: $FCM_PROJECT"
```

If it says the bucket name is taken, the bucket may already exist from an earlier try: that is fine.

Then GitHub (Claude can't set these: GitHub refuses it this way): HiCoach-v2 → Settings → Secrets and
variables → Actions → **Variables** tab → New repository variable, twice:
- `STAGING_MEDIA_BUCKET` = `hicoach-staging-media`
- `STAGING_FCM_PROJECT` = the Firebase Project ID

Then Actions → Staging → Run workflow. Unblocks photo and video uploads (issue #252) and the test site's
pushes reaching Firebase.

## 3b. Sign-in with Google and Apple: the client ids (20 minutes)

Checked on 16 Dec 2026: none is set anywhere for v2. The test site's student pages show no Google button, the
admin panel says "GOOGLE_WEB_CLIENT_ID is missing", and the coach web app was built with no Google or Apple
id. Without them, only email and password sign-in works, on the test site and in the test build.

1. `docs/deploy/staging.md`, step 4: the Google web client and the Apple Services ID.
2. Also in Google Cloud → Credentials → Create credentials → OAuth client ID: an **iOS** client for bundle ID
   `com.app.hiCoach` (or the existing one the live app uses). It shows a **Client ID** and an **iOS URL
   scheme** (the reversed client id).
3. These ids are not secret. Paste them to Claude (the web client id, the iOS client id and its URL scheme,
   the Services ID) and it fills the Codemagic group (`GOOGLE_CLIENT_ID`, `GOOGLE_IOS_CLIENT_ID`,
   `GOOGLE_REVERSED_CLIENT_ID`, `APPLE_SERVICE_ID`, `APPLE_REDIRECT_URI`). The four GitHub variables in
   step 4 of `staging.md` stay yours to add.

## 4. Google Calendar's key (15 minutes)

`docs/deploy/staging.md`, step 11, items 2 to 4 (the API was switched on by step 3 above), then its Cloud
Shell block, then the GitHub variable `STAGING_GOOGLE_CALENDAR` = `1`. After it, connect one Google account
of yours once in the coach app (Settings → Google Calendar → Connect) and once on hicoach.app/account/calendar:
Google's sign-in can't be done by Claude. When that works, submit the app in Google Auth Platform →
Verification centre (Claude writes the reasons and the video script; ask).

## 5. Airwallex (20 minutes, plus emails)

- The webhook: `docs/deploy/staging.md`, step 9 (the Airwallex sandbox page, then a Cloud Shell paste, then
  the GitHub variable `STAGING_AIRWALLEX_WEBHOOK` = `1`).
- Emails to Airwallex, before real payments: the fees for a card check, a payout, a chargeback and a refund;
  the written copy of what Neil said on 11 Dec; turning on a name per payment ("dynamic descriptor") so card
  statements read HICOACH; and registering hicoach.app for Apple Pay and Google Pay. Claude can draft these.

## 6. On the test build, once it is on your phones

The roadmap's "Things only Joshua can do" lists the tries: notifications with the app closed, Apple Calendar
as Daniel and as Lisa, and the links that open the app. Each needs a real phone in your hand.

## 7. Before the first App Store release with v2

- App Store Connect → the app → App Privacy: add "calendar busy times, linked to the user, for app
  functionality, not tracking".
- Play Console → App content: the full-screen notice declaration (HiCoach isn't a calling or alarm app).
- Once v2 has replaced v1 in production on Google Play: Play Console → App content → **Advertising ID**:
  change the answer to **No**. The "Yes" saved on 26 Sep 2025 is v1's; v2 asks for no advertising ID
  permission and has no analytics or ads library (checked in the 2.0.0 bundle, 18 Dec 2026). Until then,
  Play's error that a v2 release lacks the advertising ID permission is skipped with **Release without
  permission** (Play won't save "No" while v1's release is live; seen 19 Dec 2026). So Codemagic uploads
  each Android build as a draft, and Joshua presses Save and publish on Internal testing. When this answer
  becomes "No", set `submit_as_draft` in `codemagic.yaml` back to `false`.
- At the same time: App content → **Location permissions**. The ACCESS_FINE_LOCATION declaration filled on
  18 Dec 2026 is for v1's release; v2 asks for no location permission. Once no active release asks for it,
  check that Play no longer lists it.

## Already done, nothing to do

- The privacy policy's Apple Calendar section: reviewed by Claude in place of the lawyer, your decision of
  16 Dec 2026. #395 is ready; merging it publishes hicoach.app.
- The rehearsal copy: Google Cloud side done 12 Dec. The AWS side is Claude's, on the "HiCoach Testing"
  environment, but on 16 Dec AWS refused its login ("the security token is invalid": the key is inactive or
  deleted). See step 0 below.
- The OpenWeather secret: unused; it can stay or be deleted (`docs/deploy/staging.md`, step 6).
