# Running the app against the sample week

How to start the backend with the design's sample week on your own machine and run the Flutter app on an Android emulator against it. The endpoints are in [README.md](README.md); machine requirements are in [`SETUP.md`](../../SETUP.md); the app's build settings are in [`mobile/README.md`](../../mobile/README.md).

Passwords and secrets below are placeholders. Choose your own; never commit them.

## 1. Start the backend

You need Ruby, PostgreSQL and the gems (see `SETUP.md`). In `backend/`:

```
bundle install
export SAMPLE_COACH_PASSWORD='choose-a-password'
export DEVISE_JWT_SECRET_KEY="$(bin/rails secret)"
bin/rails db:prepare
bin/rails db:seed
bin/rails server
```

- `SAMPLE_COACH_PASSWORD` is the password for the sample coach. The development seed refuses to run without it.
- `DEVISE_JWT_SECRET_KEY` signs the sign-in tokens. Only the test environment has a built-in value, so in development sign-in answers 500 without it. Any long random string works; keep the same one while you test (a new one signs everyone out).
- `db:prepare` creates the development database and, when it creates it, runs the seed, so it needs `SAMPLE_COACH_PASSWORD` too. `bin/setup` runs `db:prepare` and then starts the server, so the same applies. `db:seed` on its own can be run again at any time: it replaces the sample data instead of adding to it, and leaves other development data alone.
- The server listens on `http://localhost:3000` (set `PORT` to change it).
- To use the coach app in a browser against this server, set `CORS_ORIGINS` to the address the app is served from, for example `export CORS_ORIGINS=http://localhost:8080`.
- In every environment but development (test, CI, production) `db:seed` does nothing.

## 2. The sample week

