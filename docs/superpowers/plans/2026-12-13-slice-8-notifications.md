# Slice 8: notifications that reach a closed phone

Plan of 13 Dec 2026. The rules are in the spec, `docs/requirements.md`, under "Notifications (Decided): only
at critical times." and the notifications check under "The app". Where the spec is silent, this plan chose,
and each choice is written into that section under "Slice 8's choices", marked "Recommended: Claude's choice,
13 Dec 2026". Joshua can change any of them.

**Goal:** what HiCoach tells a person reaches their phone even when the app is closed: push for every notice,
the reminders for things waiting on an answer, the student's lesson reminder, the coach's daily briefing, and
the coach's alarm over the lock screen. Silent mode is respected.

**How:** the backend sends through Firebase Cloud Messaging's HTTP v1 API, signed in as the service account
the server already runs as, so no key file exists anywhere. The words of every notice are written on the
server; the app shows them and opens the screen a notice is about, through the same addresses that open the
app from a link (slice 7, piece 7).

## What exists today

- **Notices are recorded, not sent.** `Notify.record` (`backend/app/services/notify.rb`) writes a
  `Notification` row. 59 files call it, for 86 kinds (`Notification::KINDS`). `sent_at` is never set
  and `channel` is always `in_app`.
- **Who reads them:**
  - `Emails::Urgent` and `Emails::UrgentClass` email the person paying, at the moment of recording, for the
    kinds where a lesson or a class place is lost without them (bank approval, a hold that failed or was lost,
    unpaid, the waiting list, a month of a class, a package that didn't renew). The email is skipped for
    someone who pressed "I no longer want to receive reminders".
  - `Emails::PriceChange` emails one message for all the notices of one price change.
  - `Rain::Notices.open_for` shows the rain notice as a card over the coach app, through
    `GET /api/v1/coach/requests`; closing it sets `read_at`. This is the only place `read_at` is used.
  - `CardHoldsJob` and `ClassPaymentsJob` look for an earlier bank-approval notice so they don't send a second.
- **Nobody reads the rest.** The coach's alarm-style pop-up (`mobile/lib/features/schedule/requests_alarm.dart`)
  and the student's "Waiting for you" lists are built from what waits (`Coach::Requests`, `Student::Home`), not
  from notices. Neither app has a list of notices. The spec says "The student's pages don't show the notice's
  words yet."
- **The pop-up** shows everything on the coach's Requests list except disagreements (`CoachRequest.alarms`).
  It asks the server every minute while the app is open. Snooze is kept on the server
  (`coach_profiles.requests_snoozed_until`, 30 minutes).
- **Sign-ins** are rows in `allowlisted_jwts`, 30 days each. Signing out deletes the row; switching an account
  off and changing a password delete all of a person's rows with `delete_all`, so no Rails callback runs.
- **The import from v1** (`Import::V1::Quiet`) already refuses to queue a job or make a web request while it
  runs, so it can't send a push either.
- **The phone app has no Firebase at all**: no `firebase_core`, no `firebase_messaging`, no Analytics. The
  config files `google-services.json` and `GoogleService-Info.plist` are in `.gitignore` and must never be
  committed. Codemagic passes the app's settings with `--dart-define` from its group `hicoach_app_config`
  (`codemagic.yaml`), and the browser build gets only `API_BASE_URL` (`.github/workflows/staging.yml`).
  `Runner.entitlements` has Sign in with Apple and Associated Domains, no push.
- **Firebase itself:** the live app sends push through Firebase, and v2 keeps that Firebase project
  (`docs/migration/v1-findings.md`). Push tokens are not carried over from v1. The website and the coach app
  in the browser are on Firebase Hosting in the Google Cloud project `hicoach-app`, where the test site runs.
- **The test site** (`docs/deploy/staging.md`): Cloud Run service `hicoach-backend-staging` running as
  `hicoach-staging-run`, with its timed jobs inside the server (`SOLID_QUEUE_IN_PUMA`, `config/recurring.yml`).
  It switches off after 15 idle minutes, so a timed job runs only while it is awake. An open app keeps it
  awake, because the app asks every minute. Google Cloud's own login for the server (`googleauth`'s
  application default credentials) is already used by `MediaStore::Gcs`.

## Pieces

Each piece is one pull request. Where a piece needs a server part and a screen, the server goes first and the
screen follows on a new branch from `main`. The order is Recommended, for Joshua to change.

1. **The phone a sign-in uses (server).** A table of push devices: the Firebase token, iPhone or Android, the
   sign-in it belongs to, whether the phone allows notifications and the alarm, the app's version, last seen.
   `POST /api/v1/devices` records or updates the phone (a token already held by another login moves to this
   one); `DELETE /api/v1/devices` with the token in the body removes it (built 13 Dec with the token in the
   body, not the address, so it never reaches a log). The device row points at its `allowlisted_jwts` row with a
   database-level cascade, so signing out, switching off, a password change and the 30 days running out all
   remove it, even through `delete_all`. Tests: a stranger can't remove someone else's phone; the same request
   twice keeps one row; signing out leaves no device.
2. **Firebase in the app, asking once and telling the server (app).** `firebase_core` and
   `firebase_messaging`, started only on a phone build that has the Firebase settings (six `--dart-define`
   values, see "Waiting on Joshua"); the browser build and the tests run without Firebase. After the first
   sign-in, on the first Home, the app asks once for notifications with one line saying why; it sends the token
   and the permission to piece 1's endpoint, again when the token changes and each time the app comes to the
   front. On sign-out it removes the phone and deletes the token on the phone. `aps-environment` goes into
   `Runner.entitlements`, and `codemagic.yaml` passes the six values. Tested with a stand-in for Firebase.
