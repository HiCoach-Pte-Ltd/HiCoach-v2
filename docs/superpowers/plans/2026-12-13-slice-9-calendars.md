# Slice 9: calendars

Plan of 13 Dec 2026. The rules are in the spec, `docs/requirements.md`, under "Google Calendar sync (Decided)",
"Booking a lesson" (steps 2 and 5), "Smart scheduling with travel time" and "What v2 has at launch". Where the spec
is silent, this plan chose, and each choice is listed below under "Gaps in the spec, and the choices for them",
marked "Recommended: Claude's choice, 13 Dec 2026", with the exact text the piece that builds it adds to the spec.
Joshua can change any of them.

**Goal:** a coach or a student with an iPhone can use Apple's Calendar app the way Google Calendar is used today:
their lessons appear in a calendar called HiCoach, move when the lesson moves and leave when it is cancelled, and
the times they are busy block lesson times (for a coach) or show as "Busy for you" (for a student). The Google
Calendar work already built gets its last gap closed (the card after a first booking, in the app) and its first
real try.

**How:** Apple has no web API for iCloud Calendar that works without an app-specific password, so the iPhone app
does the reading and writing on the phone, through Apple's EventKit, with the person's permission (spec, the
build note under "Google Calendar sync"). The server keeps deciding everything: it says which events belong in the
phone's HiCoach calendar and what to put back, using the same rules and the same words as Google Calendar, and it
keeps the busy times the phone sends. The phone only reads its calendars and does what the server answers.

## What the spec asks for in slice 9

From the roadmap's "Slice 9: calendars" and the spec:

1. Google Calendar for coaches and students: confirmed lessons and group classes go in, move and leave; a coach's
   busy times block availability; students see which times are free for them ("Busy for you").
2. Apple Calendar is supported as well as Google Calendar (Decided), and it is one of the things v2 must have
   before it replaces v1 ("What v2 has at launch", Decided 7 Dec 2026). The spec's build note says the practical
   route is the iPhone app reading and writing the phone's calendars, and that changes made while the app is
   closed reach the Apple calendar the next time the app runs.
3. Screens mention a calendar only when one is connected (Decided, 5 Dec 2026).
4. Connecting is optional for students, and onboarding prompts them to connect in a step or two (Decided).
5. Google's verification of the Calendar permission should be started early (build note).

hicoach.app already promises "two-way sync with Google and Apple Calendar so students only see free slots"
(`website/public/index.html`, the "Set your hours" card and the FAQ).

## What is already built

Google Calendar is built for both sides, on the server, on hicoach.app and in the app. None of it has met a real
Google account: the test site has no Google keys (Joshua's step 11 in `docs/deploy/staging.md`), so connecting
there is switched off, and everything was tried with the sample connections and `GoogleCalendar::Fake`.

- **The connection.** `CalendarConnection` (`backend/app/models/calendar_connection.rb`; table
  `calendar_connections`, migrations `20261209160100_add_google_details_to_calendar_connections.rb` and
  `20261209190500_create_calendar_events.rb`): the Google account, encrypted tokens, the account's calendars, the
  ones that block, `busy_read_at`, `access_lost_at`, the HiCoach calendar's id. One per person in practice (every
  reader takes `order(:created_at).last`).
- **Connecting and disconnecting.** `GoogleCalendar` (`backend/app/services/google_calendar.rb`: the three scopes
  `calendar.calendarlist.readonly`, `calendar.freebusy`, `calendar.app.created`; the signed 15-minute note; where
  Google sends a person back, in the browser and in the phone app), `GoogleCalendar::Connect`, `Disconnect`,
  `Access` (refreshing the token, losing access), `Google` (the HTTP client) and `Fake` (tests).
  `Web::GoogleCalendarsController` (`/calendar/google/return`, `/calendar/google/phone`, which opens
  `com.app.hicoach://app/settings/calendar` or `.../my/account/calendar`).
- **Busy times.** `GoogleCalendar::BusyTimes` keeps them as `CalendarBusyBlock` rows (times only), for 12 weeks
  ahead; `BusyNow` reads again just before a booking is saved and when the coach checks a time on the lesson link
  or group class form, at most once a minute; `CalendarBusyJob` reads every 15 minutes (`config/recurring.yml`).
  They block times in `Coach::FreeSlots`, `Coach::OpenHours`, `Series::TakenWeeks`, `LessonLinks::Check` and the
  booking pages, and show as "Busy" on Schedule (`Coach::Schedule`, `mobile/lib/features/schedule/week_view.dart`,
  `ScheduleBusyRow`). Each of those asks `calendar_connections.exists?` before it counts them.