The seed loads Daniel Reyes, a Singapore tennis coach, with his students, lessons, four waiting requests, a holiday (Thu 24 to Sun 27 Dec), a busy block, earnings and a withdrawal (full list in [README.md](README.md#development-login-sample-week)).

- Sign in as `daniel@example.sg` with `SAMPLE_COACH_PASSWORD`. To see the student side, sign in as `lisa.moh@example.sg` with the same password. Nobody else in the sample week can sign in.
- As designed, the sample week is Mon 7 to Sun 13 Dec 2026 and its "now" is Sat 12 Dec 2026, 8:45 am (Singapore time). That is the time the example files in [`examples/`](examples/) and the backend tests use.
- The seed does not use those dates as they are. It takes the Saturday of the current week (Monday to Sunday, in Singapore time) as the anchor and moves every date by whole weeks to it. Weekdays and clock times never change, so the lessons, requests and holiday sit in the same places in the current week, and the money figures are the same (wallet S$1,486.00, four requests waiting).
- The app shows the real current time, not 8:45 am. Home's "today" is the actual day, so Saturday's two lessons (Marcus Tan 9:00, Chloe 11:00) show on Saturdays only; on other days it shows that day's lessons. To see the design exactly, run the seed and the app on a Saturday morning.
- Reload the sample week at the start of each week, or whenever you want it reset: `bin/rails db:seed` again.

### Playing the student's answer to a reschedule

The student side isn't built yet. When the coach proposes a new time for a lesson in the app, play the student's answer with:

```
bin/rails "dev:answer_reschedule[LESSON_ID,accept]"
bin/rails "dev:answer_reschedule[LESSON_ID,decline]"
```

`LESSON_ID` is the lesson's `id` (in the lesson details answer). It answers the coach's waiting request on that lesson as the payer: accept moves the lesson, decline leaves it where it is. The command refuses to run outside development. It works for a series change too (from this lesson until a date, or for good): use the id of the lesson the change was sent from.

### Real time changes some outcomes

The server works with the real time, not the sample's 8:45 am on Saturday. A few rules depend on how far away a lesson is, so on other days some answers differ from the designs:

- **Penalty point:** cancelling with "Other" gives a point only when the lesson is less than 24 hours away. Cancel Priya Lim's Sunday 8:00 am lesson on a Saturday morning to see it; earlier in the week there is no point.
- **Card hold:** a card lesson is held 6 days before it starts. Further away, the cancel sheet says "Nothing is taken from the card." instead of "The S$80 hold on the card is released."
- **Series lessons created ahead:** an accepted series has lessons for the next 4 weeks counted from today. Accept Sarah Koh's Wednesday series on a Saturday and four Wednesdays appear; on a Monday only three do (the fourth is created by the daily job later in the week).

### A lesson in progress, to try "Weather cancellation"

The sample week has no lesson happening right now. Make one that started 25 minutes ago (a copy of Marcus Tan's Saturday lesson):

```
bin/rails runner '
src = Lesson.joins(:learner).where(learners: { name: "Marcus Tan" }).where(status: "confirmed").order(:starts_at).last
start = Time.current.change(sec: 0) - 25.minutes
start -= (start.min % 5).minutes
lesson = src.dup
lesson.assign_attributes(starts_at: start, ends_at: start + 1.hour, original_starts_at: nil, status: "confirmed")
lesson.save!
puts lesson.id'
```

It shows in today's lessons. Open it and tap "Weather cancellation"; the times offered run from its start to now, in 5-minute steps. Afterwards "Make an exception for Marcus" gives back up to the time played. `bin/rails db:seed` removes it.

### Trying the journeys with curl

Every journey the app runs is a plain API call (see [README.md](README.md)), so it can be tried without the app. Sign in (section 4) and send the token:

```
TOKEN=<token from sign-in>
curl -s http://localhost:3000/api/v1/coach/requests -H "Authorization: Bearer $TOKEN"
curl -s -X POST http://localhost:3000/api/v1/coach/bookings/<request id>/accept -H "Authorization: Bearer $TOKEN"
curl -s "http://localhost:3000/api/v1/coach/lessons/<lesson id>/cancellation_preview?reason=other" -H "Authorization: Bearer $TOKEN"
curl -s -X POST http://localhost:3000/api/v1/coach/lessons/<lesson id>/waiver -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"minutes":35}'
```

What happened to the student side is only recorded: notifications are rows in the `notifications` table with `sent_at` empty (`bin/rails runner 'pp Notification.last(5)'`).

## 3. Run the app on an Android emulator

From `mobile/`, with an emulator started (or a device attached):

```
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000
```

`10.0.2.2` is how the Android emulator reaches the computer it runs on, so `http://10.0.2.2:3000` is the backend from step 1. (On a real phone use the computer's address on your network, and start the server with `bin/rails server -b 0.0.0.0`.) On the sign-in screen tap "Sign in with email" and use `daniel@example.sg` and your `SAMPLE_COACH_PASSWORD`.

Optional, only to try Google or Apple sign-in (without them the buttons say sign-in "isn't set up in this build yet", and email sign-in still works). Add to the same command, with values from your own Google Cloud and Apple Developer setup:

```
  --dart-define=GOOGLE_CLIENT_ID=<web OAuth client id>
  --dart-define=APPLE_SERVICE_ID=<Apple Services ID>
  --dart-define=APPLE_REDIRECT_URI=http://<host>/api/v1/sessions/apple/callback
```

What each one does, and what the backend needs to match (`GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS`), is in [`mobile/README.md`](../../mobile/README.md). Apple's return URL must be a public https address, so Apple sign-in on Android needs a deployed backend, not this local one.

## 4. Check it

```
curl -s -X POST http://localhost:3000/api/v1/sessions -H 'Content-Type: application/json' \
  -d '{"email":"daniel@example.sg","password":"<SAMPLE_COACH_PASSWORD>"}'
curl -s http://localhost:3000/api/v1/coach/home -H 'Authorization: Bearer <token from the first answer>'
```

A test (`backend/test/integration/api/v1/examples_test.rb`) loads the sample week, signs in as Daniel at Sat 12 Dec 2026, 8:45 am, and checks that each coach endpoint returns exactly what its file in `examples/` says (ids and the photo URL host ignored). The Flutter tests parse the same files.