3. **Sending (server).** `Push.current` picks the sender, as `MediaStore.current` does:
   - `Push::Fcm` when `FCM_PROJECT` is set: one HTTP v1 message per phone, signed in with the server's own
     service account (scope `firebase.messaging`). A token Firebase calls unregistered or invalid is removed;
     a busy or failing Firebase is tried again with a pause, a few times.
   - `Push::Recorder` when it isn't (the test site until Joshua's step, and development): it sends nothing
     and records what would have been sent. Tests use `Push::Fake`.
   - Every attempt is a row (who, which phone, the kind, the words, the address it opens, and "sent",
     "recorded only" or "failed" with Firebase's answer), kept 90 days, as `docs/data-retention.md` says
     for push records (deleting them is slice 15's clean-up job, with the notices).
   - `Notify.record` queues the push after the notice is saved for good (as the urgent email does). The
     words and the address for each kind come from one place, `Push::Words`. This piece writes them for what
     waits on an answer, the urgent kinds and the rain notice; a kind with no words yet isn't pushed, and a
     test lists those. `lesson_cancelled_account_off` is never pushed: the spec says that notice is in the app
     only.
   - A message is marked as an alarm (a coach's request, report or reminder; the briefing) or ordinary. For
     now both go as ordinary Firebase notifications, with the iPhone's `interruption-level` already set to
     `time-sensitive` on alarms; piece 8 changes the Android alarm.
   - The admin panel's student and coach pages get a "Phone notices" section: the person's phones (no token
     shown, only the platform, the app's version and when last seen) and their last 50 pushes with what each
     said and what happened to it.
   - `docs/deploy/staging.md` gets the step for Joshua that lets the test site send (see "Waiting on Joshua"),
     and `.github/workflows/staging.yml` passes `FCM_PROJECT` from the GitHub variable `STAGING_FCM_PROJECT`.
4. **Opening a push (app).** With the app in front, no system notice shows: the app reads again what the push
   is about at once (the requests and the pop-up, the rain card, the chat), instead of waiting for its
   one-minute check. With the app in the background or closed, tapping the notice opens its address through
   `web_links.dart` (slice 7, piece 7), switching to the coach or student side first when it belongs to the
   other. Android's notice channels: "Requests and alarms", "Reminders", "Messages", "Other". All of them play
   the phone's notification sound, so silent mode silences them.
5. **Words for every other notice, and chat messages (server).** `Push::Words` for the remaining kinds, on
   both sides, each in the words the app or hicoach.app already uses for that change where they exist. A new
   chat message pushes to the other side with the sender's name and the start of the message; the phone shows
   one notice per chat, the newest. A staff message comes from "HiCoach". The app ignores a chat push while
   that chat is open on screen. After this piece every kind but one has words, and the test from piece 3
   checks that. Split in two (13 Dec 2026): 5a, words for every remaining kind; 5b, chat message pushes.
6. **The reminder schedule (server).** A job every minute works out what is due, from what waits now (not from
   notices), so a request answered a second ago is never reminded:
   - For the coach: everything the pop-up lists (bookings, weekly requests, students' requests to move,
     weather reports, no-show reports, lost holds, late class cancellations). For the student: lesson links
     and the coach's requests to move a lesson. Disagreements get none, as the spec keeps them out of the
     pop-up.
   - The spec's times: every 4 hours, between 8 am and 10 pm; 24 hours and 3 hours before the lesson; every
     30 minutes in the last 3 hours, at any hour; every 10 minutes for a weather report until the coach answers
     or the lesson ends.
   - One push per person per run: "3 requests are waiting for your answer", naming the soonest.
   - A coach's snooze holds their reminders and alarm for its 30 minutes, on every device.
   - A run the server missed while asleep (the test site) is made up at its next run if it is still before
     the next reminder and the lesson.
   - The admin panel's "Phone notices" shows each waiting thing's next reminder time.
7. **The student's lesson reminder and the coach's daily briefing (server).**
   - The lesson reminder: an ordinary notice a day before free cancelling ends (2 days before a lesson with a
     1-day window), to everyone who can cancel it, for lessons and group class places. "Your lesson with
     Daniel is on Sat 19 Dec, 9:00 am. If you can't make it, cancel in the app by Fri 18 Dec, 9:00 am."
   - The briefing: at 8 pm, an alarm to each coach with a lesson or class tomorrow: "Tomorrow: 4 lessons, the
     first at 7:00 am". `GET /api/v1/coach/briefing` gives tomorrow's list for the screen. It is on unless the
     coach turns it off (piece 10).
   - Both run from the same every-minute job, and both are made up after a sleeping server as in piece 6 (the
     briefing until 10 pm).
8. **The alarm when the app is closed (app, with one server change).**
   - Android: alarm pushes become data-only, high-priority messages, and the app's background handler shows a
     notice with a full-screen intent (`flutter_local_notifications`), so the pop-up opens over the lock screen
     as the phone's own alarm does. On Android 14 and later the coach is asked once to allow full-screen
     notices, with a button to the phone's setting; without it the notice still shows, as a heads-up. The
     sound is the notification sound, never the alarm sound, so silent mode silences it.
   - iPhone: time-sensitive notices, with `com.apple.developer.usernotifications.time-sensitive` in
     `Runner.entitlements`. They get through Focus when the coach allows it, and follow the silent switch.
     Tapping opens the pop-up.
   - Not AlarmKit and not Apple's critical alerts: both ring through silent mode, which Joshua ruled out on
     11 Dec 2026.
   - Between 10 pm and 8 am a new request's first notice comes without the alarm, unless the lesson starts
     within 3 hours.
9. **The briefing screen (app).** The briefing opens as an alarm-style screen over the lock screen (Android)
   or from the notice (iPhone): tomorrow's lessons and classes from piece 7's endpoint, each with its time,
   student or class and place, dismissed with a swipe. Without a connection it shows the notice's own line.
10. **Notification settings (server, then app).** The server keeps the coach's briefing switch
    (`GET` and `PATCH /api/v1/me/notifications`). The screen, from the coach's "Your profile and settings" and
    the student's Account tab: whether this phone shows notifications, with a button to the phone's settings
    when it doesn't; for a coach, whether the alarm can show (full-screen on Android, time-sensitive on iPhone)
    and the "Daily briefing at 8 pm" switch. A line says that notices about things waiting on an answer can't be
    turned off. In the browser the screen says notices come through the phone app.
11. **People with the app leave the urgent emails (server).** An urgent email is skipped when the push of the
    same notice reached at least one of the person's phones: Firebase took it, and that phone last said it
    allows notifications. Otherwise the email goes as today. The check runs after the push, so the email waits
    for it. Price emails keep going to everyone, since the spec says they come "on top of the notice in the app".
12. **The list of notices (server, then app).** `GET /api/v1/notifications`: a person's notices from the last
    90 days, newest first, each with its words and address, and marking them read. In both apps, a bell on Home
    with the number unread opens the list; a row opens its screen. `docs/data-retention.md` already expects
    this list ("Only recent ones are shown").

## Rules for every piece

- Every change comes with tests. A test never reaches Firebase: it uses `Push::Fake` or the app's stand-in.
- The app works out no words, money, credit or deadline. Every notice's words and its address come from the
  server.
- An endpoint that records or removes something can be sent twice by a phone with a bad connection, and is
  tested with the same request twice.
- Endpoints answer only for the signed-in login; a stranger's device or notice is `404 not_found`.
- No key, token or config file goes into the repo. The server signs in to Firebase as its Cloud Run service
  account; the app's Firebase settings come from Codemagic. A push token is never shown on a screen or in a log.
- Nothing in this slice runs during the v1 import (`Import::V1::Quiet` already stops it).
- Screens follow `docs/brand.md` and the anti-slop rules (`.claude/skills/antislop`): tap targets of 44 to
  48px, Semantics labels, text scaling and the reduce-motion setting. A notice's words follow the brand's copy
  rules ("lesson", not "class" or "session", for a booked hour).
- `docs/api/README.md` gets each new endpoint in the same pull request.

## What can be tried where

| Where | What it can show |
| --- | --- |
| The test site, through the API and the admin panel | Pieces 1, 3, 5, 6, 7, 10 and 11's server parts. Register a made-up phone for Lisa or Daniel through the API; book, decline, report weather; then read "Phone notices" in the admin panel: what would be sent, to which phone, when the next reminder is due. Before Joshua's Firebase step everything there is "recorded only". After it, a made-up token comes back "failed: unregistered" and is removed, which proves the server reaches Firebase |
| The test site, timed parts | Reminders, the lesson reminder and the 8 pm briefing run only while the test backend is awake. Keep the app open in a browser (it asks every minute) around the time to watch them, or read the made-up run after it wakes |
| The coach app in a browser (coach.hicoach.app) | The settings screen's browser state, the list of notices (piece 12), the bell's number. No push: the web app sends none |
| A real phone (the Codemagic test build, already on Joshua's list) | Everything else: asking for permission, the token reaching the server, a push arriving with the app closed, tapping it, Android's full-screen alarm over the lock screen, the iPhone's time-sensitive notice through Focus, silent mode, the briefing screen, a chat push |

## Costs

Firebase Cloud Messaging is free. So is Apple's push service, which comes with the Apple Developer membership
HiCoach already pays. The Play Console declaration is free. Nothing here needs a new paid Google Cloud service:
the sender runs inside the existing server and worker, and the every-minute job joins the ones already running.
The test backend is not kept awake for the timed parts; doing that would cost about US$60 a month, so it is not
in this plan. Each Codemagic test build uses part of the plan's 500 free macOS minutes a month. Nothing in this
plan costs money.

## Waiting on Joshua

None of these block building: every piece is built and tested with the stand-ins, and its server part can be
tried on the test site as "recorded only". They block push reaching a real phone.

1. **The test site may send through Firebase** (needed to see piece 3 reach Firebase): in Cloud Shell, turn on
   the Firebase Cloud Messaging API and give `hicoach-staging-run` the role "Firebase Cloud Messaging API
   Admin" in the Firebase project the live app uses, then the GitHub variable `STAGING_FCM_PROJECT`. Piece 3
   writes the exact block into `docs/deploy/staging.md`. No key is made or copied.
2. **The Firebase settings for Codemagic** (needed for any push on a test build, from piece 2): six values from
   the Firebase console (Project settings, Your apps, the Android and the iPhone app `com.app.hiCoach`) into the
   Codemagic group `hicoach_app_config`: `FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID`,
   `FIREBASE_ANDROID_API_KEY`, `FIREBASE_ANDROID_APP_ID`, `FIREBASE_IOS_API_KEY`, `FIREBASE_IOS_APP_ID`.
   Piece 2 writes this into the header of `codemagic.yaml`.
3. **An APNs key in Firebase** (needed for push to iPhones): Firebase console, Project settings, Cloud
   Messaging, Apple app configuration. If the live app has a key there already, nothing to do. If it has a
   certificate, add a key (made in the Apple developer account, a `.p8` file uploaded straight to Firebase and
   never stored anywhere else): a key works for TestFlight and the App Store alike and doesn't run out.
4. **Push and time-sensitive notices on the App ID** (before Codemagic's first iOS build after piece 2): in
   the Apple developer account, turn on "Push Notifications" (probably on already for the live app) and "Time
   Sensitive Notifications" for `com.app.hiCoach`, so Codemagic's signing profile carries them. Without them
   the build's signing fails.
5. **Google Play's full-screen notice declaration** (before an Android build with piece 8 goes to Google Play,
   internal testing included): Play Console asks apps that use full-screen notices to declare why. HiCoach
   isn't a calling or alarm app, so on Android 14 and later the permission starts off and the app asks the
   coach to switch it on, as the spec's check says.
6. **The Codemagic test build** on a real iPhone and Android phone (already on the list), then: allow
   notifications, have Daniel get a booking request with the app closed, with the sound on and on silent.

At cutover the live server's service account gets the same role as step 1. That goes in the cutover's plan.

## Not in this plan

- "Add your card to keep your lesson" for cards that didn't move from v1 (the move from v1, 9.11). It is built
  in slice 15 on this slice's push and the urgent email (see the spec's choice for it).
- A notice when a saved card's permission ends. The spec says the student isn't told "yet", and nothing settles
  when they are.
- Crash reports, Firebase Analytics and the "Update required" screen ("The app itself" in the roadmap).
- Browser notifications: the spec rules them out.
- Deleting notices and push records after 90 days: the clean-up jobs in `docs/data-retention.md` are slice 15's.

## Progress

- 13 Dec 2026: this plan written, with its choices in the spec and the roadmap. Next: piece 1, the server part
  of recording a phone, on Joshua's go-ahead.
- 13 Dec 2026: piece 1 built (`feature/push-devices`). `push_devices` points at its `allowlisted_jwts` row
  with `on_delete: :cascade`, and the request finds its own row from the bearer token's `jti` and `aud`.
  Choices made while building (Recommended): the token goes in the body of `DELETE /api/v1/devices`, not
  in the address, because Rails and Cloud Run write the address to their logs; each sign-in has one phone,
  so a new token from it replaces the old one; all five fields are needed on every `POST`; a second removal
  is `404 not_found`, as removing an invited student twice is. Nothing deleted sign-ins whose 30 days had
  run out, so a daily sweep at 3:11 am (`AllowlistedJwt.sweep`) now does, which removes their phones. The
  rehearsal's contact scrub replaces `push_devices.token`. Next: piece 2, on Joshua's go-ahead.
- 13 Dec 2026: piece 2 built (`feature/push-in-the-app`), not tried on a phone yet (needs the Codemagic
  test build and the six Firebase values, "Waiting on Joshua" items 2 to 4). `firebase_core` 5.2.0 and
  `firebase_messaging` 17.1.0. The app reaches Firebase only through `PushPhone`
  (`mobile/lib/core/push/push_phone.dart`): `FirebasePushPhone` on an Android or iOS build with all six
  `--dart-define` values, built into `FirebaseOptions` in code; `NoPushPhone` in the browser build, a build
  missing any value, and tests, which use `FakePushPhone`. `PushDevices` sends
  `POST /api/v1/devices` when a sign-in starts (signing in, or opening signed in), when Firebase changes
  the token and each time the app comes to the front; a failed send is silent and goes again at the next
  of those. Signing out sends `DELETE /api/v1/devices` with the token in the body, then deletes the token
  on the phone, then ends the session as before (each step best effort, 10 seconds at most).
  `allows_alarm` is the iPhone's time-sensitive setting (true only with notifications on), which needs
  piece 8's entitlement, so it is false on every phone until then; Android sends false until piece 8.
  `app_version` is the build's name and number, "2.0.0 (41)". Choices made while building
  (Recommended): the ask is a sheet with one line and a "Continue" button that opens the phone's question
  (in the spec under "Slice 8's choices"); "once" is the phone's own record, which a reinstall clears, not
  a value the app keeps (an iPhone's Keychain outlives the app, so a kept value would never ask after a
  reinstall); `aps-environment` is `production`, matching Codemagic's App Store profile;
  `UIBackgroundModes` gets `remote-notification`. firebase_messaging 17 marks the registration token
  (`getToken`, `onTokenRefresh`, `deleteToken`) deprecated in favour of Firebase Installation IDs; the
  app keeps the token, which piece 3 sends to with the HTTP v1 API (a `shortcut:` comment in
  `firebase_push_phone.dart`). Next: piece 3, on Joshua's go-ahead.
- 13 Dec 2026: piece 3 built (`feature/push-sending`), not tried on the test site yet. `Notify.record` hands
  each notice to `Push.send_for`, which, after the notice is committed, queues one `PushJob` for each phone
  that allows notifications on a sign-in whose `exp` is still ahead. `Push.current` is `Push::Fcm` with
  `FCM_PROJECT`, `Push::Recorder` without it, `Push::Fake` in tests. `Push::Fcm` uses `googleauth`'s
  application default credentials (already used by `MediaStore::Gcs`); a 404, `UNREGISTERED`, or a 400 about
  `message.token` removes the phone; 429, 5xx, no connection and a failed sign-in raise `Push::Busy`, which
  the job tries 4 times in all. Every try is a `push_messages` row (token scrubbed from Firebase's answer).
  `Push::Words` has words for 21 kinds: the six coach requests and reports (alarms), the disagreement, the
  coach's request to move a lesson, the rain notice and the 13 urgent kinds, one of them (the lost hold)
  also among the six (the student gets the urgent
  email's words; the coach gets its own for a failed or lost hold and a lost class place). The admin panel's
  coach and student pages have "Phone notices". `docs/deploy/staging.md` step 12 is Joshua's, and
  `.github/workflows/staging.yml` passes `FCM_PROJECT` from `STAGING_FCM_PROJECT`. Choices made while
  building are in the spec under "Slice 8's choices" (the words of a push). Next: piece 4, on Joshua's
  go-ahead.
- 13 Dec 2026: piece 4 merged in #369 (13 Dec 2026). The web build was checked on the test site; not tried
  on a phone yet (waits on the Codemagic test build and Joshua's Firebase and Apple steps). `PushPhone` gained
  `arrivals` (`onMessage`), `taps` (`onMessageOpenedApp`), `opening()` (`getInitialMessage`, read once a
  run) and `makeChannels`; each push is a `PushNotice` (kind, address, alarm, channel, login).
  `PushOpening` (`mobile/lib/app/push_opening.dart`) starts with each sign-in once `PushDevices` has
  started Firebase. In front it invalidates the providers the one-minute checks already use, by family:
  requests and rain read `GET /api/v1/coach/requests` (the pop-up and the rain card) and the coach's
  Home; chat the unread number and the chat lists; anything else that side's Home and lesson lists. A tap
  opens the address through the router, switching side with `useSide` first; a whole address goes
  through `appScreenFor` or the browser (`openInBrowserProvider`, now shared with the router). Signed out
  the notice waits for the sign-in. The server adds `data.channel`, `data.user` (the login's id, so a
  notice for another login opens Home only) and `android.notification.channel_id`; `Push::Words`
  chooses the channel. iOS's foreground presentation options are set to none; Android's four channels
  are made with `flutter_local_notifications` 22.3.3, never initialised (23 needs compileSdk 37), which
  needs core library desugaring in `android/app/build.gradle.kts`; the manifest names "other" as
  Firebase's default channel. Choices are in the spec under "Slice 8's choices", "Opening a push". Next:
  piece 5, on Joshua's go-ahead.
- 13 Dec 2026: piece 5 split into 5a (words for every remaining kind) and 5b (chat message pushes). Piece 5a
  built (`feature/push-words`), server only. `Push::Words` has words for every kind but
  `lesson_cancelled_account_off`; the new ones are in `push/words/` by family (requests, lessons, classes,
  money, people), included into `Push::Words`. `Words.sides` says who each kind is told to (`COACH_ONLY`,
  `BOTH_SIDES`, else the student's side); a both-sided kind is the coach's when the lesson's coach is the
  person told. A student's holiday notice to the coach now carries `to_coach`, and a removed coach holiday's
  notice the coach's name, since the holiday is deleted. Every new kind is an ordinary notice in "Other".
  The words reuse the lesson page, the class page, the price email, the wallet and the holiday screens where
  they have them. `words_test.rb` checks each kind's title, body, address and alarm on each side, and walks
  every kind but one on a made-up record. Choices are in the spec under "Slice 8's choices". Next: piece 5b,
  on Joshua's go-ahead.
- 13 Dec 2026: piece 5a merged in #376 (13 Dec 2026), and tried on the test site: Daniel and Lisa each
  recorded a made-up phone, Lisa asked for a lesson and Daniel declined it, every step 200 or 204. The pushes
  themselves couldn't be seen there (the admin panel needs Google sign-in; no access to the logs); the tests
  cover them.
- 13 Dec 2026: piece 5b built (`feature/push-chat`), server, with app tests; not tried on the test site yet.
  `Chat::Post` hands each message to `Push.send_for_chat`, which after the commit queues one `ChatPushJob`
  for each phone of each reader: the other side, both sides for staff, never the writer, with the same
  phones rule as notices. The job waits `Push::CHAT_WAIT` (5 seconds) and sends nothing to a reader whose
  read mark (`coach_read_at`, `person_read_at`) is at or after the message: an open chat reads each message
  as it comes. `Chat::Live.listener?` only says who may listen, and the live connection can stay open while
  the app is in the background, so it isn't used. `Push::ChatWords` writes the words (kind `chat_message`,
  channel "messages", the writer's name, the message cut at a word near 100 characters, the chat on the
  reader's side). `Push::Fcm` adds `data.conversation`, Android's `notification.tag`, and the iPhone's
  `apns-collapse-id` header and `thread-id`, all `chat-<conversation id>`, on chat pushes only.
  `push_messages.message_id` (cascade, as `notification_id`) names the message; a chat row's body is empty,
  and "Phone notices" shows the writer and a link to the chat. The app needed no change: a chat push in front
  reads the unread number and the chat lists again and nothing else, and a tap opens the chat; tests now
  show both. Choices are in the spec under "Slice 8's choices". Next: piece 6, on Joshua's go-ahead.
- 13 Dec 2026: piece 5b merged in #377 (13 Dec 2026), and tried on the test site: Daniel and Lisa each recorded
  a made-up phone, Lisa wrote, Daniel read and replied, and Lisa's unread number went from 1 to 0. The pushes
  themselves are recorded only there, as the test site has no FCM.
- 13 Dec 2026: piece 6 built (`feature/push-reminders`), server only, not tried on the test site yet.
  `LapseRequestsJob` runs `Reminders::Run` last, every minute: `config/recurring.yml` has no minute with room
  for one more every-minute job (at most 3 a minute). `Reminders::Waiting` builds a `Reminders::Thing` (kind,
  record, person, when asked, the lesson's start, when reminders stop) for everything waiting, from the same
  selections as the coach's Requests and the student's Home, for all coaches at once
  (`GroupClasses::LateCancel.waiting_in` was split out of `waiting_for` for that), leaving out
  disagreements. `Reminders::Schedule.next_at(thing, last_at:, now:)` is the pure rule (due when it is
  `now`): the latest moment passed, not yet reminded and at least 30 minutes (10 for weather) after the last
  reminder or the first notice, sent once the night allows it. A `reminders` row per thing and person keeps
  the moment of the schedule it was last reminded for (`reminded_at`, so a run a few seconds past the
  minute doesn't halve the cadence) and when that push went (`updated_at`); each person's due things are
  claimed in one transaction (`update_all` from the moment read, or `insert` on the unique key), after
  their words are written, so two overlapping runs send once and a fault never uses a reminder up. A
  snoozed coach's things are skipped until the snooze ends. One `ReminderPushJob` a phone, with ids only
  (the person, the phone, each thing's kind and id), writes the words again when it goes and sends
  nothing once all are answered; it goes through `Push` with kind `reminder` (`Reminders::Words`), and
  `PushMessage` accepts a reminder with no notice or message. A record that can't be read, or a person
  whose reminder fails, is logged by id and error class and skipped; a fault in the whole run is logged
  and leaves the lapse job done. Rows older than 7 days are deleted by the run. "Phone notices" lists the person's waiting things with their last and
  next reminder. Nothing runs under `Import::V1::Quiet`. Choices are in the spec under "Slice 8's choices",
  "The reminder schedule as built in slice 8's piece 6". Next: piece 7, on Joshua's go-ahead.
- 13 Dec 2026: piece 6 merged in #378 (13 Dec 2026), and tried on the test site: Daniel recorded a made-up phone,
  Lisa asked for a lesson for Chloe on Mon 14 Dec at 8:30 am, the request was left waiting for 2.5 minutes with the
  server kept awake, then Daniel declined it. Every call answered 200 or 204, and the request left his list. No
  reminder was due in that window (the lesson was about 21 hours away), so the reminder times are covered by the
  tests. The admin panel's "Waiting for their answer" table couldn't be opened, because staff sign-in is Google only.
- 13 Dec 2026: piece 7 built (`feature/push-briefing`), server only, not tried on the test site yet.
  `LapseRequestsJob` runs `Reminders::Coming` (the student's lesson reminder) and `Reminders::Briefing` (the coach's
  daily briefing) after `Reminders::Run`, each with its own rescue. Both claim `reminders` rows with
  `Reminder.claim` (piece 6's claim, moved to the model), keep the moment of the schedule (a lesson's reminder moment,
  the evening's 8 pm), queue one `ScheduledPushJob` a phone with ids only, and write the words again as it goes
  (`Coming.again`, `Briefing.again`), so a lesson cancelled or moved since, or a day emptied since, sends nothing.
  `Coming.moment` is a day before `cancellation_window_closes_at` (`CancellationWindow.closes_at` on plucked
  columns), moved to 8 pm the evening the night starts; `Coming.goes_at` is the pure rule (due when it is `now`).
  The run reads only confirmed lessons and places in open classes starting in the next 108 hours (`LOOKAHEAD`: the
  72-hour window, the day, and 12 hours for the move to 8 pm), with new partial indexes on `lessons.starts_at`
  (confirmed) and `group_classes.starts_at` (open), and reads their history (`LessonEvent`) only for those whose
  moment has come. The briefing does anything only from 8 pm to 10 pm. `coach_profiles.daily_briefing` (default
  on) is the switch piece 10 will change. `GET /api/v1/coach/briefing` (`date`, tomorrow by default) answers for the
  signed-in coach. Push kinds `lesson_reminder` and `briefing` (`PushMessage::TIMED_KINDS`). "Phone notices" shows,
  for someone with a phone, the next lesson reminder (from the next two weeks) and, for a coach, the next briefing.
  Choices are in the spec under "Slice 8's choices", the two "As built in slice 8's piece 7" points. Next: piece 8,
  on Joshua's go-ahead.
- 13 Dec 2026: piece 7 merged in #379 (13 Dec 2026), and tried on the test site. Daniel's `GET /api/v1/coach/briefing`
  answered 200 with "Tomorrow: 2 lessons, the first at 7:30 am" and his two lessons for Mon 14 Dec; `?date=2026-12-14`
  gave the same; signed out 401, a bad date 422 `invalid_date`, Lisa 403. The 8 pm push itself is recorded only there
  (no FCM on the test site), so its timing is covered by the tests.
- 13 Dec 2026: piece 8 built (`feature/push-alarm`), not tried on a phone yet. Server: `Push::Fcm` sends an alarm to
  an Android phone data-only (no `notification`, `android.priority` `high`, `title` and `body` in `data`); ordinary
  pushes and every iPhone push are as before, an iPhone's alarm `time-sensitive`. The night and snooze rule wasn't
  built: `Push::Words` now gives a coach's request no alarm when it is recorded while the coach has snoozed, or at
  night unless a reminder could go then (`Reminders::Schedule.allowed?`: the last 3 hours before the lesson, or a
  weather report), and keeps it in "requests" either way. App: `showPushInBackground`
  (`mobile/lib/core/push/firebase_push_phone.dart`, registered with `FirebaseMessaging.onBackgroundMessage` on
  Android) turns a data-only push into the app's own notice (`localNoticeFor`, `androidDetailsFor`): its channel,
  `fullScreenIntent`, the notification sound. `flutter_local_notifications` (still 22.3.3) is now
  initialised, on Android only; its taps join `PushPhone.taps` and its launch details `opening()`, so piece 4's
  `PushOpening` opens them, from a cold start too. In front nothing shows, as before. 22.3.3 has no
  `canUseFullScreenIntent`, so `MainActivity.kt` answers it on the channel `com.app.hiCoach/alarm`; the button uses
  the plugin's `requestFullScreenIntentPermission`. The manifest has `USE_FULL_SCREEN_INTENT`; `showWhenLocked` and
  `turnScreenOn` are set by `MainActivity` only when the alarm opens it (action `SELECT_NOTIFICATION`) and cleared in
  `onStop`, not in the manifest, which would have put the app over the lock screen whenever it was in front as the
  phone locked. The coach's Home asks once (`fullScreenAskedProvider`, kept on the phone) after the notifications
  question. `allows_alarm` on Android is notifications and full-screen allowed. `Runner.entitlements` has
  `com.apple.developer.usernotifications.time-sensitive` (`CODE_SIGN_ENTITLEMENTS` was already set). No Codemagic
  step changed. "Waiting on Joshua" items 4 (Time Sensitive Notifications on the App ID) and 5 (the Play Console's
  full-screen declaration) now block the builds: without 4 Codemagic's iOS signing fails, and without 5 the Android
  build can't go to Google Play. The Kotlin was not compiled here (no Android SDK in the session); the first
  Codemagic Android build compiles it. Choices are in the spec under "Slice 8's choices", "As built in slice 8's
  piece 8". Next: piece 9, on Joshua's go-ahead.
- 13 Dec 2026: piece 8 changed after review, on the same branch. The alarm has no notification category (category
  alarm went through Do Not Disturb's default "Alarms" exception, and the alarm never overrides the phone's sound
  settings); Do Not Disturb and silent mode both quiet it, to be seen on a real phone. `showLocalNotice` falls back
  to a plain notice with the same words when the full-screen one fails, and logs nothing. The notice's id is a
  31-bit FNV-1a hash of Firebase's `messageId` (the clock without one), so a message handed over twice shows once.
  The server sends the Android alarm with `android.ttl` `3600s`. Over the lock screen, only the alarm:
  `LockScreenCover` (`mobile/lib/core/widgets/lock_screen_cover.dart`) reads `overLockScreenProvider`
  (`mobile/lib/core/push/lock_screen.dart`, `isKeyguardLocked` on the `com.app.hiCoach/alarm` channel) when the app
  starts and each time it comes to the front, and while the phone is locked hides the app behind a cover with
  "Unlock"; the pop-up shows above it. Snooze and Close work as they are; an answer, or the cover's button, first
  calls `unlock` (`requestDismissKeyguard`) and goes on only once it succeeds. What the coach picks in the phone's
  full-screen setting reaches the server when the app comes back to the front (AppFrame's `tell`), now tested.
- 13 Dec 2026: piece 8 merged in #380 (13 Dec 2026). Not tried on a phone yet (it needs the Codemagic test build). The
  web build was checked on the test site: Daniel and Lisa signed in, no notification or full-screen sheet showed in
  the browser, no Firebase or devices calls were made, and Lisa signed out to the sign-in screen.
- 13 Dec 2026: piece 9 built (`feature/briefing-screen`), app only, not tried on a phone yet (it needs the Codemagic
  test build). `BriefingScreen` (`mobile/lib/features/briefing/briefing_screen.dart`) at `Routes.briefing`
  (`/briefing?date=…`, the address `Reminders::Briefing` gives the push) reads `GET /api/v1/coach/briefing` with the
  push's date, or with none when the address has no real `YYYY-MM-DD` day, so the server gives tomorrow. An Ink band
  holds "Daily briefing" and the server's `line`; each item shows its `time` (Sora), `name` ("Group class" under a
  class) and `place`, and opens `Routes.lesson` or `Routes.groupClass` with `push`. It goes with a swipe up (a
  `GestureDetector` with an `AnimatedSlide` that follows the finger and springs back in 150 ms, at once with
  reduce-motion on), Done, Escape or the screen reader's dismiss action, and then shows Home. The band and list
  scroll together only when longer than the screen (`ClampingScrollPhysics`), so a swipe on a short day dismisses;
  the foot with Done stays put. `PushNotice` gained `body` (the Android alarm's `data.body`, else the
  `notification`'s body on Firebase's messages), and `PushOpening` passes it as the route's `extra` to the briefing
  only; the screen shows it while loading and when the list fails. Over the lock screen, `LockScreenCover` takes
  `alarm: true` from AppFrame on `/briefing` and shows the screen instead of the cover; an item first calls
  `overLockScreenProvider`'s `unlock`, Done doesn't. `/briefing` is left out of AppFrame's menu screens, so no side
  menu, request pop-up or rain card covers it. In the browser the route redirects to Home (`buildRouter(web:)`).
  Also fixed: signing out of the student side made one `GET /api/v1/student/account` (401) because the Account tab
  watched the WhatsApp number, which signing out set to none; it now listens and reads again only for a new number
  while signed in. Choices are in the spec under "Slice 8's choices", "As built in slice 8's piece 9". Next: piece
  10, on Joshua's go-ahead.
- 13 Dec 2026: piece 9 merged in #381 (13 Dec 2026). Not tried on a phone yet. The web build was checked on the test
  site: Daniel opening `/#/briefing?date=2026-12-14` in the browser lands on Home, still signed in, and Lisa now signs
  out with no 401 (the Account tab fix).
- 13 Dec 2026: piece 10 built (`feature/notification-settings`), server and app on one branch, not tried on a phone
  yet (it needs the Codemagic test build). Server: `GET` and `PATCH /api/v1/me/notifications`
  (`NotificationSettingsController`) answer `{coach, daily_briefing}` for any login; only a coach with a profile may
  set `daily_briefing` (`403` otherwise, `422 invalid_daily_briefing` for anything but `true` or `false`). That a
  coach with it off gets no briefing was already tested in `test/services/reminders/briefing_test.rb`. App:
  `NotificationSettingsScreen` (`mobile/lib/features/settings/notification_settings_screen.dart`) at
  `Routes.settingsNotifications` (a row in Settings' Account part) and `Routes.studentNotifications` (a row in the
  student's Account tab). "This phone" reads `PushDevices.read` (the same `PushPhone.permission` that `tell` sends);
  its button asks the phone's question when it has never asked, else opens HiCoach's notification settings through
  `PushPhone.openNotificationSettings` (flutter_local_notifications' `openAppNotificationSettings`, already in the
  app, on both phones; no new plugin). A coach's alarm row opens piece 8's full-screen setting on Android and the
  notification settings on an iPhone. The screen reads the phone again when the app comes back to the front (an
  `AppLifecycleListener`; AppFrame's `tell` reports it to the server as before). The briefing switch moves at once
  and goes back if the `PATCH` fails. In the browser the screen says notices come through the phone app and shows
  no switch. Choices are in the spec under "Slice 8's choices", "As built in slice 8's piece 10". Next: piece 11, on
  Joshua's go-ahead.
- 13 Dec 2026: piece 10 merged in #382 (13 Dec 2026), and tried on the test site: Daniel read his switch (on), turned it
  off twice and on again (200 each, the same answer each time), a string "true" got 422, Lisa read `coach: false` and
  got 403 setting it, and signed out got 401. In the browser, Daniel's and Lisa's Notifications screens show the
  phone-app line and each side's line about what can't be turned off. Not tried on a phone.
- 13 Dec 2026: piece 11 built (`feature/push-skips-email`), server only, not tried on the test site yet.
  `Emails::Urgent.send_for` still decides who is emailed when the notice is recorded; after the commit, someone with a
  phone that `Push.phones` would push to gets an `UrgentEmailJob` `Emails::Urgent::PUSH_WAIT` (5 minutes) later instead
  of the email, and someone with none is emailed at once, as before. The job (ids only, past the query cache) reads the
  stop link again, then leaves the email out when `Push.reached?`: a `push_messages` row of that notice with outcome
  `sent` on a phone that is still one of `Push.phones` (allows notifications, sign-in not run out). "recorded only",
  "failed" and a phone signed out since don't count. A fault before the claim is tried again (3 tries). 5 minutes covers `PushJob`'s 4 tries; a push still queued after that means the email goes too, never
  that it is lost (a `shortcut:` comment). Sending claims `notifications.emailed_at` and leaving out claims the new
  `notifications.email_skipped_at`, each only while both are empty, so a job run twice sends one email at most. It
  covers the 13 urgent kinds (`Emails::Urgent::KINDS`, `UrgentClass::KINDS`, `PACKAGE_KINDS`); price emails and the
  code and password emails are unchanged. "Phone notices" says "Email not sent: the push reached their phone." under
  that push. Nothing runs under `Import::V1::Quiet`. Choices are in the spec under "Slice 8's choices", "As built in
  slice 8's piece 11". Next: piece 12, on Joshua's go-ahead.
- 13 Dec 2026: piece 11 merged in #383 (13 Dec 2026). Tried on the test site: Lisa booked, Daniel saw and declined the
  request, nothing broke.
- 13 Dec 2026: piece 12 built (`feature/notices-list`), server and app on one branch, not tried on the test site or a
  phone yet. `GET /api/v1/notifications` lists the login's notices of the last 90 days, newest first, 30 a page
  (`NoticeList`, with `next_page` and `unread`); each row has its words and address from `Push::Words` on the side it
  was recorded for (written when the list is read), the side, a `when` in the chat list's labels,
  and whether it is read. `GET /api/v1/notifications/unread` answers the bell's number; `POST
  /api/v1/notifications/:id/read` marks one read (again is fine) and answers the number; a notice that isn't the
  login's, or is older than 90 days, is 404 `not_found`. A notice whose words have gone (what it was about is no longer
  there) shows "This has changed" and opens that side's Home, so the bell never counts a row nobody can see.
  `lesson_cancelled_account_off` now has words, for the list only: it is still never pushed. A new index on
  `notifications (user_id, created_at)`. In the app a bell on the coach's Home (in the header, by Invite) and the
  student's Home (in the band, by the greeting) shows the unread number and opens "Notifications"; a row opens its
  address through `PushOpening` (over the list on the same side, switching side otherwise) and is marked read. The
  number is asked for when Home opens, when the app comes back to the front and when a push other than a chat message
  arrives in front. At large text the coach's header puts the greeting under the photo, bell and Invite. Choices are in
  the spec under "Slice 8's choices", "As built in slice 8's piece 12".
  In review: `Notify.record` now keeps each notice's side in the new `notifications.side` (`Push::Words#side`, worked
  out while the lesson or series is still there), so a coach's notice whose lesson was deleted since stays on the coach
  side; an older row without it, its lesson gone, is the coach's only for someone with no student side. A `page` that
  isn't a whole number reads as 1 and one past 1,000 as 1,000 (they were 500s). The page loads the lesson's and series'
  child and coach with it, so its queries don't grow with its rows (a test counts them). A notice whose words fail is
  still listed, now reported through `Rails.error`. Offset pages stay, with a `shortcut:` comment. In the app, a page
  that answers after the list was read again is dropped; a mark-read the server didn't take reads the list and the
  number again, so the row shows unread again; coming back to the front reads an open list again too.
- 13 Dec 2026: piece 12 merged in #384 and tried on the test site (13 Dec 2026, 16:36 UTC, 00:36 on 14 Dec Singapore
  time). Through the API: Daniel's unread number was 62, Lisa asked for a lesson on Mon 11 Jan at 8:00 pm and it went
  to 63. Daniel's list had 30 rows and a next page, newest first; the top row read "Booking request: Chloe asked for a
  lesson on Mon 11 Jan, 8:00 pm.", on the coach side, opening `/schedule?show=requests`. Daniel declined, and Lisa's
  list showed "Lesson not booked: Daniel couldn't take Chloe's lesson on Mon 11 Jan, 8:00 pm. Pick another time on
  Daniel's booking page.", on the student side. Daniel opening the row brought the number to 62, and opening it again
  kept it at 62; Lisa trying to mark Daniel's row got 404. Pages `99999999999999999999`, `page[]=1` and `abc` all
  answered 200; signed out got 401. In the browser (coach.hicoach.app, 390px): the bell shows on Daniel's Home in the
  dark header ("Notifications, 62 unread") and on Lisa's Home ("Notifications, 29 unread"); each opens
  "Notifications" with unread dots and the right words; tapping Lisa's unread row opened Daniel's booking page and took
  her number to 28; tapping Daniel's opened Schedule on Requests. The only console errors were the known CORS errors
  on the sample photos. Not tried: a push arriving with the app open, a phone, VoiceOver or TalkBack.
- 13 Dec 2026: slice 8 is built. All 12 pieces are merged. What is left is Joshua's (the Codemagic test build,
  the Firebase values, the APNs key, the App ID capabilities, the Google Play declaration and step 12 in
  `docs/deploy/staging.md`) and the first real try on a phone. The hand-over is
  `docs/handover/2026-12-13-slice-8-handover.md`.