- **Lessons into Google Calendar.** `GoogleCalendar::Events` (the coach's events: "[HiCoach] Tennis Lesson with
  Bradley", group classes with up to three names), `StudentEvents` (the student's: "[HiCoach] Chloe's Tennis
  Lesson with Daniel"), `WriteLessons` (makes the HiCoach calendar, writes, moves and deletes; puts back an event
  the coach deleted or changed and records `calendar_event_restored`; leaves a student's deleted event deleted),
  `CalendarEvent` rows with what was last written, `CalendarEventsJob` after each change through the
  `WritesToCalendar` concern on lessons, classes and places.
- **"Add to calendar".** `LessonCalendarFile` (`backend/app/services/lesson_calendar_file.rb`) and
  `Web::LessonCalendarFilesController`: an `.ics` file for a confirmed lesson or open class, offered to a coach
  whose lessons don't go into Google Calendar by themselves. In the app: `lesson_screen.dart` and
  `group_class_screen.dart` ("Add to calendar").
- **The coach's screen.** `GET/PATCH/DELETE /api/v1/coach/calendar` and `POST .../connect`
  (`Api::V1::Coach::CalendarsController`, `Coach::CalendarPage`); `mobile/lib/features/calendar/`
  (`calendar_screen.dart`: connect, "Calendars that block lesson times", "Your lessons", the Apple line "Using
  Apple's Calendar app on an iPhone? Switch the HiCoach calendar on once, on Google's page."). Settings shows the
  row only when connecting is on or a connection exists (`calendar_models.dart`, `shown`). Schedule shows "Google
  Calendar connected" (`schedule_screen.dart`).
- **The student's side.** hicoach.app/account/calendar (`Web::CalendarsController`, `Student::CalendarPage`,
  `web/calendars/show.html.erb`), "Busy for you" on the booking page (`Student::BookingPage#busy_for_me?`,
  `busy_line`), the card "Add your lessons to Google Calendar" after a first booking on hicoach.app
  (`Student::CalendarPage.offer?`, `web/shared/_calendar_offer.html.erb`). In the app:
  `GET/DELETE /api/v1/student/calendar` and `POST .../connect` (`Student::App::CalendarScreen`),
  `student_calendar_screen.dart`, the Account row, and "Busy for you" on the app's booking screen
  (`Student::App::Booking`, `booking_models.dart`).
- **The lines that name calendars.** `Copy.calendar_line` and `Copy.lessons_calendar_line`
  (`backend/app/services/copy.rb`), used by the cancellation and holiday previews: "The lesson leaves your Google
  Calendar and Priya's."
- **Elsewhere.** The v1 import's contact scrub replaces the connection's account and tokens
  (`Import::V1::ContactScrub`). The privacy policy has a Google Calendar section (`website/public/privacy.html`).
  Switching an account off kills a connect note made before (`Identity::Access.stamp`).

## What is not built

- **Apple Calendar, all of it.** The app has no calendar package and no platform code for EventKit, and
  `ios/Runner/Info.plist` has no calendar permission strings. The server has no way to hold busy times or events
  that come from a phone: `calendar_connections.google_account` is required, `BusyTimes` deletes every future busy
  block of the person when it reads Google, and the jobs and `WritesToCalendar` do nothing while Google's keys are
  missing. Nothing on hicoach.app or in the app mentions Apple Calendar except the line pointing iPhone users to
  Google's sync page.
- **The card after a first booking, in the app.** `Student::App::Booking.sent` doesn't say whether to offer
  connecting, and the app shows no card; only hicoach.app offers it.
- **The privacy policy's Apple Calendar part.** The policy describes Google Calendar only.
- **A real try of Google Calendar.** Connecting, a token refresh, busy times from a real calendar, events written
  and put back, coming back to the app on an iPhone and on Android: none has happened. It waits on Joshua's step 11.

## Pieces

Each piece is one pull request, reviewable in one sitting. The server goes first and the screens that need it
follow, each on a new branch from `main`. The order is Recommended, for Joshua to change. "Daniel" is the sample
coach and "Lisa" the sample parent, as on the test site.

1. **The iPhone's calendar connection and its busy times (server).**
   - For Daniel: the server can hold "Apple Calendar is on, on this iPhone" and the times his iPhone says he is
     busy, and those times block lesson times exactly as Google's do. For Lisa: her iPhone's busy times show as
     "Busy for you" on Daniel's booking page, on hicoach.app and in the app.
   - `calendar_connections.provider` (`google` or `iphone`, existing rows `google`); `google_account` required only
     for `google`; an `iphone` connection carries the phone's own id (made by the app, never the push token) and
     the sign-in it was made in, pointing at `allowlisted_jwts` with `on_delete: :cascade` as `push_devices` does,
     so signing out, switching off, a password change and the 30 days running out all end it.
     `calendar_busy_blocks.calendar_connection_id`, also cascading, so a connection's busy times go with it and
     `BusyTimes` replaces only Google's. Existing Google rows are filled in by the migration.
   - `PUT /api/v1/calendar/phone {phone_id, replace}` turns it on for the signed-in login (coach or student, one
     endpoint, as `/api/v1/devices` is). A person has one calendar connection: with Google connected it refuses
     `calendar_other_on` unless `replace` is true, and then runs `GoogleCalendar::Disconnect` first. Another iPhone
     of the same person takes it over the same way. Sent twice, it keeps one row.
   - `PUT /api/v1/calendar/phone/busy {phone_id, spans: [{starts_at, ends_at}]}` replaces that connection's busy
     times from now to 12 weeks ahead. At most 2,000 spans, each inside the 12 weeks and no longer than 24 hours;
     anything else is `422` and changes nothing. It sets `busy_read_at`. Only times: the endpoint takes no other
     field.
   - `DELETE /api/v1/calendar/phone` turns it off: the busy times go at once. A second `DELETE` is `404`.
   - The Google paths ask for `provider: google` (`readable`, `CalendarBusyJob`, `BusyNow`, `Events.changed`,
     `Disconnect`, `Coach::CalendarPage`, `Student::CalendarPage`), and nothing on the iPhone path asks
     `GoogleCalendar.on?`, so it works on the test site without Google's keys. The readers of
     `calendar_connections.exists?` keep working unchanged. `Student::BookingPage#my_calendar?` asks for
     `readable`, which an iPhone's connection (no Google token) isn't, so it needs a scope that takes both.
   - The contact scrub gets the new column (`phone_id` in `RULES`), or `contact_columns_test.rb` fails.
     `docs/api/README.md` gets the three endpoints.
   - Run `blast-radius` before the pull request: busy times feed every check of a free time.
   - Tests: busy spans block a booking and a lesson link and show on Schedule; Google's read every 15 minutes
     leaves the iPhone's spans alone; `replace` disconnects Google; signing out removes the connection and its
     spans; a stranger's `DELETE` is `404`; the same `PUT` twice; a span outside the 12 weeks or too long is
     refused; nothing is read or written while `Import::V1::Quiet` runs.
   - Try on the test site, through the API as Daniel and Lisa: Daniel's `PUT` without `replace` is refused
     (`calendar_other_on`, his sample Google connection); with `replace` it turns on. Send a span for tomorrow
     3:00 to 4:00 pm; Daniel's Schedule in coach.hicoach.app shows "Busy" then, and Lisa's booking page (hicoach.app
     and `GET /api/v1/student/coaches/:slug/booking`) shows 3:00 pm crossed out. Lisa turns hers on and sends a span
     at another free time of Daniel's: that start shows "Busy for you". Then turn both off. This replaces the two
     sample Google connections; say so in the Progress note, and load the sample world again if they are wanted
     back.

2. **What the iPhone's HiCoach calendar holds (server).**
   - For Daniel: his lessons and group classes land in a HiCoach calendar on his iPhone, move when they move,
     leave when cancelled, and an event he deletes or moves there is put back with the same notice as Google's
     ("Lessons can only be cancelled in HiCoach. We've put Tennis Lesson with Bradley back in your calendar.").
     For Lisa: her lessons land in hers; one she deletes stays deleted.
   - `POST /api/v1/calendar/phone/sync {phone_id, calendar_found, events: [{key, title, location, notes,
     starts_at, ends_at}]}`: the phone sends what its HiCoach calendar holds now (only events HiCoach wrote, found
     by the key HiCoach put in the event's address field, from yesterday to 13 weeks ahead). The server answers
     `{make_calendar, put: [{key, title, location, notes, starts_at, ends_at}], remove: [key]}`.
   - The rules are `GoogleCalendar::WriteLessons`, run against a stand-in client built from what the phone sent
     (`events` answers with the phone's events; `insert_event`, `update_event` and `delete_event` add to the
     answer; `create_calendar` sets `make_calendar`), so the coach's put-back, the student's "stays deleted", a
     whole calendar deleted and made again, and past lessons keeping their events are the same code as Google's.
     `CalendarEvent` rows hold the key in place of Google's event id.
   - An event the server has told the phone to write but hasn't seen there yet is written again on the next
     sync, with no notice and without counting as a student's deletion, so a phone that failed half-way never
     tells Daniel he deleted something.
   - Same words as Google's events: `Events` and `StudentEvents` drafts, with the coach app's or hicoach.app's
     link in the notes.
   - Tests: a first sync puts every confirmed lesson and open class of the 12 weeks; a second with them all is
     empty; a missing event of Daniel's is put back and `calendar_event_restored` recorded once; a missing one of
     Lisa's is not; a lesson moved or cancelled in HiCoach comes back as `put` or `remove`; `calendar_found:
     false` makes the calendar again with everything; a key the server never made is ignored; another login's
     `phone_id` is `404`; the same sync twice gives the same answer.
   - Try on the test site, through the API as Daniel (after piece 1 turned it on): a sync with no events answers
     `make_calendar` and a `put` for each confirmed lesson ("[HiCoach] Tennis Lesson with Chloe" and the rest);
     sending them all back answers nothing to do; sending all but one puts it back, and the notice shows in
     Daniel's notices in coach.hicoach.app (the bell, slice 8 piece 12). As Lisa, the same with one left out
     answers nothing for it and records no notice.

3. **The words for an iPhone's calendar (server and hicoach.app).**
   - For Daniel and Lisa: every line that names a calendar names the right one, and hicoach.app tells Lisa when
     Apple Calendar is on, on her iPhone.
   - `Coach::CalendarPage` and `Student::App::CalendarScreen` gain the Apple Calendar part: whether it is on, on
     which phone ("this iPhone" or another), when busy times were last sent, and every sentence and button label
     of the section (see the choices below), so the app writes none of its own. The Account row's line and the
     coach's Schedule label come from the server too (`calendar_label`: "Google Calendar connected" or "Apple
     Calendar connected").
   - `Copy.calendar_line` and `Copy.lessons_calendar_line` say "calendar" in place of "Google Calendar" when either
     side's calendar is an iPhone's; the booking page's `busy_line` says "your calendar" for an iPhone's.
   - `LessonCalendarFile.offered?` leaves out "Add to calendar" for a coach with Apple Calendar on, as it does for
     Google.
   - hicoach.app's "Google Calendar" page, for someone with Apple Calendar on: the line that it is on, on their
     iPhone, and a Turn off button (the same `DELETE` as piece 1, through the page's form).
   - Also the places that still say "Google Calendar" for a person whose only calendar is an iPhone's (found in
     piece 1's review): `Coach::CancellationPreview#outcome` and `holiday_preview.rb`, which ask
     `calendar_connections.exists?` and name Google Calendar; `BookingPage#busy_line`; and the lesson link's
     `calendar_busy` warning ("Your Google Calendar is busy then."), whose expected text in
     `test/integration/api/v1/calendar_phone_test.rb` ("Daniel's iPhone busy times warn on a lesson link") changes
     with it.
   - Tests: each line with each mix (Google, iPhone, none, both sides); the Add to calendar row; the page's three
     states; the endpoints' new fields.
   - Try on the test site: as Daniel with Apple Calendar on (piece 1), his cancellation preview through the API says
     "The lesson leaves your calendar and Lisa's." when Lisa's is on too; Schedule's label reads "Apple Calendar
     connected"; a confirmed lesson's screen in coach.hicoach.app shows no "Add to calendar". As Lisa on hicoach.app
     at 390 and 1280 width: the account calendar page shows the Apple line and Turn off; pressing it turns it off.

4. **The iPhone's calendars, reached from the app (app, no new screen).**
   - For Daniel and Lisa: nothing to see yet. It is the part of the app that talks to Apple's Calendar on the
     phone and to pieces 1 and 2, built and tested before any screen uses it.
   - `mobile/lib/core/calendar/phone_calendar.dart`: `PhoneCalendar` with `IosPhoneCalendar` (EventKit),
     `NoPhoneCalendar` (the browser, Android and any build where it isn't there) and `FakePhoneCalendar` for tests,
     as `PushPhone` is done. Its calls: ask permission (full access), the permission now, the phone's calendars
     with the default one marked, busy spans in chosen calendars, find or make the HiCoach calendar, the HiCoach
     calendar's events, apply the server's answer, remove the HiCoach calendar.
   - EventKit through a small Swift platform channel in `ios/Runner` (`com.app.hiCoach/calendar`, beside the
     existing alarm channel), unless a maintained package that asks iOS 17's full access is found when the piece
     starts; the piece says which and why.
   - `ios/Runner/Info.plist` gets `NSCalendarsFullAccessUsageDescription` and `NSCalendarsUsageDescription` (the
     app supports iOS 15) with the sentence below. No entitlement or App ID change is needed for EventKit.
   - `PhoneCalendarSync`: while Apple Calendar is on for this login, it sends busy times and syncs when the app
     opens, comes to the front, every 15 minutes while open, and when a push arrives with the app in front or is
     tapped. One run at a time. A failed run waits for the next.
   - Busy spans: only start and end, from events in the ticked calendars that aren't marked free, aren't all-day
     and aren't declined, never from the HiCoach calendar; touching spans merged. Nothing else leaves the phone.
   - Syncing the HiCoach calendar (piece 2's `POST /api/v1/calendar/phone/sync`): after applying an answer that had
     anything in `put`, the app syncs again at once, sending back what it wrote, so the server sees the events as
     written within seconds; until then a deletion or change on the phone is put back without a notice. On
     `make_calendar` it deletes every HiCoach calendar it finds before making the new one.
   - Signing out takes the HiCoach calendar off the phone. The phone remembers that Apple Calendar was on for this
     person, so the same person signing in again on it is put back on without asking.
   - Tests with `FakePhoneCalendar` and a fake API: what is sent and when; the server's answer applied; a refused
     permission stops it; signing out removes the calendar; the browser build never calls EventKit.
   - Can only be tried on an iPhone (the Codemagic test build). In the browser at coach.hicoach.app: check that
     nothing changed (no new question, no errors).

5. **Apple Calendar on the coach's calendar screen (app).**
   - For Daniel on an iPhone: Settings, Calendar, then "Use Apple Calendar". iOS asks once. His lessons appear in
     a HiCoach calendar in Apple's Calendar app and his busy times block lesson times. He can tick which calendars
     block, see when busy times were last sent, and turn it off.
   - `calendar_screen.dart`, `calendar_controller.dart`, `calendar_models.dart`, `settings_screen.dart`,
     `schedule_screen.dart`. On an iPhone, Settings shows the row even while Google is switched off on the server;
     the screen shows Google's part when Google is on, and Apple's part always. The ticks are kept on the phone;
     the default calendar is ticked to start. Using one while the other is on asks first, in a sheet. A refused
     permission shows the sentence and "Open Settings"; "Add events only" access shows its sentence. Turning off
     asks first. Every word is the server's (piece 3).
   - Strings in the app that still say Google and must switch to the server's fields (piece 3): `schedule_screen.dart`
     ("Google Calendar connected", twice) reads Schedule's `calendar_label`; `week_view.dart` ("Busy · Google
     Calendar") has no server field yet, so piece 5 adds one to Schedule (a busy block's label) rather than the app
     choosing between Google and Apple; `settings_screen.dart` (the row's title "Google Calendar") uses
     `apple.row_label` on an iPhone and `calendar_label` for its line; `calendar_models.dart` (`'connected' =>
     'Google Calendar connected.'`) stays Google's result line.
   - Tests: the screen's states (off, on here, on another iPhone, permission refused, add-only), the sheet before
     replacing Google, turning off, the ticks, the browser and Android showing no Apple part; 48px tap targets,
     Semantics labels, 2x text.
   - Can only be tried on an iPhone. In the browser at coach.hicoach.app, 390 and 1280 width: the screen and
     Settings are as before.

6. **Apple Calendar on the student's calendar screen (app).**
   - For Lisa on an iPhone: Account, Calendar, then "Use Apple Calendar". Her lessons appear in a HiCoach calendar
     on her iPhone, and the booking screen marks "Busy for you" from her phone's main calendar.
   - `student_calendar_screen.dart`, `student_tabs.dart` (the Account row shown on an iPhone even while Google is
     off), `account_models.dart`. The same states and sheets as piece 5, without ticks (her default calendar only,
     as Google's main calendar is for students).
   - Tests as piece 5.
   - Strings in the app that still say Google and must switch to the server's fields (piece 3):
     `student_calendar_screen.dart` (the failed state "Couldn't load your Google Calendar." and its Google-only
     header comment) reads `state`/`status_line` (now `apple`, "Apple Calendar on") and the `apple` part; the Account
     row in `student_tabs.dart` takes `apple.row_label` on an iPhone and its `line`/`calendar_label` from the server.
   - Can only be tried on an iPhone. In the browser as Lisa at 390: Account and its calendar screen unchanged.

7. **The card after a first booking, in the app.** Two pull requests.
   - 7a, the server: `Student::App::Booking.sent` adds `calendar_offer` (title, line, button label) when
     `Student::CalendarPage.offer?` holds, now also when Google is off, with `google: true/false`, so the app can
     offer Apple Calendar on an iPhone. hicoach.app's card stays as it is (Google only). Tests: a first booking
     with nothing connected gets it, a second doesn't, a person with a connection doesn't.
   - 7b, the app: Lisa's first booking in the app ends on the lesson's screen with the card; its button opens the
     app's calendar screen. Shown when the server sends it and the phone can use it (Google on, or an iPhone).
     Tests: shown once, opens the screen, not shown in the browser with Google off.
   - Try on the test site: only through the tests. The sample people have booked before, and a new account needs
     Google or Apple sign-in, which can't be done headless. On a phone: a new account's first booking.

8. **The privacy policy's Apple Calendar part (website).**
   - For Daniel and Lisa: hicoach.app/privacy says what the iPhone's calendar sends and keeps (see the choices),
     beside the Google section, and the "What we collect" line names both.
   - `website/public/privacy.html`. Tests: the website's checks (`website/test_site.py`). For the lawyer to
     check, with the Google section.
   - Try: the website's preview build at phone and computer width.
   - Not merged without Joshua: it is legal wording, and a merge to `main` that touches `website/**` publishes
     hicoach.app at once. The pull request is opened as a draft for the lawyer and merged only on Joshua's word.

After piece 8: the hand-over (`docs/handover/`), and the roadmap's lines for slice 9.

## Rules for every piece

- Every change comes with tests. A test never reaches Google or the phone's calendar: it uses
  `GoogleCalendar::Fake`, the phone stand-in of piece 2 or `FakePhoneCalendar`.
- The server decides. Which events belong in the HiCoach calendar, what is put back, what is removed, what blocks
  a time, and every word on every screen come from the server. The app reads the phone's calendars and does what
  the server answers; it works out no rule of its own.
- Only start and end times of a person's own events leave their phone. Never a title, place, note or guest of
  their events, on the wire, in the server's database or in a log. The events HiCoach itself wrote are the only
  ones whose words are sent back.
- An endpoint that records, replaces or removes something can be sent twice by a phone with a bad connection, and
  is tested with the same request twice.
- Endpoints answer only for the signed-in login. Another login's phone or connection is `404 not_found`.
- Nothing on the iPhone path asks for Google's keys (`GoogleCalendar.on?`), so the test site can try the server
  pieces without them. The Google paths keep asking.
- An iPhone's connection ends with its sign-in (the cascade from `allowlisted_jwts`), so a switched-off account
  has none (`Identity::Access`). Nothing in this slice runs while the v1 import does (`Import::V1::Quiet`).
- A new column that holds an id from a phone or an outside service goes into the contact scrub's `RULES` or
  `LEFT` (`backend/CLAUDE.md`).
- Screens follow `docs/brand.md` and the anti-slop rules (`.claude/skills/antislop`): 44 to 48px tap targets,
  Semantics labels, text scaling and the reduce-motion setting. A booked hour is a "lesson". A screen mentions a
  calendar only when one is connected.
- `docs/api/README.md` gets each new endpoint and field in the same pull request.
- Each piece writes the spec text of its choices into `docs/requirements.md` (under "Google Calendar sync"), lists
  them under "Decisions made for Joshua" in the roadmap, and adds a Progress note here.
- On the test site, sign in as Daniel and Lisa as the sample-people note describes; the default cloud environment
  can't reach the test site. What can only be tried on an iPhone is written "not run" until it has been, never as
  tried (`CLAUDE.md`, "Design work").

## What can be tried where

| Where | What it can show |
| --- | --- |
| The test site, through the API | Pieces 1, 2, 3 and 7a. Turn Apple Calendar on for Daniel or Lisa with a made-up phone id, send busy times, sync, and read the answers, Schedule, the booking pages and the notices. No Google keys are needed |
| The coach app in a browser (coach.hicoach.app) and hicoach.app | Piece 1's busy times on Schedule and the booking page; piece 2's put-back notice in the bell's list; piece 3's lines and hicoach.app's calendar page; pieces 4 to 6 only to show that nothing changed in the browser |
| A real iPhone (the Codemagic test build, Joshua's) | Everything on the phone: the permission question, the HiCoach calendar appearing in Apple's Calendar app, a lesson moving and leaving, an event deleted and put back, busy times from the phone blocking a time, signing out, the card after a first booking |
| An Android phone | Nothing new: Apple Calendar isn't offered there. Google Calendar's way back into the app is still to be tried on one |

## Costs

EventKit is part of iOS and free. No Apple capability, paid service or new Google Cloud service is needed: the new
endpoints run in the existing server, and no new timed job is added (the phone does its own timing). Google's
Calendar API costs nothing at HiCoach's size. Each Codemagic test build uses part of the plan's 500 free macOS
minutes a month. Nothing in this plan costs money.

## Gaps in the spec, and the choices for them

The spec says Apple Calendar is supported and how (the phone reads and writes), but not what it does or says.
Each choice below follows the nearest decided rule, which is almost always the Google Calendar one, and is the
simplest for Daniel and Lisa. Each is "Recommended: Claude's choice, 13 Dec 2026". The quoted text is what the
piece named adds to `docs/requirements.md`, as a new list "Apple Calendar on the iPhone (slice 9)" under the build
note at the end of "Google Calendar sync".

These are the choices as planned. Choices 6, 9, 15 and 16 were amended while building, and the spec's "Slice 9's
choices" holds their final words (cancelled events aren't busy; signing in again finds it off, and turning it on
is one tap; the iPhone card's button says "Choose a calendar"; hicoach.app's page is titled "Apple Calendar").

1. **Which phones** (piece 1). "Apple Calendar is offered in the iPhone app only. On an Android phone the calendars
   are Google accounts, which Google Calendar covers; the browser can't reach a phone's calendar."
2. **What it does** (pieces 1 and 2). "It does what Google Calendar does: lessons and group classes go into a
   calendar called HiCoach on the iPhone, with the same titles, places and descriptions, and move and leave with
   the lesson; the times the person is busy block lesson times for a coach and show as 'Busy for you' to a
   student."
3. **One calendar at a time** (piece 1). "A person uses Google Calendar or Apple Calendar, not both, and Apple
   Calendar on one iPhone at a time. Turning one on while the other is on asks first and then turns the other off:
   'Use Apple Calendar instead?', 'Google Calendar is connected. Using Apple Calendar disconnects it, and your coming
   lessons leave Google Calendar.', with 'Use Apple Calendar' and 'Keep Google Calendar'. The other way round:
   'Use Google Calendar instead?', 'Apple Calendar is on. Connecting Google Calendar turns it off, and your coming
   lessons leave Apple Calendar on your iPhone.' On a second iPhone: 'Apple Calendar is on, on another iPhone.'
   with 'Use this iPhone'." (Both at once would put every lesson twice on an iPhone that also shows the Google
   account.)
4. **Where lessons go** (piece 2). "The HiCoach calendar is made in iCloud when the iPhone has iCloud calendars,
   otherwise on the iPhone, and is shown. If the person deletes it, HiCoach makes it again with every event, without
   telling them, as for Google."
5. **Put back, or left alone** (piece 2). "The same as Google Calendar: a coach's event deleted or moved in the
   iPhone's calendar is put back, and the coach is told in the same words; a student's deleted event stays deleted,
   and one they changed is left until the lesson itself changes."
6. **What counts as busy** (piece 4). "Busy means an event in a chosen calendar that isn't marked free, isn't
   all-day and hasn't been declined. The HiCoach calendar never counts. Only each event's start and end leave the
   iPhone, never what it is called or says."
7. **Which calendars** (pieces 5 and 6). "For a coach, the iPhone's default calendar blocks lesson times to start
   with, and the coach can tick others; the ticks are kept on the iPhone. For a student, the default calendar only,
   as Google's main calendar is."
8. **When the phone and HiCoach catch up** (piece 4). "The iPhone sends its busy times and brings its HiCoach
   calendar up to date when HiCoach opens or comes to the front, every 15 minutes while it is open, and when a
   notification arrives or is tapped. Nothing happens while the app is closed. Busy times stay as last sent; they
   are not read again when a student books. The calendar screen says when they were last sent: 'Busy times last
   sent from your iPhone on Sun 13 Dec, 9:40 am.'"
9. **Signing out** (piece 4). "Signing out of the app takes the HiCoach calendar off that iPhone, and its busy times
   stop counting. The same person signing in again on it gets Apple Calendar back without being asked again."
10. **Turning it off** (pieces 1, 3, 5 and 6). "'Turn off Apple Calendar?', 'Your coming lessons leave Apple
    Calendar on this iPhone, and times you're busy stop blocking lesson times.' (for a student: '…and your coach's
    booking page stops showing when you're busy.'), with the red 'Turn off' and 'Keep it'. Afterwards: 'Apple
    Calendar turned off.' It can also be turned off on hicoach.app's calendar page or on another phone: the busy
    times stop counting at once, and the iPhone takes its HiCoach calendar away the next time HiCoach runs there."
11. **The words on the screens** (piece 3). "The section is 'Apple Calendar'. For a coach: 'Your lessons and group
    classes go into a calendar called HiCoach in Apple's Calendar app on this iPhone, and times you're busy can't be
    booked. Only when you're busy leaves your iPhone, never what your events are.' For a student: 'Your lessons go
    into a calendar called HiCoach in Apple's Calendar app on this iPhone, and your coach's booking page shows the
    times you're busy. Only when you're busy leaves your iPhone, never what your events are.' Then 'Changes reach
    Apple Calendar while HiCoach is open on this iPhone.' The button is 'Use Apple Calendar'. Schedule says 'Apple
    Calendar connected'. On an iPhone the Settings row is 'Calendar'; elsewhere it stays 'Google Calendar'."
12. **Lines that name calendars** (piece 3). "A line that names the calendars a lesson leaves says 'Google
    Calendar' when every calendar it names is Google's, and 'calendar' otherwise: 'The lesson leaves your calendar
    and Priya's.' The booking page's line for an iPhone's busy times: 'Busy for you: your calendar has something
    then. You can still book it.'"
13. **The permission** (pieces 4 to 6). "iOS asks once, with: 'HiCoach adds your lessons to a calendar called
    HiCoach and checks when you're busy, so lessons aren't booked over your plans. Only the times you're busy
    leave your iPhone.' Refused: 'HiCoach isn't allowed to use your calendars. Allow it in Settings, then come
    back.' with 'Open Settings'. With 'Add events only': 'HiCoach can add your lessons but can't see when you're
    busy. To block those times, allow Full Access in Settings.'"
14. **"Add to calendar"** (piece 3). The Decided rule gives the row to "a coach whose lessons don't go into Google
    Calendar by themselves". Proposed: "…don't go into Google Calendar or Apple Calendar by themselves."
15. **The card after a first booking** (piece 7). "In the app the card shows after the first booking too, opening
    the app's calendar screen. On an iPhone it reads 'Add your lessons to your calendar' and offers Google
    Calendar (when it can be connected) and Apple Calendar; elsewhere it is hicoach.app's card."
16. **hicoach.app with Apple Calendar on** (piece 3). "hicoach.app's Google Calendar page says 'Apple Calendar is
    on, on your iPhone. Your lessons go into it while the HiCoach app is open there.' with 'Turn off'."
17. **The privacy policy** (piece 8). "A section 'Apple Calendar': connecting is optional and happens in the iPhone
    app. HiCoach's app reads, on the iPhone, when you are busy in the calendars you choose, and sends HiCoach only
    those times; what your events are called or say never leaves the iPhone. It writes a calendar named HiCoach on
    the iPhone with your lessons and group classes, and changes only that calendar. Turning it off, or signing out
    of the app on that iPhone, deletes the busy times HiCoach held and takes the HiCoach calendar off the iPhone.
    No selling, advertising or AI training, as for Google." For the lawyer to check.

A technical choice (Claude's, 13 Dec 2026), not a product rule: the iPhone path reuses `WriteLessons` through a
stand-in client and keeps its rows in the existing tables (pieces 1 and 2), so Google and Apple can't drift apart.

## Decided points that look wrong or clash

For Joshua; nothing here is changed by this plan.

- **Apple Calendar can't fully keep the "free slots" promise.** The spec's build note says changes reach Apple's
  calendar only when the app runs, and hicoach.app promises that "students only see free slots". With Apple
  Calendar, an event Daniel adds on his iPhone blocks lesson times only after he next opens HiCoach, so a student
  can ask for that time meanwhile. Daniel can still decline. Google Calendar doesn't have this gap (read every 15
  minutes and again before a booking). A way round it later is a silent push that wakes the app; iOS decides when
  it runs, so it can't be promised either. Recommended: accept it and say it on the screen (choice 8).
- **The roadmap's "Google built" has never met Google.** Connecting has only been tried with stand-ins; the test
  site has no Google keys. Google's approval of the Calendar permission can't be asked for until connecting works
  there (step 11), and until it is approved at most 100 Google accounts can ever connect. If more than about 100
  coaches and students would connect in the first days after cutover, the approval has to be in before the
  cutover night.
- **`docs/data-retention.md` lists Google Calendar's tokens only.** Busy times and the events written (Google's
  now, the iPhone's after this slice) have no row. The policy is approved, so it is not edited here; the closest row
  says calendar data goes when the account closes or the calendar is disconnected.
- **"Onboarding prompts them to connect one in a step or two" (Decided).** hicoach.app does it with the card after a
  first booking, and the app does too since piece 7 (7a, 7b). Not a clash; the gap is closed.

## Waiting on Joshua

None of these block building. Every piece is built and tested with the stand-ins, and pieces 1 to 3 and 7a can be
tried on the test site through the API.

1. **The Google Calendar key on the test site** (already on his list: `docs/deploy/staging.md`, step 11, then
   `STAGING_GOOGLE_CALENDAR`). Needed for any real try of Google Calendar. Claude can switch the Calendar API on and
   set the GitHub variable from a session that has the access; making the OAuth client and pasting its two values
   into Secret Manager need his console sign-in.
2. **One real try of Google Calendar** after step 1, with a Google account of his: in the coach app, Settings,
   Google Calendar, Connect; then hicoach.app/account/calendar as a student. Claude can't sign in to Google headless.
3. **Google's approval of the Calendar permission** (already on his list), once step 2 works. The reasons and the
   video script are written for him then.
4. **The Codemagic test build on a real iPhone** (already on his list), then for slice 9: turn on Apple Calendar as
   Daniel, book and accept a lesson, move it, cancel it, delete an event in the HiCoach calendar, add a busy event
   in the phone's own calendar and see the time crossed out on the booking page; then as Lisa, and sign out.
5. **App Store Connect's App Privacy answers**, before the first App Store release with piece 5: the app now sends
   HiCoach the times a person is busy in their calendar, linked to their account, used for the app's function, not
   for tracking.
6. **The lawyer**: the privacy policy's Apple Calendar section (piece 8), with the Google one.

At cutover the live backend needs its own Google OAuth client with the live return address. That goes in the
cutover's plan.

## Not in this plan

- A silent push that wakes the iPhone to bring its calendar up to date while the app is closed (see "Decided points
  that look wrong"). A later piece if Joshua wants it.
- Busy times from an Android phone's own calendars, Outlook and Microsoft accounts. Google Calendar covers Android.
- Event names on Schedule. The spec keeps them out on purpose.
- Deleting busy times and calendar rows when an account closes: slice 15's clean-up jobs.

## Progress

- Piece 1, the iPhone's calendar connection and its busy times (server): built 13 Dec 2026, in review.
  `PUT /api/v1/calendar/phone`, `PUT /api/v1/calendar/phone/busy` and `DELETE /api/v1/calendar/phone`
  (`PhoneCalendars`, `Api::V1::CalendarPhonesController`); migration `20261213220000`, which also gives
  `calendar_events` → `calendar_connections` `on_delete: :cascade`, so a sign-in ending (signing out, switching
  off, the nightly sweep of a whole batch) is never refused by an event row. Choices 1, 2, 3, 6, 8 and 9
  are in the spec under "Slice 9's choices"; 6, 8 and 9 only for the server's part, the phone's is piece 4's.
  Choice 10's behaviour (the busy times go at once) is built; its words are left to pieces 3, 5 and 6. Connecting
  Google Calendar now turns Apple Calendar off too (choice 3, the other way round).
  After review (13 Dec 2026): a span is no longer refused for being long or outside the 12 weeks. Each is cut to
  the window from a day before now to a day past the 12 weeks, one wholly outside it is left out, and only a span
  over 14 days is refused, so one odd event (a three-day camp marked busy) doesn't leave the phone stuck on old
  times. The plan's "no longer than 24 hours" is replaced by this; the spec's choices 6 and 8 name no length, so
  their text is unchanged. Busy times come only from the sign-in that turned it on; another sign-in of the login
  turns it on again first, which moves it. Two iPhones turning it on at once: the one that saves second makes the
  decision again (refused, or replaces with `replace`). Left as it is (low risk): turning on with `replace`
  disconnects Google first, and if the sign-in ends before the iPhone's row is saved, the person is left with
  neither calendar and turns one on again. The try on the test site through the API (as Daniel and Lisa) is not
  run: this session can't reach the test site. It replaces the two sample Google connections; load the sample
  world again afterwards if they are wanted back.
- 13 Dec 2026: piece 1 merged in #387 and tried on the test site, through the API as Daniel and Lisa. Daniel's
  turn-on without `replace` got `409 calendar_other_on` (his sample Google connection); with `replace` it got
  `200`, and the same again was `200`. His one busy hour (Tue 15 Dec, 5:00 to 6:00 pm) showed in Schedule's
  `busy` and made that start not free on Lisa's booking page; a bad span got `422`. Lisa's busy hour showed as
  busy for her and still free. Lisa sending to Daniel's phone got `404`. Turning off gave `204`, then `404`, and
  Daniel's hour was free again after. Signed out got `401`. The booking page's busy line still says "your Google
  Calendar"; that is piece 3. The sample Google connections of Daniel and Lisa were replaced by the trial.
- Piece 2, what the iPhone's HiCoach calendar holds (server): built 13 Dec 2026, in review.
  `POST /api/v1/calendar/phone/sync` (`PhoneCalendars.sync`, `Api::V1::CalendarPhonesController#sync`). The rules
  are `GoogleCalendar::WriteLessons`, which now takes its client: `PhoneCalendars::Phone` stands in for Google's,
  answering with the events the phone sent and turning inserts, updates, deletes and a new calendar into `put`,
  `remove` and `make_calendar`. An iPhone's connection has no token, so `WriteLessons` asks `Access` only for
  Google's. The key is made from the connection and the lesson or class (32 hex characters), so the same request
  twice gets the same answer, also for a calendar made again; `CalendarEvent#google_event_id` holds it. Migration
  `20261213230000` adds `calendar_events.unseen`: an event told to the phone and not yet seen there as written is
  shown to `WriteLessons` as written and put again, so a phone that stopped half-way gets no notice and no
  student deletion. `put` is in time order. Up to 2,000 events; a title, place or notes over 1,000, 1,000 or
  10,000 characters is cut (so it counts as changed), not refused, so one odd edit doesn't leave the phone stuck;
  the logs hide `events`. `make_calendar: true` means the phone deletes any HiCoach calendar it has and makes a new
  one, so events of an earlier connection don't stay behind. Choices 4 (the server's part: made again with every
  event) and 5 are in the spec under "Slice 9's choices". Left as it is: a first sync whose answer is lost while
  the phone already had an old HiCoach calendar (`calendar_found: true`) answers `make_calendar: false` the second
  time, so events of an earlier connection can stay in it; an event the person changes on the phone after HiCoach
  wrote it but before the next sync is written again as HiCoach had it, without a notice (for a student too,
  once). The try on the test site is not run.
  After review (13 Dec 2026): a lesson cancelled before the phone had written it came back in both `put` and
  `remove` (the answer read the rows `WriteLessons` had already loaded); the rows are now read again and a key in
  `remove` is never put. The app syncs a second time right after writing an answer with `put` entries (piece 4's
  notes), so the gap in which a deletion is put back silently is seconds. The phone's title, place and notes are
  compared with line endings made the same and trailing spaces left out; Google's comparison is unchanged. The
  put-back notice says "Back in your Apple Calendar" for an iPhone (`data.calendar`), and older notices without it
  stay Google's.
- Piece 2 merged 13 Dec 2026 (#388) and tried on the test site through the API: Daniel's first sync put 16
  lessons and the confirming sync answered nothing to do; an event he deleted was put back, and his bell's newest
  notice read 'Back in your Apple Calendar'; notes sent back with Windows line endings counted as unchanged; Lisa's
  first sync put 3, and an event she deleted stayed deleted with no notice; Lisa with Daniel's phone id got 404, a bad
  calendar_found 422, signed out 401, and a sync after turning off 404.
- Piece 3, the words for an iPhone's calendar (server and hicoach.app): built 13 Dec 2026, in review.
  `PhoneCalendars::Section` gives `GET /api/v1/coach/calendar` and `GET /api/v1/student/calendar` an `apple` part
  (on, `on_this_iphone` when the connection's sign-in is the request's, `busy_read_at` and its line, and the words of
  choices 3, 8, 10, 11 and 13); `calendar_label` on the coach's calendar screen, Schedule and the student's Account
  row. `Copy.calendar_line`, `Copy.lessons_calendar_line`, the booking page's `busy_line` and the lesson link's
  warning ("Your calendar is busy then.") name the right calendar (`CalendarConnection.all_google?`).
  `LessonCalendarFile.offered?` leaves out a coach with Apple Calendar on. hicoach.app/account/calendar shows the
  Apple line with Turn off (`POST /account/calendar/turn_off`, `PhoneCalendars.turn_off`). The student's Account
  row now shows while Google Calendar is off here if Apple Calendar is on. Choices 11, 12, 14 and 16 are in the
  spec under "Slice 9's choices". The try on the test site is not run.
  After review (13 Dec 2026): with Apple Calendar on, hicoach.app's page is titled "Apple Calendar" with the
  student's sentence as its intro, and says what turning off does above Turn off (choice 16 amended in the spec);
  `calendar_label` is `null` for a Google Calendar that lost its access; the student's screen sends `state`
  `apple` and "Apple Calendar on" (the coach's screen has no state or status line, so nothing changed there);
  `all_google?` is one query of ids and providers, and a Google Calendar that lost its access still counts as
  Google's; `google:` is required on the calendar lines and the outcome lines.
- Piece 3 merged 13 Dec 2026 (#389) and tried on the test site through the API: with Apple Calendar on, Daniel's calendar screen and Schedule said 'Apple Calendar connected', on_this_iphone was true in his sign-in and 'Apple Calendar is on, on another iPhone.' in a second one; Lisa's calendar screen had state apple and 'Apple Calendar on', her Account row 'Apple Calendar connected', and after her phone sent a busy hour the booking page said 'Busy for you: your calendar has something then.' and her screen 'Busy times last sent from your iPhone on Mon 14 Dec, 3:00 am.'; turned off, both went back to nothing connected. The hicoach.app page was not tried in a browser (web sign-in as the sample Lisa needs a WhatsApp number).
- Piece 4 built 13 Dec 2026, in review; the Swift not compiled (no Mac). `mobile/lib/core/calendar/phone_calendar.dart`
  (`PhoneCalendar`, `IosPhoneCalendar`, `NoPhoneCalendar`, `busySpansFrom`; `FakePhoneCalendar` is in
  `test/support/`, as `FakePushPhone` is), `phone_calendar_sync.dart` (`PhoneCalendarSync`, started by `AppFrame`
  and `PushOpening`), and the channel in `ios/Runner/AppDelegate.swift`, a platform channel rather than a package
  (`device_calendar` was last published in 2024; `device_calendar_plus` is at 0.12 and can't say whether the
  person declined an event). The sync runs only with full access, reads `apple` from `GET
  /api/v1/student/calendar` (any login can), and keeps `on` on the phone while it is on here, so the HiCoach
  calendar is taken off when it is turned off elsewhere or the person signs out. The key is in the event's URL
  field (`hicoach://event/<key>`). Left for piece 5: only the default calendar blocks until the coach's ticks
  exist (a `shortcut:` in `PhoneCalendarSync`), and nothing asks iOS's question yet. Everything on the iPhone
  itself is not run.
  After review (13 Dec 2026): busy times that fail to send no longer stop the lesson sync, and a span over 14 days
  goes in 14-day pieces. The Swift side keeps the identifiers of the calendars it made (UserDefaults) and deletes
  or writes only those; with none on the phone (a reinstall), a writable "HiCoach" calendar whose every event
  carries a HiCoach address is taken as HiCoach's. The silent turn-back-on at sign-in is gone (choice 9 amended in
  the spec: the iPhone can't tell signing out with it on from turning it off on hicoach.app meanwhile); signing in
  again finds it off, and pieces 5 and 6 turn it on again in one tap. A removal that can't happen at signing out
  (no full access, or an error) leaves a `remove` note that the next run with full access acts on, signed in or
  not. Events are written in Singapore time, and an event its organiser cancelled isn't busy (choice 6 amended).
- Piece 4 merged 13 Dec 2026 (#390); in the browser at coach.hicoach.app, Daniel and Lisa signed in with no call to
  the iPhone calendar endpoints and no new errors (only the known photo CORS errors); the Swift is first compiled by
  the Codemagic iOS build.
- Piece 5 built 13 Dec 2026, Apple Calendar on the coach's calendar screen, in review; the iPhone parts not run (no
  iPhone). `calendar_screen.dart` shows Google Calendar's part while it can be used, then, on an iPhone only, the
  Apple Calendar part in the server's words: Use Apple Calendar (the `replace_google` sheet first with Google
  connected, then iOS's question, then `PUT /api/v1/calendar/phone` and a run of the sync at once), on another
  iPhone with Use this iPhone, refused and "Add events only" with Open Settings (url_launcher's `app-settings:`, so
  no new Swift), the ticks with the busy line, and Turn off (the `turn_off` sheet, `DELETE`, the HiCoach calendar
  taken off the phone, `done_line`). Connecting Google with Apple Calendar on asks first (`replace_apple`).
  `PhoneCalendarSync` reads the ticks (`appleCalendarTicksProvider`, kept on the phone; the default calendar when
  none), which replaces piece 4's default-only shortcut, and gained `turnOn`, `turnOff` and `choose`. Settings'
  row is `apple.row_label` with `calendar_label` on an iPhone, also with Google off on the server. Schedule's label
  reads `calendar_label`, and its busy rows a new server field, `busy_label` ("Busy · Google Calendar" or "Busy ·
  Apple Calendar", `Copy.busy_label`). Two more server words: `replace_apple` gets `confirm_label` "Use Google
  Calendar" and `keep_label` "Keep Apple Calendar", and `apple.blocks_label` ("Calendars that block lesson times",
  `null` for a student) heads the ticks. Choices 7, 10 and 13 are in the spec under "Slice 9's choices", with the
  screen's own choices. Not checked in a browser at 390 and 1280 (no local sign-in set up); the tests cover the
  browser and Android showing no Apple part.
- Piece 5 review fixes, 13 Dec 2026: a second tap while a step runs does nothing (one sheet, one iOS question, one
  `PUT`); after any failure, also one after the `PUT` or `DELETE` went through, the screen reloads and shows
  "Couldn’t load your calendar." with Try again; Turn off waits for a running sync, as signing out does; the ticks
  are kept per login (`hicoach_apple_calendar_ticks_<login id>`), cleared by Turn off, and fall back to the default
  calendar when none kept is still on the phone or the read fails or takes over 2 seconds. The `replace_apple`
  sheet shows on every platform, and the spec's "One calendar at a time" choice now says so.
- Piece 5 merged 13 Dec 2026 (#391); in the browser at coach.hicoach.app, Daniel's Settings and Calendar screen were
  as before, with no call to the iPhone calendar endpoints and no new errors; the iPhone parts not run (no iPhone);
  on the test server Schedule's busy_label read "Busy · Apple Calendar" with Apple on and nothing with no calendar
  connected.
- Piece 6 merged 13 Dec 2026 (#392); in the browser at coach.hicoach.app, Lisa's Account and calendar screen were
  as before, with no call to the iPhone calendar endpoints and no new errors; the iPhone parts not run (no iPhone).
  What it built: `student_calendar_screen.dart` on an iPhone is titled `apple.row_label`, shows Google Calendar's part
  (its title and intro as a section) unless connecting is switched off on the server, then the Apple Calendar part
  in the server's words: Use Apple Calendar (the `replace_google` sheet first with Google connected, also one that
  lost its access, then iOS's question, then `PUT /api/v1/calendar/phone` and a run of the sync at once), Use this
  iPhone on another iPhone, the refused and "Add events only" lines with Open Settings, `status_line` "Apple Calendar
  on" as the part's heading while it is on here (Google's connect box then drops it as its own heading), the busy
  line and Turn off (the `turn_off` sheet, `DELETE`, the HiCoach calendar off the phone, `done_line`). Connecting
  Google with Apple Calendar on asks first (`replace_apple`) on every platform. No ticks: the sync already sends the
  default calendar for a login with none kept, and ticks are kept per login, so a student never reads or writes a
  coach's (tested with a coach's ticks left on the same iPhone). The failed state says "Couldn't load your
  calendar." (the payload has no word for it). The Account row on an iPhone reads `apple.row_label` from the
  calendar screen and its line from `calendar_label` (or the row's "Access lost. Connect again"), also with Google
  off on the server. Moved to `mobile/lib/core/calendar/`: the Apple part's model (`apple_calendar_part.dart`), and
  iOS's access, Open Settings, the ask-first sheet, the Use button and the turn-on steps
  (`apple_calendar_widgets.dart`), which the coach's screen now uses too. The browser build at 390 not checked
  against a local server (no local sign-in set up); the tests cover the browser and Android being as before.
- Piece 7a merged 13 Dec 2026 (#393); on the test server a sample person's booking answer carried
  `calendar_offer: null` (the sample people have booked before).
  What it built: the card after a first booking, the server's part. `Student::App::Booking.sent`
  adds `calendar_offer` (`Student::CalendarPage.app_offer`): null except on a first booking with no calendar connected
  (Google or iPhone), then `{google, title, line, button_label, iphone: {title, line, button_label}}`. The rule is
  `first_booking?`, shared with hicoach.app's `offer?`, which still needs Google on. Every word is a constant in
  `Student::CalendarPage`, the web partial's button included. "Choose a calendar" is Claude's choice, recorded in the
  spec and the roadmap. The app's part is piece 7b.
- Piece 7b built 13 Dec 2026, the card after a first booking in the app, in review; the iPhone and a real first
  booking not run. `BookingSent` reads `calendar_offer` (`CalendarOffer.wordsFor`: the `iphone` words on an iPhone,
  else Google's while `google` is true, else none). The booking screen hands the words to
  `calendarOfferAfterBookingProvider` (`calendar_offer_card.dart`), a one-shot holder that waits for the address
  the booking lands on: the lesson's page, the weekly request's page, or Lessons with several lessons. That screen
  (`TakesCalendarOffer`) takes the words into its own state and empties the holder, so the card stays while that
  screen is open (also under a screen pushed on top and popped again), goes when the screen is closed or the button
  (the app's calendar screen) is tapped, and is never kept. Where it sits and how it goes are
  Claude's choices, in the spec and the roadmap. Browser build at 390 not checked against a local server.
- Piece 7b merged 13 Dec 2026 (#394); in the browser at coach.hicoach.app, Lisa's Lessons, Account and calendar
  screen were as before, with no card (she has booked before) and no new errors; a real first booking and the
  iPhone not run.
- Piece 8 drafted. Draft pull request #395 for the lawyer; not merged without Joshua (a merge to main publishes
  hicoach.app). `website/build.py` (and the built `privacy.html`): the Calendar line names both calendars, and a
  new "Apple Calendar" section follows "Google Calendar". Two words go beyond choice 17, from choices 9 and 10:
  if the app can't take the HiCoach calendar off the iPhone at once (for example, calendar access was taken away),
  it does so the next time it can. The website's checks pass; rendered locally at 390 and 1280 wide (the section
  is there, with no sideways scroll), without the site's styles, so its look was not checked.
- Hand-over: docs/handover/2026-12-14-slice-9-handover.md
