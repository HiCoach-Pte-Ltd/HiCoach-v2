# Slice 1: foundations, sign-in, Home and Schedule — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A coach signs in to the Flutter app and sees their real Home and Schedule (week, day, requests and the lesson lists), served by the Rails API from v2's own database.

**Architecture:** Rails 8 API under `backend/app/controllers/api/v1/`, with every rule and figure worked out in `backend/app/services/`. The Flutter app calls the API over HTTPS with a bearer token and only formats what comes back. Example responses live in `docs/api/examples/`; the backend tests prove the API returns that shape and the Flutter tests parse the same files, so the two sides cannot drift.

**Tech Stack:** Rails 8.1, Ruby 3.4.13, PostgreSQL 16, Devise + devise-jwt, googleauth and jwt gems (ID-token checks), minitest. Flutter 3.50.1 with go_router, flutter_riverpod, dio, flutter_secure_storage, intl, google_sign_in, sign_in_with_apple.

**Spec:** `docs/requirements.md`; data model: "HiCoach v2 — Data model" (https://claude.ai/artifact/RUbmb1adv1ybDR2UMemRxU, approved 5 Dec 2026); screens: `design/canvas/project/{SignIn,Home,Schedule-week,Schedule-day,Requests}.dc.html` with `design/README.md`; design spec `docs/superpowers/specs/2026-12-04-app-design-design.md`.

**Branch:** `feature/slice-1-foundations`, from `main` after PR #23 is merged.

## Scope

In: the database tables the data model lists for people, coach setup, lessons and the money that Home shows; email-and-password sign-in end to end; Google and Apple sign-in on the server, and in the app behind configuration; the coach's Home, Schedule week, Schedule day, Requests list and the Upcoming, Completed and Cancelled lists, all read-only; a development data set that draws the design's sample week.

Out, and left to later slices: accepting, declining, rescheduling and cancelling (the four journeys), payments and Airwallex, credits being reserved or used, Google Calendar sync (the busy-time table exists and is read; nothing fills it yet), chat, the setup path and invites, the new-coach Home, the student side, the v1 import, deploying to Cloud Run.

## Calls made in this plan (open to Joshua's correction)

- Flutter libraries: go_router (screens and links), flutter_riverpod (state), dio (HTTP), flutter_secure_storage (keeps the sign-in token in the phone's keychain), intl (dates and money).
- Sign-in tokens: devise-jwt with an allowlist, as v1 does, so a token can be revoked at sign-out; a token lasts 30 days.
- Ids are UUIDs (the data model's "long random codes").
- The API sends facts (times, amounts in cents, statuses, names); the app puts them into the fixed wording of the designs. Relative words such as "Today" and "tonight" are the app's, from Singapore time.
- Error wording not drawn in the designs: a failed email sign-in says "That email and password don't match."
- A new Google or Apple sign-up gets a login with no role yet; the app shows a holding screen ("Coach setup is coming in the next update") until the setup path is built.

## Global Constraints

- All times are Singapore time (Asia/Singapore, UTC+8, no daylight saving); store in UTC, group and show in Singapore time.
- All money is SGD, stored as integer cents. Shown as `S$80`, `S$1,486`, or `S$96.50` when there are cents.
- Business rules and figures live only in `backend/app/services/`; controllers and the app never work them out.
- Screens follow `docs/brand.md` and `design/system/project/tokens.json`: tokens only, never hex in widgets; primary buttons are Ink text on Emerald 500; one primary button per screen; nothing smaller than the 12px caption.
- UI copy says "lesson" (never "class" or "session"); a booked hour is a lesson.
- Android applicationId and iOS bundle ID stay `com.app.hiCoach`.
- No secrets in the repo: Google and Apple client ids come from environment variables on the server and `--dart-define` in the app; the JWT secret comes from `DEVISE_JWT_SECRET_KEY`.
- Every change comes with tests; `bin/ci` (backend) and `dart format`, `dart analyze --fatal-infos`, `flutter test` (mobile) pass before a task is done.
- Lesson statuses (data model): `waiting_for_coach`, `waiting_for_student`, `confirmed`, `completed`, `cancelled`, `declined`.
- An unanswered request does not block its time; two requests for one time both show, each naming the other.
- Home "This week" = the coach's earnings for lessons in the current Monday–Sunday week, including the charge for a lesson cancelled late, whether or not the coach waived it (a waiver gives the student a credit hour; the coach keeps the money); `null` when the coach has never earned (a coach never sees `S$0`).
- A screen names Google Calendar only when the coach has connected one.

## Review Focus

1. A lesson at 11:30 pm Singapore time on a Sunday is on that Sunday and in that week, not Monday's (UTC is 8 hours behind) — Task 5 test `test_groups_by_singapore_day`.
2. "This week" on a Monday at 12:30 am Singapore time counts only the new week — Task 4 test `test_this_week_starts_monday_singapore_time`.
3. A token that has expired or been revoked sends the app back to Sign in with no error screen — Task 8 test `expired token returns to sign in`.
4. A coach with no lessons today, no requests and no earnings sees empty states and no `S$0` — Task 4 test `test_new_coach_has_no_money_figures` and Task 9 test `no S$0 for a coach with no earnings`.
5. A wrong password and an unknown email give the same answer, so the API does not reveal who has an account — Task 2 test `test_unknown_email_and_wrong_password_look_the_same`.

---

### Task 1: Accounts and coach setup tables

**Files:**
- Modify: `backend/Gemfile` (add `devise`, `devise-jwt`), `backend/config/application.rb` (UUID primary keys)
- Create: migrations and models `User`, `Learner`, `GuardianLink`, `CoachProfile`, `Sport`, `CoachSport`, `CoachStudent`, `WeeklyAvailability`, `CoachHoliday`, `CalendarConnection`, `CalendarBusyBlock`
- Test: `backend/test/models/*_test.rb`

**Interfaces:**
- Produces: `User` (`email`, `name`, `google_uid`, `apple_uid`, `roles` text array of `student coach parent admin`, `has_role?(role) -> Boolean`); `CoachProfile` (`user`, `slug`, `photo_url`, `bio`); `Sport` (`name`); `CoachSport` (`coach_profile`, `sport`, `hourly_rate_cents`); `Learner` (`name`, `user` optional); `GuardianLink` (`parent: User`, `learner`); `CoachStudent` (`coach_profile`, `payer: User`, `learner`, `invited_by_coach: Boolean`, `joined_on`); `WeeklyAvailability` (`coach_profile`, `weekday` 1=Mon..7=Sun, `start_minute`, `end_minute`, minutes from midnight Singapore time); `CoachHoliday` (`coach_profile`, `starts_on`, `ends_on`, `set_at`); `CalendarConnection` (`user`, `google_account`, encrypted token columns); `CalendarBusyBlock` (`user`, `starts_at`, `ends_at`).

- [ ] **Step 1: Prepare the workspace.** Ruby must be 3.4.13 (`backend/.ruby-version`); start PostgreSQL 16; `bundle install`; `bin/rails db:prepare`. Expected: `bin/rails test` runs the existing tests green.
- [ ] **Step 2: Write the failing model tests**

```ruby
# test/models/coach_profile_test.rb
test "slug comes from the coach's name and gets a number when taken" do
  a = CoachProfile.create!(user: users(:daniel))
  b = CoachProfile.create!(user: users(:daniel_two))   # also named Daniel Reyes
  assert_equal "daniel-reyes", a.slug
  assert_equal "daniel-reyes-2", b.slug
end
test "slug is lowercase letters, digits and hyphens" do
  assert_not CoachProfile.new(user: users(:daniel), slug: "Daniel Reyes!").valid?
end
# test/models/user_test.rb
test "one login can hold several roles" do
  u = users(:daniel); u.update!(roles: %w[coach parent])
  assert u.has_role?("coach"); assert u.has_role?("parent")
end
test "roles outside the four are refused" do
  assert_not User.new(email: "a@b.sg", name: "A", roles: %w[superuser]).valid?
end
# test/models/weekly_availability_test.rb
test "end after start, inside the day" do
  assert_not WeeklyAvailability.new(weekday: 1, start_minute: 600, end_minute: 540).valid?
  assert_not WeeklyAvailability.new(weekday: 8, start_minute: 0, end_minute: 60).valid?
end
# test/models/coach_holiday_test.rb
test "ends on or after it starts" do
  assert_not CoachHoliday.new(starts_on: "2026-12-27", ends_on: "2026-12-24").valid?
end
```

- [ ] **Step 3: Run them and see them fail.** Run: `bin/rails test test/models`. Expected: errors, the models don't exist.
- [ ] **Step 4: Add the gems, migrations and models.** UUID primary keys for every table (`config.generators { |g| g.orm :active_record, primary_key_type: :uuid }`). `users` holds Devise's `encrypted_password` (nullable: Google and Apple logins have none) and unique indexes on `email`, `google_uid`, `apple_uid`. Slug: `name.parameterize`, then `-2`, `-3` until free; format `/\A[a-z0-9]+(-[a-z0-9]+)*\z/`. `CalendarConnection` token columns use Active Record encryption with keys from environment variables.
- [ ] **Step 5: Run the tests.** Run: `bin/rails test test/models`. Expected: PASS.
- [ ] **Step 6: Run `bin/ci`.** Expected: lint, security and tests pass.
- [ ] **Step 7: Commit.** `git commit -m "Backend: accounts and coach setup tables"`

### Task 2: Sign-in API

**Files:**
- Create: `backend/app/controllers/api/v1/base_controller.rb`, `api/v1/sessions_controller.rb`, `backend/app/services/identity/google_token.rb`, `identity/apple_token.rb`, `backend/app/models/allowlisted_jwt.rb`, `backend/config/initializers/devise.rb`
- Modify: `backend/config/routes.rb`
- Test: `backend/test/integration/api/v1/sessions_test.rb`, `backend/test/services/identity/*_test.rb`
- Create: `docs/api/README.md` (the endpoints, the error shape, how the token is sent)

**Interfaces:**
- Consumes: `User` from Task 1.
- Produces: `POST /api/v1/sessions` `{email, password}`; `POST /api/v1/sessions/google` `{id_token}`; `POST /api/v1/sessions/apple` `{identity_token, name?}`; each returns `201 {"token": "...", "user": {"id", "name", "roles": [...]}}`. `DELETE /api/v1/session` → `204` and the token stops working. Every API error is `{"error": {"code": "...", "message": "..."}}`. `Api::V1::BaseController#current_user` and `#require_role!(role)` for later controllers. `Identity::GoogleToken.verify(id_token) -> {uid:, email:, name:}` and `Identity::AppleToken.verify(identity_token) -> {uid:, email:}`, each raising `Identity::InvalidToken`.

- [ ] **Step 1: Write the failing tests**

```ruby
test "email and password sign-in returns a token and the user" do
  post "/api/v1/sessions", params: { email: "daniel@example.sg", password: "correct-horse" }, as: :json
  assert_response :created
  assert response.parsed_body["token"].present?
  assert_equal %w[coach], response.parsed_body.dig("user", "roles")
end
test "test_unknown_email_and_wrong_password_look_the_same" do
  post "/api/v1/sessions", params: { email: "daniel@example.sg", password: "nope" }, as: :json
  wrong = [response.status, response.parsed_body]
  post "/api/v1/sessions", params: { email: "nobody@example.sg", password: "nope" }, as: :json
  assert_equal wrong, [response.status, response.parsed_body]
  assert_equal 401, response.status
  assert_equal "invalid_login", response.parsed_body.dig("error", "code")
end
test "sign-out revokes the token" do
  token = sign_in(:daniel)
  delete "/api/v1/session", headers: { "Authorization" => "Bearer #{token}" }
  assert_response :no_content
  get "/api/v1/coach/home", headers: { "Authorization" => "Bearer #{token}" }
  assert_response :unauthorized
end
test "Google sign-in creates a login with no role the first time, and finds it the next" do
  Identity::GoogleToken.stub(:verify, { uid: "g-1", email: "new@gmail.com", name: "New Coach" }) do
    post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json
    assert_response :created
    assert_equal [], response.parsed_body.dig("user", "roles")
    assert_no_difference("User.count") { post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json }
  end
end
test "a Google token that fails the check is refused" do
  Identity::GoogleToken.stub(:verify, ->(_) { raise Identity::InvalidToken }) do
    post "/api/v1/sessions/google", params: { id_token: "x" }, as: :json
    assert_response :unauthorized
  end
end
```

Plus service tests: `GoogleToken.verify` rejects a token whose audience is not `GOOGLE_CLIENT_IDS` (comma-separated) and accepts one that matches, using a locally signed test token and a stubbed key set; `AppleToken.verify` the same against `APPLE_CLIENT_IDS` and Apple's key set (stubbed).

- [ ] **Step 2: Run and see them fail.** Run: `bin/rails test test/integration/api test/services/identity`. Expected: FAIL, routes missing.
- [ ] **Step 3: Implement.** Devise `database_authenticatable` + devise-jwt `JTIMatcher`-free allowlist strategy (`allowlisted_jwts` table, as v1); 30-day expiry; secret from `DEVISE_JWT_SECRET_KEY`. `GoogleToken` uses `Google::Auth::IDTokens.verify_oidc`; `AppleToken` checks the RS256 signature with `jwt` against `https://appleid.apple.com/auth/keys` (cached 24 hours), issuer `https://appleid.apple.com`. A Google or Apple login whose email matches an existing email login is the same user (links the uid).
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Run `bin/ci`, then commit.** `git commit -m "Backend: sign-in API (email, Google, Apple)"`

### Task 3: Lesson tables

**Files:**
- Create: migrations and models `RecurringSeries`, `Lesson`, `RescheduleRequest`, `Cancellation`, `StudentHoliday`
- Test: `backend/test/models/lesson_test.rb`, `reschedule_request_test.rb`, `cancellation_test.rb`

**Interfaces:**
- Consumes: Task 1 models.
- Produces: `Lesson` (`coach_profile`, `sport`, `learner`, `payer: User`, `recurring_series` optional, `starts_at`, `ends_at`, `location_name`, `court_booker` `student|coach`, `title`, `coach_private_note`, `coach_note_for_student`, `student_note_for_coach`, `status`, `created_via` `student_booking|chat_card|payment_link|series`, `original_starts_at`, `times_rescheduled`, `rate_cents`, `cancellation_window_hours`; scopes `upcoming`, `completed`, `cancelled_or_declined`, `waiting_for_coach`, `between(from, to)`). `RecurringSeries` (`coach_profile`, `sport`, `learner`, `payer`, `weekday`, `start_minute`, `duration_minutes`, `repeats` `weekly`, `status`). `RescheduleRequest` (`lesson`, `requested_by: User`, `new_starts_at`, `new_ends_at`, `scope` `this_lesson|all_later`, `status` `waiting|accepted|declined|lapsed`). `Cancellation` (`lesson`, `cancelled_by: User` optional, `reason`, `inside_window`, `coach_holiday` optional, `student_holiday` optional, `waived_at`, `waived_by` optional, `cancelled_at`); `Cancellation#charged?` true when the student cancelled (late or early: the student is always charged); `Cancellation#credit_returned?` true when the student cancelled before the window or the coach waived a late cancellation. `StudentHoliday` (`learner`, `starts_on`, `ends_on`, `set_by: User`, `coach_profile` optional: present when a coach set it).

- [ ] **Step 1: Write the failing tests**

```ruby
test "a lesson ends after it starts" do
  assert_not Lesson.new(starts_at: t("2026-12-12 09:00"), ends_at: t("2026-12-12 09:00")).valid?
end
test "original_starts_at is kept when the lesson moves" do
  l = lessons(:alex_sun); first = l.starts_at
  l.move_to!(t("2026-12-13 07:00"), t("2026-12-13 08:00"))
  assert_equal first, l.original_starts_at
  assert_equal 1, l.times_rescheduled
end
test "a waived late cancellation stays charged and gives the credit back" do
  c = cancellations(:james_wong_late)
  assert c.charged?; assert_not c.credit_returned?
  c.update!(waived_at: Time.current, waived_by: users(:daniel))
  assert c.charged?; assert c.credit_returned?
end
test "a student holiday set by a coach names the coach; one set by the student does not" do
  assert StudentHoliday.new(learner: learners(:priya), starts_on: "2026-12-20", ends_on: "2026-12-27",
                            set_by: users(:daniel), coach_profile: coach_profiles(:daniel)).valid?
end
```

(`t("…")` is a test helper that reads the string as Singapore time.)

- [ ] **Step 2: Run and see them fail.** Run: `bin/rails test test/models`. Expected: FAIL.
- [ ] **Step 3: Implement the migrations and models.** `move_to!` sets `original_starts_at` only the first time, adds 1 to `times_rescheduled`. Indexes on `lessons (coach_profile_id, starts_at)` and `(status)`.
- [ ] **Step 4: Run the tests.** Expected: PASS. Run `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: lesson, series, reschedule, cancellation and holiday tables"`

### Task 4: Coach Home API

**Files:**
- Create: migrations and models `CoachEarning`, `Withdrawal`; `backend/app/services/coach/home_summary.rb`; `backend/app/controllers/api/v1/coach/homes_controller.rb`; `docs/api/examples/coach_home.json`
- Test: `backend/test/services/coach/home_summary_test.rb`, `backend/test/integration/api/v1/coach/home_test.rb`

**Interfaces:**
- Consumes: Tasks 1–3; `require_role!("coach")` from Task 2.
- Produces: `CoachEarning` (`coach_profile`, `lesson` optional, `amount_cents`, `source` `lesson_charge|cancellation_charge|package_upfront|package_credit_used`, `earned_at`, `withdrawal` optional); `Withdrawal` (`coach_profile`, `amount_cents`, `requested_at`, `paid_on`, `status`). `Coach::HomeSummary.new(coach_profile, now: Time.current).call -> Hash` shaped as the example. `GET /api/v1/coach/home` → 200 with:

```json
{
  "coach": { "first_name": "Daniel", "photo_url": "https://…" },
  "today": { "date": "2026-12-12", "lessons": [LESSON_CARD, LESSON_CARD] },
  "money": {
    "this_week_cents": 40000,
    "wallet_cents": 148600,
    "withdraw_by": "2026-12-12T23:59:00+08:00",
    "paid_on": "2026-12-13"
  },
  "month": { "name": "December", "so_far_cents": 248000, "best_month_cents": 324000 },
  "requests_waiting": 3,
  "calendar_connected": true
}
```

`LESSON_CARD` (used by every later endpoint): `{"id", "starts_at", "ends_at", "learner_name", "payer_name" (null when the learner pays), "location_name", "private_note" (null if none), "status", "late_cancellation" (true when cancelled inside the window and charged), "series": {"weekday": 6} | null, "reschedule": {"new_starts_at", "new_ends_at"} | null}`. Times are ISO 8601 with `+08:00`. `this_week_cents` is `null` when the coach has no earnings at all; `best_month_cents` is `null` until a month before this one has earnings; `wallet_cents` is earnings minus withdrawals.

- [ ] **Step 1: Write the failing tests**

```ruby
# now = Sat 12 Dec 2026, 8:45 am Singapore time, data from the sample fixtures
test "this week counts the week's lesson earnings and James Wong's charged late cancellation" do
  assert_equal 40_000, summary.dig(:money, :this_week_cents)
end
test "a waived late cancellation still counts: the coach keeps the money" do
  cancellations(:james_wong_late).update!(waived_at: now, waived_by: users(:daniel))
  assert_equal 40_000, summary.dig(:money, :this_week_cents)
end
test "test_this_week_starts_monday_singapore_time" do
  monday = t("2026-12-14 00:30")
  assert_equal 0, Coach::HomeSummary.new(coach, now: monday).call.dig(:money, :this_week_cents)
end
test "today lists the day's lessons in time order, Singapore day" do
  assert_equal ["Marcus Tan", "Chloe"], summary.dig(:today, :lessons).map { _1[:learner_name] }
end
test "withdraw by tonight 11:59 pm, paid the next day when today is Saturday" do
  assert_equal t("2026-12-12 23:59"), Time.zone.parse(summary.dig(:money, :withdraw_by))
  assert_equal "2026-12-13", summary.dig(:money, :paid_on)
end
test "test_new_coach_has_no_money_figures" do
  s = Coach::HomeSummary.new(coach_profiles(:new_coach), now: now).call
  assert_nil s.dig(:money, :this_week_cents); assert_nil s.dig(:month, :best_month_cents)
  assert_equal [], s.dig(:today, :lessons)
end
# integration
test "GET /api/v1/coach/home matches docs/api/examples/coach_home.json" do
  get "/api/v1/coach/home", headers: auth(:daniel)
  assert_response :ok
  assert_matches_example "coach_home.json", response.parsed_body   # same keys and value types, ids ignored
end
test "a login without the coach role gets 403 forbidden" do
  get "/api/v1/coach/home", headers: auth(:lisa)
  assert_response :forbidden
end
```

The fixtures hold the design's sample week (`design/README.md`, "The sample world"): Daniel Reyes at S$80 an hour, his weekly hours, Marcus Tan's 9:00 am and Chloe's 11:00 am lessons today, James Wong's late cancellation at 8:30 am, December earnings of S$2,480 and a best month of S$3,240, a wallet of S$1,486.

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** `CoachEarning`, `Withdrawal`, `Coach::HomeSummary`, the controller and the example file. "This week" sums `CoachEarning.amount_cents` whose lesson starts in the Monday–Sunday week containing `now` (Singapore time). The withdrawal cutoff is the coming Saturday 23:59; it is paid the Sunday after. `assert_matches_example` lives in `test/test_helper.rb`: it compares key sets and value types recursively, and treats `null` as matching any type.
- [ ] **Step 4: Run the tests.** Expected: PASS. Run `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: coach Home API"`

### Task 5: Coach Schedule, Requests and lesson lists API

**Files:**
- Create: `backend/app/services/coach/schedule.rb`, `coach/requests.rb`, `coach/lesson_list.rb`; controllers `api/v1/coach/schedules_controller.rb`, `requests_controller.rb`, `lessons_controller.rb`; `docs/api/examples/coach_schedule.json`, `coach_requests.json`, `coach_lessons.json`
- Test: `backend/test/services/coach/*_test.rb`, `backend/test/integration/api/v1/coach/*_test.rb`

**Interfaces:**
- Consumes: Tasks 1–4, `LESSON_CARD`.
- Produces:
  - `GET /api/v1/coach/schedule?from=YYYY-MM-DD&to=YYYY-MM-DD` (default: the Monday of this week to 4 weeks later; at most 42 days, else `422 {"error":{"code":"range_too_long"}}`) → `{"from", "to", "lessons": [LESSON_CARD], "holidays": [{"starts_on", "ends_on"}], "busy": [{"starts_at", "ends_at"}], "calendar_connected": true, "requests_waiting": 3}`. Lessons are those confirmed, completed, waiting for the student, or with a reschedule waiting; ordered by start.
  - `GET /api/v1/coach/requests` → `{"requests": [{"kind": "booking"|"series"|"reschedule", "lesson": LESSON_CARD, "learner_photo_url", "student_note", "series": {"weekday", "starts_on"} | null, "also_requested_by": ["Priya Lim"]}]}`, oldest first. `also_requested_by` names the other learners with a request waiting for an overlapping time.
  - `GET /api/v1/coach/lessons?list=upcoming|completed|cancelled&page=1` → `{"lessons": [LESSON_CARD], "next_page": 2 | null}`, 20 a page; upcoming soonest first, the others latest first.

- [ ] **Step 1: Write the failing tests**

```ruby
test "test_groups_by_singapore_day" do
  late = create_lesson(starts_at: t("2026-12-13 23:30"), ends_at: t("2026-12-14 00:30"))
  s = Coach::Schedule.new(coach, from: Date.new(2026, 12, 7), to: Date.new(2026, 12, 13)).call
  assert_includes s[:lessons].map { _1[:id] }, late.id
end
test "the default range is four weeks from this week's Monday" do
  s = Coach::Schedule.new(coach, now: now).call
  assert_equal ["2026-12-07", "2027-01-03"], [s[:from], s[:to]]
end
test "the holiday Thu 24 - Sun 27 Dec is listed and its lessons are not" do
  s = Coach::Schedule.new(coach, now: now).call
  assert_equal [{ starts_on: "2026-12-24", ends_on: "2026-12-27" }], s[:holidays]
  assert_empty s[:lessons].select { _1[:starts_at].between?("2026-12-24", "2026-12-28") }
end
test "a waiting reschedule shows on the lesson" do
  alex = Coach::Schedule.new(coach, now: now).call[:lessons].find { _1[:learner_name] == "Alex Tan" }
  assert_equal "2026-12-13T07:00:00+08:00", alex.dig(:reschedule, :new_starts_at)
end
test "two requests for the same time each name the other" do
  r = Coach::Requests.new(coach).call[:requests]
  james = r.find { _1.dig(:lesson, :learner_name) == "James Wu" }
  assert_equal ["Priya Lim"], james[:also_requested_by]
end
test "busy blocks are sent only when a calendar is connected" do
  calendar_connections(:daniel).destroy
  s = Coach::Schedule.new(coach, now: now).call
  assert_equal false, s[:calendar_connected]; assert_empty s[:busy]
end
test "a range over 42 days is refused" do
  get "/api/v1/coach/schedule", params: { from: "2026-12-01", to: "2027-02-01" }, headers: auth(:daniel)
  assert_response :unprocessable_entity
end
test "another coach's lessons never appear" do
  get "/api/v1/coach/lessons", params: { list: "upcoming" }, headers: auth(:other_coach)
  assert_empty response.parsed_body["lessons"].select { _1["learner_name"] == "Marcus Tan" }
end
```

Plus one integration test per endpoint with `assert_matches_example`.

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** the three services and controllers. "Overlapping" means the two waiting requests' times overlap by at least one minute.
- [ ] **Step 4: Run the tests.** Expected: PASS. Run `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: coach Schedule, Requests and lesson lists API"`

### Task 6: The sample week as development data

**Files:**
- Create: `backend/db/seeds/sample_world.rb`; Modify: `backend/db/seeds.rb`
- Test: `backend/test/lib/sample_world_test.rb`

**Interfaces:**
- Consumes: every model above.
- Produces: `SampleWorld.load!(anchor_saturday: Date)` that writes the design's sample world with every date moved so that the sample Saturday (12 Dec 2026) falls on `anchor_saturday`. `db:seed` calls it in development only, with this week's Saturday, and creates the login `daniel@example.sg` with the password in `SAMPLE_COACH_PASSWORD` (refuses to run without it).

- [ ] **Step 1: Write the failing test**

```ruby
test "the sample week, moved to a given Saturday, matches the designs" do
  SampleWorld.load!(anchor_saturday: Date.new(2026, 12, 12))
  home = Coach::HomeSummary.new(CoachProfile.find_by!(slug: "daniel-reyes"), now: t("2026-12-12 08:45")).call
  assert_equal 40_000, home.dig(:money, :this_week_cents)
  assert_equal 148_600, home.dig(:money, :wallet_cents)
  assert_equal 3, home[:requests_waiting]
end
test "every sample lesson sits inside Daniel's weekly hours" do
  SampleWorld.load!(anchor_saturday: Date.new(2027, 3, 6))
  Lesson.find_each { |l| assert inside_weekly_hours?(l), l.inspect }
end
test "refuses to run in production" do
  Rails.env.stub(:production?, true) { assert_raises(RuntimeError) { SampleWorld.load!(anchor_saturday: Date.today) } }
end
```

- [ ] **Step 2: Run and see it fail.** Expected: FAIL.
- [ ] **Step 3: Implement** from `design/README.md` "The sample world" and the boards Home, Schedule-week, Schedule-day and Requests (people, places, times, notes, series, holiday, the waiting requests from James Wu, Sarah Koh and Alex Tan, Priya Lim's competing request).
- [ ] **Step 4: Run the tests.** Expected: PASS. Run `bin/ci`.
- [ ] **Step 5: Commit.** `git commit -m "Backend: sample week for development"`

### Task 7: App foundations

**Files:**
- Modify: `mobile/pubspec.yaml`, `mobile/lib/main.dart`, `mobile/lib/app/app.dart`, `mobile/CLAUDE.md` (add `home` and `schedule` to the feature folders)
- Create: `mobile/lib/core/api/api_client.dart`, `core/api/api_error.dart`, `core/format/sg_format.dart`, `core/models/lesson_card.dart`, `core/widgets/{lesson_card,status_chip,segmented_control,tab_bar}.dart`, `app/router.dart`
- Test: `mobile/test/core/format/sg_format_test.dart`, `test/core/models/lesson_card_test.dart`, `test/core/widgets/*_test.dart`

**Interfaces:**
- Produces: `ApiClient({required String baseUrl, required TokenStore tokens})` with `Future<Map<String, dynamic>> get(String path, {Map<String, String>? query})` and `post`, throwing `ApiError(code, message, status)`; a 401 calls `onUnauthorized`. `SgFormat.money(int cents) -> String` (`S$80`, `S$1,486`, `S$96.50`), `SgFormat.time(DateTime) -> String` (`9:00 am`), `SgFormat.day(DateTime) -> String` (`Sat 12 Dec`), `SgFormat.toSingapore(DateTime) -> DateTime` (adds +8 hours to UTC; Singapore has no daylight saving). `LessonCard.fromJson(Map) -> LessonCard`, `LessonCard.whoLabel -> String` (`Chloe (Lisa Moh)` when payer differs, else the learner's name). Widgets `HcLessonCard`, `HcStatusChip`, `HcSegmentedControl`, `HcTabBar` following `design/system/project/components/<Name>/README.md`. The API base URL comes from `--dart-define=API_BASE_URL`.

- [ ] **Step 1: Write the failing tests**

```dart
test('money', () {
  expect(SgFormat.money(8000), 'S\$80');
  expect(SgFormat.money(148600), 'S\$1,486');
  expect(SgFormat.money(9650), 'S\$96.50');
});
test('times are Singapore time', () {
  final utc = DateTime.utc(2026, 12, 12, 1, 0); // 9:00 am in Singapore
  expect(SgFormat.time(SgFormat.toSingapore(utc)), '9:00 am');
  expect(SgFormat.day(SgFormat.toSingapore(utc)), 'Sat 12 Dec');
});
test('every example file parses', () {
  for (final name in ['coach_home', 'coach_schedule', 'coach_requests', 'coach_lessons']) {
    final json = jsonDecode(File('../docs/api/examples/$name.json').readAsStringSync());
    expect(() => parseExample(name, json), returnsNormally);
  }
});
testWidgets('lesson card shows time, who, place and status', (t) async {
  await t.pumpWidget(wrap(HcLessonCard(lesson: chloe)));
  expect(find.text('11:00 am'), findsOneWidget);
  expect(find.text('Chloe (Lisa Moh)'), findsOneWidget);
  expect(find.text('Condo court, East Coast'), findsOneWidget);
  expect(find.text('Confirmed'), findsOneWidget);
  expect(find.text('Every Sat'), findsOneWidget);
});
```

- [ ] **Step 2: Run and see them fail.** Run: `flutter test`. Expected: FAIL.
- [ ] **Step 3: Implement.** Colours, type and spacing only through `context.colors`, `HiCoachText`, `HiCoachShape`; add any missing token from `tokens.json` to `lib/app/theme/` with a test.
- [ ] **Step 4: Run** `dart format --output=none --set-exit-if-changed .`, `dart analyze --fatal-infos`, `flutter test`. Expected: all pass.
- [ ] **Step 5: Commit.** `git commit -m "App: foundations (API client, formats, lesson card, navigation)"`

### Task 8: Sign in on the app

**Files:**
- Create: `mobile/lib/core/auth/token_store.dart`, `core/auth/session_controller.dart`, `features/auth/sign_in_screen.dart`, `features/auth/email_sign_in_screen.dart`, `features/auth/holding_screen.dart`
- Modify: `mobile/lib/app/router.dart`, `mobile/ios/Runner/Info.plist` and Android config only as the two sign-in plugins require, with client ids from `--dart-define` (none committed)
- Test: `mobile/test/features/auth/*_test.dart`

**Interfaces:**
- Consumes: `ApiClient`, the sessions endpoints from Task 2.
- Produces: `TokenStore` (`read`, `write`, `clear`, backed by flutter_secure_storage, an in-memory fake for tests); `SessionController` (Riverpod) with states `signedOut | signedIn(User)`; the router sends `signedOut` to Sign in, a coach to Home, a login with no role to the holding screen.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('sign in screen matches the design copy', (t) async {
  await t.pumpWidget(app(signedOut));
  for (final s in ['Coach more.', 'Chase less.', 'Continue with Google',
                   'Continue with Apple', 'Sign in with email']) {
    expect(find.text(s), findsOneWidget);
  }
});
testWidgets('email sign-in stores the token and opens Home', (t) async { … });
testWidgets('a wrong password shows "That email and password don\'t match." and stays', (t) async { … });
testWidgets('expired token returns to sign in', (t) async {
  // fake API answers 401 to /coach/home
  await t.pumpWidget(app(signedInAsCoach, api: fakeApi401));
  await t.pumpAndSettle();
  expect(find.text('Continue with Google'), findsOneWidget);
  expect(tokens.value, isNull);
});
testWidgets('Google and Apple buttons say they are not set up yet when no client id is given', (t) async { … });
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** from `SignIn.dc.html`. The Google and Apple buttons call the plugins when `GOOGLE_CLIENT_ID` / `APPLE_SERVICE_ID` are defined and post the token to the API; without them they show "Google sign-in isn't set up in this build yet."
- [ ] **Step 4: Run the format, analyze and test commands.** Expected: all pass.
- [ ] **Step 5: Commit.** `git commit -m "App: sign in"`

### Task 9: Home on the app

**Files:**
- Create: `mobile/lib/features/home/home_screen.dart`, `features/home/home_controller.dart`, `features/home/home_summary.dart`
- Test: `mobile/test/features/home/home_screen_test.dart`

**Interfaces:**
- Consumes: `GET /api/v1/coach/home` (`docs/api/examples/coach_home.json`), `HcLessonCard`, `HcTabBar`, `SgFormat`.
- Produces: `HomeSummary.fromJson`; `HomeScreen`.

- [ ] **Step 1: Write the failing tests** (fake API answering with `coach_home.json`, clock at Sat 12 Dec 2026, 8:45 am)

```dart
testWidgets('Home draws the example', (t) async {
  await t.pumpWidget(app(home: example('coach_home')));
  await t.pumpAndSettle();
  for (final s in ['Saturday 12 December', 'Morning, Daniel', '2 lessons', 'Marcus Tan',
                   'Chloe (Lisa Moh)', 'S\$400', 'S\$1,486',
                   'Withdraw by 11:59 pm tonight to be paid Sun 13 Dec',
                   'December so far', 'S\$2,480 of your best month, S\$3,240']) {
    expect(find.text(s), findsOneWidget, reason: s);
  }
  expect(find.text('3 requests waiting', findRichText: true), findsWidgets);
});
testWidgets('no S\$0 for a coach with no earnings', (t) async {
  await t.pumpWidget(app(home: example('coach_home', with: {'money.this_week_cents': null})));
  await t.pumpAndSettle();
  expect(find.textContaining('S\$0'), findsNothing);
});
testWidgets('no lessons today shows the empty state', (t) async { … });
testWidgets('Withdraw is a text button, not the primary', (t) async { … });
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement** from `Home.dc.html`: dark Ink header, Today, Money coming in, On your way. "Morning / Afternoon / Evening" by Singapore hour (before 12, before 6 pm, after). Withdraw opens nothing yet (area 3); Invite opens nothing yet (journey 1 slice).
- [ ] **Step 4: Run the format, analyze and test commands.** Expected: all pass.
- [ ] **Step 5: Commit.** `git commit -m "App: Home"`

### Task 10: Schedule on the app

**Files:**
- Create: `mobile/lib/features/schedule/{schedule_screen,week_view,day_view,requests_view,lesson_list_view,schedule_controller}.dart`
- Test: `mobile/test/features/schedule/*_test.dart`

**Interfaces:**
- Consumes: the three endpoints from Task 5 and their example files; Task 7 widgets.
- Produces: `ScheduleScreen` with Day/Week and Requests/Upcoming/Completed/Cancelled controls, as `Schedule-week.dc.html`, `Schedule-day.dc.html` and `Requests.dc.html` draw them.

- [ ] **Step 1: Write the failing tests** (fake API with the example files, clock at Sat 12 Dec 2026, 8:45 am)

```dart
testWidgets('week view groups lessons by week and marks the holiday', (t) async {
  // expects 'This week · Mon 7 – Sun 13 Dec', 'Mon 14 – Sun 20 Dec',
  // 'Holiday · Thu 24 – Sun 27 Dec', 'Busy · Google Calendar', 'Reschedule requested'
});
testWidgets('day view shows today and "No more lessons today"', (t) async { … });
testWidgets('requests show both times for a reschedule and the same-time note', (t) async {
  // expects 'Sun 13 Dec, 10:00 am' struck through, 'Sun 13 Dec, 7:00 am · 1 hr',
  // 'Priya Lim also asked for this time. If you accept James, Priya is told and shown your other open times.'
});
testWidgets('Accept and Decline are shown but do nothing in this slice', (t) async { … });
testWidgets('no calendar connected: no "Google Calendar connected" line and no busy blocks', (t) async { … });
testWidgets('Upcoming, Completed and Cancelled load their lists and the next page', (t) async { … });
```

- [ ] **Step 2: Run and see them fail.** Expected: FAIL.
- [ ] **Step 3: Implement.** The four-week grid stays composed on this screen (as the design notes); Accept and Decline buttons are drawn disabled with the label "Coming soon" read out by screen readers, until the journeys slice.
- [ ] **Step 4: Run the format, analyze and test commands.** Expected: all pass.
- [ ] **Step 5: Commit.** `git commit -m "App: Schedule"`

### Task 11: End-to-end check and hand-over

**Files:**
- Create: `docs/api/running-locally.md` (start the backend with the sample week, run the app on an Android emulator against it)
- Test: `backend/test/integration/api/v1/examples_test.rb`

- [ ] **Step 1: Write the test** that loads the sample week (anchor 12 Dec 2026), calls each of the four endpoints as Daniel at Sat 12 Dec 2026, 8:45 am, and checks each response against its file in `docs/api/examples/` with exact values (ids and the photo URL host ignored), so the files the app tests use are what the server really sends.
- [ ] **Step 2: Run it.** Expected: PASS (fix the example files if they drifted, then rerun the Flutter tests).
- [ ] **Step 3: Run everything.** `cd backend && bin/ci`; `cd mobile && dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos && flutter test`. Expected: all pass.
- [ ] **Step 4: Commit and open the pull request** "Slice 1: foundations, sign-in, Home and Schedule".

---

## What Joshua needs to supply (not blocking this plan's tests)

- Google sign-in: the OAuth client ids for Android, iOS and the web (Google Cloud console), and the SHA-1 of the Play upload key, stored in Codemagic and Secret Manager.
- Apple sign-in: the Services ID and the "Sign in with Apple" capability on the App ID `com.app.hiCoach`.
- To try the app on a phone against a real server: a staging deploy to Cloud Run, which is its own task after this slice.
