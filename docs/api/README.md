# HiCoach API (v1)

Base path: `/api/v1`. JSON in, JSON out. All times are Singapore time (Asia/Singapore), all money is SGD in integer cents.

## Sending the token

Sign-in returns a `token`. Send it on every other request:

```
Authorization: Bearer <token>
```

A token lasts 30 days and is valid until it expires or the user signs out (`DELETE /api/v1/session`). Each sign-in makes its own token, so signing out on one device does not sign out another. The app keeps the token in secure storage.

## Errors

Every error, from every endpoint, has this shape:

```json
{ "error": { "code": "invalid_login", "message": "Email or password is not right." } }
```

Match on `code`; `message` is for people and can change. A few errors carry one extra field inside `error`, named in the endpoint's section (for example `email` on `password_needed`).

| Status | code | When |
|---|---|---|
| 400 | `bad_request` | A required parameter is missing |
| 401 | `unauthorized` | No token, or the token is invalid, expired or signed out |
| 401 | `invalid_login` | Wrong email or password (the same answer for an unknown email, a wrong password, and an account that only signs in with Google or Apple) |
| 401 | `invalid_token` | The Google or Apple token failed verification |
| 401 | `account_switched_off` | The token belongs to an account HiCoach has switched off. Every endpoint that needs a sign-in answers this, from the next request on. Sign the person out and show `error.message` on the sign-in screen. Switching off deletes every token the account had: once the account is switched on again an old token gets the plain `401 unauthorized`, and the person signs in afresh |
| 403 | `account_switched_off` | A sign-in to an account HiCoach has switched off, said only after proof: the right password, a checked Google or Apple sign-in, or the right forgotten-password code. Nobody is signed in. Show `error.message`. A wrong password still gets `401 invalid_login`, as for any account |
| 403 | `forbidden` | Signed in, but the user does not have the role this needs |
| 422 | `invalid_code`, `invalid_password` | Forgotten password: the emailed code or the new password was refused (see `POST /api/v1/password_resets/finish`). `invalid_code` also for the code that finishes a Google or Apple sign-in (see `POST /api/v1/sign_in_codes/finish`) |
| 422 | `sign_in_again` | The code for a Google or Apple sign-in: the sign-in has ended. The `confirmation` is missing, is not one HiCoach gave, is more than 30 minutes old, or was finished already; or what it waited on has changed. Sign in with Google or Apple again |
| 429 | `too_many_tries` | Forgotten password, and the code for a Google or Apple sign-in: too many asks or tries (see `POST /api/v1/password_resets` and `POST /api/v1/sign_in_codes`) |
| 404 | `not_found` | A coach login that has no coach profile yet (every `/coach/...` endpoint but `POST /coach/profile`); a coach sport that isn't the signed-in coach's; a lesson, series or reschedule request that is not the signed-in coach's (including the coach's own reschedule proposal, which the student answers), or an id that is no lesson, series or request |
| 404 | `not_found` | `POST /api/v1/places`: Google knows no place with that id |
| 409 | `password_needed` | Google sign-in: an email-and-password account has this email and Google does not vouch for the inbox; send the account's `password` once. `error.email` is the account's email |
| 409 | `held_by_series` | Accepting: an active series holds the time in that week, beyond its created lessons (for a series request, when the other series holds the time for good; weeks it holds only for a while are skipped instead, see the series endpoint; for a series change, in any later week it covers, and then nothing changes and the request keeps waiting). The message names the series: "Ravi Nair's Monday series holds this time. Move or cancel that week's lesson first." |
| 409 | `held_by_class` | One of the coach's weekly group classes has the time, so nothing else weekly can be set there: accepting a series request, checking or sending a series lesson link, checking or making a second weekly class, and accepting a series change whose new time meets the class in any later week it covers (then nothing changes and the request keeps waiting). The message names the class: "Your weekly class Beginners' clinic has this time every Wednesday. Another weekly lesson or class can't take it." A class whose first date is still ahead doesn't refuse a new weekly lesson or class with at least two weeks before it: that one runs until the week before the class (its `ends_on`; see each endpoint). A class that has ended holds nothing. One lesson or one-off class at a week of the class gets `time_taken` |
| 409 | `not_waiting` | Accepting or declining: the request isn't waiting for the coach any more (answered, declined, lapsed; for a booking, its lesson is no longer open; for a reschedule, its lesson isn't confirmed; for a series change, its series has ended, and the change lapses). A second call gets this and changes nothing |
| 409 | `on_holiday` | Accepting: the time is in one of the coach's holidays (whole Singapore days) |
| 409 | `time_taken` | Accepting: a confirmed lesson shares at least a minute with the time. A lesson link waiting for the student does not refuse it: the link closes instead |
| 409 | `time_not_free` | Accepting a reschedule request that offers several times: the time picked can't be taken any more (taken, held by a series, in a holiday, or its own deadline has passed); the request's other times may still be picked |
| 409 | `too_late` | Accepting or declining at or after the request's answer deadline (see `POST /api/v1/coach/bookings/:id/accept`) |
| 409 | `not_reschedulable` | Rescheduling: the lesson isn't confirmed, or has started |
| 409 | `reschedule_waiting` | Rescheduling (the picker and proposing a new time): a reschedule request, from either side, is already waiting on the lesson; for a series change (the picker, `week_options` and proposing), also a series change waiting on another lesson of the same series; for one lesson, also a series change waiting on an earlier lesson of its series whose weeks include this one. Those two say "A change to Chloe's series is already waiting for an answer." A second call gets this and changes nothing |
| 409 | `no_reschedules` | A student asking to move a lesson (the move sheet and sending): the coach set "no reschedules". The message says so |
| 409 | `not_cancellable` | Cancelling (and its preview): the lesson isn't confirmed or a lesson link waiting for the student (already cancelled, declined, completed, or a request waiting for the coach), or it has started. A second call gets this and changes nothing |
| 409 | `not_reportable` | Weather (the options and reporting): the lesson isn't confirmed, hasn't started (reporting; the options then offer cancelling for weather), has ended, or already has a weather report, or a student's weather report waits for the coach's answer (the coach answers it instead). A second report gets this and changes nothing |
| 409 | `not_waiting` | A student's weather report: none waits on the lesson (none was made, or it was answered). A second answer gets this and changes nothing |
| 409 | `not_waiting` | A student's report that the coach didn't show up: none waits on the lesson (none was made, it was answered, or the student took it back). A second answer gets this and changes nothing |
| 409 | `cant_disagree` | Disagreeing about a lesson: the 48 hours are over, there is nothing to disagree about, the coach has already written, or HiCoach has decided |
| 409 | `not_waivable` | Waiving: the lesson has no charged cancellation or weather report with credit left to give back and is not a paid lesson that was taught, or it is more than 2 weeks past the lesson's end |
| 409 | `not_skippable` | Skipping a series week: the week has started or passed, is already skipped (a second call gets this and changes nothing), its lesson is no longer open, or the series is not active |
| 409 | `holiday_overlaps` | Setting a holiday (and its preview): one of the coach's holidays already shares a day with the dates. A second call for the same dates gets this and changes nothing |
| 409 | `not_editable` | Editing a lesson's details: the lesson has ended, or isn't confirmed or a lesson link waiting for the student |
| 409 | `rate_needed` | A lesson link (and its check), or a new group class's starting values, for a sport whose hourly rate isn't set yet: "Set your hourly rate for Tennis first." |
| 409 | `media_missing` | Attaching a photo or video: the `key` isn't one this coach was given for that kind, or no file arrived at it. Files on a disagreement: a `file_ids` entry isn't an upload of this coach's for that lesson, or it didn't arrive |
| 409 | `cant_add_files` | Files on a disagreement: the coach can't write about the lesson now and hasn't written, hasn't sent their side yet (adding to it), or HiCoach has decided |
| 409 | `not_planned` | Calling off a price rise that has started or was already called off |
| 409 | `sport_in_use` | Removing a sport with lessons still to come, or a series waiting or active: "You have Tennis lessons still to come. Cancel them, or let them finish, first." |
| 409 | `sport_has_credit` | Removing a sport a student still has credit for that hasn't expired |
| 409 | `package_upfront` | A package "Paid upfront" from a coach who isn't verified and has no package a student has used every hour of |
| 409 | `package_limit` | Adding a package when the coach already has 20, on offer or paused |
| 409 | `package_paused` | Sending a link to a package that is paused |
| 409 | `package_link_bought` | Cancelling a package link a student has already bought through |
| 409 | `person_switched_off` | A new lesson link, lesson card or package link for a student, or the parent who pays for them, whose account HiCoach has switched off. The same for a message or any card sent into a chat with that person, and for accepting a booking or a series request they sent earlier (declining still works), and for proposing a new time for a lesson of theirs. Nothing is made. Show `error.message` |
| 409 | `address_taken` | Changing the booking page address: another coach has it, or had it (old addresses keep forwarding and are never given to anyone else) |
| 409 | `sign_in_another_way` | Google sign-in: an account made another way (Apple, no password) has this email; it is not linked. Google or Apple sign-in: the account can't be matched to one HiCoach account moved from v1 (see `POST /api/v1/sessions/google`). Show `error.message` |
| 409 | `email_code_needed` | Google or Apple sign-in: the account is linked to a HiCoach account moved from v1 that has another email. Nobody is signed in; `error.confirmation` goes to `POST /api/v1/sign_in_codes` |
| 422 | `invalid_date` | `from` or `to` is not a `YYYY-MM-DD` date, or `to` is before `from`; skipping a series week: `date` is not a `YYYY-MM-DD` date that is one of the series' weeks; the reschedule picker: `from` is not a `YYYY-MM-DD` date from today to 33 days ahead (the dates the picker offers; for a series change, also within 6 days of the lesson's usual date); a series change: `until_on` is missing or is not one of the series' next 26 dates (`series.until_choices`), a week in `weeks` is not one the change covers (a later week of the series up to `until_on`, not skipped or moved on its own) or its `choice` is not `skip` or `move`, or a week option's `date` is not a week the change covers; a holiday (and its preview): `starts_on` or `ends_on` is not a `YYYY-MM-DD` date, `ends_on` is before `starts_on`, or `starts_on` is before today |
| 422 | `invalid_reason` | Cancelling (and its preview): `reason` is not one the lesson and scope can be cancelled for now (`cancel.reasons` in the lesson details): not `weather`, `student_asked` or `other`; `weather` with `all_later` ("Weather cancels one lesson, not a series. Pick another reason, or cancel this lesson only."); or `weather` more than 2 hours before the start ("A lesson can be cancelled for weather from 2 hours before it starts.") |
| 422 | `reason_needed` | Cancelling a lesson: `note`, the coach's optional typed words, is longer than 300 characters ("Keep the reason to 300 characters."). Cancelling a group class: the same |
| 422 | `invalid_scope` | Editing a lesson's details: `scope` is not `this_lesson` or `all_later`, or `all_later` for a lesson that is not part of an active series. Rescheduling: `scope` is not `this_lesson`, `until` or `all_later`, or a series change (`until`, `all_later`, also its picker and week options) for a lesson that is not part of a series or whose series has ended. Cancelling (and its preview): `scope` is not `this_lesson` or `all_later`, or `all_later` for a lesson that is not part of a series or whose series has ended |
| 422 | `invalid_amount` | Waiving: `minutes` is not one of the waiver steps (5-minute steps, never past the most that can still be given back, so the total given back never passes the lesson's length) |
| 422 | `invalid_time` | Reporting weather: `stopped_at` is not one of the times `weather_options` offers (or can't be read as a time) |
| 422 | `one_time_for_series` | Proposing a series change (`scope` `until` or `all_later`) with more than one time: several times are for one lesson only |
| 422 | `pick_a_time` | Accepting a reschedule request that offers several times without `starts_at`, or with a time it doesn't offer |
| 422 | `slot_not_offered` | Proposing a new time: the time is not a free slot the reschedule picker offers for this lesson and scope (taken, not on the hour, outside the weekly hours or the picker's dates, started, where the lesson already is; for a series change also more than 6 days from the lesson's usual date, or held by another series in a later week), or `starts_at` can't be read; a week's other time in `weeks` is neither a suggestion nor a free slot of that week's options |
| 422 | `link_time` | A lesson link or a group class: `starts_at` can't be read, has passed, or isn't on the hour or half hour |
| 422 | `link_length` | A lesson link or a group class: `duration_minutes` isn't 30 to 180 in 30-minute steps |
| 422 | `link_sport` | A lesson link or a group class: `sport_id` isn't one of the coach's sports (needed only when the coach teaches more than one) |
| 422 | `link_student` | A lesson link: `student` is neither `{"new": true}` nor a `learner_id` and `payer_id` pair from `GET /api/v1/coach/students` |
| 422 | `link_place` | A lesson link: `place_chosen_by` isn't `coach` or `student`, or the coach chooses and `location_name` is empty |
| 422 | `link_court` | A lesson link or editing a lesson: `court_booker` isn't `student` or `coach` |
| 422 | `text_too_long` | A lesson link or editing a lesson: a title over 60 characters, a place over 120 or a note over 300 |
| 422 | `address_format` | Changing the booking page address: not 3 to 30 lowercase letters, digits and single hyphens starting and ending with a letter or digit, or one of the site's own words (`l`, `p`, `explore`, `admin`, `api`, `help`, ...) |
| 422 | `invite_name` | Adding to the Invite list: the name is empty or over 80 characters |
| 422 | `invite_mobile` | Adding to the Invite list: the mobile isn't 8 to 15 digits (an 8-digit number gets `+65`; spaces, hyphens and brackets are ignored) |
| 422 | `media_kind` | A photo or video endpoint: `kind` isn't `photo` or `video` |
| 422 | `media_type` | Uploading a photo or video: a type not in `limits` ("Pick a JPG, PNG or HEIC photo." / "Pick an MP4 or MOV video."); on attach, the file that arrived isn't one (it is deleted) |
| 422 | `media_size` | Uploading a photo or video: `byte_size` isn't a whole number from 1 to the kind's `max_bytes` ("A video can be up to 100 MB.") |
| 422 | `invalid_setting` | Changing settings: a value that isn't one of its choices (`choices` in `GET /api/v1/coach/settings`), surcharge tiers that aren't up to 5 different whole-km distances with whole-dollar amounts from S$1 to S$500, or a start address over 120 characters. The message names the setting; nothing changes |
| 422 | `invalid_hours` | Weekly hours: `days` isn't a list of days each sent once with `weekday` 1 to 7, a block doesn't start and end on the hour or half hour (`"07:30"`, up to `"24:00"`) or is under an hour, two blocks on a day overlap, or a day has more than 6. The message says which; the week stays as it was |
| 422 | `sport_name` | Adding a sport by `name`: not 2 to 40 letters, numbers, spaces, hyphens, apostrophes or `&`, starting with a letter or number |
| 422 | `sport_unknown` | Adding a sport by `sport_id`: no such sport |
| 422 | `invalid_message` | Sending a chat message: empty ("Type a message.") or over 2,000 characters |
| 422 | `invalid_report` | Reporting a chat with no reason, or one over 500 characters |
| 409 | `chat_blocked` | Sending a message or a card in a chat where either side has blocked the other |
| 422 | `invalid_number` | Setting the WhatsApp number: not 8 digits, and not a `+` with a country code and 8 to 15 digits in all |
| 422 | `invalid_rate` | Setting a rate: not whole cents from 104 (S$1.04, the minimum charge) to 100000 (S$1,000) |
| 422 | `package_sport` | A package: `sport_id` isn't one of the coach's sports (needed only when the coach teaches more than one) |
| 422 | `package_hours` | A package: `hours` isn't a whole number from 2 to 100 |
| 422 | `package_price` | A package: `price_cents` isn't whole cents from the package's own fee (571, S$5.71, for 10 hours: the lowest price the fee of 3.6% + S$0.50 + S$0.50 an hour doesn't pass) to 100000 (S$1,000) for each of its hours. The message says the range |
| 422 | `package_expiry` | A package: `expiry_weeks` isn't a whole number from 4 to 104 |
| 422 | `package_payout` | A package: `payout` isn't `per_lesson` or `upfront` |
| 422 | `package_status` | A package: `status` isn't `active` or `paused` |
| 422 | `package_fixed` | Changing a saved package's sport or hours |
| 422 | `link_rate` | A lesson link (and its check): `hourly_rate_cents` isn't whole cents from 104 (S$1.04) to 100000 (S$1,000) |
| 422 | `class_place` | A group class: `location_name` is empty |
| 422 | `class_ends_on` | A weekly group class: `ends_on` is not a date, or is before the first class |
| 409 | `class_started` | Cancelling a group class, or a student giving up a place in one: the class has started, or it isn't open any more (already cancelled, or its time was taken) |
| 409 | `class_no_place` | A student giving up a place: the account pays for no place of that learner in the class |
| 422 | `class_scope` | Cancelling a group class: `scope` isn't `this_class` or, for a week of a weekly class, `all_later`. A student giving up a place: `scope` isn't `this_class` or, for a weekly class, `every_week` |
| 422 | `class_capacity` | A group class: `capacity` (or, when it isn't sent, the largest size in `rates`) isn't a whole number from 2 to 30 |
| 422 | `class_minimum` | A group class: `min_students` isn't a whole number from 1 to `capacity` |
| 422 | `class_rates` | A group class: `rates` is empty, has a row whose `students` isn't 1 to 30 or whose `hourly_rate_cents` isn't whole cents from 104 (S$1.04) to 100000 (S$1,000), has a size twice, or has no rate for one of the sizes from `min_students` to `capacity` |
| 422 | `usual_class_rates` | The usual rates by class size: `rates` isn't a list, doesn't start at 2 students, misses a size or has one twice, goes past 30, or has a rate outside S$1.04 to S$1,000 |
| 422 | `class_monthly_price` | A weekly group class: `monthly_price_cents` isn't whole cents within what a month can cost (`GroupClasses::Monthly`): S$5.20 to S$5,000 for a 1-hour class |
| 422 | `class_text` | A group class: the title is over 60 characters, the place over 120, the description over 600 or the prerequisite over 300 |
| 422 | `price_applies_to` | A new rate's `applies_to` isn't `new_bookings`, `all_series` or `some_series` |
| 422 | `price_series` | `some_series` with no `series_ids`, or one that isn't the coach's running recurring class for that sport |
| 422 | `rise_date` | A rise's `starts_on` sooner than the earliest day: "Pick a start from Sun 27 Dec, at least 14 days after your students are told." |
| 422 | `too_many_times` | Proposing a reschedule with more times than the coach's setting allows (`reschedule_times_limit`; with reschedules off, the coach can still offer one): "Offer up to 2 times." or "Offer one new time." |
| 422 | `range_too_long` | The schedule range is more than 42 days |
| 422 | `invalid_list` | `list` is not `upcoming`, `completed` or `cancelled` |
| 422 | `disagree_text` | Disagreeing about a lesson: `text` is empty or longer than 1,000 characters |
| 422 | `file_type` | Files on a disagreement: not a JPG, PNG or PDF |
| 422 | `file_size` | Files on a disagreement: empty, or over 10 MB |
| 422 | `file_count` | Files on a disagreement: more than 5 from the coach |
| 422 | `book_times`, `book_length`, `book_overlap`, `book_custom_time`, `book_sport`, `book_court`, `book_who`, `book_class_size`, `book_class_place` | A student's booking (`POST /api/v1/student/coaches/:slug/booking`): no start or more than 12, a length that isn't 30, 60, 90 or 120, two starts that overlap, a custom time that can't be read or is sent with `times` or `repeat`, a sport the coach has no rate for, a `court_booker` that isn't `student` or `coach`, a `learner_id` that isn't the login's child, a class size the coach has no rate for, a group class without a place. The message says which |
| 409 | `book_closed`, `account_stopped`, `payment_owed`, `card_needed`, `book_custom_off`, `book_asked_already`, `book_charge_changed`, `card_declined`, `card_hold_unavailable` | A student's booking: the coach takes no bookings yet, HiCoach stopped this login booking, a lesson is unpaid, no card while payments are on (these four also on the custom time, the details step and the place; `payment_owed` and `card_needed` carry `error.web_url`, hicoach.app's card page), custom times are off, a different request of theirs already waits for that time, the place's distance charge went up since it was shown, the card was declined or Airwallex couldn't be reached (nothing is booked) |
| 429 | `slow_down` | Place search: more than 30 searches, or 30 saves, in a minute from one login. The student addresses: more than 30 requests in a minute from one login |
| 503 | `places_unavailable` | Place search: Google couldn't be reached, or the backend has no Google Maps key |
| 503 | `media_unavailable` | Photo and video uploads: no bucket is set up, or Cloud Storage couldn't be reached |
| 503 | `provider_unavailable` | Google's or Apple's keys could not be fetched; try again shortly |

## Endpoints

The user object everywhere is `{"id": "<uuid>", "name": "...", "roles": ["coach"], "sides": ["coach"], "whatsapp_number": "+6591234567"}`. `roles` is a list of `student`, `coach`, `parent`, `admin`; it is empty for a brand-new Google or Apple login until the person picks a role. `sides` says which screens the login gets, `coach` first when it has both: `coach` with a coach profile, `student` when it is a student or parent (it has a lesson, a request, a child, credit, a class place, a link or a chat with a coach, or it answered "I'm a student or parent"). `[]` means a new person: the app asks once and sends `POST /api/v1/coach/profile` or `POST /api/v1/student/profile`. Go by `sides`, not `roles`: someone who has only asked for a lesson on a booking page has no role. `whatsapp_number` is `null` until the person gives one; the coach app asks for it before showing anything else (spec, Chat, 8 Dec 2026).

### POST /api/v1/sessions

Email and password sign-in (existing users).

Body: `{"email": "...", "password": "..."}` (email is matched ignoring case and spaces)

`201` `{"token": "...", "user": {...}}`. `401 invalid_login` otherwise. `403 account_switched_off` when the password is right and HiCoach has switched the account off.

### POST /api/v1/sessions/google

Body: `{"id_token": "<Google ID token>", "password": "<optional>"}`

`201` `{"token": "...", "user": {...}}`. The first time creates the user (no role); after that it finds them. `401 invalid_token` if the token is not signed by Google, is expired, is for a different app, or has an unverified email.

When no login has this Google account yet but an existing login has its email, Google is linked to that login (the same user from then on) only when Google vouches for the inbox: a `gmail.com` or `googlemail.com` address (any case), or a Google Workspace account (the token has an `hd` claim). Otherwise:

- the existing login has no password (made with Apple): `409 sign_in_another_way`; nothing is linked, and the person signs in the way they did before;
- no `password` sent (or an empty one): `409` with the account's email inside `error`; nothing is linked:

  ```json
  { "error": { "code": "password_needed", "message": "This email already has a HiCoach account. Enter its password once to sign in with Google from now on.", "email": "daniel@example.sg" } }
  ```

- `password` sent and right: Google is linked and the answer is the usual `201`; later Google sign-ins need no password;
- `password` wrong: `401 invalid_login`, the same answer and the same check as `POST /api/v1/sessions`; nothing is linked.

`password` is ignored in every other case.

Accounts moved from v1 (spec, "Google and Apple for accounts moved from v1"). For each moved account HiCoach keeps the Google and Apple ids v1 held. They are never proof; the token is verified as always.

- The token's Google account and its email are both the moved account's: `201`, and Google is linked. No `password` is asked for, whatever the address.
- The token's Google account is one a single moved account holds, and no account has the token's email: `409`, nobody is signed in and no user is created:

  ```json
  { "error": { "code": "email_code_needed", "message": "That account is linked to a HiCoach account under another email. Confirm with a code sent to that email.", "confirmation": "<opaque text>" } }
  ```

  Send `confirmation` to `POST /api/v1/sign_in_codes`, show the screen for the code, then send the code to `POST /api/v1/sign_in_codes/finish`. `confirmation` is opaque, can only be made and read by the server, and stands for this sign-in for 30 minutes or until it is finished. Keep it in memory only, and drop it when the code screen is left. No email is sent by this call.
- The token's Google account is held by two moved accounts, or by one that already has a different Google account linked, and no account has the token's email: `409 sign_in_another_way` with a message that sends the person to email and password, and someone new to a different Google or Apple account. Nothing is linked and no user is created.
- An account has the token's email: the rules above this list apply to that account, also when another moved account holds the Google id.

### POST /api/v1/sessions/apple

Body: `{"identity_token": "<Apple identity token>", "name": "optional"}`

Same as Google, the answers for accounts moved from v1 included (`email_code_needed`, `sign_in_another_way`). Apple only gives the app the person's name and email on the first sign-in, so send `name` then. A first sign-in without an email is refused (`401 invalid_token`), unless a moved account holds that Apple id: then it is `email_code_needed` as above.

### POST /api/v1/sessions/apple/callback

Android only. Apple's web sign-in (used because Android has no native Apple sheet) form-POSTs its result here (`application/x-www-form-urlencoded`); this URL is the Services ID's return URL in Apple Developer, and the app is built with it as `APPLE_REDIRECT_URI`. Nobody else calls it. No sign-in is needed.

Apple sends some of `code`, `id_token`, `state`, `user` (the person's name, first sign-in only) and `error` (e.g. `user_cancelled_authorize`). The answer is `307` with `Cache-Control: no-store` and

```
Location: intent://callback?<those parameters, url-encoded>#Intent;package=com.app.hiCoach;scheme=signinwithapple;end
```

which makes Android open the app's callback screen. Only those five parameters are passed on, in that order, and absent ones are skipped; anything else is dropped. The values are url-encoded, so they cannot change the link. The logs hide `code`, `user` and `id_token`, and the redirect target.

It does not verify anything, create a user or start a session. The app then signs in as on iOS with `POST /api/v1/sessions/apple`, which verifies the identity token.

### POST /api/v1/password_resets

Forgotten password, step one: asks for a code by email. No sign-in is needed.

Body: `{"email": "..."}` (matched ignoring case and spaces)

`202` `{"code_digits": 8, "code_lasts_minutes": 15, "password_min_length": 8}`, the same for every email: one with an account, one without, and an account that only signs in with Google or Apple. Only an account that has a password is emailed a code (8 digits, good for 15 minutes, once; a new code replaces the one before). An account HiCoach has switched off gets the same answer and no email. The email is sent a moment later, by a job, so the answer takes the same time either way. Where email is off (no `SMTP_ADDRESS`), nothing is sent and no code is made.

`429 too_many_tries`, with a sentence to show: more than 5 asks for one email in a day (counted for every email alike), or more than 20 asks from one connection in an hour. The app and hicoach.app share the count. A connection is an IPv4 address or an IPv6 /64.

`400 bad_request` when `email` is a list or an object, not text.

### POST /api/v1/password_resets/finish

Forgotten password, step two: the emailed code and the new password. No sign-in is needed.

Body: `{"email": "...", "code": "12345678", "password": "..."}`

`201` `{"token": "...", "user": {...}}`, as a sign-in answers: the password is set and the person is signed in. Every token the account had before stops working, and so does its sign-in on hicoach.app. The account's address is then emailed "Your HiCoach password was changed".

- `400 bad_request`: `email`, `code` or `password` is a list or an object, not text.
- `422 invalid_password`: the password is shorter than 8 characters or longer than 72 bytes. The code is not tried, so it still works.
- `422 invalid_code`: the code is wrong, ran out, was used, was replaced by a newer one, or has had 5 wrong tries (the fifth burns it). The same answer when the email has no account or was sent no code.
- `429 too_many_tries`: more than 30 tries from one connection in an hour.
- `403 account_switched_off`: the code was right, and HiCoach switched the account off after the code was sent. The code is used up, the password is not changed and nobody is signed in.

Show `error.message` for the last four. The logs hide `email`, `code` and `password`.

### POST /api/v1/sign_in_codes

A Google or Apple sign-in that answered `409 email_code_needed`, step one: asks for the code by email. No sign-in is needed.

Body: `{"confirmation": "<error.confirmation from the sign-in>"}`

`202` `{"sent_to": "t•••@o•••.example", "code_digits": 8, "code_lasts_minutes": 15}`. The code goes to the HiCoach account's email, a moment later, by a job (8 digits, good for 15 minutes, once; a new code replaces the one before). `sent_to` is all the person may see of that address: its first letter, the first letter after the "@" and the ending. For an account whose email is one of Apple's private addresses it is the words `your Apple private email address`. Show it in a sentence ("A code is on its way to ..."). The full address is never in an answer. Calling again sends a new code. Where email is off (no `SMTP_ADDRESS`), nothing is sent and no code is made; the answer is the same.

- `422 sign_in_again`: the sign-in has ended. `confirmation` is missing, is not one HiCoach gave or is more than 30 minutes old; the Google or Apple account is linked by now (to this account, so it signs in on its own, or to another); the HiCoach account has a different one linked; the account no longer holds that id; or HiCoach has switched the account off. One message for all of them ("That sign-in has ended. Sign in with Google or Apple again."). Leave the code screen and show `error.message` on the sign-in screen. No code is sent.
- `429 too_many_tries`, with a sentence to show: more than 5 asks for one account in a day, or more than 20 asks from one connection in an hour. The app and hicoach.app share the count. It is counted apart from forgotten password.
- `400 bad_request` when `confirmation` is a list or an object, not text.

### POST /api/v1/sign_in_codes/finish

Step two: the emailed code. No sign-in is needed.

Body: `{"confirmation": "...", "code": "12345678"}`

`201` `{"token": "...", "user": {...}}`, as a sign-in answers: the Google or Apple account of that sign-in is linked to the HiCoach account, and it signs the person in on its own from then on. The account's password, if it has one, keeps working.

Nobody is signed in without a code that is right in that same request. Sent again after it worked, the answer is `422 sign_in_again`: the sign-in has ended, and Google or Apple now signs the person in on its own.

- `422 invalid_code`: the code is wrong, ran out, was used for something else, was replaced by a newer one, or has had 5 wrong tries (the fifth burns it). The same answer when no code was sent, and when the code was sent for a different sign-in (Google's code with an Apple sign-in, a forgotten-password code).
- `422 sign_in_again`: as above, whatever the code. Also when two requests link the same Google or Apple account in the same moment: one gets through.
- `429 too_many_tries`: more than 30 tries from one connection in an hour.
- `400 bad_request`: `confirmation` or `code` is a list or an object, not text.

Show `error.message` for the first three. The logs hide `confirmation` and `code`.

### DELETE /api/v1/session

Signs out: the token stops working. `204` with no body. `401 unauthorized` without a valid token.

### GET /api/v1/me

The signed-in user. The app calls this on launch to restore a saved session: `200` `{"user": {...}}`, or `401 unauthorized` (go to sign-in).

### PATCH /api/v1/me

Sets the signed-in user's WhatsApp number. Body: `{"whatsapp_number": "9123 4567"}`, as the person typed it: 8 digits are taken as a Singapore number; any other number needs its country code (`"+60 12 345 6789"`). Spaces, dashes and brackets are ignored. It is stored as `+` and 8 to 15 digits (`"+6591234567"`). `200` `{"user": {...}}` with the stored number; `422 invalid_number` when it can't be read as a number, with a message to show as it is; `401 unauthorized` without a valid token.

### POST /api/v1/student/profile

A new person answered "I'm a student or parent" (slice 7). No body. `200` `{"user": {as everywhere}}`, now with `student` in `sides`, so the question isn't asked again on another phone. Sending it twice, or for someone who is already a student or parent, changes nothing. `401 unauthorized` without a valid token.

### GET /api/v1/student/home

The student side's Home (slice 7). Any signed-in login may ask every `/api/v1/student` address: it sees what it pays for, and every lesson of a child it is a parent of, whoever booked it. They are limited to 30 requests a minute for each login (`429 slow_down`).

`200` with `first_name`, `today` ("Sat 12 Dec"), `next_lesson` (a card, or `null` with nothing booked in the next 4 weeks), `waiting_for_you` and `waiting_for_coach` (cards, earliest first), and `coaches`: each has `id`, `slug` (their address on hicoach.app), `name`, `first_name`, `photo_url` and `credit_lines` ("3 h of credit until 1 Oct 2027", one for each sport; `[]` without credit). Each also has `closed_line`: `null`, or the sentence to show in place of "Book" for a coach who can't be booked now ("This coach isn't taking bookings on HiCoach right now."). A coach whose account HiCoach has switched off is listed only while the person has credit with them, with `closed_line` set; their booking endpoints answer `404`. With no coach, no card and no next lesson the person is new: "No lessons yet".

A card has:

- `kind` and `id`: what it opens. `lesson` (the lesson's id), `lesson_link` (a lesson or weekly lesson the coach sent; the link's code), `weekly_request` (asked for on the booking page, so it has no lesson until the coach accepts; the weekly lesson's id), `skipped_week` (the week's id), `group_class` (the class's id).
- `state`: `booked`, `waiting_for_you`, `waiting_for_coach`, `skipped` or `waiting_list`.
- `starts_at` (ISO 8601, Singapore time), `day` ("Today" or "Sat 19 Dec"), `time`, `length` ("1 h", or "No lesson" for a skipped week), `title` ("Tennis with Daniel"; the lesson's own title takes the sport's place), `who` (whose lesson it is; `null` on a link for a student HiCoach doesn't know yet) and `place` (or `null`).
- `line`: what is asked or offered, as it is shown ("Move to Mon 14 Dec, 5:00 pm?", "Accept this lesson?", "Every Wednesday."), or `null`. Show it instead of the place.
- `status`: "Waiting for Daniel" while the coach hasn't answered, else `null`.

Example: [`examples/student_home.json`](examples/student_home.json).

### GET /api/v1/student/lessons

The Lessons tab, "Coming up": `200` `{"lessons": [cards]}`, earliest first. It has what is booked in the next 4 weeks, everything waiting for an answer, the skipped weeks another time can be picked for, and the waiting lists of full classes. A booked lesson somebody asked to move is there once, with what was asked. Example: [`examples/student_lessons.json`](examples/student_lessons.json).

### GET /api/v1/student/lessons/history

The Lessons tab, "History": the lessons and group classes that ended, and the booked ones that were cancelled, newest first, 20 to a page (`page`, from 1; `next_page` is the next one or `null`). `months`: each has its `name` ("December", with the year when it isn't this year) and its `lessons`: `id` (`null` for a group class, which opens nothing), `when`, `title`, `who` and `cost` ("1 h of credit", "S$80", "Cancelled", "Cancelled, S$80"; "30 min of credit, S$40 not charged yet" for a lesson that ended a moment ago and isn't charged yet; `null` when nothing was recorded). A month can go on to the next page. Example: [`examples/student_history.json`](examples/student_history.json).

### GET /api/v1/student/lessons/:id

A lesson's own page. `200` with `status` ("Booked", "Waiting for Daniel", "Cancelled"), `booked` (whether it is still to come and booked), `when` ("Today, 11:00 am", or "3 times offered"), `title`, `who` ("Chloe, 1 h"), `coach`, `alerts` (a payment that needs the person now), `lines` (other sentences about the lesson), `rows` (`label`, `value` and, for a place picked from Google Maps, `maps_url`) and `notes` (`label`, `text`). The `Price` row of a lesson still to come says how it is paid, and follows credit the payer got after booking: "S$80", "1 h of credit", "30 min of credit, S$40". Show the words as they are. `404 not_found` for a lesson that is neither the login's nor their child's, or a booking that became a group class. A booking that asks for a group class has the rows `Class` and `Price`, with what each student pays for each number in it. The changes that are open now (piece A4): `buttons` has each button's words, or `null` when it isn't offered: `move`, `cancel`, `take_back` (a booking, or the first lesson of a weekly request, the coach hasn't answered), and `no_moves_line` (why there is no Move, for a coach who takes no requests). `coach_request` is the coach's request to move the lesson, waiting for this login's answer, or `null`: `{"id", "title": "Daniel asks to move this lesson", "lines": ["New time: Sun 13 Dec, 9:00 am.", ...], "choices": [{"starts_at", "free", "label": "Accept"}], "decline_label": "Decline"}`; a choice that can't be picked any more has `free` false and a `label` that says so ("Sun 13 Dec, 9:00 am: No longer free"). `own_request` is the login's, or the other parent's, request to move it that the coach hasn't answered, or `null`: `{"id", "title", "lines", "take_back_label"}`. Opening a lesson the coach cancelled records that the person has seen it. Example: [`examples/student_lesson.json`](examples/student_lesson.json).

#### Changing a lesson

The same services and sentences as hicoach.app's lesson page (spec, "Student side, 8 Dec 2026"). The other parent of the child can do each of these too. Every write answers `200` `{"notice": "...", "lesson": {the lesson's page, as GET /api/v1/student/lessons/:id}}`: show the notice and the lesson as given. A second send of any of them is refused and changes nothing. `404 not_found` for a lesson that is neither the login's nor their child's, or a request that isn't on it. Example: [`examples/student_lesson_change.json`](examples/student_lesson_change.json) (after asking to move).

- `GET /api/v1/student/lessons/:id/cancel` {`scope`}: the cancel sheet. For a lesson of a weekly lesson, without `scope` it asks first: `scope_question` and `scope_choices` (`scope`, `label`: `this_lesson` "Just this lesson", `all_later` "This and all future lessons"), and send it again with the one picked. Then `question` ("Cancel Sat 19 Dec, 11:00 am?"), `intro_lines` (what it costs first: "Nothing is charged." or "It's less than 24 hours before the lesson, so ..."), `lines` (for `all_later`, each lesson's `when`, `cost` and `charged`), `note_label`, `note_max`, `button` and `keep_label`. `409 not_cancellable` when it can't be cancelled (not booked, or started). Example: [`examples/student_cancel.json`](examples/student_cancel.json).
- `POST /api/v1/student/lessons/:id/cancel` {`scope`, `note`}: cancels (`Lessons::CancelByStudent`). Notice: "The lesson is cancelled. Daniel has been told." Errors: `409 not_cancellable`, `422 invalid_scope`, `422 reason_needed` (a note over 300 characters).
- `GET /api/v1/student/lessons/:id/move` {`scope`, `until_on`}: the move sheet. For a lesson of a weekly lesson, without `scope` it has `scope_choices` (`scope`, `label`, `hint`: `this_lesson`, `until`, `all_later`); with `until` and no `until_on`, `until_hint`, `until_label`, `until_choices` (`value` to send as `until_on`, `label`) and `continue_label`. Then `title`, `intro_lines`, `one_time` (one time only, else up to the coach's limit), `days` (`label`, `slots`: `label`, `value` to send in `times`, `note`: for a change to the weekly lesson, the weeks it leaves out; the times start on the hour and the half hour and keep the lesson's length, while the coach's own picker keeps to the hour), `note_label`, `note_max` and `button`; with no free time, `none_line` and `message_label` instead. Errors: `409 no_reschedules`, `409 not_reschedulable`, `409 reschedule_waiting`. Example: [`examples/student_move.json`](examples/student_move.json).
- `POST /api/v1/student/lessons/:id/move` {`times`: [ISO 8601], `scope`, `until_on`, `note`}: asks the coach (`Reschedules::Ask`); the request is the lesson's `own_request`. Notice: "Daniel has your request. Until Daniel accepts, the lesson stays at Sat 19 Dec, 11:00 am." Errors as the sheet's, and `422 slot_not_offered` (no time, a time twice, or one that isn't offered: open the sheet again), `422 too_many_times`, `422 one_time_for_series`, `422 invalid_scope`, `422 reason_needed`.
- `POST /api/v1/student/lessons/:id/requests/:request_id/accept` {`starts_at`, the choice's, when several are offered} and `.../decline`: answers `coach_request` (`Reschedules::Answer`). Notices: "The lesson is now Sun 13 Dec, 9:00 am. Daniel has been told." and "The lesson stays at Sat 12 Dec, 11:00 am. Daniel has been told." Errors: `409 not_waiting`, `422 pick_a_time`, `409 time_not_free`, and to accept, as the coach's answer is refused: `409 time_taken`, `held_by_series`, `held_by_class`.
- `POST /api/v1/student/lessons/:id/requests/:request_id/take_back`: takes back `own_request` (`Reschedules::TakeBack`). Notice: "Your request is taken back. The lesson stays at Sat 19 Dec, 11:00 am." Error: `409 not_waiting`.
- `POST /api/v1/student/lessons/:id/take_back`: takes back a booking the coach hasn't answered, or, from the first lesson of a weekly request, the whole request (`Requests::TakeBack`). Notice: "You took your request back. Nothing is charged." Error: `409 not_waiting`.

There is no skipping one week of a weekly lesson as the student: "this and all future lessons" is the `all_later` scope of cancelling and moving, as on hicoach.app.

### A weekly request: /api/v1/student/weekly_requests/:id

A weekly request the coach hasn't answered has no lesson, so it has a page of its own, hicoach.app's `/home/requests/:id` (`Student::WeeklyRequestPage`, every sentence as it writes it). It is the Home card of kind `weekly_request`'s `id`. Only the login that asked, or a parent of the child it is for, can read or take it back; anyone else, a coach, an id that is no request and a request that became a group class get `404 not_found`; signed out is `401`.

- `GET /api/v1/student/weekly_requests/:id`: `200` shaped like a lesson's page (`id`, `status`: "Waiting for Daniel", "Booked" or "Not booked", `booked`, `when`: "Wednesdays at 7:00 am", `title`, `who`, `coach` with `slug` for the chat, `alerts` (always empty), `lines` (the intro sentence), `rows` (`label`, `value`, `maps_url` always `null`), `notes` ("From you")), with `buttons` holding only `take_back` ("Take back request", or `null` once it isn't waiting). Example: [`examples/student_weekly_request.json`](examples/student_weekly_request.json). An accepted, declined or taken back request still reads.
- `POST /api/v1/student/weekly_requests/:id/take_back`: takes the whole request back (`Requests::TakeBack`, as hicoach.app does). `200` `{"notice": "You took your request back. Nothing is charged.", "weekly_request": {the page as it now reads}}`. Error: `409 not_waiting` (answered, lapsed or taken back already; changes nothing).

### A lesson the coach sent: /api/v1/student/lesson_links/:code

A lesson, or a weekly lesson, the coach sent as a link (spec, "A lesson the coach sends, 11 Dec 2026"). `:code` is the link's code, as the "Waiting for you" card of kind `lesson_link` carries it in `id` (upper or lower case, with or without the hyphen). Unknown code: `404 not_found`.

- `GET /api/v1/student/lesson_links/:code`: `200`, hicoach.app's link page (`LessonLinks::Page`) with the same words: `code`, `state` (`waiting`, `other_account`, `confirmed`, `booked`, `taken`, `declined`, `expired` or `cancelled`; `yours` for the coach who sent it), `weekly`, `title`, `when`, `coach` (with `slug` for the chat), `question` ("Accept this lesson?" or "Accept this weekly lesson?", above Accept and Decline; `null` when this login can't answer it), `lines` (the sentences under the title, then "Others can still book this time until you accept." while it is open), `rows` (`label`, `value`, `maps_url`; only while it is open, or booked for this login), `notes` ("From Daniel"), `payment_line` (what is paid and when, while it is open), `buttons` (`accept` "Accept" and `decline` "Decline" while this login can answer, else `null`; `message` "Message Daniel" always), `decline` (the question Decline asks: `question` "Decline this lesson?" or "Decline this weekly lesson?", `line`, `button`, `keep` "Keep it"; `null` when it can't be declined), `web_url` (the link on hicoach.app) and `chat_url` (the chat with the coach on hicoach.app, which "Message Daniel" opens until the app has the student's chat, piece A8). Example: [`examples/student_lesson_link.json`](examples/student_lesson_link.json).
- Accepting isn't in the API yet: it can need a name, a place picked from search, a card or the bank's approval, which the app's screens bring in the next piece. Until then the app opens `web_url`.
- `POST /api/v1/student/lesson_links/:code/decline`: declines it (`LessonLinks::Decline`, as hicoach.app does). `200` `{"notice": "You declined this lesson. Nothing is charged.", "lesson_link": {the page as it now reads, state declined}}`. Sent again by the login that declined it (a double tap, or an answer lost on a bad connection), it answers the same `200` and the coach isn't told again. Errors, each `409`, changing nothing: `link_closed` (accepted, withdrawn, taken or ended already, or declined by someone else), `link_other_account` (sent to another account), `link_own` (the coach's own link).

### A group class: /api/v1/student/group_classes/:id

A group class the family is in (spec, "Group classes"), with the services and words of hicoach.app's class page, `/g/CODE`. `:id` is the class's id, as a card of kind `group_class` carries it, `booked` or `waiting_list`; for a weekly class it is one week's class, and the page is about that week. Only a login whose family (the login, or a child it is a parent of, whoever booked) has a place in the class, is having one paid for or given from the waiting list, comes every week to the weekly class, is on its waiting list, or cancelled a place late and still pays for it, can read it. Anyone else, the coach included, a class hidden from the login and an id that is no class get `404 not_found`; signed out is `401`. Show every word as given: the app works out no price, deadline or sentence. Paying monthly isn't in the app (spec: dropped, 11 Dec 2026).

- `GET /api/v1/student/group_classes/:id`: `200` with `id`, `state` (`open`, `joined`, `waiting`, `full`, `started`, `taken` or `cancelled`), `weekly`, `title` ("Your place is booked", "Chloe is on the waiting list", "Daniel cancelled this class"), `when` ("Wed 16 Dec, 8:00 am"), `coach` (with `slug` for the chat), `lines` (the sentences under the title: who is in it, why it was cancelled, what weather stopping it costs, a place from the waiting list that is free to cancel until when, what a place cancelled late costs), `waits` (each of the family's learners in line: `learner_id`, `line` "1 person is ahead of Chloe.", `button` "Leave the waiting list" or "Take Chloe off the waiting list"), `approvals` (a place whose payment the bank wants approved: `line`, `button` "Approve the payment" and `web_url`, hicoach.app's page for it until the app has the card, piece A5), `description`, `rows` (`label`, `value`, `maps_url` for a place picked from Google Maps: When, for a weekly class "Next class" or "This class" and "Until", Length, Place, Places "1 of 4 taken", Price; `[]` once the class has started, closed or been cancelled), `notes` (`label`, `lines`: "What each student pays", with each class size's price, the distance charge, the fewest students it needs with its second check, and until when cancelling is free; "Before you join" with what students need first), `learners` (each of the family's learners whose place can be cancelled now: `id` to send as `learner_id`, `name`, `button` "Cancel Chloe's place", and what its question says: `question`, `note`, `cost` (what cancelling now costs, or `null` while it is free), `choices` (`scope` to send, `label`: "Yes, cancel the place", or for a weekly class "Just this class" and "The entire series"), `keep` "Keep the place" and `line` (under the choices)), `buttons` (`join` "Join the class" or "Add to the class", `wait` "Join the waiting list" or "Add someone else to the waiting list", each `null` when it isn't offered: both open `web_url`, where joining, its card and the bank's approval happen for now; `message` "Message Daniel", which opens `chat_url`), `web_url` (the class on hicoach.app, with `?week=` for a later week the family has a place in) and `chat_url` (the chat with the coach on hicoach.app, until piece A8). Opening a class the coach cancelled records that the person has seen it. Example: [`examples/student_group_class.json`](examples/student_group_class.json).
- `POST /api/v1/student/group_classes/:id/leave` `{"learner_id", "scope"}`: cancels the place (`GroupClasses::Leave`, as hicoach.app does). `scope` is `this_class`, or `every_week` for every week still to come of a weekly class. Free until free cancellation ends, and the hold is let go; after that the place is still paid for, and the page says so. `200` `{"notice": "The place is cancelled. Daniel has been told.", "group_class": {the page as it now reads}}` ("The entire series is cancelled. Daniel has been told."; for the student who started the class, "The class on Wed 16 Dec is cancelled for everyone. Daniel has been told."). `group_class` is `null` when the family has nothing left in the class. Sent again for a place the family gave up already (a double tap, or an answer lost on a bad connection), it answers the same `200`, and nothing more is charged or told to the coach. Errors, changing nothing: `409 class_started` (started, or cancelled), `409 class_no_place` (no place in it for that learner), `422 class_scope`.
- `POST /api/v1/student/group_classes/:id/stop_waiting` `{"learner_id"}`: takes that learner off the waiting list, as hicoach.app does; the others in line keep their places. `200` `{"notice": "The place in line is given up.", "group_class": {the page, or null}}`, and the same when sent again. Error: `409 class_not_in_line` ("That place in line isn't there any more.").

### Booking: /api/v1/student/coaches/:slug/booking

Asking a coach for lessons (piece A6), with the services and words of hicoach.app's booking page (spec, "The length of a booked lesson", "A custom time" and "Simpler booking screens", 11 Dec 2026). `:slug` is the coach's address (`slug` on Home's coaches; an old address works too). `404 not_found` for an address that is no coach's, for the login's own, and for a coach whose account HiCoach has switched off. Show every word and amount as given: the app works out no price, hold or sentence. The custom time and the details step are each counted on their own 30 requests a minute, so trying times never stops the booking.

- `GET .../booking?length=90`: the screen, at that length (`minutes`; 1 h when it isn't one of the four). `coach`, `price_lines`, `state` (`open`; or `closed`, `stopped`, `owes`, `card` with `state_line` to show in place of the form, and for `owes` and `card` a button, `web_label` and `web_url`, that opens hicoach.app's card page until the app has its own), `lengths` (`minutes`, `label`, `current`) and `length_price_lines` ("1 h 30 min, S$120"), `days` (the next 4 weeks: `date`, `name`, `number`, `label`, `free`, and `parts`, "Morning", "Afternoon", "Evening", each with `starts`: `label`, `starts_at` to send in `times`, `ends_at`, `free`, `span` to list it once picked, `taken_line` to say when a crossed-out one is tapped, `busy` with `busy_label` "Busy for you" and `busy_line` when the login's Google Calendar has something then), `none_line` (no free start at this length), `custom_label` ("Custom time", or `null` when the coach has custom times off), `max_times` (12), `sports` (`id`, `label`; `[]` unless the coach has several: then send one as `sport_id`), `class_label`, `class_choices` (`value` to send as `class_size`, `label`) and `class_lines` (`[]` without group class rates), `who_label` and `people` (`id` to send as `learner_id`: `""` for the login, each child, `"new"` for a new child, who needs `child_name` and `child_birth_year` from `new_child`), `repeat_label`, `rows` (the three rows' names) with `place`, `court` and `note` (each row's `unset` words, the field's words and limits; `place.search` says whether the place is picked from suggestions or typed, `place.needed` is the row's words while a group class is picked), `money_line` (the general one, before a start is picked) and `button`. Example: [`examples/student_booking.json`](examples/student_booking.json).
- `GET .../booking/custom?day=2026-12-16&starts=06:00&minutes=75`: the custom time. `days`, `starts` and `ends` (`value`, `label`, `current`; an end's `value` is the length), `time` (the time as it is read, to send), `answer` (`free`, `taken`, `too_soon`, `too_far`), `free`, `said_line` ("Daniel has nothing on then." or "Daniel isn't free 5:45 to 6:45 pm."), `span`, `price_lines`, `next_label`. Without a time it opens as hicoach.app's page does. Ask again as the time changes; "Next" only while `free`. `409 book_custom_off`. Example: [`examples/student_booking_custom.json`](examples/student_booking_custom.json).
- `GET .../booking/details` with the request as it stands (`times[]`, `length`, or `day`, `starts` and `minutes`; `sport_id`, `repeat`, `class_size`, `place_ticket`, `place_charge_cents`): the details step. `money_line` (what booking would hold on the card now, "S$80 is held on your card, not taken. Free to cancel until 24 hours before."), `title` and `line` (the heading: "Wed 16 Dec, 7:00 am" or "2 lessons", and "1 h of tennis with Daniel, S$80"), and `weekly`, the question to ask before sending while "Repeat every week" is off: `question`, `lines`, `yes_label` (send with `repeat` true) and `no_label`. `title`, `line` and `weekly` are `null` while the request would be refused; `weekly` is `null` with `repeat` or a custom time. Example: [`examples/student_booking_details.json`](examples/student_booking_details.json).
- `POST .../booking/place` `{"ticket", "session"}`: the place picked, before asking. `ticket` is the suggestion's from `GET /api/v1/places`. `200` `{"name", "address", "charge_cents", "charge_line"}`: show `charge_line` and send `ticket` as `place_ticket` and `charge_cents` as `place_charge_cents` with the request. `422 place_pick` for a ticket that is wrong or over an hour old; `409 place_not_found`, `places_unavailable`, `link_distance_unmeasured`. While `place.search` is false the place is typed as `location_name`.
- `POST .../booking` `{"times": ["2026-12-13T09:00:00+08:00"], "length": 60, "sport_id", "repeat", "learner_id", "child_name", "child_birth_year", "location_name", "place_ticket", "place_charge_cents", "place_session", "location_detail", "class_size", "court_booker", "note"}`, or `day`, `starts` and `minutes` in place of `times` and `length` for a custom time: asks the coach (`Requests::Book`), as hicoach.app's form does. `200` `{"notice", "lesson_ids", "weekly_request_ids", "lesson", "approve"}`: `notice` is the website's ("Daniel has your 2 requests. You'll be told when Daniel answers."), `lesson` is the lesson's page as `GET /api/v1/student/lessons/:id` when one lesson was asked for (else `null`: open Lessons), and `approve` is `null` or, when the bank wants to approve a hold, `{"lesson_id", "line", "web_url"}` (hicoach.app's page for it, until piece A5). **Sending the same request again** (a retry on a bad connection) answers the same and books, holds and tells the coach nothing more, while every lesson or weekly request it asks for still waits for the coach exactly as asked (the same person, times, place, court, note and class). A different request for a time they already asked for is `409 book_asked_already`. Errors: the two `book_` rows of the table above, `422 slot_not_offered` (a start that isn't free any more: read the screen again), `422 text_too_long`, `422 child_name`, `422 child_birth_year`, and the place's. Example: [`examples/student_booking_sent.json`](examples/student_booking_sent.json).

### GET /api/v1/coach/conversations

The Messages tab (spec, "Chat, 8 Dec 2026"): the coach's chats, the latest first, 30 to a page (`page`, from 1; `next_page` is the next one or `null`). A chat nobody has written in yet isn't listed. Each has the person's `name`, a `line` for a parent ("Parent of Chloe", else `null`), `unread` (the student's and HiCoach's messages since the coach last read the chat) and `last_message`: its `text` (one line, at most 140 characters), `sent_by` (`coach`, `student` or `staff`) and `when` ("8:30 am" for today, "Yesterday", "Wed" for the six days before, then "5 Dec"). The top-level `unread` is the total, for the tab's number. Example (Sat 12 Dec 2026, 8:45 am): [`examples/coach_conversations.json`](examples/coach_conversations.json).

### GET /api/v1/coach/conversations/unread

`200` `{"unread": 3}`: the number on the Messages tab. The app asks when it opens or comes back to the front.

### GET /api/v1/coach/conversations/people

Who the coach can start a chat with: the people who book and pay and have a lesson, a lesson link or a class place with the coach. Query: `query`, matched against their name or a child's. `200` `{"people": [{"id": "<user id>", "name": "Lisa Moh", "line": "Parent of Chloe", "conversation_id": null}]}`, sorted by name, at most 50; `conversation_id` is the chat the coach already has with them.

### POST /api/v1/coach/conversations

Opens the chat with a person. Body: `{"person_id": "<user id>"}` (one of `people`), or `{"lesson_id": "<lesson id>"}` for "Message" on a lesson, which opens the chat with whoever pays for it. `201` for a new chat, `200` for the one they already have; the answer is the chat screen (below). `422 chat_with_yourself` ("You can't start a chat with yourself.") for the coach's own login, or a lesson they booked with it; `404 not_found` for a person the coach can't write to or a lesson that isn't theirs; `400 bad_request` with neither.

### GET /api/v1/coach/conversations/:id

The chat screen. `conversation`: `person_id` (the login the coach chats with: the New lesson form in a chat lists the students whose `payer_id` is this), `blocked` (`"by_you"` when the coach has blocked this person, `"by_them"` when they have blocked the coach, else `null`; while it is set nobody can send), `name`, `line`, `unread` and `whatsapp_url` (the person's WhatsApp chat, for "Send a photo or video on WhatsApp"; `null` if they have no number yet). `messages`: 30 at most, the oldest first; each has `text`, `sent_by`, `mine` (the coach's own), `from` (`"HiCoach"` on a staff message, else `null`), `sent_at`, `time` ("8:30 am"), `day` ("Today", "Yesterday", "Thu 10 Dec": the app puts it above the first message of each day) `seen` (`true` on the coach's last message once the other person has read it) and `card` (`null` for a plain message; see Cards below). `earlier` is the id to send as `before` for the page before these, or `null` at the start of the chat. Reading this marks nothing read. `404 not_found` for a chat that isn't the coach's. Example (Sat 12 Dec 2026, 8:45 am): [`examples/coach_conversation.json`](examples/coach_conversation.json).

### POST /api/v1/coach/conversations/:id/read

The coach has the chat on screen and has read it. `200` `{"unread": 2}`: the new total. `404 not_found` as above.

### POST /api/v1/coach/conversations/:id/messages

The coach sends a message. Body: `{"text": "On my way."}`; spaces and line breaks at its ends are dropped. `201` `{"message": {...}}`, as in `messages` above. `422 invalid_message` for an empty message or one over 2,000 characters; `404 not_found` as above. A message can't be changed or deleted.

A message in a blocked chat is refused: `409 chat_blocked`, with a message to show ("You blocked Lisa. Unblock to send a message." or "You can't send messages in this chat.").

A message or card to a person whose account HiCoach has switched off is refused: `409 person_switched_off` ("This person's account is switched off."). The chat stays in the list and its earlier messages can still be read.

Body `{"card": "booking_page"}` sends the booking page card instead of text. `422 invalid_message` for any other card.

### Cards: POST /api/v1/coach/conversations/:id/lesson_card

A message can be a card. Its `card` is:

| Field | Meaning |
|---|---|
| `kind` | `lesson` or `booking_page` |
| `title` | "Chloe's serve" (the lesson's title, else "Tennis lesson"), or "Book a lesson with Daniel" |
| `lines` | What sits under the title, in order: a lesson's time, place (when there is one) and price; the booking page's address |
| `status` | A lesson card's state: `open` (waiting for the person to confirm), `confirmed`, or `closed` (withdrawn, expired, taken or deleted). `null` on a booking page card |
| `status_line` | "Waiting for Lisa to confirm", "Confirmed" or "No longer open"; `null` on a booking page card |
| `lesson_id` | The lesson the coach's app opens from a lesson card; `null` once it is deleted, and on a booking page card |
| `url` | The lesson link or the booking page |

The message's `text` is the line the chat list shows for it ("Lesson: Wed 16 Dec, 8:00 am", "Booking page"). Example: [`examples/coach_conversation_cards.json`](examples/coach_conversation_cards.json).

`POST /api/v1/coach/conversations/:id/lesson_card` sends a lesson as a card. The body is the New lesson form, exactly as `POST /api/v1/coach/lesson_links` takes it, and it makes the same lesson link, for the person in the chat only: `student` is one of the pairs they pay for (`payer_id` is the chat's `person_id`), or `{"new": true, "for_child": false}`, and then the link is theirs to confirm from the start. `201` `{"message": {...}}`. Refused as a lesson link is, plus `422 link_student` for a student someone else books for, `409 chat_blocked`, `409 person_switched_off` (looked at before the form) and `404 not_found`. Nothing is made when it is refused.

### POST /api/v1/coach/conversations/:id/report

"Report this chat": sends the chat to HiCoach. Body: `{"reason": "What happened"}` (needed, up to 500 characters). `201` `{"reported": true}`. `422 invalid_report` without a reason or with one too long. The other person isn't told, and nothing else changes.

### POST /api/v1/coach/conversations/:id/block, DELETE /api/v1/coach/conversations/:id/block

The coach blocks, or unblocks, the person in the chat. `200` with the chat screen again (as `GET /api/v1/coach/conversations/:id`), its `blocked` now `"by_you"` or `null` (or still `"by_them"`: only the one who blocked can lift their block). An open chat on the other side gets the live signal `{"event": "block", "by": "coach"}`.

### Live updates for an open chat: POST /api/v1/live_ticket, then `/cable`

While a chat is on screen the app keeps a live connection (a web socket, Rails Action Cable) so a new message and "Seen" show at once. It is open only while a chat screen is.

1. `POST /api/v1/live_ticket` (any signed-in login). `200` `{"ticket": "...", "expires_in": 60}`. A ticket stops working after a minute; ask for a new one each time the app connects. `401 unauthorized` when signed out.
2. Open `wss://<this server>/cable?ticket=<ticket>` with the subprotocol `actioncable-v1-json`. The server sends `{"type": "welcome"}` (and a `{"type": "ping"}` every 3 seconds). A missing, made-up or old ticket is refused: the server sends `{"type": "disconnect", "reason": "unauthorized", "reconnect": false}` and closes. So is the ticket of an account HiCoach has switched off since. When an account is switched off, its open connections are closed with `{"type": "disconnect", "reconnect": false}`.
3. Send `{"command": "subscribe", "identifier": "{\"channel\":\"ChatChannel\",\"id\":\"<conversation id>\"}"}`. The answer has that same `identifier` and `"type": "confirm_subscription"`, or `"reject_subscription"` for a chat that isn't this login's.
4. Signals arrive as `{"identifier": "...", "message": {"event": "message", "by": "student"}}`. `event` is `message` (a new message or card), `read` (someone has read the chat, so "Seen" may now show) or `block` (someone blocked or unblocked the other); `by` is `coach`, `student` or `staff`. A signal never carries the message: ask for the chat again (`GET /api/v1/coach/conversations/:id`).

The connection can drop at any time (the server cuts it after an hour at most). The app connects again with a new ticket and asks for the chat again once it is back, in case a signal was missed.

### Searching for a place: GET /api/v1/places, POST /api/v1/places

A lesson's place is picked from Google's suggestions, so it has a map position (spec, "Lesson places from Google Maps, 8 Dec 2026"). The app never talks to Google or holds a key: it asks these two endpoints. Both are for any signed-in login.

- `GET /api/v1/places?q=kallang&session=<uuid>`: Google's suggestions for what was typed, for Singapore only. `200`, example `docs/api/examples/places.json`: `suggestions`, each `{google_place_id, name, address, ticket}` (`address` can be `null`; `ticket` is what a student's booking sends back for the one picked, good for an hour), `credit` (the words to show under the suggestions, "Google Maps", which Google asks for) and `min_letters` (3). Under `min_letters` letters the answer is an empty list and Google isn't asked, so the app should wait for the third letter, and for a short pause in typing, before calling. `q` is cut to 120 characters.
- `recent`, in the same answer whatever was typed: the coach's last 5 places, newest first, each `{place_id, name, address}`, for the place box to list before anything is typed (`[]` for a login that isn't a coach). A recent place is already saved: send its `place_id` and `name` with the lesson, with no `POST /api/v1/places`.
- `session` is a UUID the app makes up when a search starts and sends with every request of that search, the `POST` included. Google bills the requests of one session together. Start a new one after a place is picked.
- `POST /api/v1/places` `{"google_place_id": "...", "session": "<uuid>"}`: saves the place picked, with its address and position from Google. `200`, example `docs/api/examples/place.json`: `{"place": {"id", "address"}}`. `id` is HiCoach's id for the place; `address` is Google's full address and can be `null`. A place saved before answers the same and asks Google nothing. `404 not_found` for an id Google doesn't know; `400 bad_request` without one.
- `503 places_unavailable` when Google can't be reached, or when the backend has no Google Maps key (then place search is off). `429 slow_down` after 30 searches, or 30 saves, in a minute from one login. `401 unauthorized` when signed out.
- **The distance charge on a lesson.** A lesson or weekly lesson made with `POST /api/v1/coach/lesson_links` and a `place_id` gets the coach's distance charge for the trip from where their trips start to that place: the driving distance on Google Maps, one way, put in the coach's tiers. It is on every week of a weekly lesson, is paid by card whatever credit covers, and is in every card amount (`payment.card_cents`, a lesson card's `money`, the hold and the charge). No charge is added when the coach has no tiers, where their trips start isn't a picked place, the place is left to the student or was only typed, or Google can't measure the distance (the lesson is still made). A `PATCH /api/v1/coach/lessons/:id` that changes the place works the charge out again from the tiers the lesson was booked with and records `distance_charge_changed` for whoever pays; while Google can't measure the new trip it is refused with `422 distance_unmeasured` and nothing changes. A cancellation that is charged takes the distance charge only when the coach's choice at booking was to still charge it with no trip.
- **Sending a place with a lesson.** `POST /api/v1/coach/lesson_links`, `POST /api/v1/coach/group_classes` and `PATCH /api/v1/coach/lessons/:id` take, beside `location_name` (the words shown, the suggestion's `name`): `place_id` (the saved place's `id`) and `location_detail` (the optional "Court or meeting point" line, up to 60 characters). While place search is on, a new or changed place must come with a `place_id`: `422 place_pick` ("Pick the place from the suggestions.") without one, or with one that is no saved place; `422 text_too_long` for a longer `location_detail`. A place the student is to choose needs none. On `PATCH`, the same `location_name` with no `place_id` keeps the place the lesson has (so places typed before this was built stay as they are); new words drop the old `location_detail` unless one is sent; `location_detail` alone changes only that line; an empty `location_name` clears all three. While place search isn't working (`503 places_unavailable`: no key, or Google can't be reached), a typed `location_name` is taken as before and has no position. The backend counts Google as unreachable for a minute after a failed request, then asks it once to see.
- **Reading it back.** `GET /api/v1/coach/lessons/:id` and a group class's details carry `place`: `{id, detail, maps_url}`. `id` is `null` for a place that was only typed; `detail` is the "Court or meeting point" line; `maps_url` opens Google Maps at the place ("Open in Google Maps"), and is `null` without a picked place.
- The position isn't sent to the app. Google allows it to be kept for 30 days: a daily job clears positions held that long, and the backend asks Google again when a lesson next needs one.

### GET /api/v1/coach/home

The coach's Home screen. Needs a signed-in user with the `coach` role. `403 forbidden` for any other login; `404 not_found` for a coach login that has no coach profile yet. Example (Sat 12 Dec 2026, 8:45 am): [`examples/coach_home.json`](examples/coach_home.json). A test checks the real answer has the same keys and kinds of values as that file.

`200`:

| Field | Meaning |
|---|---|
| `coach` | `first_name`, `photo_url` (may be null) |
| `today` | `date` (Singapore date) and `lessons`: the coach's lessons that start today with status `confirmed`, `completed` or `waiting_for_student`, in start order, as lesson cards |
| `today.group_classes` | The coach's group classes that start today, in start order, as group class cards (below). The app shows them with the lessons, by start time |
| `today.next_class` | The first group class with a student in it that starts on a later Singapore day than today, as a group class card, when it starts before `next_lesson` (or there is no next lesson): Home then shows the class as what is next. `null` otherwise |
| `today.next_lesson` | The coach's first lesson with status `confirmed` or `waiting_for_student` that starts on a later Singapore day than today, as a lesson card; `null` when there is none. Always sent, whether or not today has lessons. Lessons waiting for the coach, cancelled, declined and completed lessons are skipped |
| `money.wallet_cents` | What the coach can withdraw now: the Wallet tab's `available_cents`. There is no weekly figure |
| `money.pending_cents` | Money not yet available: the Wallet tab's `pending_cents` |
| `money.can_withdraw` | `true` when `wallet_cents` is above zero; Home shows its Withdraw prompt only then |
| `money.withdraw_by` | The coming Saturday 11:59 pm Singapore time (tonight when today is Saturday), ISO 8601 |
| `money.paid_on` | The Sunday after `withdraw_by`, `YYYY-MM-DD` |
| `month.name` | English name of the current calendar month (Singapore) |
| `month.earned_cents` | "Earned so far": everything that reached the coach's wallet this calendar month (Singapore), by `earned_at`, after HiCoach's fee (3.6% rounded up to the cent, plus S$1, on each payment; on a package 3.6% plus S$0.50 plus S$0.50 for each hour): lesson charges, cancellation charges (waived or not: the coach keeps the money), and package money as it is earned. `null` when the coach has never earned anything, so the app shows no figure instead of S$0; `0` for a coach with earlier earnings and none this month |
| `month.booked_cents` | "More booked": confirmed lessons that start this calendar month and have not ended yet (a lesson is charged at its end time), each at what the coach would receive: the card's part after the fee, plus the credit the lesson holds at what it will put in the wallet (a "Paid per lesson" package's share; nothing for credit that was paid upfront or given back). Requests, lessons waiting for the student, cancelled and declined lessons do not count. Group classes that start this month and have not ended add what the students who have joined would pay: each pays the rate for the number joined, so a class counts that many payments, each after the fee. A class nobody has joined, or with fewer students than it needs, adds nothing. `0` when there are none |
| `month.best_month_cents` | The highest total earned (as `earned_cents`) in any earlier calendar month, `null` when no earlier month has earnings |
| `students` | Home's "Your students" card, or `null` when there is nothing to show (the app then draws no card). `heading` ("Top by earnings in December"); `top`: up to 5 students, each `{name, earned_cents}`, by what reached the coach's wallet this calendar month (Singapore) from that student's lessons, after HiCoach's fee, the highest first and the same amount by name (package money with no lesson, paid upfront or for credit that expired unused, counts for the student the package was sent to; for a package sent to a new student, the first student its buyer booked for with the coach, and nobody until they book; a student whose month adds up to S$0 or less is left out); `lines`: sentences the coach can act on, shown as sent, `[]` when none apply. "2 packages about to finish": packages a student can still book with that have 2 hours or less not yet booked and something still to be taught. "3 students haven't booked in 30 days": students who have had a lesson with the coach and whose latest lesson, cancelled and declined ones aside, started more than 30 days ago, so nothing since and nothing booked ahead |
| `requests_waiting` | Lessons waiting for the coach, plus series waiting for the coach, plus reschedule requests waiting, plus students' weather reports and no-show reports waiting |
| `unread_messages` | Chat messages the coach hasn't read, for the Messages tab's number (the same as `GET /api/v1/coach/conversations/unread`) |
| `calendar_connected` | The coach has connected a Google Calendar |
| `setup` | The set-up path, as `GET /api/v1/coach/setup` answers it. While `complete` is false Home shows the "Get set up" card |
| `rain_loading` | True while the job a card asked for is reading the weather, for at most 30 seconds. The app then loads Home again every 4 seconds, so the forecast appears by itself. The app also loads Home again every 2 minutes in the hour before a lesson or class whose card has `rain` |

**Lesson card.** Every coach endpoint that lists lessons uses this shape:

```json
{
  "id": "<uuid>",
  "starts_at": "2026-12-12T09:00:00+08:00",
  "ends_at": "2026-12-12T10:00:00+08:00",
  "learner_name": "Chloe",
  "learner_age": "9 this year",
  "payer_name": "Lisa Moh",
  "location_name": "Condo court, East Coast",
  "private_note": "Unit #12-04, tell the guard it's the tennis coach",
  "private_note_from": null,
  "status": "confirmed",
  "late_cancellation": false,
  "weather_stopped": false,
  "rain": null,
  "money": null,
  "series": { "weekday": 6 },
  "reschedule": { "new_starts_at": "…", "new_ends_at": "…", "requested_by": "student" }
}
```

`payer_name` is null when the learner pays for themselves. `learner_age` is the age a child reaches this year, from the birth year the parent gave (there is no birthday): `"9 this year"` in 2026 for a child born in 2017. It is `null` for an adult, and for a child whose birth year hasn't been given. `private_note`, `location_name` and `reschedule` are null when there is none. `reschedule.requested_by` is `student` for a request the coach has to answer and `coach` for one the coach sent. On Home, Schedule, the lesson lists and lesson details, a lesson still to come with no private note of its own carries the one from the student's previous lesson; `private_note_from` then holds that lesson's day (`"Sat 5 Dec"`) and the card says "Previous". It is `null` everywhere else. `late_cancellation` is true when the student cancelled inside the cancellation window and was charged. `series` is null for a one-off lesson and for a lesson of a series that has ended (`weekday`: 1 = Monday .. 7 = Sunday). `reschedule` shows the proposed new time while a reschedule request is waiting for an answer.

`weather_stopped` is true once weather stopped the lesson: the coach's report, or a student's report the coach accepted. `status` is unchanged by it: `confirmed`, then `completed` once the lesson is charged at its end time. The app's chip says "Stopped by weather" for both (Joshua, 11 Dec 2026).

**Money on a lesson card.** `money` is null, or what a card-paid lesson earns (spec, "Money on the lesson card"): `line`, the sentence the card shows, "You earn S$76.12" (only what the coach earns, Joshua, 9 Dec 2026; the lesson's own screen shows what the card pays); `card_cents`, what the student's card pays for the lesson; and `coach_receives_cents`, what reaches the coach after HiCoach's fee (3.6% rounded up to the cent, plus S$1). It is filled on Home, Schedule, the lesson lists and Requests, for a lesson that is waiting for the coach, waiting for the student or confirmed, when a card pays for some of it. A lesson partly paid with credit names the card's part only. It is null for a lesson credit covers in full, for a weekly request (a series), for a lesson that is over or cancelled, and on every other screen; the lesson's own screen says what happened on the card in `payment`.

**Package progress on a lesson card.** `credit` is null, or what the card says about the credit that pays for the lesson (spec, "Money on the lesson card"), on the same screens and for the same lessons as `money`:

```json
{
  "line": "2 hours left after this lesson",
  "done_minutes": 480,
  "total_minutes": 600,
  "wallet_cents": 9151,
  "wallet_line": "S$91.51 to your wallet",
  "offer_line": "A good time to offer Marcus the next package",
  "unlock_line": null,
  "offer": { "learner_id": "...", "payer_id": "..." }
}
```

`line` is the sentence under the bar: "First lesson of Marcus's 10-hour package", "After this lesson: 3 of 10 hours done", "Halfway through Marcus's package after this lesson", "3 hours left after this lesson", "Last lesson of Marcus's 10-hour package". `done_minutes` of `total_minutes` fills the bar: the package's credit that lessons have used, what the lessons before this one hold, and what this lesson holds. `wallet_line` is "S$92.15 to your wallet" for a "Paid per lesson" package (`wallet_cents`, what the lesson puts in the wallet when it ends; the last of the credit carries the cents the rounding left), "Paid upfront" for a "Paid upfront" one (`wallet_cents` 0), and null when HiCoach has no purchase for the credit. With 2 hours or less left after the lesson, and no other package credit waiting for that student, `offer_line` is set and `offer` says who to send the next package to (`POST /api/v1/coach/package_links`). `unlock_line`, "Finishing this package unlocks Paid upfront", is on the lesson that finishes a package for a coach who can't offer "Paid upfront" yet. Credit that came from no package (given back for weather, or waived) has `line` "Paid with 1 h of credit" and null `done_minutes`, `total_minutes`, `wallet_line`, `offer_line`, `unlock_line` and `offer`. A lesson that finishes one package and starts the next shows the one it finishes. A lesson credit pays for in part has both `money` (the card's part) and `credit`.

**Rain on a lesson card.** `rain` is null, or what the card says about rain (spec, "Weather on the lesson card"). Example, Marcus's 9:00 am lesson at 8:45 am after rain nearby: [`examples/lesson_rain.json`](examples/lesson_rain.json).

Changed 12 Dec 2026: the forecast comes from NEA, in words, and `chance` (OpenWeather's percentage) is gone; `forecast` takes its place, and `line` and `card_line` carry NEA's words instead of the percentage (Joshua: "let's just use NEA's forecast"). Nothing live used v2 yet, and the coach app's web build deploys with the backend, so the old field was removed rather than kept beside the new one.

| Field | Meaning |
|---|---|
| `forecast` | NEA's forecast for the lesson's time, as the card shows it: NEA's own words in sentence case when they mean rain ("Thundery showers"), else "No rain forecast". Null when no fresh forecast is kept: a 2-hour forecast read more than 1 hour ago or whose period has ended, or a 24-hour forecast read more than 6 hours ago |
| `line` | The lesson's page: "NEA's forecast: thundery showers" or "NEA's forecast: no rain". Null with no `forecast` |
| `card_line` | The card's one line, beside a rain-cloud icon: the forecast and the rain check together, "Thundery showers · no rain as of 8:45 am", "No rain forecast · no rain as of 8:45 am" or "Thundery showers · rain in the last hour", or either half alone ("Thundery showers", "No rain as of 8:45 am"). A dry line gives the time of the newest reading from the stations near the place, because NEA's readings come some minutes late (Joshua, 11 Dec 2026). The place is left out because the card shows it on the line above |
| `check` | The rain check, from 1 hour before the lesson starts until it ends; null at other times and when no rain reading newer than 15 minutes is kept. From the start on it stays as it was at the start: `line` becomes "No rain near Farrer Park Tennis Centre in the hour before the start", `card_line` "Thundery showers · no rain in the hour before", and `ask` is null. `rained`; `line` ("Rain near Farrer Park Tennis Centre in the last hour", or "No rain near Farrer Park Tennis Centre as of 8:45 am"); `ask`, null unless it rained: `label` ("Ask Marcus about the court") and `message`, which the app puts in the chat with that student as a draft the coach can change before sending |

Which forecast: a lesson whose start (or, once it is under way, the present time) falls within NEA's 2-hour forecast period gets the words of the nearest of NEA's 47 areas. Any other gets the 24-hour forecast of the nearest of NEA's five regions, for each part of the day the lesson touches. When there are several, the wettest words win: thundery or heavy first, then showers, rain or moderate, then light, passing or drizzle, and the earliest part of the day among equals.

`rain` is filled on Home, Schedule, the lesson lists and lesson details, from 24 hours before the lesson starts until it ends, for a lesson that is confirmed or waiting for the student and whose place was picked from Google Maps. Everywhere else, and when there is nothing to say, it is null. The app shows nothing for a null `rain`, a null `line`, a null `card_line` or a null `check`.

Building a card asks no outside service. A job (`refresh_rain` in `config/recurring.yml`) runs every 5 minutes and keeps what NEA says: its 2-hour forecast (read again every 15 minutes), its 24-hour forecast (every 30 minutes), and its rain readings while a lesson starts within the hour. While no such lesson exists it asks nothing. A server that has been asleep (the test site sleeps when idle) has old data: the first card built then starts the job, and the forecast is there on a reload a moment later (Home reloads by itself, `rain_loading`).

NEA's data requires a visible credit wherever it shows (spec, "Weather on the lesson card", "Credits"). The app shows it; the API sends no credit text.

**Group class card.** Schedule and Home list the coach's group classes in this shape:

```json
{
  "id": "<uuid>",
  "title": "Beginners' clinic",
  "starts_at": "2026-12-16T08:00:00+08:00",
  "ends_at": "2026-12-16T09:30:00+08:00",
  "location_name": "Kallang Tennis Centre",
  "capacity": 4,
  "joined": 2,
  "joined_line": "2 of 4 joined",
  "weekly": false,
  "rain": null
}
```

`rain` is what the card says about rain, in the shape a lesson card's has ("Rain on a lesson card" above), for an open class whose place was picked from Google Maps, from 24 hours before it starts until it ends; else null. Its `check` never has an `ask`: a class has several students and a chat is with one. It is filled on Schedule and on Home (`group_classes` and `next_class`), and null on the holiday preview.

`title` is the class's own, or "Tennis group class". `weekly` is true for one week of a weekly class. With `joined` 0 a one-off class does not hold the coach's time yet (other students can still book it), so the app draws it as waiting; a weekly class holds its time every week from the day it is made, whoever has joined. Listed: open classes still to start, and open classes with a student in. A class that started with nobody in it, that lost its time to another booking, or that was cancelled is not listed. `id` opens `GET /api/v1/coach/group_classes/:id`.

### GET /api/v1/coach/earnings_trend

Home's "Earnings trend" graph (`docs/requirements.md`, "An earnings trend graph on Home"), worked out by `Coach::EarningsTrend`. Query: `period`, one of the `periods` keys: `3m` (the last 13 weeks, week by week), `12m` (the last 12 months, month by month; also what any other value gives), a calendar year the coach has earned in such as `2026` (month by month), or `all` (month by month from the first earning). Example (Sat 12 Dec 2026, 8:45 am): [`examples/coach_earnings_trend.json`](examples/coach_earnings_trend.json).

`200` `{"period", "periods", "unit", "points", "total_cents", "total_line", "average_cents", "average_line"}`:

- `period`: the period answered. `periods`: the buttons, in order, `[{"key": "3m", "label": "3 months"}, {"key": "12m", "label": "12 months"}, {"key": "2026", "label": "2026"}, {"key": "all", "label": "All time"}]`, with one entry for each calendar year the coach has earned in, the newest first.
- `unit`: `week` or `month`.
- `points`: oldest first, each `{"starts_on": "2026-11-01", "label": "Nov", "long_label": "November 2026", "cents": 61200, "so_far": false}`. `cents` is what reached the wallet in that week (Monday to Sunday) or month, Singapore time, after HiCoach's fee, as `month.earned_cents` on Home counts it; it can be `0`, and below `0` when a chargeback outweighs the rest. `label` goes under the graph: "Nov", or with the year ("Jan 2027") where a year begins in a period that spans two; a week is named by its Monday, "23 Nov". `long_label` is for touching a point and for screen readers ("Week of 23 Nov", with the year when it isn't this year's). `so_far` is true for the week or month that today is in. Weeks and months before the coach's first earning are left out, so `points` is `[]` for a coach who has never earned.
- `total_cents` and `total_line` ("S$4,820 in the last 12 months", "S$300 in total", "S$500 in 2026"; `null` with no points).
- `average_cents` and `average_line` ("S$402 a month on average"): the average of the weeks or months shown that are over, to the whole dollar; `null` when none is over yet.

### GET /api/v1/coach/earnings

"Earnings" in the Wallet tab (`docs/requirements.md`, "Earnings dashboard"), worked out by `Coach::MoneyPage`. Query: `period`, a month (`2026-12`), `3m`, `12m`, a calendar year (`2026`) or `all`; anything else, or a month or year before the coach's first or after this one, gives this month. Every amount is after HiCoach's fee, Singapore time. The shape, with made-up figures: [`examples/coach_earnings.json`](examples/coach_earnings.json).

`200`:

- `period`, `title` ("December 2026", "Last 3 months", "2026", "All time"). `earlier` and `later`: the month or year on either side, `{"key", "label"}`, or `null` (always for `3m`, `12m` and `all`). `choices`: what the picker offers, in order.
- `headline`: `label` ("Month to date", "Earned in November 2026"), `line` (the amount) and `more_line` ("S$1,312.40 more expected", as Home counts it; `null` when nothing is booked or the period is over).
- `figures`: `[{"value": "64%", "label": "of open hours taken"}, ...]`, then hours taught and lessons given. The first is left out for a coach with no open hours in the period.
- `trend`: as `GET /api/v1/coach/earnings_trend` answers, always by month: the period's months, or for a month or `3m` the 12 months that end with it.
- `average`: `{"columns": ["Last 3", "Last 12"], "rows": [{"label": "Earned", "values": ["S$1,667", "S$1,377"]}, ...]}` over months that are over, whatever the period; `null` before one is.
- `lost`: `title`; `months`, the same months as the trend (from the coach's first month), each with its total `cents` and `by_reason` (`weather`, `student`, `holiday`, `coach`, `card`, `account`, `waived`, in cents, only those with something lost; `account` reads "Cancelled by HiCoach": a lesson HiCoach cancelled because an account was switched off, which the words never say); `reasons`, `[{"key", "label", "line"}]`, with the period's amount for each; `lessons`, the period's lost lessons, the latest first (`lesson_id` is `null` for a week left out before its lesson was made).
- `top_students`: `earnings` (`rows` of up to 5 with `cents`, `line` and `percent`, and `everyone_else` or `null`), `cancelled` (`rows` with `line` "3 of 8, 1 late" and `percent`, and `note`), `packages` (`rows` with `line` "38 days" and `days`, the quickest first, and `lines` for packages still going).
- `next_month`: `month` ("2027-01"), `title` ("January looks like S$1,944"), `rows` of `{"label", "cents", "line"}` (students' holidays are below 0) and `note`; `null` when the period is over or nothing is planned.

### GET /api/v1/coach/stats

"Stats" in the Wallet tab (`docs/requirements.md`, "Earnings dashboard"), worked out by `Coach::StatsPage`. Query: `period`, as for `GET /api/v1/coach/earnings`. The shape, with made-up figures: [`examples/coach_stats.json`](examples/coach_stats.json).

`200`:

- `period`, `title`, `earlier`, `later`, `choices`: as for `GET /api/v1/coach/earnings`.
- `hours`: how the open hours were used, up to now (`Coach::OpenHours`). `title`; `line` ("64% taken", the same share Earnings shows; `null` when no hour was open); `parts`, `[{"key", "label", "line": "18 h", "percent"}]` for `lessons`, `travel` and `free`, whose percentages add up to 100 (empty when no hour was open); `note` ("Your average month is 58%", or why there are no figures, or `null`).
- `rest`: the same `title` and `parts` from now to the end of this month; `null` for any other period and when no open hour is left.
- `busy_hours`: the week in steps of 2 hours (`Coach::BusyHours`). `note`; `summary` ("Fullest on Saturday mornings, emptiest on Tuesday afternoons.", `null` when nothing stands out); `rows`, each with a `label` ("8 am") and 7 `cells`, Monday first: `{"level": 0 to 4, "line"}`, or `null` where the coach is closed. `null` before any open hour has passed.
- `lessons`: `rows` of `{"label", "line"}` (answer time, requests not answered in time, cancelled by students, cancelled by the coach, stopped by weather; the first two only when there is something to say) and `note` or `null`.
- `booking_page`: `rows` for views, bookings asked for and bookings made (`Coach::PageVisits`), each `{"label", "note": "from 52 people" or null, "line": "84", "percent"}`, where `percent` is the share of the views; empty when nobody opened the page. `note` says what isn't counted, or why there is nothing.
- `students` (`Coach::StudentMix`): `new`, `returning` (both 0 for `all`: the split isn't shown) and `packages`, `{"label", "line": "3 of 4", "note"}` or `null`. `null` when there is nothing to show.
- `weather`: what weather took by time of day, over the months the graphs draw (`Coach::WeatherHours`): `note` ("Jan 2026 to Dec 2026") and `rows` of `{"label", "note": "before 12 pm", "line": "-S$76.12" or "None", "lessons": "1 lesson", "percent"}`, beside the largest. `null` when it took nothing.
- `contacts`: the students to get in touch with now, whatever the period (`Coach::StudentsToContact`), the most urgent first: `name`, `line`, `action` (`message`: open the chat with `payer_id`; `send_package`: send `learner_id` and `payer_id` a package), `learner_id` (can be `null` for `message`) and `payer_id`.

### GET, POST /api/v1/coach/travel

The trips to lessons and what an hour earns with them (`docs/requirements.md`, "Earnings dashboard"), once a Singapore calendar month for each coach (`Coach::TravelOnce`, worked out by `Coach::Travel`). Google's terms don't allow distances to be saved, so the figures come only in the answer to the POST; the app shows them until it is closed. `period`, as for `GET /api/v1/coach/earnings`: in the query for GET, in the body for POST. The shape, with made-up figures: [`examples/coach_travel.json`](examples/coach_travel.json).

`200`, the same shape for both:

- `period`.
- `ready`: whether the coach can ask now. GET says so without asking Google.
- `line`: what to say about it ("You worked out your travel on 11 Dec. You can do it again from 1 January.", or why there is nothing to measure).
- `figures`: `null` from GET, and from POST when there is nothing to measure. Otherwise:
  - `hourly`: `with_travel` ("S$58"), `teaching` ("S$76"), and `students` and `places`, the best hour first: `{"name", "cents", "line": "S$69 an hour", "note": "5 h taught, 30 min travel"}`. `null` when Google has no route for any trip.
  - `distance`: `line` ("115 km"), `to` ("to 18 lessons this month") and `rows`, the 5 farthest students: `{"name", "metres", "line": "34 km", "note": "2 lessons, about 17 km each"}`. `null` like `hourly`.
  - `note`: which lessons are left out and why, or `null`. `credit`: the line naming Google Maps, to show under the figures.

POST refuses with `409 travel_used` (asked for already this month; the same period can be asked for again within 10 minutes), `409 travel_none_left` (the free requests for all coaches are used) and `503 travel_unavailable` (Google didn't answer). The last two don't use up the coach's month.

### GET /api/v1/coach/income_statement

A calendar year's income (`docs/requirements.md`, "Yearly income statement"), worked out by `Coach::IncomeStatement`. Query: `year` (`2026`); anything else gives this year. The shape, with made-up figures: [`examples/coach_income_statement.json`](examples/coach_income_statement.json).

`200`: `year`, `years` (those that can be picked, the newest first), `title`, `paid`, `fee` ("-S$698.40"), `received` and `note`.

### GET /api/v1/coach/income_statement/file

The same year month by month, as a file. Query: `year`, and `kind`: `pdf` (A4, one page) or `csv`. `200` with the file, named "HiCoach income statement 2026.pdf".

### GET /api/v1/coach/students_away

"Students away" (`docs/requirements.md`, "Holiday outlook"), worked out by `Coach::StudentsAway`. Query: `period`, a month (`2026-12`): this month or one of the 12 after it; anything else gives this month. Every amount is after HiCoach's fee. The shape, with made-up figures: [`examples/coach_students_away.json`](examples/coach_students_away.json).

`200`:

- `period`, `title`, `earlier`, `later`, `choices`: as for `GET /api/v1/coach/earnings`, months only.
- `summary`: the month's `label`, `line` ("-S$686.52" or "Nothing lost"), `note` ("9 lessons, 5 students") and `tone`.
- `tone`, here and below: `lost` (a student's holiday takes out a lesson), `none`, or `holiday` (nothing lost, and the coach is on holiday the whole time).
- `quietest`: the week that loses the most, of those that aren't over: `{"starts_on", "label", "line"}`, or `null`. `selected`: the Monday of the week to open on.
- `weeks`: Monday to Sunday, every week with a day of the month in it: `starts_on`, `tone`, `line` (whole dollars: "-S$305"; "None"; "Away" for `holiday`), `days` and `detail`.
- Each of `days`: `date`, `day` (its number), `this_month`, `past`, `today`, `tone`, `level` (lessons lost: 0, 1, or 2 for more), `students` (how many miss a lesson that day) and `detail`.
- `detail`: `title`, `line` ("S$381.40 less than usual"), `note` (about the coach's own holiday, or `null`); `students`, the most money first, `{"learner_id", "name", "dates", "line", "lessons"}` (`dates` is `null` once the holiday was removed); `still_on`, `{"line", "lessons"}`, what is still to come in a week (`null` for a day, and when nothing is); `take_off`, `{"label", "from", "to"}`, the dates to open "Set a holiday" with, or `null`.

### GET /api/v1/coach/schedule

The coach's Day and Week schedule. Needs the `coach` role (`403`; `404 not_found` without a coach profile).

Query: `from` and `to`, Singapore dates `YYYY-MM-DD`, both included (`to` is the whole of that day). Default: this week's Monday to four weeks on (`to` = `from` + 27 days; Sunday night Singapore time is still the old week). At most 42 days: `422 range_too_long`; a bad date or `to` before `from`: `422 invalid_date`. Example (Sat 12 Dec 2026, 8:45 am, no parameters): [`examples/coach_schedule.json`](examples/coach_schedule.json). It is exactly what the endpoint returns for the sample data, and a test checks that.

`200`:

| Field | Meaning |
|---|---|
| `from`, `to` | The range actually used, `YYYY-MM-DD` |
| `lessons` | Lesson cards for lessons that start in the range with status `confirmed`, `completed` or `waiting_for_student` (a lesson link waiting for the student; it does not block time), in start order. Cancelled and declined lessons are not listed. A confirmed lesson with a reschedule request waiting shows `reschedule` on its card |
| `group_classes` | Group class cards (above) for classes that start in the range, in start order |
| `holidays` | The coach's holidays that overlap the range, whole: `{"id", "starts_on", "ends_on"}` (`id` is what removing or changing one takes) |
| `busy` | The coach's Google Calendar busy time that overlaps the range: `{"starts_at", "ends_at"}`. Always `[]` when no calendar is connected |
| `calendar_connected` | The coach has connected a Google Calendar |
| `requests_waiting` | The number of requests, weather reports, no-show reports, lost card holds, disagreements and classes cancelled late on `/coach/requests` |

### GET /api/v1/coach/requests

Everything waiting for the coach's answer, oldest first (by when it was asked). Same errors as above. Example: [`examples/coach_requests.json`](examples/coach_requests.json).

`200` `{"requests": [...], "weather_reports": [...], "no_show_reports": [...], "lost_holds": [...], "disagreements": [...], "late_class_cancels": [...], "rain_notices": [...], "snoozed_until": null}`. `rain_notices` (11 Dec 2026) are what the app shows over any screen when it rained near a lesson's place in the last hour, the soonest lesson first; they come with this answer because the app asks for it every minute. Example of one: [`examples/rain_notice.json`](examples/rain_notice.json). `lesson_id` or `group_class_id` is set, the other null; `ask` is as on a lesson card's rain `check`, null for a class. They are not requests and are not in `requests_waiting`. `POST /api/v1/coach/rain_notices/:id/read` (no body) closes one on every device: `204`, or `404 not_found` for a notice that isn't the coach's. `weather_reports` and `no_show_reports` are below. `snoozed_until` is until when the coach has snoozed the alarm-style pop-up that shows these requests (`"2026-12-12T09:15:00+08:00"`), `null` when it isn't snoozed or the time has passed. `POST /api/v1/coach/requests/snooze` (no body) snoozes it for 30 minutes from now, on every device, and answers `200` `{"snoozed_until": "..."}`; snoozing again starts the 30 minutes afresh. Each request is:

| Field | Meaning |
|---|---|
| `id` | What the request is answered by: the lesson id (`booking`), the series id (`series`) or the reschedule request id (`reschedule`) |
| `kind` | `booking`: a lesson waiting for the coach. `series`: a repeating lesson (a series) waiting for the coach. `reschedule`: a student asking to move a lesson that is booked |
| `lesson` | A lesson card. `booking`: the lesson asked for (`status` `waiting_for_coach`). `series`: there is no lesson yet, so this is the card of the series' first lesson: `id` is the **series** id, `status` is `waiting_for_coach`, and `series` is `{"weekday", "starts_on"}`. `reschedule`: the booked lesson as it stands, with `reschedule` giving the proposed new time |
| `learner_photo_url` | The learner's photo, or `null` |
| `student_note` | What the student wrote, or `null` |
| `series` | `{"weekday": 3, "starts_on": "2026-12-16"}` for a `series` request (1 = Monday .. 7 = Sunday), else `null` |
| `change` | For a student's series change (a `reschedule` with scope `until` or `all_later`): `{"scope": "until", "until_on": "2027-01-02", "line": "From Sat 19 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am."}` (`all_later`: `until_on` `null`, line "From Sat 19 Dec, every Sun at 9:00 am."; dates are the weeks' usual dates). `null` otherwise |
| `times` | For a `reschedule` that offers several times (one lesson only; decided 7 Dec 2026), or a `booking` that does (another time for a skipped week, 9 Dec 2026), each time, earliest first: `{"starts_at", "ends_at", "label": "Sun 13 Dec, 7:00 am", "free": true, "line": null}`. A time that can't be picked any more (taken, held by a series, in a holiday, or less than an hour away) has `free` `false` and `line` "No longer free". `null` for a request with one time (its time is in `lesson.reschedule`) and for every other kind |
| `make_up_line` | For a `booking` in place of a skipped week (spec, "Picking another time for a skipped week"): "Instead of Chloe's Sat 26 Dec lesson, which was skipped." (the week's usual date). `null` for every other request |
| `class_lines` | For a `booking` or `series` that asks for a group class (spec, "A student starts a class", 11 Dec 2026), the sentences to show: the size ("Group class of up to 4 students. Once you accept, Marcus shares its link, ..."), what each student pays by class size with the distance charge in it, and what the coach earns with 1 student and with the most. Its `lesson.money` is `null`. `[]` for every other request |
| `also_requested_by` | Names of the other learners with a request waiting for a time that overlaps this one by at least a minute (a reschedule counts at its proposed new time, or any of its times when it offers several; a series request in any of its weeks, not only the first; a series change against a series request in any week it covers, against other requests at its first new time only). `[]` when none |
| `outside_hours_line` | "Outside your weekly hours" for a `booking` whose time isn't inside one block of the coach's weekly hours as they are now: a custom time (spec, "A custom time, 11 Dec 2026", 12 Dec 2026). `null` otherwise, and for every other kind |

`weather_reports` are students' weather reports waiting for the coach (10 Dec 2026), the soonest `answer_by` first; `[]` when none. They are a list of their own, so an app from before them still reads `requests`. They count in `requests_waiting`. A report on a lesson cancelled another way isn't listed. Each is answered with its lesson's id: `POST /api/v1/coach/lessons/:id/weather_report/agree` or `/decline`.

| Field | Meaning |
|---|---|
| `id` | The report's id |
| `lesson` | The lesson's card; `money` and `credit` are `null` |
| `learner_photo_url` | The learner's photo, or `null` |
| `line`, `answer_by`, `answer_by_line` | As `student_weather` on the lesson's details |

`no_show_reports` are students' reports that the coach didn't show up (10 Dec 2026), a list of its own with the same fields, its sentences as `no_show` on the lesson's details. They count in `requests_waiting` too. Each is answered with its lesson's id: `POST /api/v1/coach/lessons/:id/no_show_report/agree` or `/decline`.

`lost_holds` are lessons whose card hold was lost close to them (11 Dec 2026), for the coach to teach or call off: a list of its own with the same fields, its sentences as `lost_hold` on the lesson's details. They count in `requests_waiting` too. Each is answered with its lesson's id: `POST /api/v1/coach/lessons/:id/lost_hold/agree` or `/decline`.

`disagreements` are students' disagreements about a lesson that wait for the coach's side (11 Dec 2026), oldest first: a list of its own, each `{"id", "lesson", "learner_photo_url", "line", "text"}`. `line` says whose it is ("Lisa disagrees about this lesson. Send your side, then HiCoach decides."); `text` is what they wrote. They count in `requests_waiting`, but the app's alarm-style pop-up leaves them out: they have no deadline. Each is answered on its lesson: `POST /api/v1/coach/lessons/:id/disagreement`.

`late_class_cancels` are students who cancelled a group class late (11 Dec 2026), the soonest class first, while the coach can choose whether they still count towards its size: a list of its own, each as in a class's `late_cancels` (below) with `learner_photo_url` and `group_class` (`id`, `title`, `starts_at`, `ends_at`, `location_name`). They count in `requests_waiting`. Each is answered on its class: `POST /api/v1/coach/group_classes/:id/late_cancels/:place_id`.

### POST /api/v1/coach/bookings/:id/accept, POST /api/v1/coach/bookings/:id/decline

The coach answers a booking (a `booking` request; `:id` is its `id`). No body, except for a booking that offers several times (another time for a skipped week): accepting it sends `{"starts_at": "2026-12-28T09:00:00+08:00"}`, one of its `times`, and the lesson moves there before it is confirmed (`422` `pick_a_time` without one or with one it doesn't offer; `409` `time_not_free` for one that can't be picked any more, while the others still can). Declining needs no time. Same errors as above, `404 not_found` for a lesson that is not the signed-in coach's, and `409` `not_waiting`, `too_late`, and for accepting `time_taken`, `held_by_series`, `on_holiday` (see Errors).

- The answer deadline: a booking made at least 1 hour before its start must be answered by 1 hour before the start; one made later, by the start. At or after it the answer is refused and the timer cancels the booking.
- Accept: `409 person_switched_off` when HiCoach has switched off the account of the person who asked, or of the student; the request stays waiting and can be declined. Otherwise the lesson is `confirmed` and the student is told. Every other request waiting for a time that shares at least a minute with it is declined at once, with no penalty point: other bookings, series requests with any week at that time (the whole series request), students' reschedule requests for that new time (their lesson stays), and lesson links waiting for the student (the link closes). Each payer is told the time is gone, with the time they wanted, and is named in `declined_names` (the person told: for a child's request, the parent). A reschedule the coach proposed for that time is withdrawn too (the lesson stays); the student is told it was withdrawn, and it is not in `declined_names`. Accepting is refused only by a confirmed lesson, a series hold or a holiday; a lesson link and Google Calendar busy time do not stop it.
- Decline: the lesson is `declined` and the student is told, with the time they wanted.

`200`: the Requests screen as it now stands, plus its count and who was told the time is taken:

```json
{ "requests": [ "...as GET /api/v1/coach/requests..." ], "requests_waiting": 2, "declined_names": ["Priya Lim"] }
```

`declined_names` is `[]` for a decline.

### POST /api/v1/coach/reschedule_requests/:id/accept, POST /api/v1/coach/reschedule_requests/:id/decline

The coach answers a student's reschedule request (a `reschedule` request; `:id` is its `id`), for one lesson or a series change (`scope` `until` or `all_later`). No body, except when accepting a request that offers several times: `{"starts_at": "2026-12-16T07:00:00+08:00"}`, the time picked. Without it, or with a time the request doesn't offer, `422 pick_a_time`; a time that can't be picked any more, `409 time_not_free` (the others still can). Same errors and answer as the bookings above; `404 not_found` also for a request the coach made (the student answers those). `409 not_waiting` also when the lesson is not confirmed. The deadline is the booking rule on the new time (for a series change, the new time of its first lesson; for several times, the latest of them), and never after the lesson's current start.

- Accept: the lesson moves to the new time (`original_starts_at` keeps where it was first booked); for a lesson of a series, that week moves and the series holds the new time for it. Requests waiting for the new time are declined as above. The student is told.
- Accept a series change: as `POST /api/v1/coach/lessons/:id/reschedule_requests` describes for the student's answer; the first new time is checked as above, and `409 held_by_series` when another series has come to hold a later week's new time, or `409 held_by_class` when a weekly group class has come to have one (nothing changes).
- Decline: the lesson stays where it is. The student is told.

### POST /api/v1/coach/series/:id/accept, POST /api/v1/coach/series/:id/decline

The coach answers a series request (a `series` request; `:id` is its `id`) once, for every week. No body. Same errors as above, `404 not_found` for a series that is not the signed-in coach's (or an id that is no series), and `409` `not_waiting`, `too_late`, and for accepting `held_by_series` and `held_by_class` (see Errors). The deadline is the booking rule on the series' first lesson.

- Accept: `409 person_switched_off` as for a booking. Otherwise the series is active and holds its weekly time in every future week; its lessons for the next 4 weeks are created at once, `confirmed`. A week whose time a confirmed lesson already takes (in any week ahead) is skipped, not refused: it is not charged, the student is told and can pick another time for it, and its usual date is in `skipped_dates`. A week whose time another active series holds only for a while, because that series was moved onto it for a period or for one week (a move the other side has accepted; one still waiting holds nothing), is skipped the same way and listed in `skipped_dates` (decided 7 Dec 2026). A week in a holiday is skipped too, but is not listed. A lesson link waiting for the student never skips a week. Every other request waiting for a time that shares at least a minute with a week that still happens (not skipped, for any reason) is declined as for a booking (other bookings, other series requests with any week at that time, reschedule requests to that time, and lesson links, which close), and named in `declined_names`; one in a skipped week (a holiday) stays open. Refused only when another active series holds the time for good: the two weekly times still meet once every series is back in its weekly pattern. The student is told (notification `series_accepted`, with the first week that happens and `skipped_dates`). A request that asks for a weekly group class becomes that class instead (`GroupClasses::FromRequest`): the series is `class_made`, the class is on the schedule, and it is refused when its first week is taken (`409 time_taken`, `on_holiday`, `held_by_series` or `held_by_class`).
- Decline: the series is `declined` (no lessons are made) and the student is told, with the first time they wanted.

`200`: as the bookings above, plus `skipped_dates` (`YYYY-MM-DD`, Singapore; `[]` when none, and for a decline) and `ends_line`. `ends_line` is `null` unless the series stops where one of the coach's weekly classes starts later at its time: then the series got an end date (the week before the class's first one) and the line says so, to show as given: "Sarah's weekly lesson runs from Wed 16 Dec to Wed 3 Mar, 12 lessons. It stops there because your weekly class Evening clinic has this time from Wed 10 Mar." The student's `series_accepted` notification then also carries `last_at`, `lessons`, `class_from` and the same sentence written for them (`line`). A series with an end date has no week after it, holds no time after it, and becomes `ended` once its last lesson is over:

```json
{ "requests": [ "...as GET /api/v1/coach/requests..." ], "requests_waiting": 3, "declined_names": ["Marcus Tan"], "skipped_dates": ["2026-12-23"], "ends_line": null }
```

### GET /api/v1/coach/lessons

A list of the coach's lessons, 20 a page. Same errors as above. Example (`list=upcoming`, page 1): [`examples/coach_lessons.json`](examples/coach_lessons.json).

Query: `list` = `upcoming` (default), `completed` or `cancelled`; `page` (from 1). Any other `list`: `422 invalid_list`.

- `upcoming`: `confirmed` or `waiting_for_student` lessons that start now or later, soonest first.
- `completed`: completed lessons, latest first.
- `cancelled`: cancelled and declined lessons, latest first.

`200` `{"lessons": [lesson cards], "next_page": 2}`. `next_page` is `null` on the last page; a page past the end is an empty list.

### GET /api/v1/coach/lessons/:id

One of the coach's lessons, as the lesson details screen shows it. Same errors as above, and `404 not_found` for a lesson that is not the signed-in coach's (or an id that is no lesson). Examples (Sat 12 Dec 2026, 8:45 am): Chloe's lesson today, [`examples/coach_lesson.json`](examples/coach_lesson.json), and James Wong's late cancellation, [`examples/coach_lesson_cancelled_late.json`](examples/coach_lesson_cancelled_late.json). Each is exactly what the endpoint returns for the sample data, and a test checks that.

Every sentence (`line`, `lines`, `label`, `button`) is written by the backend; the app shows it as given.

`200`:

| Field | Meaning |
|---|---|
| `lesson` | The lesson card |
| `title` | The lesson's own title, or else "<Sport> lesson" ("Tennis lesson"); never `null` |
| `sport_name` | e.g. `Tennis` |
| `court_booker` | Who books the court: `student`, `coach`, or `null` when not set |
| `payment` | `credit_minutes` (credit used for the lesson, 60 = 1 credit), `card_cents` (what the card would be charged, at least S$1.04 when anything is due) and `line`, which follows the lesson's state. Open (waiting or confirmed): "1 h of credit reserved from Lisa's package", "S$80 on James's card", "1 h of credit reserved, S$40 on Ravi's card". Charged (completed, or a charged cancellation): "1 h of credit used from Lisa's package", "S$80 charged to James's card", "1 h of credit used, S$40 charged to Ravi's card". Not charged (a free cancellation, a declined or lapsed request): "1 h of credit back in Lisa's package", "Nothing charged to Priya's card", "1 h of credit back in Ravi's package, nothing charged to the card". Credit always reads in hours and minutes: "45 min of credit", "1 h 30 min of credit". While card payments are on, the card's part of `line` says what has really happened, with the amount really held, charged or owed: "S$80 held on James's card", "S$80 charged to James's card", "S$80 not paid yet", and "Nothing charged to James's card" for a lesson that ended with no charge; and `note` is a second sentence when there is more to say ("The card is held from Wed 16 Dec, 6 days before the lesson.", "James's bank wants James to approve the payment. If it isn't approved by Mon 14 Dec, 10:00 am, the lesson is cancelled."), else `null`. A hold placed before the payer got credit can be for more than the card now pays; `line` then names the hold in full and `note` says what is taken from it: "30 min of credit reserved, S$80 held on Lisa's card" with "S$40 of it is charged when the lesson ends. The rest goes back to Lisa's card." (spec, "Charging and credits", 6: credit that arrives is reserved at once for the lessons already booked, so `credit_minutes`, `card_cents` and `line` of a booked lesson can change without anyone touching the lesson). `note` is always `null` while payments are off. `credit_left` says what the payer can still book with, with this coach in this sport: "Lisa has 2 h 30 min of tennis credit left, expires 30 Nov 2027" (the year is named when it isn't this year; "Lisa has 2 h 30 min of tennis credit left, 1 h expires 31 Dec" when only part of it expires first), or `null` with none. `null` when nothing is paid |
| `surcharge` | The lesson's distance charge, or `null` when it has none: `cents`; `line`, "S$30 · 5 km or more from where your trips start"; and `note`, what happens to it when no trip is made: "It isn't charged if the lesson is cancelled." or "It is still charged if the student cancels late or the lesson is cancelled for bad weather." `payment`'s card amount includes it |
| `notes` | `private` (only the coach sees it), `for_student` (the coach's note the student sees), `from_student` (the student's note); each `null` when empty. A lesson still to come with no `private` or `for_student` note of its own carries the one from the student's previous lesson (the latest earlier booked lesson with the same student and sport whose note was written); `private_from` and `for_student_from` then hold that lesson's day (`"Sat 5 Dec"`) and the app labels the note "Your previous note" or "Previous note for Marcus"; they are `null` when the note is the lesson's own. A note sent empty to `PATCH` stays empty: the previous note doesn't come back |
| `original_starts_at` | Where the lesson was first booked, when it has moved; else `null` |
| `series` | `null` for a one-off lesson, and for a lesson of a series that is no longer active (ended by "This and all future lessons" from a later lesson). Otherwise `id` (the series id, which "Skip a week" posts to), `weekday` (1 = Monday .. 7 = Sunday), `start_time` (the series' usual time, `HH:MM`, Singapore), `repeats_line` ("Chloe's lesson repeats every Sat at 11:00 am. This one is Sat 12 Dec."; a series with an end date: "... every Sat at 11:00 am until Sat 27 Feb. This one is Sat 12 Dec.") and `until_choices`: the series' next 26 usual dates after this lesson's, the dates a "From this lesson until…" change can end on, each `{"date": "2026-12-19", "label": "Sat 19 Dec", "caption": "After it, Chloe's lessons go back to Saturdays at 11:00 am."}` (the caption names the week after it as the series has it now), and `skip_choices`: up to 12 weeks the coach can skip, each `{"date": "2026-12-19", "label": "Sat 19 Dec"}` (the week's usual date, as `POST /api/v1/coach/series/:id/skipped_weeks` takes it), this lesson's own week first when it can still be skipped, then the later weeks that can (not started, not skipped already, lesson not cancelled: the same checks as that endpoint) |
| `reschedule` | The latest reschedule request on the lesson, whatever its status, or `null`: `id`, `requested_by` (`coach` or `student`), `new_starts_at`, `new_ends_at`, `scope` (`this_lesson`, `until`, `all_later`), `until_on` (`YYYY-MM-DD` for `until`, else `null`), `skipped_dates` (the usual dates of the series weeks the change skips, `YYYY-MM-DD`), `status` (`waiting`, `accepted`, `declined`, `lapsed`), `answered_at` (or `null`) and `lines`: what the request covers ("This lesson only.", "The series stays on Saturdays." for one lesson of a series, naming the period's day during a period; "These weeks: Sat 12 Dec – Sat 2 Jan.", from the lesson's usual date; "This and all future lessons."; then "Skipped: Sat 26 Dec." when weeks are skipped, including weeks taken after sending, once accepted). While the coach's own request waits for the student, two more lines follow (the Reschedule-sent board): "Sat 12 Dec, 11:00 am stands until Lisa answers." (a series change: "Chloe's lessons stay on Saturdays at 11:00 am until Lisa answers.") and "If Lisa declines or doesn't answer in time, the lesson goes ahead as booked. If Lisa accepts, the reserved credit moves with it." ("…the card hold moves with it." for a card lesson, "…the reserved credit and the card hold move with it." for both). Otherwise `[]` for a one-off lesson |
| `cancellation` | `null` unless the lesson is cancelled. `reason` (a cancellation reason, e.g. `student`, `coach`, `weather`), `note` (words the coach typed when cancelling, else `null`), `detail` and `detail_label` (why, as the coach picked it, such as `unwell` and "Sick"; else `null`), `cancelled_at`, `cancelled_by` (`student`, `coach`, or `null` when nobody did, e.g. a request nobody answered, or the reason `account_switched_off`), `reason_line` (when the coach cancelled because the student asked or for their own reason, whose cancellation it counts as: "Lisa asked to cancel: Feeling unwell. Counts as Lisa's late cancellation.", "Your reason: Sick. Lisa isn't charged."; for the reason `account_switched_off`, always "HiCoach cancelled this lesson. Nothing is charged.", which never says whose account was switched off; else `null`), `inside_window`, `window_hours` (the lesson's cancellation window), `charged_line` (the charged `payment.line`, e.g. "S$80 charged to James's card"; `null` when not charged), `waived_minutes`, `waived_at` (`null` until a waiver), `waived_line` ("Waived Sat 12 Dec: James gets 35 min of credit back."; `null` until a waiver) and `waiver` |
| `cancellation.waiver` | `null` unless the coach can give credit back now (a charged cancellation with something left to give, until 2 weeks after the lesson's end). `max_minutes`, `of_line` ("of 1 h", under the stepper), `current_minutes` (the amount already given, or `null`) and `options`, one per 5-minute step up to `max_minutes`: `{"minutes": 35, "label": "35 min", "button": "Give back 35 min", "lines": ["James gets 35 min of credit back with you.", "Your earnings for this lesson don't change."]}`. The whole lesson of a cancellation the student asked for reads as drawn: button "Waive late cancellation", "James gets this lesson back as 1 h of credit with you." |
| `weather` | `null` until the coach reports weather for the lesson. Then `stopped_at`, `played_minutes`, `unplayed_minutes`, `line` ("Weather stopped play at 9:20 am: 30 min played. Marcus gets 30 min of credit back."; "…: nothing played. Marcus gets 1 h of credit back."), `waived_minutes`, `waived_at` (`null` until a waiver), `waived_line` ("Waived Sat 12 Dec: Marcus gets 30 min of credit back."; `null` until a waiver) and `waiver`, shaped as `cancellation.waiver`, `null` unless the coach can give credit back now (something played, until 2 weeks after the lesson's end); its `max_minutes` is the time played, and the amount that gives the whole lesson back reads "Marcus gets the whole lesson back as credit with you." The lesson stays `confirmed` |
| `student_weather` | `null` unless a student's weather report waits for the coach's answer (spec, 10 Dec 2026); also `null` once the lesson is cancelled another way. Then `stopped_at` (`null` for a report made before the lesson started, which asks for a weather cancellation), `reported_by` (the name of whoever reported), `answer_by` (an hour after the lesson's end; unanswered by then, it is accepted), `line` ("Lisa reported that weather stopped play at 11:20 am: 30 min played. If you agree, Lisa gets 30 min of credit back."; before the start: "Lisa asks you to cancel for the weather. If you agree, the lesson is cancelled and Lisa gets 1 h of credit back, as when you cancel for weather.") and `answer_by_line` ("Answer by 1:00 pm. If you don't, it is accepted.") |
| `no_show` | `null` unless a student's report that the coach didn't show up waits for the coach's answer (spec, 10 Dec 2026). Then `reported_at`, `reported_by` (a name), `answer_by` (the midnight that ends the lesson's day, or an hour after the lesson's end when that is later; unanswered by then, the lesson is cancelled and nothing is charged), `line` ("Lisa reported at 11:12 am that you didn't show up. If you agree, the lesson is cancelled and Lisa isn't charged. You get no penalty point.") and `answer_by_line` ("Answer by midnight. If you don't, the lesson is cancelled and you aren't paid."). At most one of `student_weather` and `no_show` is set |
| `lost_hold` | `null` unless the lesson lost its card hold after its deadline (normally 24 hours before it starts), it couldn't be held again, and the coach hasn't chosen yet (spec, "A hold lost close to the lesson", 11 Dec 2026). Then `answer_by` (the lesson's start; unanswered by then, the lesson stays on), `line` ("Lisa's card can't be held for this lesson any more (S$80). If you teach it, the card is tried again at the end, and you're paid once the money arrives. If you call it off, Lisa isn't charged and you get no penalty point.") and `answer_by_line` ("Answer by Sat 12 Dec, 11:00 am. If you don't, the lesson stays on.") |
| `disagreement` | `null` unless one side disagrees about the lesson (spec, "Weather reports, coach no-show and contests", 11 Dec 2026). Then `title`, `line` (where it stands) and `messages`, oldest first: each `{"label": "Lisa wrote", "text": "...", "files": [{"id", "label"}]}`, HiCoach's decision last. Shown as given. `files` are the photos and PDFs that side sent ("Photo 1", "court-booking.pdf"). `add_files` is `null` unless the coach can add files to what they have sent: then `label` (its button), `line`, `left` (how many more) and `max_bytes` |
| `disagree` | `null` unless the coach can disagree, or answer the student who did. Then the form to show: `label` (its button, "Disagree" or "Send your side"), `title`, `lines`, `field` (the text box's label), `max_length` and `files`, shaped as `add_files` above |
| `refund` | The credit the coach can give back, or gave back, for a lesson that was taught ("Coach-issued credit refunds"). `null` for a lesson that has not ended, a free one, one with no payer, one whose card payment is still owed, one with a `cancellation` or a `weather` report (those give credit back through their own `waiver`), and once 2 weeks have passed since its end with nothing given. A lesson past its end counts as taught while it is still `confirmed` (it has not been charged yet, or payments are off). Then `waived_minutes`, `waived_at`, `waived_line` ("Given back Sat 12 Dec: Alex gets 30 min of credit."; all `null` until something is given) and `waiver`, shaped as `cancellation.waiver`, `null` once the 2 weeks are over: its `max_minutes` is the lesson's length, and the amount that gives the whole lesson back reads "Alex gets the whole lesson back as credit with you." |
| `cancel` | `null` unless the lesson can be cancelled now (confirmed or waiting for the student, not started). `withdraw`: `true` for a lesson link the student has not accepted, which is taken back with no reason, no charge and no penalty point. `reasons`: the reasons the cancel sheet offers, in its order, for each scope the lesson has: `{"this_lesson": ["weather", "student_asked", "other"], "all_later": ["student_asked", "other"]}` (`all_later` only for a lesson of an active series). `weather` is offered for one lesson only, and only from 2 hours before it starts; a link being withdrawn has `[]` |
| `link` | `null` unless the lesson is a lesson link waiting for the student. Then how to share it again (as `POST /api/v1/coach/lesson_links` answers: `url`, `shown`, `code`, `heading`, `message`), `waiting_line` ("Waiting for Lisa Moh to confirm"; "Waiting for the new student to confirm" for a new student) and `lines`: "Other students can still book this time until Lisa confirms." and "If Lisa hasn't confirmed by the end of the lesson, 9:00 am on Wed 16 Dec, the link closes." |
| `edit` | `null` unless the coach can change the lesson's title, notes, place and who books the court now (confirmed or a link waiting for the student, not ended). Then `scopes`: `["this_lesson", "all_later"]` for a lesson of an active series, else `["this_lesson"]` |
| `actions` | What the coach can do, in this order: `reschedule` (confirmed, not started, no reschedule request waiting, and no series change waiting whose weeks include this lesson), `message` (confirmed), `report_weather` (confirmed, not ended, no weather report yet, and no student's report waiting), `agree_weather` and `decline_weather` (`student_weather` is not `null`), `agree_no_show` and `decline_no_show` (`no_show` is not `null`), `cancel` (confirmed or waiting for the student, not started), `waive` (`cancellation.waiver`, `weather.waiver` or `refund.waiver` is not `null`), `skip_week` (the series is active and `series.skip_choices` is not empty), `student_holiday` (confirmed, not started: a holiday for this student, `POST /api/v1/coach/student_holidays` with `learner.id`) |
| `learner` | Who the lesson is for: `{"id", "name"}`; `id` is what `/api/v1/coach/student_holidays` takes as `learner_id` |
| `calendar_file_url` | "Add to calendar": a link to the lesson's calendar file (iCalendar, `text/calendar`), which Apple's Calendar, Outlook and Google Calendar open; on an iPhone Safari offers to add it. Sent for a confirmed lesson that hasn't ended while HiCoach doesn't keep the coach's Google Calendar up to date (none connected, Google stopped HiCoach's access, or Google Calendar off on the server); else `null`. The link (`/calendar/lesson?t=…`) names nothing, needs no sign-in, and works for a day; after that, or once the lesson is no longer confirmed, it is `404`. The event reads as the HiCoach calendar's would: "[HiCoach] Tennis Lesson with Marcus", the place, and the link back to the lesson. The examples show `null`: the link is signed and dated, so it differs every time |

### GET /api/v1/coach/lessons/:id/reschedule_options

The reschedule picker for one of the coach's lessons. Query: `from` (a Singapore date `YYYY-MM-DD`, default today), `scope` (`this_lesson`, the default; `until` with `until_on`, one of `series.until_choices`; or `all_later`) and `until_on`. The picker offers every date from today to 33 days ahead (the last day of the page that starts 27 days ahead); `from` may be any of them, and a page never runs past the last one, so a later `from` gives the last seven days (it starts at most 27 days ahead). Following `next_free_date` or a day's `next_free.date` is therefore never refused. Same errors as above, `404 not_found` for a lesson that is not the signed-in coach's (or an id that is no lesson), `409 not_reschedulable`, `409 reschedule_waiting`, `422 invalid_date` (not a date, or not an offered date) and `422 invalid_scope` (see Errors). Example (Sat 12 Dec 2026, 8:45 am, Chloe's lesson, `from=2026-12-13`): [`examples/coach_reschedule_options.json`](examples/coach_reschedule_options.json), exactly what the endpoint returns for the sample data, and a test checks that.

Every sentence (`*_line`, `line`, `button`) is written by the backend; the app shows it as given.

`200`:

| Field | Meaning |
|---|---|
| `lesson` | The lesson card of the lesson being moved |
| `scope` | `this_lesson` |
| `scope_line` | For a lesson of a series, "The series stays on Saturdays at 11:00 am." (the series' usual day and time); `null` for a one-off lesson |
| `pending_line` | Under the picker: "Lisa gets the new time to accept. Until Lisa accepts, Chloe's lesson stays at Sat 12 Dec, 11:00 am." ("…Until Priya accepts, the lesson stays at…" when the learner pays) |
| `length_line` | The lesson's length for the day heading ("Sun 13 Dec · 1-hour lessons"): "1-hour lessons", "90-minute lessons", "2-hour lessons" (whole hours in hours, otherwise minutes) |
| `days` | Seven days: `date`, `day_off` (no weekly hours that weekday), `hours` (the weekly hours that day, `{"starts_at", "ends_at"}`), `hours_line` ("Your Sunday hours: 7:00 am – 11:00 am"; two blocks "… 7:00 am – 10:00 am and 5:00 pm – 9:00 pm"; `null` on a day off), `slots`, `no_free_line` ("No free times on Sun 13 Dec." for a day with hours and no free slot, else `null`) and `next_free` (on such a day, the next offered date with a free slot, `{"date", "button": "Next free day: Mon 14 Dec"}`, or `null`) |
| `days[].slots` | `{"starts_at", "ends_at", "state", "learner_name", "line", "button"}`: every slot that starts on the hour inside one block of hours, is as long as the lesson and has not started. `state`: `free`; `lesson` (a confirmed lesson or a lesson link waiting for the student); `series` (a time an active series holds beyond its created lessons); `busy` (Google Calendar busy time, while a calendar is connected); `holiday`; `current` (the lesson being moved, at its exact current time; every other slot ignores it, as its time is free once it moves). `learner_name` names the learner of a `lesson`, `series` or `current` slot. `line` is what takes the slot, shown under it: the learner for a `lesson` ("Priya Lim"), "Ravi Nair's series" for a `series`, else `null`. `button` is the primary button for a `free` slot ("Send Sun 13 Dec, 9:00 am to Lisa"), else `null`. A request waiting for the coach takes no slot. Only `free` slots can be sent |
| `next_free_date` | When none of the seven days has a free slot, the first later offered date that has one, else `null` |

A series change (`scope` `until` or `all_later`, decided 6 Dec 2026) changes this lesson and the series' later weeks: to `until_on` (then back to the usual time), or for good. Each later week moves by the same amount from its usual time as this lesson does from its own. Example (Sat 12 Dec 2026, 8:45 am, Chloe's lesson, `scope=until`, `until_on=2027-01-02`, `from=2026-12-13`, with a confirmed lesson of Marcus Tan's on Sun 20 Dec 9:00 am): [`examples/coach_series_change_options.json`](examples/coach_series_change_options.json), exactly what the endpoint returns, and a test checks that. Differences from `this_lesson`:

- `scope_line`: "From Sat 12 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am." (`until`; the dates are the weeks' usual dates) or "This and all future lessons." (`all_later`).
- The series' held time and its lessons that move with the change (for `all_later` every later one still following the pattern; for `until` those up to `until_on`) don't take a slot; its other lessons do (a week moved on its own, or the first week after `until_on`). This lesson is `current` at its own time.
- The days are those within 6 days of this lesson's usual date (and from today to 33 days ahead), as a change moves each week by less than a week: the page starts at `from` (default the first of them) and stops at the last, so it can be shorter than seven days. Any other `from` is `422 invalid_date`.
- `409 reschedule_waiting` ("A change to Chloe's series is already waiting for an answer.") while a series change waits on any lesson of the series.
- A free slot whose new time another active series holds in a later week the change covers (beyond its created lessons) reads `series`, named, and can't be sent.
- Every slot has `taken_weeks` (`[]` unless free): the later weeks whose new time is taken (by a confirmed lesson, a lesson link, a group class with a student in it, a holiday or Google Calendar busy time), `{"date": "2026-12-19", "line": "Sun 20 Dec is taken"}`, `date` being the week's usual date and the line naming the date at the new time. They don't stop the change: each is skipped unless another time is picked for it (`week_options`). A slot whose new time a weekly group class has in any later week the change covers is not offered at all: it is a `lesson` slot named after the class. For `all_later` the weeks are checked up to the last thing in the coach's diary or the series' last created lesson. For `until`, the series' first week after `until_on` (which keeps its time) takes the new time too.
- Every slot has `scope_line`: for `all_later`, on a free slot, "From Sat 12 Dec, every Sun at 9:00 am." (the line to show once that slot is chosen); else `null`.

### GET /api/v1/coach/lessons/:id/week_options

Another time for one later week of a series change. Query: `scope` (`until` with `until_on`, or `all_later`), `date` (the week's usual date) and `starts_at` (the new time chosen for the lesson, ISO 8601, which sets the week's new time). Same errors as above, `404 not_found` for a lesson that is not the signed-in coach's, `400 bad_request` without `date` or `starts_at`, `409 not_reschedulable`, `409 reschedule_waiting`, `422 invalid_scope` (not a series lesson, or `scope` isn't `until` or `all_later`), `422 invalid_date` (`until_on` as for the picker, or not a week the change covers: a later week of the series up to `until_on`, not skipped or moved on its own, whose lesson is still open) and `422 slot_not_offered` (`starts_at` can't be read, or is a week or more from the lesson's usual time).

`200` `{"date": "2026-12-19", "title": "Another time for Sun 20 Dec", "suggestions": [{"starts_at", "ends_at", "label": "Sun 20 Dec, 8:00 am"}], "days": [...]}`: `suggestions` are the nearest free times on the day of the week's new time, then that clock time on the other days, all inside the Monday-to-Sunday week holding the new time; `days` are that week's seven days (`date`, `day_off`, `hours`, `hours_line`, `slots` with `line`, `no_free_line`, as the picker), where any free slot can be picked too. The series' held time and its lessons that move with the change (as the picker) take nothing.

### POST /api/v1/coach/lessons/:id/reschedule_requests

The coach proposes a new time for one of their lessons, or a series change from it. Body: `{"starts_at": "2026-12-13T09:00:00+08:00", "scope": "this_lesson"}`; a series change also sends `until_on` (for `until`) and `weeks`, one entry per taken week the coach decided on, `[{"date": "2026-12-19", "choice": "move", "starts_at": "2026-12-19T17:00:00+08:00"}]` (`choice` `skip` or `move`; a taken week left out is skipped; a week that isn't taken may be given another time too). To offer several times for this lesson only (decided 7 Dec 2026), send `"times": ["2026-12-13T09:00:00+08:00", "2026-12-16T07:00:00+08:00"]` instead of `starts_at`; each must be a free time the picker offers, each once (`422 slot_not_offered`), and a series change with more than one is `422 one_time_for_series`. The student picks one; while they choose, `reschedule.new_starts_at` is the earliest, `reschedule.times` lists them all (`{"starts_at", "ends_at", "label"}`; `null` for one time), and the lines say "Lisa picks one of the 2 times you offered." Same errors as above, `404 not_found` for a lesson that is not the signed-in coach's, `400 bad_request` without `starts_at`, `409 not_reschedulable`, `409 reschedule_waiting`, `422 slot_not_offered`, `422 invalid_scope` and `422 invalid_date` (see Errors).

The request waits for the student (payer), who is told (notification `reschedule_proposed`, with the new time). The lesson keeps its time until the student accepts; if the student declines, or doesn't answer by the deadline (the booking rule on the new time, and never after the lesson's current start), the lesson goes ahead as booked. Answer `201`: the lesson details as `GET /api/v1/coach/lessons/:id`, with `reschedule` showing the request (`requested_by` `coach`, `status` `waiting`, the Reschedule-sent `lines`, and for a series change `skipped_dates`, the weeks to be skipped).

When the student accepts a series change: this lesson moves to the new time and each later week it covers moves to its own new time (a week moved on its own before, skipped, or whose lesson is no longer open is left alone); after `until_on` the series goes back to its time before the change, and during it the series holds only the new time. A week given another time moves there; a week to skip is skipped (not charged, the student told, notification `week_skipped`). A week taken at its new time since the change was sent, or whose other time was taken since, is skipped too and named in `skipped_dates` (decided 6 Dec 2026). Requests waiting for any of the new times are declined, as when accepting a booking. Refused with `409 held_by_series`, changing nothing, when another series has come to hold a later week's new time. The coach is told (`reschedule_accepted`, with `skipped_dates`).

### GET /api/v1/coach/lessons/:id/cancellation_preview

What the cancel sheet shows before the coach cancels. Query: `reason` = one of the lesson's `cancel.reasons` for the scope (`weather`, `student_asked` (the student asked to cancel) or `other`; none for a lesson link being withdrawn, where it is ignored); `scope` = `this_lesson` (default) or `all_later` (this and all future lessons of the lesson's series). Same errors as above, `404 not_found` for a lesson that is not the signed-in coach's, `409 not_cancellable`, `422 invalid_reason` (also when `reason` is missing) and `422 invalid_scope` (see Errors). Changes nothing.

Answer `200` `{"reason", "scope", "lessons_count", "note_needed", "outcome": [...]}`: `reason` is `null` for a link being withdrawn; `note_needed` is always `false` (since 9 Dec 2026 no reason needs typed words); `lessons_count` is how many lessons would be cancelled (for `all_later`, this lesson and every later week's lesson already created and not started; weeks not created yet are simply never created), and `outcome` the "What happens" sentences, shown as given: what the payer is charged or gets back, the penalty point line, and which Google Calendars the lesson leaves (only for people who have connected one). For `all_later` they are summed: "3 lessons are cancelled. Lisa isn't charged; 3 h of credit goes back to Lisa's credits.", "You get 1 penalty point, for the lesson less than 24 hours away.", "The lessons leave your Google Calendar and Lisa's." When the student asked and only some lessons are inside the window: "3 lessons are cancelled. Lisa's 1 h of credit for the lesson is used: the Sat 12 Dec lesson is inside your 24-hour cancellation window. You can waive some or all of that lesson afterwards. The other 2 lessons aren't charged; 2 h of credit goes back to Lisa's credits." Example (Sat 12 Dec 2026, 8:45 am, Priya's Sun 13 Dec lesson, `reason=other`): [`examples/coach_cancellation_preview.json`](examples/coach_cancellation_preview.json), exactly what the endpoint returns, and a test checks that.

### POST /api/v1/coach/lessons/:id/cancellation

The coach cancels. Body: `{"reason": "other", "scope": "this_lesson", "detail": "unwell"}` (as the preview; `scope` defaults to `this_lesson`). The app shows `student_asked` as "The student asked to cancel" and `other` as "I'm not able to make it". `detail`, optional, for `student_asked` and `other` only, is why: `cant_make_it`, `family_emergency` or `unwell` (shown for `student_asked` as "Can't make it anymore", "Family emergency", "Feeling unwell", and for `other` as "No longer able to make it", "Family emergency", "Sick"); any other value is `422 invalid_reason`, and it is ignored for `weather`. `note`, optional, is typed words for those two reasons (up to 300 characters). The student and HiCoach see both. The lesson's `cancellation` then has `detail` and `detail_label` (the words above, or `null`), and the payer's `lesson_cancelled_by_coach` notification has `detail`. A lesson link the student has not accepted needs no `reason`. Same errors as the preview, and `422 reason_needed`; a second call gets `409 not_cancellable` and changes nothing.

Each lesson cancelled records the decision (the payments and credits slices carry it out): `other` is cancelled free (hold released, reserved credit back) with a penalty point when the lesson is less than 24 hours away; `weather` (one lesson only, from 2 hours before it starts) charges the lesson and gives its length back as credit; `student_asked` follows the student cancellation rules (decided 7 Dec 2026: before the coach's window it is free, the hold released and reserved credit back, with no new credit and nothing to waive; inside the window it is charged and the coach can waive afterwards). A lesson whose price is S$0 is never charged, gets no credit back and has nothing to waive. A lesson link the student has not accepted is withdrawn: no charge and no penalty point, however close. Weather and `student_asked` never give a penalty point. A reschedule request waiting on a cancelled lesson lapses. The payer is told once (notification `lesson_cancelled_by_coach`, with `reason`, `starts_at`, `ends_at`, `scope`, `lessons` (the start and end of every lesson cancelled: one, or for `all_later` all of them), `note` when the coach typed one, and `link_withdrawn: true` for a link taken back). Cancelling one lesson of a series frees that week's time; the series goes on. `all_later` ends the series: it holds no more time and no more weeks are created, and a series change still waiting on an earlier lesson whose weeks include this one lapses. Once a series has ended, its lessons' details show `series: null` and only `this_lesson` reschedules are offered; a series change answered after that lapses and the answer gets `409 not_waiting`. Answer `200`: the lesson details as `GET /api/v1/coach/lessons/:id`, now with `cancellation` (`cancelled_by` `coach`).

### GET /api/v1/coach/lessons/:id/weather_options

The Report-weather sheet for one of the coach's lessons: the times play could have stopped at. Errors: `404 not_found` for a lesson that is not the signed-in coach's (or an id that is no lesson), `409 not_reportable` (see Errors). Changes nothing.

`200`: `lesson` (the lesson card), `step_line` ("Time played rounds up to the next 15 minutes."; 15 until the coach setting exists), `before_start` and `stop_times`. `stop_times` has one entry for every 5 minutes from the lesson's start to the earlier of now and its end, keeping only times that leave credit to give back: `stopped_at`, `label` ("9:20 am"), `played_minutes` (the time since the start, rounded up to the step, never more than the lesson's length), `unplayed_minutes`, `button` ("Report weather at 9:20 am") and `lines`: what happens ("30 min played. Marcus gets 30 min of credit to book with you again." or "Nothing played. Marcus gets 1 h of credit to book with you again."; "Marcus's card is charged in full." or, for a lesson paid with credits, "The lesson's credit is used." (part credit and part card: "The lesson's credit is used and Marcus's card is charged in full."); "Your earnings for this lesson don't change."). A lesson whose price is S$0 gives no credit back: "30 min played. The lesson is free, so no credit comes back." and "Marcus isn't charged." Before the start `stop_times` is `[]` and `before_start` is `{"line": "The lesson hasn't started. If weather stops it before then, cancel it for weather.", "button": "Cancel for weather"}` (cancel with `reason` `weather`) within 2 hours of the start, and `{"line": "The lesson hasn't started. You can cancel it for weather from 2 hours before it starts.", "button": null}` earlier than that (no button to show); otherwise `before_start` is `null`. Example (Sat 12 Dec 2026, 9:25 am, Marcus's 9:00 am lesson, S$80 on his card): [`examples/coach_weather_options.json`](examples/coach_weather_options.json), exactly what the endpoint returns, and a test checks that.

### POST /api/v1/coach/lessons/:id/weather_report

The coach reports that weather stopped the lesson. Body: `{"stopped_at": "2026-12-12T09:20:00+08:00"}`, one of the `stopped_at` values `weather_options` offers. Errors: `404 not_found` for a lesson that is not the signed-in coach's, `400 bad_request` without `stopped_at`, `409 not_reportable` (a second call gets this and changes nothing), `422 invalid_time` (see Errors).

Records the report (the step used, the minutes played and not played) inside the coach's write lock. The lesson stays `confirmed`: the card is still charged in full at its end and the student gets credit for the time not played (the payments and credits slices carry that out); no penalty point and no calendar change. The payer is told (notification `weather_reported`, with `stopped_at`, `played_minutes` and `unplayed_minutes`). Answer `201`: the lesson details as `GET /api/v1/coach/lessons/:id`, now with `weather`.

### POST /api/v1/coach/lessons/:id/weather_report/agree and /decline

The coach answers a student's weather report (`student_weather`; spec, "Weather reports, coach no-show and contests", 10 Dec 2026). No body. Agreed before the lesson starts, a report made before the start cancels the lesson for weather, as `POST …/cancellation` with `weather` does. Otherwise agreeing records the lesson's `weather`, at the time the student picked, or at the start for a report made before it (the whole lesson comes back). Declined, nothing changes: the lesson is charged in full. A lesson cancelled another way while the report waited is left as it is. The student, or both parents of a child, are told (`weather_report_accepted` or `weather_report_declined`). A report still waiting an hour after the lesson's end is accepted, with `answered: false`. Answer `200`: the lesson details as `GET /api/v1/coach/lessons/:id`. Errors: `404 not_found` for a lesson that is not the signed-in coach's, `409 not_waiting` (see Errors).

### POST /api/v1/coach/lessons/:id/no_show_report/agree and /decline

The coach answers a student's report that they didn't show up (`no_show`; spec, "Weather reports, coach no-show and contests", 10 Dec 2026). No body. Agreed, the lesson is cancelled with the reason `coach_no_show` and `cancelled_by` `student`: the card isn't charged, reserved credit goes back, and there is no penalty point. Declined, the coach was there: the lesson stays and is charged in full at its end. Until the report is settled the lesson isn't charged. The student, or both parents of a child, are told (`no_show_accepted` or `no_show_declined`). A report still waiting at `answer_by` is accepted, with `answered: false`, and the coach is told as well. Answer `200`: the lesson details as `GET /api/v1/coach/lessons/:id`. Errors: `404 not_found` for a lesson that is not the signed-in coach's, `409 not_waiting` (see Errors).

### POST /api/v1/coach/lessons/:id/lost_hold/agree and /decline

The coach chooses what happens to a lesson whose card hold was lost close to it (`lost_hold`; spec, "A hold lost close to the lesson", 11 Dec 2026). No body. Agree: the coach teaches it, the lesson stays, and the card is tried again at its end; if that fails the lesson is unpaid. Decline: the coach calls it off. The lesson is cancelled with the reason `failed_hold` and `cancelled_by` `coach`, nothing is charged, there is no penalty point, and it counts towards the 3 failed holds that end a series; the payer is told (`lesson_hold_failed`). Answer `200`: the lesson details as `GET /api/v1/coach/lessons/:id`. Errors: `404 not_found` for a lesson that is not the signed-in coach's, `409 not_waiting` once answered, held again or started.

### POST /api/v1/coach/lessons/:id/disagreement

The coach disagrees about a lesson, or answers the student who did (`disagree` on the lesson details; spec, "Weather reports, coach no-show and contests", 11 Dec 2026). Body: `{"text": "We finished at 12."}`, up to 1,000 characters. The first side to write opens the disagreement and the other side's words are the reply, so the same call does both. Either side can open one until 48 hours after the lesson's end; the reply has no deadline but HiCoach's decision. While HiCoach hasn't decided, the coach's earnings from the lesson stay pending. Answers `200` with the lesson details. `409 cant_disagree`, `422 disagree_text`.

`file_ids` is optional: the photos and PDFs uploaded for it, below. When one can't be taken nothing is sent.

### Photos and PDFs on a disagreement: POST, PUT and GET /api/v1/coach/lessons/:id/disagreement/files

Files that show what happened (spec, 11 Dec 2026): JPG, PNG or PDF, up to 10 MB each and 5 from each side. The student and HiCoach's staff can open them. Send a photo without its location data (the app makes it again as a JPG).

- POST `files` `{"name": "court-booking.pdf", "content_type": "application/pdf", "byte_size": 204800}`: `201` `{"id", "upload_url", "headers", "expires_at"}`. PUT the file's bytes to `upload_url` with exactly those `headers` within 15 minutes, without the sign-in token. Then name the `id` in `file_ids`. An upload never named is deleted after a day.
- PUT `files` `{"file_ids": ["..."]}`: adds them to the words the coach has sent, until HiCoach decides. The student is told. `200` with the lesson details.
- GET `files/:file_id`: `200` `{"url": "..."}`, a link that shows the file for 5 minutes. Ask for it when the file is tapped. `404 not_found` for a file not sent on this lesson.

Errors: `409 cant_add_files`, `409 media_missing`, `422 file_type`, `422 file_size`, `422 file_count`, `503 media_unavailable`.

### POST /api/v1/coach/lessons/:id/waiver

The coach gives credit back on a charged cancellation (a late cancellation, or one the student asked for), on a weather report or on a lesson that was taught (`refund` in the lesson details), or changes what was given. Body: `{"minutes": 35}`, the new total given back on top of what the rules give: one of the `waiver.options` of the lesson details. The first waiver, waiving again and changing the amount up or down are the same call, until 2 weeks after the lesson's end. Errors: `404 not_found` for a lesson that is not the signed-in coach's, `400 bad_request` without `minutes`, `409 not_waivable`, `422 invalid_amount` (a `minutes` that is not a whole number counts as that too; see Errors).

Records the amount, when and by whom inside the coach's write lock; the coach's earnings do not change. The payer is told (notification `cancellation_waived`, `weather_waived` or, for a lesson that was taught, `lesson_credit_given`, with `minutes` and `previous_minutes`, `null` for the first waiver). For a taught lesson the credit is its own batch (source `refund`) that follows the amount. Sending the amount already given answers `200` and changes nothing and tells no one. Answer `200`: the lesson details as `GET /api/v1/coach/lessons/:id`, now with `waived_minutes`, `waived_at` and `waived_line` ("Waived Sat 12 Dec: James gets 35 min of credit back.", the date of the latest change) on `cancellation`, `weather` or `refund`; the `waiver` stepper stays, with `current_minutes` and a `button` of "Change to 50 min" on every option except the current one, whose `button` is `null`.

### POST /api/v1/coach/series/:id/skipped_weeks

The coach skips future weeks of an active series, whether their lessons are created yet or not. Send `{"dates": ["2027-01-18", "2027-01-25"]}`: the weeks' usual dates (the series' own weekday, Singapore time, before any change of time for a period), any number up to 52; `{"date": "2027-01-18"}` still skips one. Every week is checked before any is skipped: if one can't be, none is. Same errors as above, `404 not_found` for a series that is not the signed-in coach's (or an id that is no series), `400 bad_request` without `date` or `dates` (or with `dates` not a list of dates), `409 not_skippable` and `422 invalid_date` (see Errors).

A created lesson is cancelled (reason `week_skipped`: not charged, reserved credit back), with a penalty point when it is less than 24 hours away; a week not created yet is never created, and its time is no longer held. The payer is told (notification `week_skipped`, with the week's time) and can pick another time for that week. Answer `201`, `dates` (the skipped weeks' usual dates, earliest first), `date` (the first of them) and `line`, which names each lesson by the date it falls on ("Ravi Nair's Mon 18 Jan and Mon 25 Jan lessons are skipped. Ravi Nair is told and can pick another time for each of those weeks."). Example (Sat 12 Dec 2026, 8:45 am, Ravi Nair's Mon 18 Jan week): [`examples/coach_series_week_skipped.json`](examples/coach_series_week_skipped.json), exactly what the endpoint returns, and a test checks that.

### GET /api/v1/coach/holidays/preview

The Holiday-review screen: what a holiday for whole Singapore days would do, before it is set. Query: `starts_on` and `ends_on`, `YYYY-MM-DD`, both days included. Errors: `400 bad_request` without a date, `409 holiday_overlaps`, `422 invalid_date` (see Errors). Changes nothing.

Answer `200`: `starts_on`, `ends_on`, `days`, `set_at` (now: the 24-hour rule counts from the moment the holiday is set), `warning` (`null`, or for a holiday longer than one month a sentence with its length to show before the coach confirms, in case the dates were a slip: "This holiday is 3 months long. Is that right?", "This holiday is more than 1 month long (41 days). Is that right?"; there is no maximum length), and
- `lessons`: every lesson that would be cancelled (confirmed or a lesson link waiting for the student; one that has started is not touched) and every week of an active series in the dates that has no lesson yet, earliest first. A lesson that overlaps the dates at all is in them, so one that runs past midnight into the first day (11:30 pm to 12:30 am) is listed too (decided 7 Dec 2026). Each entry: `{"lesson": LESSON_CARD, "within_24_hours", "outcome": [...]}`. A week not created yet has a card with `id` `null` and the outcome "Skipped. Nothing is charged." (it is never created and no longer held). A lesson's outcome is what its payer gets: "Sarah isn't charged. Nothing is taken from the card.", "1 h of credit goes back to Lisa's package."; when the lesson is less than 24 hours away (exactly 24 hours gives no point) "Ravi gets the lesson back as 1 h of credit." and "You get 1 penalty point."; when the holiday has lessons on both sides of that line, the others say "No penalty: more than 24 hours away."
- `classes`: every group class in the dates that hasn't started (a one-off class, or a week of a weekly class), earliest first: the holiday cancels them. Each is a group class card (see Home) with `outcome`: "Cancelled. Its 3 students are told, and nobody is charged." or "Cancelled. Nobody has joined yet.", and `within_24_hours`: `true` for a class with a student in it that starts less than 24 hours after `set_at`, which gets the coach a penalty point as a lesson does (its `outcome` ends "You get 1 penalty point."). `[]` when there are none.
- `requests`: `{"count", "line"}`, the waiting bookings in the dates, and the students' waiting requests to move one lesson to a time in the dates, which are declined without a penalty point (the lesson stays where it is; named by learner, oldest request first; "2 requests in these dates are declined: James Wu and Priya Lim."; `line` is `null` when none). A waiting series request or series change is not declined: its weeks in the holiday are skipped when it is accepted. The coach's own proposals to move a lesson into the dates lapse, with no notification, and are not counted.
- `students`: `{"name", "line"}` for each payer who will be told ("Lisa Moh, for Chloe" when someone else is the learner). `line`: "Lessons resume Thu 31 Dec." (a series lost a week; the series' first date after the holiday, "Chloe's lessons resume Sat 2 Jan." when a parent pays), "Chloe's lessons carry on Sat 19 Dec." (only one-off lessons lost; their next lesson after the holiday) or "Gets your holiday dates.".
- `what_happens`: "No penalty: every lesson is more than 24 hours away." (only when no lesson is within 24 hours), the Google Calendar line (only for people who have connected one) and "Your hours are blocked Thu 24 – Sun 27 Dec, so no one can book them."
- `done`: `null`.

Example (Sat 12 Dec 2026, 8:45 am, Thu 24 - Sun 27 Dec, Daniel's holiday not yet set): [`examples/coach_holiday_preview.json`](examples/coach_holiday_preview.json); a test checks that the endpoint returns exactly this (the lessons' ids are made when the test runs, so it compares them with the ones returned).

### POST /api/v1/coach/holidays

The coach sets the holiday. Body: `{"starts_on": "2026-12-24", "ends_on": "2026-12-27"}`. Same errors as the preview; a second call for the same dates gets `409 holiday_overlaps` and changes nothing. A holiday is whole Singapore days, today or later, and cannot share a day with another of the coach's holidays; to remove one or change its dates, see below.

Inside the coach's write lock: each week of an active series in the dates becomes a skipped week (reason `holiday`, not charged; the payer is told by the one `coach_holiday` notification below, so no `week_skipped`), its lesson cancelled when it exists (reason `coach_holiday`); every other lesson in the dates that has not started is cancelled the same way (free: the hold is released, reserved credit goes back); a lesson less than 24 hours from the moment the holiday is set gives one penalty point (`holiday_within_24_hours`), one per lesson; waiting bookings in the dates are declined (notification `booking_declined`), as are students' reschedule requests into them (`reschedule_declined`), and reschedule requests waiting on a cancelled lesson lapse. Each payer affected is told once (notification `coach_holiday`, with `starts_on`, `ends_on`, `resume_on` and `skipped_dates`). Every group class in the dates that hasn't started is cancelled (`cancelled_reason` `holiday`): nobody is charged, and each payer with a place is told once (`class_cancelled`). A class with a student in it that is less than 24 hours from the moment the holiday is set gives one penalty point (`holiday_within_24_hours`), as a lesson does. A weekly class carries on after the holiday; removing the holiday later doesn't bring a cancelled class back.

Answer `201`: the preview as it was before setting (its `classes` too), with `done` (when classes were cancelled its `title` counts them, "2 lessons and 1 class cancelled", and `lines` gains "Beginners' clinic on Wed 30 Dec is cancelled. Its students have been told, and nobody is charged."): `{"title": "2 lessons cancelled", "lines": ["Sarah Chen on Thu 24 Dec and Chloe on Sat 26 Dec. Sarah isn't charged; Lisa's credit is back in the package."], "told": "Sarah Chen and Lisa Moh have been told", "resume": "Sarah Chen on Thu 31 Dec. Chloe on Sat 2 Jan."}`. The line names payers by first name, or by full name when two of them share one ("Sarah Koh and Sarah Chen aren't charged."). With no lesson cancelled the title is "No lessons cancelled" and `lines` is `[]`; `told` and `resume` are `null` when there is nobody to tell.

### GET /api/v1/coach/holidays

"Your holidays" (spec, "Your holidays", 9 Dec 2026): the coach's own holidays that haven't ended, soonest first. `200` `{"holidays": [{"id", "starts_on", "ends_on", "dates": "Thu 24 – Sun 27 Dec", "days": 4, "on_now": false, "when": "Starts in 12 days", "back": "You're back Mon 28 Dec.", "first_day_stays": false}]}`. `when` is "On now" from the first day, else "Starts tomorrow", "Starts in 12 days" (under 14 days), "Starts in 3 weeks" (under 60 days) or "Starts in 2 months". `first_day_stays` is `true` once it started before today: a change of dates keeps its first day. A coach can have any number of holidays, none sharing a day. Example (Sat 12 Dec 2026, 8:45 am): [`examples/coach_holidays.json`](examples/coach_holidays.json), exactly what the endpoint returns, and a test checks that.

### GET /api/v1/coach/holidays/:id/change_preview

What removing one of the coach's holidays, or changing its dates, would do (decided 7 Dec 2026). Changes nothing. Query: none, to remove it; or `starts_on` and `ends_on` (`YYYY-MM-DD`, both needed: `400 bad_request` with one), to change its dates. `:id` is a holiday's `id` from `GET /api/v1/coach/holidays` or `GET /api/v1/coach/schedule`.

Changing the dates removes the days the new dates leave out and sets a holiday on the days they add, so each follows its own rules:

- Days removed (the holiday's days from today on that the new dates leave out, or all of them): a series week the holiday skipped comes back when it starts more than 24 hours from now (its cancelled lesson is booked again; a week whose lesson was never made is made as usual), unless the learner is on their own holiday then. A week less than 24 hours away, and every one-off lesson the holiday cancelled, stay cancelled. Penalty points the holiday gave stay; requests it declined stay declined. Days already past are left as they were: removing a holiday that has started ends it the day before (today is free again); one that starts today or later is removed whole.
- Days added are set as `POST /api/v1/coach/holidays` sets a holiday, the 24-hour rule counting from now. A holiday that has started keeps its first day.

Errors: `404 not_found` (not the signed-in coach's holiday, or no holiday), `409 holiday_over` (it has ended), `422 invalid_date` (new dates that are not dates, end before they start or before today, start before today, or move the first day of a holiday that has started, whose message says so), `409 holiday_overlaps` (another of the coach's holidays shares a day).

`200`:

| Field | Meaning |
|---|---|
| `holiday` | The holiday as it is: `id`, `starts_on`, `ends_on` |
| `after` | Its dates afterwards, `{starts_on, ends_on}`, or `null` when it is removed whole |
| `warning` | For new dates longer than one month, as the holiday preview's; else `null` |
| `back` | Lesson cards (status `confirmed`) of the series weeks that come back, earliest first; `id` is `null` for a week whose lesson is not made yet |
| `back_line` | "2 lessons are back on: Sarah, Thu 24 Dec and Chloe, Sat 26 Dec." (first names unless two learners share one), or `null` |
| `staying` | Lesson cards of the lessons in the days removed that stay cancelled |
| `staying_line` | "1 lesson stays cancelled: Marcus, Sat 19 Dec.", or `null` |
| `cancelled` | For days added: the lessons and weeks they cancel or skip, each as the holiday preview's `lessons` entries; `[]` when removing |
| `classes` | For days added: the group classes they cancel, each as the holiday preview's `classes` entries; `[]` when removing |
| `requests` | For days added: `count` and `line`, as the holiday preview's |
| `students` | Each payer who is told (and learner, "Lisa Moh, for Chloe"): `name` and `line`, "Back on Sat 26 Dec.", "Cancelled Thu 31 Dec.", or both |
| `what_happens` | Lines: "Your hours Thu 24 – Sun 27 Dec are open again, so students can book them."; "The days already past stay as holiday." (removing one that has started); "Your hours are blocked Mon 28 – Thu 31 Dec, so no one can book them." (days added); "Lessons less than 24 hours away stay cancelled, so no student is put back in a lesson without warning." (when one does); "Penalty points and declined requests from this holiday stay as they are." |
| `done` | `null` |

Every sentence is written by the backend (wording Recommended, 7 Dec 2026).

Example (Sat 12 Dec 2026, 8:45 am, removing Daniel's Thu 24 - Sun 27 Dec holiday): [`examples/coach_holiday_change_preview.json`](examples/coach_holiday_change_preview.json); a test checks that the endpoint returns exactly this (a lesson made for a week that comes back gets its id when the test runs).

### DELETE /api/v1/coach/holidays/:id, PATCH /api/v1/coach/holidays/:id

Removes the holiday, or changes its dates (PATCH body `{"starts_on": "2026-12-24", "ends_on": "2026-12-25"}`, both needed: `400 bad_request`), inside the coach's write lock, as the change preview says. Same errors. Each payer with lessons back on or newly cancelled is told once (notification `coach_holiday_removed` or `coach_holiday_changed`); a payer whose lessons stay as they were is not told. Answer `200`: the change preview as it was before, with `done`: `{"title": "Holiday removed", "lines": ["2 lessons are back on: Sarah, Thu 24 Dec and Chloe, Sat 26 Dec."], "told": "Sarah Chen and Lisa Moh have been told"}` (title "Holiday dates changed" for PATCH; `lines` holds `back_line`, `staying_line` and, for days added, who lost which lesson; `told` is `null` when nobody is told).

### A holiday for one student: /api/v1/coach/student_holidays

The coach sets a holiday for one of their students, for lessons with this coach only (spec, "A coach's holiday for one student", Joshua, 9 Dec 2026), and changes or removes one they set. It follows the student holiday rules (`StudentHolidays::Plan`, `Set` and `Change` with the coach): each of the student's lessons with the coach in the dates that hasn't started is cancelled as the student's cancellation (free before the coach's window closes, charged inside it, never a penalty point), each week of a weekly lesson with no lesson made yet is skipped, and places in the coach's group classes are given up. Bookings that wait for the coach are left for the coach to answer. Dates are `YYYY-MM-DD`, whole Singapore days, today or later. Every sentence is written by the backend.

- `GET /api/v1/coach/student_holidays`: `200` `{"holidays": [{"id", "learner_id", "learner_name", "starts_on", "ends_on", "dates": "Sat 19 Dec – Sat 9 Jan", "first_day_stays"}]}`, the holidays the coach set that haven't ended, soonest first. `first_day_stays` is `true` once it has started: a change of dates must keep its first day.
- `GET /api/v1/coach/student_holidays/preview?learner_id=…&starts_on=…&ends_on=…`: the review, changing nothing (`Coach::StudentHolidayReview`). `200` `{"learner_id", "learner_name", "starts_on", "ends_on", "title": "Chloe's holiday, Sat 19 Dec – Sat 9 Jan", "intro", "warning", "lines": [{"title": "Sat 19 Dec, 11:00 am", "detail": "Cancelled. Nothing is charged.", "charged": false}], "nothing_line", "resume_lines": ["Chloe's weekly lesson starts again on Sat 16 Jan."], "waive", "told_line": "Lisa and Tom are told.", "button": "Set holiday"}`. A charged line says "Cancelled. It's inside your cancellation window, so Lisa is charged." and has `charged` `true`; a week with no lesson made says "No lesson that week."; a class place "Chloe's place is given up.". `warning` is the long-holiday sentence or `null`; `nothing_line` is `null` unless nothing is booked. `waive` is `null` unless a lesson would be charged: `{"label": "Waive the late charges", "detail": "Lisa is still charged and gets each lesson back as credit with you."}`, the switch.
- `POST /api/v1/coach/student_holidays` `{"learner_id", "starts_on", "ends_on", "waive": true}`: sets it. With `waive` `true`, each lesson cancelled inside the window is waived as `POST /api/v1/coach/lessons/:id/waiver` does with the whole lesson (charged, and the lesson back as credit), with no separate `cancellation_waived` notification. `201` `{"holiday": {as in the list}, "notice": "Chloe's holiday, Sat 19 Dec – Sat 9 Jan, is set. Lisa and Tom have been told."}`. The student's login, or every parent of a child, is told (`student_holiday_set`, with `waived`).
- `GET /api/v1/coach/student_holidays/:id/change_preview`: removing it, or, with `starts_on` and `ends_on`, changing its dates (`Coach::StudentHolidayChangeReview`). Changes nothing. `200` `{"id", "title": "Remove Chloe's holiday?", "intro_lines", "warning", "lines" (as above; "Back on.", "Stays cancelled: it's less than 24 hours away.", "No lesson that week: you have given this time to someone else."), "rejoin_lines", "nothing_line", "resume_lines", "waive", "told_line", "button": "Remove holiday" or "Change dates", "keep_label", "starts_on", "ends_on"}`. The rules are those of a student's own holiday (see `/account/holidays/:id/remove` below); `waive` is for lessons the days added would charge.
- `PATCH /api/v1/coach/student_holidays/:id` `{"starts_on", "ends_on", "waive"}` and `DELETE /api/v1/coach/student_holidays/:id`: do it. `200` `{"holiday": {as in the list, or null once removed whole}, "notice": "The holiday is removed. 3 lessons are back on. Lisa has been told."}`. Everyone told when it was set is told (`student_holiday_removed` or `student_holiday_changed`).

Errors: `404 not_found` (`learner_id` is not a student who has booked with the coach: "That student hasn't booked with you."; or `:id` is not a holiday this coach set), `422 invalid_date`, `409 holiday_overlaps` (another holiday already covers the student's lessons with this coach on one of the days, the student's own or one this coach set: "Chloe already has a holiday in those dates."), `409 holiday_over` (changing one that has ended).

### PATCH /api/v1/coach/lessons/:id

The coach changes a lesson's details (spec, "Class title and notes"). Body: any of `title`, `note_for_student`, `private_note`, `location_name`, `court_booker` (`student` or `coach`), and `scope` (`this_lesson`, the default, or `all_later`: this and every later lesson of the lesson's active series, which keeps the new title, place and court booker for the weeks made later). Only the fields sent change; an empty one clears it. Same errors as above, `404 not_found`, `409 not_editable`, `422 invalid_scope`, `422 text_too_long` and `422 link_court`. Answer `200`: the lesson details as `GET /api/v1/coach/lessons/:id`.

### GET /api/v1/coach/students

The coach's students, for New lesson's student picker. Query: `query` (optional; matches the student's or the parent's name, any case) and `payer_id` (optional; only the students that person books for, which is what New lesson asks for when it is opened from their chat). `200` `{"students": [{"learner_id", "payer_id", "name": "Lisa Moh", "learner_name": "Chloe", "learner_age": "9 this year", "line": "Parent of Chloe", "for_child": true}]}`: one entry per learner and payer pair, by payer name, at most 50. `name` is who pays; `line` is `null` and `for_child` `false` when the learner pays. `learner_age` is as on a lesson card: `null` unless the learner is a child whose birth year is known.

### GET /api/v1/coach/students/overview

The Students tab (`docs/superpowers/specs/2026-12-09-students-tab-design.md`): every student the coach has, one row per learner, with the figures worked out here (`Coach::StudentsOverview`). Example: `examples/coach_students_overview.json`. `200` `{"count_line": "12 students", "packages_on_offer", "students": [...]}`. `packages_on_offer` is whether the coach has a package on offer, so the app knows where "Package" goes. Each row:

- `learner_id`, `name`, `learner_age` (as on a lesson card); `payer_id`: who "Message" and "Package" are for, the payer of the learner's latest lesson with the coach; `payer_first_name`; `payer_line`: "Lisa Moh pays", "Lisa Moh and Tom Moh pay" with two parents, `null` when the student pays.
- `lessons_taught`: lessons completed with the coach, from the start. `last_lesson_on` (`YYYY-MM-DD`) and `last_lesson` ("Tue 8 Dec", with the year when it isn't this year's) are the latest of those; `null` with none.
- `earned_cents`: what the coach earned from the learner after HiCoach's fee, from the start, as Home's "Your students" counts it (`Coach::StudentEarnings`): lesson and cancellation charges, package money, a chargeback taking its amount off. `earned` ("S$1,120") is `null` unless it is above S$0.
- `next_lesson` ("Sat 19 Dec, 9:00 am"): the learner's earliest lesson still to come that is waiting or confirmed; `null` with none. (Until 12 Dec 2026 it was sent only for a learner with nothing taught yet.)
- `credit`: one entry for each payer and sport with credit left, `{"line": "Lisa has 3 h of tennis credit left, expires 30 Nov 2027", "package_used": 0.7}`. `package_used` is the share of the package behind the soonest-expiring credit that is booked or used, `null` when that credit didn't come from a package.

Order: learners with nothing taught first, the latest joined first; then the latest lesson first; then by name.

### GET /api/v1/coach/students/:id

One student's page (`docs/superpowers/specs/2026-12-10-student-page-design.md`); `:id` is the learner's id. Example: `examples/coach_student.json`. `404 not_found` unless the learner is the coach's student. `200` `{"student", "packages_on_offer", "note", "coming_up", "history"}`:

- `student`: the learner's row exactly as `GET /api/v1/coach/students/overview` gives it, so the page and the tab never disagree. `packages_on_offer` as there.
- `note`: the coach's private note about this learner, `{"text", "saved_on": "Thu 10 Dec"}`, or `null`. Only the coach who wrote it ever gets it; it is per learner, so a parent's two children have a note each.
- `coming_up`: the learner's lessons with the coach still to come and still on (waiting for the coach, waiting for the student, or confirmed), and a confirmed one under way until it ends, soonest first, as lesson cards (the shape of `GET /api/v1/coach/lessons`).
- `history`: `{"lessons", "next_page"}`, the first 20 of the learner's finished lessons (taught, cancelled or declined), latest `starts_at` first, a cancelled one still to come included; `next_page` is `null` on the last page. Each `{"id", "starts_at", "ends_at", "location_name", "outcome"}`, `location_name` being `null` when no place was set and `outcome` what happened in the app's words: "S$76.28 earned" (what the coach earned from it after HiCoach's fee, a chargeback taking its amount off), "Taught" (no money of its own above S$0), "S$76.28 late cancel" (a charged late cancellation, waived or not), "Rained off", "Cancelled by Lisa", "Cancelled by you", "Cancelled by HiCoach" (HiCoach cancelled it because an account was switched off), "Cancelled" or "Declined".

### GET /api/v1/coach/students/:id/history

Query: `page` (2 and on). `200` `{"lessons", "next_page"}`, as `history` above. `404 not_found` as above.

### PUT /api/v1/coach/students/:id/note

Body: `{"text": "Backhand is getting stronger."}`. Saves the coach's private note about the learner, at most 2,000 characters after trimming; blank text removes it. `200` `{"note": {"text", "saved_on"}}`, or `{"note": null}` when removed. Errors: `400 bad_request` without a `text` (the note is kept), `404 not_found` as above, `422 note_too_long`.

### GET /api/v1/coach/lesson_links/next_free

Where New lesson's time (and a new group class's) starts. Query: `duration_minutes` (one of the lesson lengths; anything else counts as 60). `200` `{"starts_at"}`: the coach's next free hour from now, inside their weekly hours, as the reschedule picker's free slots (not a holiday, no confirmed lesson, lesson link waiting for the student, class or series hold, and not busy in Google Calendar), looking 28 days ahead; ISO 8601, or `null` when nothing is free then or the coach has no weekly hours (the app then starts at 9:00 am tomorrow).

### GET /api/v1/coach/lesson_links/check

What New lesson shows about a time before the link is sent; changes nothing. Query: `starts_at` (ISO 8601), `duration_minutes`, `repeats` (`true` for a weekly series), `sport_id` (only when the coach teaches more than one sport), `hourly_rate_cents` (only for a rate the coach sets for this link), and the place the form has so far, for the distance charge: `place_chosen_by` and `place_id` (the saved place's `id`, when one is picked). Errors: `422 link_time`, `422 link_length`, `422 link_sport`, `422 link_rate`.

`200` `{"refusal", "warnings", "price", "price_line", "hourly_rate_cents", "usual_hourly_rate_cents", "ends_on"}`. `price` is what the student pays for a lesson, the distance charge included (spec, "Distance surcharges"), and `price_line` says whether there is one: "Includes your S$30 distance charge: the place is 5 km or more from where your trips start.", or why not: "No distance charge." (the coach has set none), "No distance charge: pick where your trips start in Settings to add one.", "Pick the place to see its distance charge.", "Your distance charge is added if the place the student picks is far enough." (the place is left to the student), "No distance charge for this place." (it is nearer than the first distance), "Google Maps finds no route to this place, so no distance charge is added." or "The distance couldn't be measured just now, so no distance charge is added. Try again in a minute to include it." `refusal` is `null`, or `{"code", "message"}` when the link can't be sent for this time: `time_taken` (a confirmed lesson), `held_by_series`, `on_holiday` or, for a series, `held_by_class`, as Errors. `ends_on` (`YYYY-MM-DD`) is `null` unless a series stops where one of the coach's weekly classes starts later at its time: it is then the series' last date, and the last warning says "This weekly lesson runs from Wed 16 Dec to Wed 3 Mar, 12 lessons. It stops there because your weekly class Beginners' clinic has this time from Wed 10 Mar." Other links and requests waiting for the time don't stop it: whoever confirms first gets it. `warnings` don't stop it: "Outside your weekly hours.", "Your Google Calendar is busy then." and, for a series, one line per later week of its first 4 that is taken or on holiday, "Thu 24 Dec is taken, so that week is skipped." `price` is the lesson's price at `hourly_rate_cents` ("S$80"), `price_line` "No travel fee for this place." (travel fees come with the place slice). `hourly_rate_cents` is the rate sent, or the coach's rate for the sport, `usual_hourly_rate_cents` (New lesson's rate box starts with it).

### POST /api/v1/coach/lesson_links

The coach sends a lesson, or a weekly series, as a link the student confirms (spec, "Payment links"; answers of 7 Dec 2026). Body:

```json
{
  "student": {"learner_id": "...", "payer_id": "..."},
  "starts_at": "2026-12-16T08:00:00+08:00",
  "duration_minutes": 60,
  "repeats": false,
  "place_chosen_by": "coach",
  "location_name": "Condo court, East Coast",
  "court_booker": "student",
  "title": "Chloe's serve",
  "note_for_student": "Bring water.",
  "private_note": "Gate code 4821",
  "sport_id": "...",
  "hourly_rate_cents": 7000
}
```

`student` is a pair from `GET /api/v1/coach/students`, or `{"new": true, "for_child": false}` for someone not on HiCoach yet (the lesson's learner is "New student" until they confirm). `place_chosen_by` `student` leaves the place to the student (`location_name` is then ignored). `title`, the notes and `sport_id` are optional. `hourly_rate_cents` is optional: a rate for this link only, from 104 to 100000 like a sport's rate (`422 link_rate`); without it the link uses the coach's rate for the sport. The lesson, or the series and its lessons, keep the link's rate, and a later change to the coach's rate doesn't touch a link already sent. Errors: the 422 `link_*` codes and `text_too_long`, and `409 time_taken`, `409 held_by_series`, `409 on_holiday`, `409 held_by_class` for the time (as the check). A series the check gives an `ends_on` is made with that end date: the link's message and page say the dates it runs between and how many lessons that is ("Wednesdays at 8:00 am from Wed 16 Dec to Wed 3 Mar, 12 lessons"), and the page says why it stops.

The lesson waits for the student (`waiting_for_student`); it shows on the Schedule, Home and the lists, but doesn't hold the time. A series makes a `waiting_for_student` series and lessons for its first 4 free weeks. Answer `201`:

```json
{
  "lesson_id": "...",
  "link": {
    "url": "https://hicoach.app/l/K7QM4-XP2RD",
    "shown": "hicoach.app/l/K7QM4-XP2RD",
    "code": "K7QM4-XP2RD",
    "heading": "Chloe's serve with Daniel Reyes",
    "message": "Hi Lisa, here's Chloe's next lesson with me: Wed 16 Dec, 8:00 am at Condo court, East Coast. Check the details and confirm here: hicoach.app/l/K7QM4-XP2RD"
  }
}
```

A series reads "Hi Lisa, here's Chloe's weekly lesson with me: Wednesdays at 8:00 am from Wed 16 Dec, at Condo court, East Coast. ..."; a learner who pays, "here's your ..."; a new student, "Hi, here's your ...". The code is 10 letters and digits (no I, L, O or U), shown in two groups of 5; typed back, case, the hyphen and I, L, O (read as 1, 1, 0) don't matter.

A link closes (its lessons cancelled, no charge, no penalty point):

- when the coach withdraws it (`POST /api/v1/coach/lessons/:id/cancellation`, `cancel.withdraw`);
- when the coach accepts another booking for the time: the student's link page then says the time is taken and shows the coach's booking page; the coach is told (notification `link_taken`), and so is the payer (`time_taken`) when there is one;
- when the student hasn't confirmed by the end of the (first) lesson: cancelled with reason `no_answer_from_student`;
- when the coach sets a holiday over a link to a new student (withdrawn without telling anyone; a link to a known student is cancelled with the holiday, as their other lessons).

A series link closes whole.

### Group classes

A class several students join through one link (spec, "Group classes", answers of 8 Dec 2026). The coach sets an hourly rate per student by how many are in the class: S$100 for one, S$60 each for two, S$50 each for three. The largest size with a rate is the most a class takes. The class doesn't hold the coach's time until the first student joins; from then it takes the time as a confirmed lesson does (`time_taken` for a lesson link, a booking or a reschedule there, a skipped week for a recurring class, and a taken slot in the reschedule picker, named by the class's title). Students join on the link's page, `hicoach.app/g/CODE` (Student pages, below).

### GET /api/v1/coach/group_classes/defaults

What a new class starts with. Query: `sport_id` (only when the coach teaches more than one sport; `422 link_sport`). `200` `{"sport_id", "capacity", "min_students", "rates": [{"students": 1, "hourly_rate_cents": 8000}]}`: the coach's usual rates by class size (`PUT /api/v1/coach/sports/:id/class_rates`, below) with the sport's hourly rate for one student, and `capacity` the largest size with a rate. A coach who hasn't set them gets the rates and size of their last class in that sport. `min_students` is that last class's, never more than `capacity`. With neither: `capacity` `null`, `min_students` 1 and one rate, the sport's hourly rate for one student (`409 rate_needed` when the sport has no rate yet).

### GET /api/v1/coach/group_classes/check

What the class form shows about a time; changes nothing. Query: `starts_at` (ISO 8601), `duration_minutes`, `sport_id` (only when the coach teaches more than one sport), and for a weekly class `repeats=true` and, when it has one, `ends_on` (as the POST below). A class starts on the hour or half hour and runs 30 minutes to 3 hours, as a lesson link. Errors: `422 link_time`, `422 link_length`, `422 link_sport`, `422 class_ends_on`.

`200` `{"refusal", "warnings", "ends_on"}`, as `GET /api/v1/coach/lesson_links/check`: `refusal` is `null`, or `{"code", "message"}` when a class can't be made for this time (`time_taken`, `held_by_series`, `on_holiday`, and for a weekly class `held_by_class` when another weekly class has the time with no room before it); `warnings` don't stop it ("Outside your weekly hours.", "Your Google Calendar is busy then."). When another weekly class starts later at the time, `ends_on` is the last date this one can run to (else `null`) and a warning says "This weekly class runs from Wed 6 Jan to Wed 3 Mar, 9 classes. It stops there because your weekly class Beginners' clinic has this time from Wed 10 Mar."; the class is then made with that end date, or its own `ends_on` if that is sooner. For a weekly class the first 4 weeks are checked, as for a series link: the first must be free, and a later week that is taken or on holiday only warns ("Wed 23 Dec is taken, so that week is skipped.").

### POST /api/v1/coach/group_classes

The coach makes a class. Body:

```json
{
  "sport_id": "...",
  "starts_at": "2026-12-16T08:00:00+08:00",
  "duration_minutes": 90,
  "location_name": "Kallang Tennis Centre",
  "capacity": 4,
  "min_students": 2,
  "rates": [
    {"students": 1, "hourly_rate_cents": 10000},
    {"students": 2, "hourly_rate_cents": 6000},
    {"students": 3, "hourly_rate_cents": 5000},
    {"students": 4, "hourly_rate_cents": 5500}
  ],
  "title": "Beginners' clinic",
  "description": "Grips, rallying and serving.",
  "prerequisite": "Bring a racket.",
  "listed": false
}
```

`listed` is `true` when anyone can find the class, on the coach's booking page, and `false`, as when it is not sent, when only people with the link can. `repeats: true` makes it a weekly class (below); `ends_on` (`"2027-03-31"`, optional, only read with `repeats`) is the date it stops, on or after the first class (`422 class_ends_on`). `monthly_price_cents` (optional, only read with `repeats`) is what a month of it costs a student who chooses to pay monthly (spec, "Monthly subscriptions"); without it students only pay for each class (`422 class_monthly_price`). `capacity` is how many students the class takes, 2 to 30 (optional: the largest size in `rates` when not sent). `min_students` is the fewest it needs (optional, 1 when not sent): with fewer by 8 pm the night before, the class is cancelled and nobody is charged (the 8 pm check, below). `rates` needs a rate for every size from `min_students` to `capacity`; a rate for a size outside those is kept and not used. `sport_id`, `title`, `description` and `prerequisite` are optional. Errors: the 422 `class_*` codes, `link_time`, `link_length` and `link_sport`, and `409 time_taken`, `409 held_by_series`, `409 on_holiday`, `409 held_by_class` for the time (as the check).

`201` `{"group_class": {...}}`, [examples/coach_group_class.json](examples/coach_group_class.json):

| Field | What it is |
|---|---|
| `title` | The class's title, or "Tennis group class" |
| `status` | `open`, `taken` (its time was booked before anyone joined) or `cancelled` |
| `repeats_line` | For a week of a weekly class, "Every Wednesday", or "Every Wednesday until Wed 31 Mar 2027" when it has an end date. `null` for a one-off class |
| `joined`, `joined_line` | How many students have joined: 0, "0 of 4 joined" |
| `lines` | What the coach should know while the class fills: "Other students can still book this time until the first student joins." (until one has) and, when `min_students` is over 1, "Needs at least 2 students. If fewer have joined by 8 pm the night before, the class is cancelled and nobody is charged." For a weekly class: "This time is held for the class every week, so nobody else can book it." and, when `min_students` is over 1, "Needs at least 2 students each week. A week with fewer by 8 pm the night before is cancelled, and nobody is charged for it." When the class has a second check (below), either is followed by "It is checked again 2 hours before it starts, when your cancellation window closes." |
| `rates` | What each student pays by class size, for the sizes the class can run at (`min_students` to `capacity`), one row per size: `students`, `label` ("2 students"), `hourly_rate_cents`, `hourly_rate` ("S$55"), and one student's price for a class of this length, `price_cents` and `price` ("S$82.50") |
| `students` | Who is in the class, in the order they joined: `learner_name`, `learner_age` (as on a lesson card: `"9 this year"` for a child whose birth year is known, else `null`), `payer_name` when a parent pays (else `null`), and `pays_monthly` |
| `monthly_line` | "S$180 a month" for a weekly class with a monthly price, else `null` |
| `can_cancel` | Whether the coach can still cancel it: open and not started |
| `cancel_choices` | What "Cancel class" asks, each `{"scope", "label", "reasons"}`: `this_class` "Cancel this class" for a one-off class; for a week of a weekly class `this_class` "Just this class (Wed 16 Dec)" and `all_later` "This and all future classes". `[]` when it can't be cancelled. `reasons` are what "Why are you cancelling?" offers for that scope, each `{"reason", "label", "penalty_line", "details"}`: `weather` "Weather" (one class only, from 2 hours before it starts) and `other` "I'm not able to make it". `details` are the whys the coach can add, at most one, each `{"detail", "label"}`: for `other` `unwell` "Sick", `family_emergency` "Family emergency" and `cant_make_it` "No longer able to make it"; `[]` for `weather`. `penalty_line` is "You get 1 penalty point, because the class is less than 24 hours away.", "No penalty point: weather cancellations don't count." or `null`. `reasons` is `[]` when nobody is in the classes: no reason is asked for |
| `cancel_line` | Shown with the choices: "Its 3 students are told, and nobody is charged.", or "Nobody has joined yet, so nobody is told." With someone in it who pays monthly it adds that they get that part of their month back, unless the class is cancelled for the weather |
| `cancelled_line` | For a cancelled class, why it isn't happening: "You cancelled this class. The students were told, and nobody was charged.", "You cancelled this class for the weather. ...", "Cancelled for your holiday. The students were told, and nobody was charged.", "Cancelled: fewer than 2 students had joined by 8 pm the night before. Nobody was charged." or, for the second check, "Cancelled: fewer than 2 students were in it when your cancellation window closed. Nobody was charged." One HiCoach cancelled because an account was switched off says "HiCoach cancelled this class. Nobody is charged.", and never whose account. A class that got the coach a penalty point adds "You got 1 penalty point.", and one cancelled for Other adds `Your reason: "The court is closed".` Else `null` |
| `late_cancels` | The students who cancelled late and pay for their place, while the class is open: `id` (the place's), `learner_name`, `line` ("Priya cancelled late and pays S$50."), and the coach's choice while there is one: `question` ("What do the other 2 students pay?"), `answer_by_line` (until when, and that the student counts with no answer) and `choices`, each `{"counts", "label"}` ("S$60 each, the rate for 2"). With nothing to choose, `question` and `answer_by_line` are `null`, `choices` is `[]`, and the line adds what was decided |
| `waiting_list`, `waiting_line` | Who is in line for a place in a full class, first in line first, each as in `students`, while the class is to come; and how it works ("When a place opens, the first in line gets it, until 2 hours before the class."), `null` when nobody is. Every week of a weekly class has the same list |
| `listed` | Whether anyone can find the class, on the coach's booking page; `false` when only people with the link can. The same for every week of a weekly class |
| `hidden_from` | The names of the students the class is hidden from (below), by name; `[]` for nobody |
| `can_report_weather` | Whether the coach can say now that weather stopped the class: it is on, a student is in it and it hasn't been reported |
| `weather_line` | When weather stopped it partway, "Weather stopped the class at 8:20 am. 30 min counts as played, so each student pays S$25."; else `null` |
| `calendar_file_url` | "Add to calendar": a link to this one class's calendar file, as a lesson's `calendar_file_url` ([lesson details](#get-apiv1coachlessonsid)). Sent for an open class that hasn't ended while HiCoach doesn't keep the coach's Google Calendar up to date; else `null`. For a week of a weekly class it holds that week's class only. The link is `/calendar/class?t=…` and works for a day; then, or once the class is cancelled, it is `404`. The example shows `null`: the link is signed and dated, so it differs every time |
| `link` | How to share it, as a lesson link: `url`, `shown`, `code`, `heading` ("Beginners' clinic with Daniel Reyes") and `message`, ready for WhatsApp |

### GET /api/v1/coach/group_classes, GET /api/v1/coach/group_classes/:id

The coach's classes that haven't ended, soonest first: `200` `{"group_classes": [...]}`, each as above. One class: `200` `{"group_class": {...}}`; `404 not_found` for another coach's class or an id that is no class.

**Weekly classes.** A class made with `repeats: true` runs at the same time every week from its first date, until the coach stops it or its `ends_on`. Each week is a class of its own (its own `id`, `starts_at`, `joined`), made 4 weeks ahead by a daily job; the POST answers the first week's class, and the list has one entry per week made. All weeks share one link (`link` is the same in each): a student who joins through it has a place in every week's class. The class holds the coach's time every week from the day it is made, with or without students, in the weeks made and in every later week: `time_taken` for anything else at that time, and the slot shows as taken in the reschedule picker. A later week whose time is already taken when its class would be made (a confirmed lesson, another class, a holiday) is skipped: it has no class and holds nothing. When the class is made, every request waiting for the time of one of its first weeks is declined and a lesson link there closes, as when a lesson is confirmed.

### PATCH /api/v1/coach/group_classes/:id

Who can find the class. Body: `{"listed": true}` or `false`; for a week of a weekly class it counts for every week. `200` `{"group_class": {...}}`, the class as it now is. Errors: `400 bad_request` (`listed` isn't true or false), `404 not_found`, and `class_started` when the class has started or isn't open.

### GET /api/v1/coach/group_classes/:id/hiding, PUT /api/v1/coach/group_classes/:id/hiding

Hiding a class from students (spec, "Hiding a class from a student", 11 Dec 2026; `GroupClasses::Hiding`). `GET`: the coach's students by name, [examples/coach_group_class_hiding.json](examples/coach_group_class_hiding.json): `learner_id`, `learner_name`, `learner_age` and `payer_name` as in the class's `students`, `hidden`, and `why_not`, which says why it can't be hidden from them ("Has a place in it", "Someone in the family has a place in it"), else `null`. `PUT {"learner_ids": [...]}` hides it from these students and nobody else, for a weekly class in every week: `200` `{"group_class": {...}}`. They come off its waiting list, and nobody is told. Errors: `400 bad_request` (no list), `404 not_found`, `class_started`, `class_hide_student` (not one of the coach's students) and `class_hide_place` (they, or their family, have a place in it).

A hidden class is left off the booking page for the student's own login, a child's parents and whoever pays the coach for them. For them every `/g/:code` address goes to the coach's booking page, which says "This class is no longer available.".

### POST /api/v1/coach/group_classes/:id/cancel

The coach cancels a class. Body: `{"scope", "reason", "detail"}`. `scope` is one of the class's `cancel_choices`: `this_class` (the default), or for a week of a weekly class `all_later`, which cancels this week and every later week made, and ends the weekly class the day before, so no later week is made or held; earlier weeks still to come go ahead. `reason` is one of that choice's `reasons`, as for a lesson: `weather` (`cancelled_reason` `weather`), or `other` (`cancelled_reason` `coach`), with an optional `detail`, one of that reason's `details`, which is kept (`cancelled_detail`) and shown to the students. An app from before the details sends the coach's own words instead, as `note` (up to 300 characters), and they are still kept (`cancelled_note`) and shown. When the choice has no reasons (nobody is in the classes), `reason`, `detail` and `note` are ignored. Each payer with a place in the classes cancelled is told once (`class_cancelled`), nobody is charged and the time is free again.

A class follows the lesson rules for penalty points: `other` gives the coach one point (`cancelled_within_24_hours`) for each class cancelled that starts less than 24 hours later and has a student in it: one for the class, not one per student. `weather` gives none.

`200` `{"group_class": {...}, "told_names": ["Marcus Tan"], "points": 0, "said": "Class cancelled. Marcus Tan has been told."}`: the class as it is now (`status` `cancelled`), the payers told, the penalty points given, and the sentence the app shows ("This class and all future ones are cancelled." for `all_later`; "You got 1 penalty point." is added when one was given). Errors: `404 not_found`, `422 class_scope`, `409 class_started`, `422 invalid_reason` (not a reason offered for this class and scope now, or a `detail` that isn't one), `422 reason_needed` (a `note` that is too long).

**The checks for too few students.** A class keeps the cancellation window the coach had when it was made (a weekly class for every week), and is checked twice at most:

- Both checks are given by one job, every 5 minutes (`cancel_small_classes` in `config/recurring.yml`). Each check is given once (`night_checked_at`, `window_checked_at`), so a run that was missed, because the server was off or the job could not start, is made up at the next run, until the class starts.
- The 8 pm check. From 8 pm Singapore time the evening before, the job cancels each open class with fewer students than its `min_students` (`cancelled_reason` `too_few`), a class nobody is in included. A class made after 8 pm that evening doesn't have it.
- The check at the cancellation window. The job gives each class whose window has closed its second check and cancels it the same way if it is short. Only a class whose window closes later than 8 pm the night before has it (a window of a few hours, or the night before at 9 pm or 10 pm); a class made after its window closed doesn't.

The students of a cancelled class are told (`class_cancelled`) and so is the coach (`class_too_few`). A week of a weekly class is cancelled for that week only. After its last check a class runs with whoever is in it.

### POST /api/v1/coach/group_classes/:id/late_cancels/:place_id

Whether a student who cancelled late still counts towards the class size, which sets what the others pay (spec, "Paying for a class", 11 Dec 2026). Body: `{"counts": true}` or `false`. The student pays the same either way, and the answer is final. With no answer by the start the student counts. `200` `{"group_class": {...}}`, the class as it now is. Errors: `400 bad_request` (`counts` isn't true or false), `404 not_found`, `409 not_waiting` (answered already, the class has started, or both answers cost the same).

### GET /api/v1/coach/group_classes/:id/weather_options, POST /api/v1/coach/group_classes/:id/weather_report

Weather stopped a class partway. The options are what the sheet shows, [examples/coach_group_class_weather_options.json](examples/coach_group_class_weather_options.json): `step_line`, and `stop_times` as for a lesson (every 5 minutes from the start until now), each with its `lines`. The report's body is `{"stopped_at"}`, one of those times: `201` `{"group_class": {...}}`. The students then pay for the minutes that count as played only, with no credit (`GroupClasses::WeatherStop`), when the class would have ended; each is told (`class_weather_stopped`). Errors: `404 not_found`, `409 not_reportable` (not on, nobody in it, or reported already), `422 invalid_time`.

### GET /api/v1/coach/booking_page, PATCH /api/v1/coach/booking_page

The coach's booking page address (spec, "Link addresses"). `200` `{"slug": "daniel-reyes", "url": "https://hicoach.app/daniel-reyes", "shown": "hicoach.app/daniel-reyes", "message": "Hi, I've moved my bookings to HiCoach. Book your next lesson with me here: hicoach.app/daniel-reyes"}`. PATCH body `{"slug": "coach-daniel"}` changes it (`400 bad_request` without `slug`, `422 address_format`, `409 address_taken`) and answers the same shape. The old address keeps forwarding to the new one and is never given to another coach; a coach can take back one of their own old addresses.

### GET /api/v1/coach/invited_students, POST /api/v1/coach/invited_students

The Invite list: students the coach is inviting to their booking page by WhatsApp (answers of 7 Dec 2026: kept on the server, and deleted when the student joins or after 90 days). `200` `{"booking_page": {as GET /api/v1/coach/booking_page}, "students": [{"id", "name", "mobile": "+6591234567", "sent": false, "message": "Hi Marcus, I've moved my bookings to HiCoach. Book your next lesson with me here: hicoach.app/daniel-reyes", "whatsapp_url": "https://wa.me/6591234567?text=..."}], "sent_count": 0}`, in the order they were added. POST body `{"name": "Marcus Tan", "mobile": "9123 4567"}` adds one (`422 invite_name`, `422 invite_mobile`) and answers `201` with the list.

### POST /api/v1/coach/invited_students/:id/sent, DELETE /api/v1/coach/invited_students/:id

`sent`: the coach sent the WhatsApp message; answers `200` with the list. DELETE removes the student from the list: `204`. Both `404 invite_not_found` for an id not on the coach's list.

### POST /api/v1/coach/profile

Becoming a coach (slice 6): the coach app calls this for a login that isn't a coach with a profile yet (`roles` without `coach`, or a coach endpoint answering `404 not_found`). Any signed-in login can; a student or parent keeps their roles and gains `coach`. `201` when the profile is made, `200` when it already existed (nothing changes): `{"user": {as everywhere}, "setup": {as GET /api/v1/coach/setup}}`.

### GET /api/v1/coach/setup, POST /api/v1/coach/setup/invite_done

The set-up path (designs Setup-path and Home-new-coach). `200`, example `docs/api/examples/coach_setup.json`: `label` ("2 of 6 done"), `complete`, `next_step` (the first step not done, `null` when complete) and the six `steps` in order, each `{key, title, line, done}`: `account` (always done), `sport` (a sport added; `line` names them), `photo_video` (a photo and a showcase video), `rate` (every sport has its rate; `line` is the rate), `hours` (any weekly hours), `invite` (shared the booking page, invited someone, sent a link, or has a student or lesson). The app shows Home's day-one card while `complete` is false. `invite_done`: the coach shared their booking page from the Invite step; answers the same shape.

### Photo and showcase video: GET /api/v1/coach/media, POST /api/v1/coach/media/uploads, PUT /api/v1/coach/media/:kind, DELETE /api/v1/coach/media/:kind

The files go straight from the app to Cloud Storage, never through the API, so a 100 MB video is fine.
`kind` is `photo` or `video`.

- GET `media`: `200`, example `docs/api/examples/coach_media.json`. `photo` and `video` are `null` until
  added; `url` is a link that shows the file for about 6 hours (read it again for a fresh one). `limits`
  lists each kind's `content_types` and `max_bytes` (photo 10 MB; video 100 MB). The app checks the
  video's length (up to 60 seconds) itself; the server can't.
- POST `media/uploads` `{kind, content_type, byte_size}`: `201`, example
  `docs/api/examples/coach_media_upload.json`. Then PUT the file's bytes to `upload_url` with exactly
  the `headers` given, before `expires_at` (15 minutes). Cloud Storage refuses a file larger than the
  limit. `422 media_kind`, `422 media_type`, `422 media_size`.
- PUT `media/:kind` `{key}`: after the upload, shows that file as the coach's photo or video and deletes
  the one it replaces. Answers as GET. `409 media_missing` when nothing arrived; `422 media_type` when
  what arrived isn't an allowed type or size (it is deleted).
- DELETE `media/:kind`: takes it down and deletes the file. Answers as GET.

Every one can answer `503 media_unavailable`. Home's `photo_url`, the booking page and lesson link pages
show the uploaded photo (the older `photo_url` from the profile until one is uploaded).

### GET /api/v1/coach/settings, PATCH /api/v1/coach/settings

The coach's settings (spec, "Coach set-up, 7 Dec 2026"). `200`, example `docs/api/examples/coach_settings.json`: `settings`, `choices` (every value each setting can take, with its label), `lines` (the sentence under each setting) and `response_time` (how fast the coach usually replies in chat, "Usually replies within 1 hour"; `null` until they have 5 timed replies in the last 30 days; spec, "Chat, 8 Dec 2026"). PATCH sends any of the settings and changes only those; it answers the same shape, or `422 invalid_setting`.

- The cancellation window is `cancellation_window_hours` (2, 4, 6, 12, 24, 48 or 72; default 24) or `cancellation_night_before` (`"18:00"` to `"22:00"` on the hour): sending one clears the other, and GET shows the other as `null`. A lesson or series keeps the window, and the weather step, it was booked with.
- `minimum_notice_hours` (0, 1, 2, 3, 6, 12 or 24) and `travel_minutes` (0 to 30 in 5s) shape the times students can book, move a lesson to or pick for a skipped week on the student pages. The coach's own pickers ignore both.
- `weather_step_minutes`: 15, 20, 30 or 60, which time played rounds up to when weather stops a lesson, or `0`, "Whole lesson": the whole lesson counts as played however early it stops, so no credit comes back (`weather_options` then offers every time, each with nothing to give back).
- `reschedule_times_limit`: how many times one reschedule request can offer; `null` is no limit (the default), `0` is no reschedule requests from students (the coach can still offer one time).
- Distance surcharges: `surcharge_tiers` `[{"km": 5, "dollars": 30}]` (up to 5, whole km and dollars, saved nearest first), `trips_start_from` (an address or postal code, up to 120 characters; blank clears it) and `surcharge_when_no_trip`. A new lesson whose place the coach picks gets its distance charge from them (below, "The distance charge on a lesson"); lessons already booked keep the tiers and the choice they were booked with. Where the trips start is searched like a lesson's place (`GET` and `POST /api/v1/places`): send `trips_start_place_id`, the saved place's `id`, with `trips_start_from`, the words that were picked. While place search works, new words with no `trips_start_place_id`, or an id that is no saved place, are refused with `422 place_pick`; the same words as before keep the place they had, so the other surcharge settings can be saved without picking again. GET answers `trips_start_place_id` and `trips_start_address` (the picked place's address), both `null` for a start that was only typed.
- `tags`: any of the six tag keys in `choices.tags`; GET lists them in that order.
- `custom_times` (12 Dec 2026; spec, "A custom time, 11 Dec 2026"): `true` (the default) or `false`, whether students can ask for a custom time on the booking page. Off, the page has no "Custom time" button and `POST /:slug/book` refuses one (`book_custom_off`). `lines.custom_times` is the sentence under the switch. Anything but `true` or `false` is `422 invalid_setting`.

### GET /api/v1/coach/weekly_hours, PUT /api/v1/coach/weekly_hours

The weekly hours (design Setup-hours). `200`, example `docs/api/examples/coach_weekly_hours.json`: seven `days`, Monday first, each `{weekday, name, blocks: [{starts, ends, label}], line}` (`line` is "Day off" for a day with no hours, else `null`), plus `line` and `calendar_connected`. PUT `{"days": [{"weekday": 1, "blocks": [{"starts": "07:00", "ends": "10:00"}]}]}` replaces the whole week (a weekday not sent is a day off) and answers the same shape, or `422 invalid_hours`. Lessons already booked stay.

### GET /api/v1/coach/sports, POST /api/v1/coach/sports, PATCH /api/v1/coach/sports/:id, DELETE /api/v1/coach/sports/:id

The sports the coach teaches (spec, "Multiple sports"). `200`, example `docs/api/examples/coach_sports.json`: `sports`, in the order added, each `{id (the coach's sport), sport_id, name, hourly_rate_cents, rate_label, class_rates}` (`null` rate while it waits for the Rate step; `class_rates` the usual rates by group class size, below, `[]` until they are set), and `choices`, HiCoach's other sports. POST `{"sport_id": "..."}` adds one from the list, or `{"name": "pickleball"}` one typed in: an existing sport of that name, whatever its case, or a new one that joins the list for every coach at once ("Pickleball"); `201`, already taught changes nothing (`422 sport_unknown`, `422 sport_name`). PATCH sets a new rate (below). DELETE stops teaching it and deletes its packages (`409 sport_in_use`, `409 sport_has_credit`). Each answers the same shape; an id that isn't one of the coach's sports is `404 not_found`.

### Price advice: GET /api/v1/coach/price_advice

What shows under an hourly rate as the coach types it (spec, "Showing the fee where a coach sets a price"; `Coach::PriceAdvice`): first-time setup, a new rate in Settings, New lesson's own rate and a group class's rates. A package's advice comes with its preview (below). The app shows these sentences and never works out a fee.

Query: `rate_cents`, whole cents from 104 to 100000 (`422 invalid_rate` otherwise; the app then shows no lines), and `per=student` for a group class rate. `per=month` with `duration_minutes` is for a monthly price (`422 class_monthly_price` outside what it can be): its `receive_line` says what comes in from each student in a month with 5 classes and in one with 4, and the suggested price is for 5. `200`, example `docs/api/examples/coach_price_advice.json`:

- `receive_line`: one payment for a one-hour lesson, because the S$1 is taken on each payment whatever the lesson's length. "For a 1-hour lesson you receive S$76.12 after HiCoach's S$3.88 fee (3.6% + S$1)." With `per=student`: "From each student in a 1-hour class you receive S$76.12 after HiCoach's S$3.88 fee (3.6% + S$1)."
- `advice_line`, `suggested_cents`, `use_label`: the rate typed is taken as what the coach wants to receive. "To receive S$80, charge S$85.", `8500`, "Use S$85": the next whole dollar that brings at least that much. All three are `null` when that rate would pass S$1,000.

### Packages: GET /api/v1/coach/packages, GET /api/v1/coach/packages/preview, POST /api/v1/coach/packages, PATCH /api/v1/coach/packages/:id, DELETE /api/v1/coach/packages/:id

The packages the coach offers (spec, "Lesson packages" and "The packages a coach offers"): hours of one sport for one price. A student buys one through a package link (next section).

- GET: `200`, example `docs/api/examples/coach_packages.json`. `packages`, by sport then hours, each `{id, sport_id, sport, hours, price_cents, expiry_weeks, payout ("per_lesson" or "upfront"), status ("active" or "paused"), title, price_line, terms_line, receive_line}`: the four lines are ready to show. `sports`: the coach's sports to pick from, each `{sport_id, name, hourly_rate_cents}`. `hours_choices`: the sizes to offer first; any whole number from 2 to 100 is allowed. `expiry_weeks`: the weeks to start the form with, 52. `upfront_allowed`, and `upfront_line` saying why not (`null` when allowed). `links`: the package links sent, those not bought yet first (newest first, up to 30), then the latest 10 that were bought, each `{id, package_id, title, student (who it is for, or "New student"), status, line, share}`. `status` is `waiting` (can be bought), `paused` (closed while its package is paused) or `bought`; `line` is ready to show ("Sent Sat 12 Dec · not bought yet", "Bought Sun 13 Dec for S$750"); `share` is `{url, shown, code, heading, message}` as for a lesson link, and `null` once bought. A cancelled link, and an unbought link of a deleted package, are left out.
- GET preview `?sport_id=...&hours=10&price_cents=75000&expiry_weeks=52&payout=per_lesson` (a new package; `sport_id` can be left out by a coach with one sport), or `?id=...&price_cents=70000` (one of the coach's packages with changes): `200`, example `docs/api/examples/coach_package_preview.json`, `{title, price_line, terms_line, receive_line, advice_line, suggested_cents, use_label}`. `receive_line` says what the coach receives after the fee and names the fee's rule. The last three are the price advice (spec, "Showing the fee where a coach sets a price"): the price typed is taken as what the coach wants to receive, `advice_line` says what to charge for that ("To receive S$750, charge S$784.", the next whole dollar that brings at least that much), `suggested_cents` is that price and `use_label` the button that puts it in the box ("Use S$784"). All three are `null` when that price would pass S$1,000 an hour. Nothing is saved. The same refusals as POST and PATCH.
- POST `{"sport_id": "...", "hours": 10, "price_cents": 75000, "expiry_weeks": 52, "payout": "per_lesson"}` (only `hours` and `price_cents` are needed for a coach with one sport): `201`, the list as GET. `422 package_sport`, `422 package_hours`, `422 package_price`, `422 package_expiry`, `422 package_payout`, `409 package_upfront`, `409 package_limit`.
- PATCH `{"price_cents": 70000, "expiry_weeks": 40, "payout": "upfront", "status": "paused"}`, each optional: `200`, the list as GET. `status` is `"active"` or `"paused"` (`422 package_status`). A different `sport_id` or `hours` is `422 package_fixed`. A change reaches later purchases only.
- DELETE: `200`, the list as GET, without it. Credit already bought stays.

An id that isn't one of the coach's packages, or is one they deleted, is `404 not_found`.

### Package links: POST /api/v1/coach/package_links, DELETE /api/v1/coach/package_links/:id

The coach sends one of their packages as a link, `hicoach.app/p/` and a code (spec, "Payment links" and "Buying a package"). A link is for one student and is bought once; it shows the package's price as it is when the student opens it.

- POST `{"package_id": "...", "student": {"learner_id": "...", "payer_id": "..."}}` for one of the coach's students (as for a lesson link), or `"student": {"new": true}` for a new student: `201`, example `docs/api/examples/coach_package_link.json`, `{link}` as in the packages list, with `share` to show in "Share the link". `404 not_found` for a package that isn't the coach's or was deleted, `409 package_paused`, `422 link_student`, `409 person_switched_off`.
- DELETE: cancels a link nobody has bought through; it closes for good. `200`, the packages list as `GET /api/v1/coach/packages`. `404 not_found` for a link that isn't the coach's or is already cancelled, `409 package_link_bought`.

When a student buys, the coach's wallet follows (spec, "Package money"): a "Paid upfront" package adds a `package_upfront` earning at once; a "Paid per lesson" package adds a `package_credit_used` earning as each lesson that used its credit ends, and a `package_credit_expired` earning for credit that expires unused. The coach is told with a `package_bought` notification.

### PUT /api/v1/coach/sports/:id/class_rates

The coach's usual rates by group class size for a sport (spec, "Group classes", "Where they are set"), which a new class starts with. Body `{"rates": [{"students": 2, "hourly_rate_cents": 6000}, {"students": 3, "hourly_rate_cents": 5000}]}`: what each student pays an hour, from 2 students up with no size missed, so the last row is the largest class; `[]` for none. One student pays the sport's hourly rate, so it isn't sent. Classes already made keep their rates. `200`, the sports as above. `422 usual_class_rates`, `409 rate_needed` while the sport has no hourly rate, `404 not_found`.

### New rates and price rises: GET /api/v1/coach/sports/:id/price_change, PATCH /api/v1/coach/sports/:id, GET /api/v1/coach/price_changes, DELETE /api/v1/coach/price_changes/:id

A new hourly rate (spec, "Recurring lessons" and "Coach set-up, 7 Dec 2026"). It is for new bookings at once. The coach also picks the recurring classes it reaches: none (`new_bookings`), all (`all_series`) or some (`some_series` with `series_ids`). Against each class's own rate it is a rise, a drop or no change: a rise starts on `starts_on` (`"YYYY-MM-DD"`, Singapore; the earliest, and the default, is the first whole day 14 days or more after today), and the class's booked lessons from that day take it, as do the ones made later; a drop reaches the class's lessons not yet held at once. One-off lessons already booked or asked for, and lesson links already sent, keep their price. A new change for a class replaces the rise planned for it. Setting a sport's first rate (the Rate step) reaches nothing else.

- GET `price_change?hourly_rate_cents=9000[&starts_on=...]`: the price sheet before anything changes. `200`, example `docs/api/examples/coach_price_change.json`: the rates, `earliest_rise_on` (the date picker's first day), `rises_from_on`, the three `choices`, the coach's running recurring classes for the sport, each with `change` (`rise`, `drop` or `same`), its `line` and the rise already planned for it (`planned_line`, or `null`), and `lines` for the sheet. `422 invalid_rate`, `422 rise_date`.
- PATCH `{"hourly_rate_cents": 9000, "applies_to": "some_series", "series_ids": ["..."], "starts_on": "2027-01-04"}` (only the rate is needed): `200`, the sports as above plus `lines` saying what changed, example `docs/api/examples/coach_sport_rate.json`. `422 invalid_rate`, `422 price_applies_to`, `422 price_series`, `422 rise_date`.
- GET `price_changes`: the rises told to students that haven't started, soonest first. `200`, example `docs/api/examples/coach_price_changes.json`. DELETE calls one off: its classes keep their rate and their students are told; the rate for new bookings stays (set it again to change it). It answers the list, or `409 not_planned`, or `404 not_found`.

### GET /api/v1/coach/wallet

The Wallet tab (`Coach::Wallet`; spec, "Payouts and earnings"). Example (Sat 12 Dec 2026, 8:45 am): [`examples/coach_wallet.json`](examples/coach_wallet.json); a test checks the real answer has the same keys and kinds of values.

| Field | Meaning |
| --- | --- |
| `available_cents` | What a withdrawal can take: earnings after HiCoach's fee whose wait is over, less every withdrawal. Below zero after a chargeback the wallet couldn't cover (spec, "Chargebacks in the app") |
| `pending_cents`, `pending` | Money from a lesson (a lesson charge, a charged cancellation, a package credit used) until 48 hours after that lesson's end time. `pending` has one entry for each day money becomes available: `amount_cents`, `available_on` (`YYYY-MM-DD`) and the `line` to show ("S$76.28 available from Mon 14 Dec"; below zero when a payment went back whole, "S$3.88 comes off on Mon 14 Dec"). Upfront package money is never pending |
| `withdraw` | What withdrawing now would do: `amount_cents` (0 when there is nothing to take; the app then turns the button off), `withdraw_by` (the coming Saturday 11:59 pm Singapore time), `paid_on` (the Sunday after it) and a `line` |
| `on_the_way` | `null`, or the withdrawals asked for and not paid yet as one amount: `amount_cents`, `paid_on`, `line` ("S$1,399.56 is to be paid on Sun 13 Dec."; "S$1,399.56 is on its way to your bank." once every one is with Airwallex; "S$1,399.56 is waiting to be paid." when one failed or its Sunday has passed) |
| `owed_line` | `null`, or what a disputed payment, or one HiCoach gave back after a disagreement, left the coach owing while `available_cents` is below zero: "You owe S$30 for a payment that went back to a student. It comes off your next earnings, and you can withdraw again once it's cleared." |
| `disagreed_line` | `null`, or the part of `pending_cents` that waits because HiCoach hasn't decided a disagreement about a lesson: "S$76.12 waits until HiCoach decides about a lesson." It isn't in `pending`, because it has no day yet |
| `notice` | `null` where payments are on. Where they are off (no Airwallex keys), a line saying that on the test site no money moves |
| `bank_account` | `null` where payments are off. Otherwise where payouts go: `needed` and a `line`. With a bank account: `needed` false, "Paid to your DBS / POSB account ending 4321.". Without one: `needed` true, "Add your bank account to withdraw."; the app then sends the coach to the bank account screen instead of withdrawing |
| `withdrawals` | The latest 20, newest first: `id`, `amount_cents`, `status` (`requested`; `sending` once staff approved it and Airwallex has the transfer; `paid`; `failed` when the transfer didn't go through, until it is sent again), `requested_at`, `paid_on` (the Sunday it is due, then the day it was paid), `line` ("To be paid on Sun 13 Dec", "On hold while HiCoach checks it", "On its way to your bank", "Paid on Sun 6 Dec", "Couldn't be paid: check your bank account, and HiCoach will send it again"; a withdrawal a chargeback was recovered from or a refund came off adds ", less S$80 for a payment that went back") |
| `earnings` | The latest 30, newest first: `id`, `amount_cents` (after the fee), `title` ("Lesson with Alex Tan", "Late cancellation charge, James Wong" (or "Weather cancellation, James Wong"), "Package paid upfront", "Lesson with Alex Tan, from a package"; for a chargeback "Disputed payment, Sarah Koh" with an amount below zero, and "Disputed payment returned, Sarah Koh"; "Given back, Sarah Koh", below zero, for what HiCoach gave back after a disagreement), `earned_at`, `dated_on` (the day the row shows, `YYYY-MM-DD` in Singapore: for money taken when a lesson or class ends, a lesson charge, a class charge or package credit used, that lesson's or class's own date, which a charge after midnight would otherwise move on; for everything else, a cancellation charge, a chargeback, a refund or package money, the day it was earned), `available_on` while it is still pending (else `null`), and `waiting_line` ("waits for HiCoach's decision", with `available_on` `null`) while the lesson is disagreed about (else `null`) |

### POST /api/v1/coach/withdrawals

Withdraws everything available (`Coach::Withdraw`): no body, no minimum and no fee. The withdrawal is `requested`, to be paid on the Sunday after the coming Saturday midnight, and the earnings it covers are marked with it. Answers `201` with the wallet as it now is (the shape above). `409 nothing_to_withdraw` when `available_cents` is 0 or less. `409 bank_account_needed` where payments are on and the coach has no bank account yet.

### GET /api/v1/coach/bank_account, PUT /api/v1/coach/bank_account

The bank account a coach's payouts go to (spec, "Payouts and earnings", 9 Dec 2026). Example: `examples/coach_bank_account.json`.

| Field | Meaning |
| --- | --- |
| `bank_account` | `null`, or the coach's bank account as HiCoach keeps it: `bank` (a code from `banks`), `bank_name`, `last4` and the `line` to show ("DBS / POSB account ending 4321"). The account number itself is with Airwallex only |
| `can_save` | False where payments are off (no Airwallex keys): the app then shows the screen without the form |
| `kept_line` | A sentence to show under the form, saying where the account number is kept |
| `banks` | The Singapore banks to pick from, in the order to show: `code`, `name`, `digits` (how long that bank's account numbers are, such as `[9, 10]`) and `digits_line` ("9 or 10 digits") |

`PUT` adds the bank account or replaces it (`Coach::SaveBankAccount`), with `bank` (a code from `banks`), `account_number` (spaces and dashes are dropped) and `account_name` (the name on the account, 2 to 200 characters). The number and the name are passed to Airwallex, which saves them as a payout recipient, and are kept out of HiCoach's database and logs; a bank account this one replaces is removed from Airwallex. Answers `200` with the screen as it now is. `422 bank_unknown`, `422 bank_account_number` (not digits, or not a length that bank uses: "DBS / POSB account numbers have 9 or 10 digits."), `422 bank_account_name`, `422 bank_account_refused` (Airwallex wouldn't take the details), `409 payouts_off` where payments are off, and `503 bank_account_unavailable` when Airwallex can't be reached.

### Google Calendar: GET /api/v1/coach/calendar, POST /api/v1/coach/calendar/connect, PATCH /api/v1/coach/calendar, DELETE /api/v1/coach/calendar

The coach's Google Calendar (spec, "Google Calendar sync", 9 Dec 2026). HiCoach reads the coach's list of calendars and when they are busy in the ones they choose, never what an event is; those busy times become the calendar busy blocks that already block lesson times (Schedule, free slots, lesson links). Example: `examples/coach_calendar.json`.

| Field | Meaning |
|---|---|
| `available` | Whether Google Calendar can be connected on this server (`GOOGLE_CALENDAR_CLIENT_ID` and `GOOGLE_CALENDAR_CLIENT_SECRET` are set) |
| `connected`, `google_account` | Whether a Google account is connected, and which (its main calendar's id, an email address) |
| `access_lost` | Google stopped HiCoach's access (the coach removed it at Google, or it ran out): busy times no longer block lesson times until the coach connects again |
| `busy_read_at` | When busy times were last read, or `null` |
| `lessons_written` | HiCoach has made its "HiCoach" calendar in the account and writes the coach's confirmed lessons and open group classes into it (`GoogleCalendar::WriteLessons`): on connecting, after each lesson or class changes, and every 15 minutes. An event the coach deletes or moves there is put back, and the coach gets a `calendar_event_restored` notification whose `data.line` says so. Disconnecting takes the lessons still to come out of it |
| `calendars` | The account's calendars: `id`, `name`, `main` (the account's own calendar) and `blocks` (its busy times block lesson times) |

`POST .../connect` with the optional `from` (`"web"` or `"phone"`) answers `{url}`: Google's page, to open in place of the app (in the browser, the same tab; from the phone app, the phone's own browser). It answers `503 calendar_off` when Google Calendar isn't set up. HiCoach asks Google for three permissions: the list of calendars (`calendar.calendarlist.readonly`), busy times (`calendar.freebusy`) and calendars HiCoach makes (`calendar.app.created`, for lessons, written in a later piece). Google then sends the coach to `WEB_BASE_URL/calendar/google/return` on this backend, which sends them on to the coach app at `COACH_APP_URL/#/settings/calendar?calendar=RESULT`, or, for `from: "phone"`, to `/calendar/google/phone?calendar=RESULT`, a page that opens the phone app at `com.app.hicoach://app/settings/calendar?calendar=RESULT`. RESULT is `connected`; `cancelled` (they said no on Google's page); `not_allowed` (they unticked a permission: HiCoach gives up what it got); `expired` (more than 15 minutes passed, or the link wasn't HiCoach's); or `unavailable`. One Google account per coach: connecting another replaces the first. The main calendar blocks lesson times at first; connecting the same account again keeps the coach's choice.

`PATCH` with `blocking_ids` (calendar ids from `calendars`; `422 calendar_pick` for any other) chooses the calendars whose busy times block lesson times, and reads them again at once. `DELETE` disconnects: HiCoach gives up its access at Google and the busy times stop blocking. Both answer the screen as it now stands.

Busy times are read for the next 12 weeks, every 15 minutes (`CalendarBusyJob`), on connecting and on a change of calendars.

## Student pages (not API)

Pages a student opens in a browser, served by the same backend at `WEB_BASE_URL` (a session cookie, not a token; every page is kept out of search engines, sends no address to other sites, and slows down more than 30 requests a minute from one address):

- `GET /l/:code`: the lesson link. Open: the lesson, its price and who books the court, "Others can still book this time until you accept.", then sign in (Google, Apple, or an existing email and password) and accept (the button says "Accept"; it is what `POST /l/:code/confirm` does), or decline; a new student gives their name (for a child, the child's), and a link that leaves the place to the student asks for it. Until payments (slice 4) confirming takes no payment, and the page says so. Other states: for another account, booked (the details for the account it's for), the time taken (with the coach's booking page), closed at the lesson's end, cancelled by the coach.
- A place the student chooses (spec, "A place the student chooses on a lesson link"): while place search works (`Places.working?`), `GET /l/:code` shows a search box for a link that leaves the place to the student, in place of the typed place. `POST /account/places {q, session}` (JSON, signed in with the page's cookie) answers `{"suggestions": [{"name", "address", "ticket"}], "credit": "Google Maps"}`: Google's suggestions from the third letter, each with a signed `ticket` (`Places::Ticket`: Google's id and the name, good for an hour). Signed out `401`, search off or Google not answering `503` (`places_unavailable`; the page then lets the place be typed), more than 30 a minute `429` (`places_slow_down`), each as `{"error": {"code", "message"}}`. `POST /l/:code/place {ticket, session}` (`LessonLinks::ChoosePlace`) saves the place and its distance charge on the link's lesson, or on a weekly link's series and waiting lessons, and goes back to the page, which now shows the place, its address and the price with the charge. Refused, with the reason shown on the page: `place_pick` (a wrong or old ticket), `place_not_found`, `places_unavailable`, `link_distance_unmeasured` (Google couldn't measure the trip, so the place isn't taken), `link_place_fixed` (the coach set the place), `link_closed`, `link_other_account`. `POST /l/:code/confirm` then needs no `location_name`; while place search works and no place is picked it is refused with `place_pick`, and while it doesn't the typed `location_name` is taken as before, with no charge. It also takes the optional `location_detail` ("Court or meeting point", up to 60 characters).
- `POST /l/:code/confirm`: confirms (`LessonLinks::Confirm`): the lesson is confirmed and requests waiting for its time are declined, or a series link becomes an active series; the student joins the coach's students; the coach is told (`link_confirmed`). If the time was taken meanwhile, the link closes as taken and the coach is told (`link_taken`). The coach who sent the link sees what their student sees ("Your lesson link") with nothing to confirm, and their own confirm is refused with `link_own`.
- Declining (spec, "A lesson the coach sends, 11 Dec 2026"): under Accept, a quieter "Decline" opens `GET /l/:code/decline`, which asks once: "Decline this lesson?" (or "Decline this weekly lesson?"), which lesson, "You can't undo this. Nothing is charged, and Daniel is told.", then "Decline" and "Keep it" (back to the link). Signed out, it asks to sign in first and comes back to the question; a link no longer open goes back to its page. `POST /l/:code/decline` (`LessonLinks::Decline`) declines a weekly lesson whole: the link closes (cancellation reason `link_declined`; nothing charged, no penalty point), the coach is told (`link_declined`), and the page then reads "You declined this lesson" with "Message Daniel". The coach sees "Lisa declined this lesson"; anyone else "This link has closed". Only the account that may accept the link may decline it; a refusal (`link_closed`, `link_other_account`, `link_own`) goes back to the page. In the coach's chat the lesson card's `status_line` becomes "Declined" (its `status` stays `closed`).
- `GET /account/card[?return_to=/l/CODE]`: "Your card", only while payments are on (the Airwallex keys are set; otherwise 404). Signed out: the sign-in. Signed in: the saved card as "Visa ending 4242" with its expiry, or "Add a card". The button asks `POST /account/card/setup` for `{"intent_id", "client_secret", "currency": "SGD", "env"}` (`Payments::StartCard`: the login's Airwallex customer, made once, and a zero-amount payment), loads Airwallex's card form with it, and when the form finishes sends `POST /account/card` (`intent_id`). `Payments::SaveCard` then asks Airwallex whether that set-up belongs to this login and the card passed its check, keeps the card (replacing an earlier one, whose permission is ended) and answers `{"card": "Visa ending 4242"}`; the page goes to `return_to` when it is an address on this site. Refused: `422 {"error"}` (the card wasn't saved, or it wasn't issued in Singapore: `card_not_singapore`, spec "Singapore cards only", in which case its permission is ended at Airwallex and the earlier card stays); Airwallex unreachable: `503 {"error"}`; signed out: `403`; more than 10 a minute: `429`. The card number never reaches the backend.
- A login HiCoach's staff stopped from booking (spec, students piece of the admin panel, 9 Dec 2026): booking from a booking page, confirming a lesson link, buying a package and joining a class are refused with `account_stopped` ("Your account can't book right now. Message HiCoach on WhatsApp."), answered `409` where an API answers, and those pages show the sentence in place of their form. Lessons already booked, weekly ones included, carry on; moving and cancelling them still work.
- A lesson that is still unpaid (spec, "A lesson that is still unpaid"): `GET /account/card` lists what the signed-in person owes, with "Pay S$80 now" when they have a card that can be charged. `POST /account/card/pay {return_to}` tries every lesson they owe on the saved card and goes back to the card page, saying "Paid. Thank you." or that the payment didn't go through (403 signed out, 404 while payments are off). `POST /account/card` pays what is owed with the new card at once. While anything is owed, `GET /l/:code` shows "Pay for it" (to the card page and back) instead of the confirm form, and `POST /l/:code/confirm` is refused (`payment_owed`).
- A package link (spec, "Buying a package"): `GET /p/:code` shows the package as it is now (the coach, the hours and sport, the price and what it is an hour, the last day to use the credit), then sign in and buy. Other states: for another account; the coach's own link (what the student sees, with nothing to buy); bought (for the account that bought it, with the credit it now has and a link to the coach's booking page; for anyone else, only that it has been bought); closed (the package was paused or deleted, or the coach cancelled the link). `POST /p/:code/buy` is the one click (`Packages::Buy`): the price is taken from the saved card and the credit given at once, then back to the page. A refusal goes back to the page with its sentence: `package_link_closed`, `link_other_account`, `package_owed` (a lesson is still unpaid), `package_card_needed`, `package_card_declined`, `card_hold_unavailable`, and `account_switched_off` (the account was switched off while it was paying: nothing is taken, and the sentence is the switched-off one, not one about the card). While payments are off it gives the credit without paying. When the bank wants to approve the payment, the page shows "Approve with your bank" and Airwallex's form: `POST /p/:code/setup` opens a payment for it, `{intent_id, client_secret, currency, env, customer_id}`, and `POST /p/:code/pay {intent_id}` asks Airwallex whether the price is held, takes it and gives the credit: `{done: true}` (422 `payment_not_approved`; `card_not_singapore` or `package_link_closed`, where the hold is let go and nothing is taken). Both answer 403 signed out, 404 for a wrong code and 503 when Airwallex can't be reached. Airwallex's `payment_intent.*` message about a package payment runs the same check, and `PackageCreditsJob` does every hour for payments left unfinished.
- "Approve your payment" (spec, "Approving a payment with the bank"), only while payments are on: `GET /account/pay/:lesson_id[?return_to=/l/CODE]` shows the lesson, the amount and "Approve with your bank" to whoever pays for the lesson or may confirm its lesson link (404 for anyone else; signed out, the sign-in). There is something to approve for a confirmed lesson within 6 days that has no hold, a lesson link's lesson within 6 days, or a lesson that is still unpaid; otherwise the page says there is nothing to approve. `POST /account/pay/:lesson_id/setup` lets any earlier payment that is still waiting go and opens a new one for Airwallex's form: `{intent_id, client_secret, currency, env, customer_id}` (422 `nothing_to_approve` or `card_needed`). `POST /account/pay/:lesson_id {intent_id}` asks Airwallex whether the amount is held and records the hold, paying an unpaid lesson from it at once: `{done: true}` (422 `payment_not_approved`, or `card_not_singapore` when the bank approved it on a card issued outside Singapore: that payment is recorded as failed and let go at once). Both answer 403 signed out and 503 when Airwallex can't be reached. `POST /l/:code/confirm` now goes to this page when the bank wants an approval, and `POST /account/card/pay` does the same for an unpaid lesson.
- `GET /account/pay/class/:place_id`, `POST /account/pay/class/:place_id/setup` and `POST /account/pay/class/:place_id` are the same page for a student's place in a group class (`Payments::ClassApproval`), for whoever pays for it: joining a class within 6 days, a place with no hold yet within 6 days, or a class that is still unpaid. The last answers `{done: true}`, with `next` (a path) when another place joined with it still needs approving.
- `GET /account/pay/month/:month_id`, `POST /account/pay/month/:month_id/setup` and `POST /account/pay/month/:month_id` are the same page for a month of a weekly class (`Payments::MonthApproval`), for whoever pays for it: joining or changing to paying monthly when the bank wants to approve it, or a payment on the 1st that didn't go through. The money is taken at once, not held.
- `POST /webhooks/airwallex`: Airwallex's messages to HiCoach (spec, "Airwallex's messages to HiCoach"). 404 until `AIRWALLEX_WEBHOOK_SECRET` is set and payments are on. The `x-signature` header must be the HMAC-SHA256, in hex, of the `x-timestamp` header (milliseconds) followed by the raw body, keyed with that secret, and the timestamp within 5 minutes: otherwise 400. A `payment_intent.*` message has HiCoach ask Airwallex about that hold and record what it says (`Payments::Sync`); `payment_consent.disabled` ends a saved card whose permission Airwallex confirms has ended (the card's status becomes `disabled`). A `payout.transfer.*` message carries the transfer itself (`data.id`, `data.request_id`); HiCoach asks Airwallex where that transfer stands and the payout and its withdrawal follow (`Payouts::Sync`). Other messages are answered 200 and ignored. 503 when Airwallex can't be asked, so that it sends the message again.
- `GET /admin/unpaid_lessons`: the admin panel's list of lessons owed, and those paid since; the "Unpaid" link in the bar counts what is owed.
- `GET /admin/payouts`: the Sunday payouts (spec, "The Payouts page in the admin panel"): withdrawals to send now with Airwallex's balance beside their total, transfers with Airwallex, withdrawals for a later Sunday, and the last 30 paid or failed. `POST /admin/payouts/approve` (`count`, `total_cents`: what the page showed), only for staff named to approve payouts, starts a payout for every withdrawal on the list that isn't held and has a bank account (`Payouts::Approve`), and each is sent in the background (`SendPayoutJob`, `Payouts::Send`); refused when the list has changed, when Airwallex's balance doesn't cover it or can't be read, and where payments are off. `POST /admin/payouts/:id/hold` (`reason`, up to 500 characters) and `DELETE /admin/payouts/:id/hold` hold a withdrawal back and release it; `POST /admin/payouts/:id/send_again` sends one failed withdrawal again (named staff only); `POST /admin/payouts/check` asks Airwallex now where each transfer stands (what `PayoutsJob` does every 5 minutes). `:id` is the withdrawal's. `POST /admin/staff/:id/approver` and `DELETE /admin/staff/:id/approver` name a staff member to approve payouts and take that away (`Admin::StaffList#approves_payouts!`); only someone who approves payouts can, and not for themselves when taking it away.
- While payments are on, `GET /l/:code` shows "Add a card to accept" (to the card page and back) instead of the confirm form when part of the lesson is paid by card and the person has no card that can be charged, and "Paying with Visa ending 4242" above the confirm button when they have; `POST /l/:code/confirm` is refused with "Add a card before you confirm." Under the button the page says when the card part is held: "S$80 is held on your card when you accept." for a lesson starting within 6 days, else "S$80 is held on your card 6 days before the lesson.", then "It is charged when the lesson ends." Confirming a lesson within 6 days places that hold first (`Payments::PlaceHold`, a `CardPayment`): a declined card confirms nothing ("Your card was declined, so the lesson isn't booked. Change your card and confirm again."), and so does a bank that wants the student's approval, or Airwallex not answering ("Your card couldn't be checked right now. Try again in a minute."). Later lessons, and a series' later weeks, are held by `CardHoldsJob` every 5 minutes, which also releases the hold of a lesson cancelled without a charge; a hold the bank declines there cancels the lesson (`Payments::HoldFailed`, cancellation reason `failed_hold`; the third in a series ends the series). `CardChargesJob`, also every 5 minutes, charges a lesson from its hold once its end time has passed and makes it `completed`, and charges a cancellation that is charged (`Payments::Charge`); each charge records the coach's earning (the charge less HiCoach's fee), which the wallet shows as pending until 48 hours after the lesson's end.
- `GET /g/:code`: a group class's link. While it can be joined: the class, its description, how many places are taken, what each student pays by class size and the fewest students it needs, then sign in and join. While payments are on it asks for a saved card first ("Add a card to join"), and for what is owed to be paid, and says under the button how much is held on the card and when (`GroupClasses::Page#payment_line`). A student whose bank wants to approve a place's payment sees it at the top with "Approve the payment". Afterwards: "Your place is booked" with who it is for (and the form again while there is space), "This class is full", "This class has started", "This time has been taken" with the coach's booking page, or why it was cancelled ("Daniel cancelled this class", "Daniel is away then", or "This class isn't going ahead" when too few were in it at a check; the coach's typed reason is shown, or that it was for the weather). A student with a place sees "Cancel my place" (`POST /g/:code/leave`, below).
- `POST /g/:code/join` (`myself`, `child_names[]`, `child_birth_years[]`): joins (`GroupClasses::Join`) for the account itself, for one or more children, or both; each learner takes one place, and nobody is added twice. A child is found by name among the account's children, or added to them with the birth year chosen beside the name (`child_birth_years[]`, in the same order): a child the account doesn't have yet needs one ("Choose Ethan's birth year."). More people than places left are refused whole. The first student to join takes the coach's time: requests waiting for it are declined and a lesson link there closes, as when a lesson is confirmed. If the time was taken before anyone joined, the class closes as taken and the coach is told (`class_taken`). Each learner joins the coach's students; the coach is told (`class_joined`). While payments are on (spec, "Paying per class, the hold"), joining a class within 6 days holds the most a place can cost on the saved card for each learner first (`Payments::ClassHold`): their places are `paying`, which take up no space, until every one is held, and nobody joins when one is declined. If the bank wants to approve one, the student is sent to `/account/pay/class/:place_id`, which finishes the joining. Every 5 minutes `ClassPaymentsJob` holds the cards for later classes 6 days before them, charges each student the price for the number in the class once it ends (a `class_charge` earning), and lets go of holds that aren't needed. Refusals: `card_needed`, `payment_owed`, `card_declined`, `card_hold_unavailable`.
- Paying monthly (spec, "Monthly subscriptions", 11 Dec 2026). For a weekly class with a monthly price, `GET /g/:code` asks how to pay and says what isn't refunded, and `POST /g/:code/join` with `pay=monthly` charges the classes left this month and joins (`GroupClasses::Subscribe`); more refusals: `class_not_monthly`, `card_not_singapore`. `POST /g/:code/pay_monthly` (`learner_id`) changes someone in the class from paying for each class. For someone who pays monthly, `POST /g/:code/leave` with `every_week` stops the payments: they keep their place to the end of the month that is paid for. `ClassPaymentsJob` takes the payments on the 1st, gives up the place of a month that isn't paid in time, pays the coach class by class, and gives back the classes the coach cancelled (`GroupClasses::Subscriptions`).
- `POST /g/:code/leave` (`learner_id`, `scope`): a signed-in student gives up a learner's place (`GroupClasses::Leave`). On the page each learner the account pays for has "Cancel my place" (or "Cancel Chloe's place"), which opens a pop-up; the page has no JavaScript, so the pop-up is the browser's own (`popover`). For a weekly class it asks "Do you want to cancel just this class, or the entire series?": `scope` `this_class` gives up that week's place only, `every_week` the place in every week still to come and in the weeks not made yet. A one-off class asks "Cancel your place in this class?" (`this_class`). Allowed until the class starts. It is free until the class's cancellation window closes, and a hold on the card is let go; after that the place is still paid for when the class ends (`GroupClasses::LateCancel`), which the pop-up says first. The coach is told (`class_left`). A one-off class nobody is in any more stops holding the coach's time. Refusals (`class_started`, `class_no_place`, `class_scope`) show their sentence on the page. The student who started the class cancels it for everyone (`GroupClasses::GiveUp`): `this_class` that class, `every_week` the whole weekly class.
- A full class's waiting list (spec, "The waiting list", 11 Dec 2026). `GET /g/:code` says how it works and where this account's learners stand. `POST /g/:code/wait` (`myself`, `child_names[]`, `child_birth_years[]`, as for joining) joins it (`GroupClasses::JoinWaitingList`), and gives what is open already at once; refusals: those of joining, `class_list_closed` (under 2 hours before a one-off class) and `class_in_line` (everyone named is in it already). `POST /g/:code/stop_waiting` (`learner_id`) leaves it. When someone gives up a place, `GiveClassPlacesJob` gives it to the first in line (`GroupClasses::GivePlaces`); it also runs every 10 minutes for what that missed. While someone is in line the class counts as full for `POST /g/:code/join`. `GET /g/:code?week=2026-12-30` is the page of one week of a weekly class, for a student with a place in it; `POST /g/:code/leave` takes the same `week`.
- `POST /auth/password`, `POST /auth/google` (`credential`), `POST /auth/apple` (`id_token`, `name`), `DELETE /auth`: signing in and out.
- `GET /:slug` (hicoach.app/daniel-reyes): the coach's booking page (spec, "Booking from the coach's booking page", 9 Dec 2026; `Student::BookingPage`). Anyone sees the coach, "Message Daniel" (the chat page, with how fast the coach usually replies), each sport's hourly rate, the cancellation rule and the coach's free 1-hour times for the next 4 weeks (none sooner than the coach's minimum notice); signed out it then asks to sign in. Signed in: the times to tick (`times[]`, ISO 8601), the sport when the coach has several (`sport_id`), "Repeat every week" (`repeat`), who it is for when the login pays for a child (`learner_id`, empty for themself), the place (`location_name`, optional), who books the court (`court_booker`: `student`, `coach` or empty) and a note (`note`, up to 300 characters). While payments are on it shows "Add a card to book" instead of the form to someone with no card that can be charged, and what is owed to someone with a lesson still unpaid. The coach sees their own page without the form; a coach with no rate or no weekly hours isn't taking bookings there. Above the times, "Group classes" lists the coach's `listed` classes still to come (`GroupClasses::Listed`), without those hidden from the login. An address the coach used before forwards to the current one.
- A place on the booking page (spec, "A place the student gives on the coach's booking page"): while place search works, "Where?" searches with `POST /account/places` as on a lesson link. `POST /:slug/place {ticket, session}` (JSON, signed in) saves nothing and answers `{"name", "address", "charge_cents", "charge_line"}`: the coach's distance charge for the place picked and the sentence the form shows for it (`null` when the coach charges for no place). Signed out `401`; refused `422 {"error": {"code", "message"}}` (`place_pick`, `place_not_found`, `places_unavailable`, `link_distance_unmeasured`). `POST /:slug/book` then takes `place_ticket` (the suggestion's ticket), `place_charge_cents` (the charge the form showed), `place_session` and the optional `location_detail`: the lessons, or the weekly request, keep the place and the charge. It is refused with `book_charge_changed` when the charge is now more than the form showed, with `place_pick` when a place is typed but not picked while place search works, and as `POST /:slug/place` for the rest. With no `place_ticket` while place search isn't working, `location_name` is the typed place and there is no charge.
- A custom time (spec, "A custom time, 11 Dec 2026"; 12 Dec 2026). Signed in and able to book, while the coach has `custom_times` on, `GET /:slug` has "Custom time" under the starts, a link to `GET /:slug/custom?minutes=60&day=2026-12-16` (the length picked and the day shown). That page (`Student::CustomTimePage`) has the day (`day`, the next 4 weeks), the start (`starts`, `"06:00"`, every 15 minutes) and the end (`minutes`, 30 to 120 in 15s, shown as the end time, on the same day), the answer ("Daniel has nothing on then." or "Daniel isn't free 6:00 to 7:00 pm.", never why or who; or that it is too soon for the notice or after the 4 weeks), the time and its price ("1 h 15 min, S$100", the hourly rate for the minutes), and "Next", off until the answer is that the coach is free. As the time changes the page asks `GET /:slug/custom/check` with the same three, which answers only the form's part (HTML) for it; nothing is saved. Both have their own limit of 30 a minute for each address; anyone else, or a coach with custom times off, goes back to `/:slug` (`check`: `404`). "Next" opens `GET /:slug?day=&starts=&minutes=`, the form with the time in place of the length and the starts, and no "How often?"; a time that can't be asked for goes back to the custom time page. `POST /:slug/book` then takes `day`, `starts` and `minutes` in place of `length` and `times[]`: one lesson (`Requests::CustomTime`), which may be outside the weekly hours but not clash with a lesson, a class, a weekly time, a holiday, Google Calendar busy time (while a calendar is connected) or the travel time around a lesson. Refused: `book_custom_off`, `book_custom_time` (not in 15-minute steps of 30 minutes to 2 hours on one day, or sent with `times[]` or `repeat`), `slot_not_offered` (not free, sooner than the notice, after the 4 weeks), and the rest as for any booking; a refusal goes back to the custom time page with its sentence.
- `POST /:slug/book`: asks (`Requests::Book`). Times next to each other on a day make one lesson of up to 3 hours; each lesson waits for the coach as a booking (`booking_requested`), or with `repeat` as a weekly request with no lesson yet (`series_requested`). A request doesn't hold its time. One booking goes to its own page, anything else to `/home`, saying "Daniel has your request. You'll be told when Daniel answers." While payments are on, each lesson that starts within 6 days has its price held on the saved card before the coach is told (`Payments::PlaceHold`); a declined card sends none of them, and a bank that wants to approve the hold sends the person to `/account/pay/:lesson_id` with the request already waiting. A refusal goes back to the page with its sentence: a declined card, a time no longer offered, more than 3 hours in a row, more than 12 times, a time already asked for, no card or a lesson unpaid while payments are on. Signed out, it goes back to the page. With `class_size` (one of the sizes the coach has a rate for in the sport; blank for a lesson) it asks for a group class of up to that many (spec, "A student starts a class"); `book_class_size` and `book_class_place` (a class needs a place) refuse it.
- `GET /account/children` is "Your children" (`Student::ChildrenPage`, `Children`): the children the login books for, each with their name and the age they reach this year ("9 this year", from the birth year), linked from `/home`. `POST /account/children` (`name`, `birth_year`) adds a child; `POST /account/children/:id` changes the name and birth year; `POST /account/children/:id/remove` removes a child who has never had a lesson or class booked. The birth years offered run from this year back 17. Refusals go back to the page with their sentence: no name or one over 80 characters, no birth year, a name the login already has ("You already have a child called Chloe."), removing a child with a lesson or class. Someone else's child is 404; signed out, the page shows the sign-in buttons.
- "Add another parent" (`ParentLinks`): on "Your children", `POST /account/children/:id/parent_link` makes a link for the child, `hicoach.app/parent/<code>` (a `ParentInvite`; the link still open is given again), which works once and for 7 days; the page then shows it with "Send on WhatsApp". `GET /parent/:code` says who asks and for which child, with the sign-in buttons when signed out; `POST /parent/:code/join` makes the signed-in login a parent of the child (the child is then on their "Your children" and on the booking page's "Who is it for?"), tells the sender (`parent_joined`) and goes to `/account/children`. A link that is used, has ended, is the login's own, or whose child already has 4 parents says why it can't be used. `POST /account/children/:id/parents/:parent_id/remove` removes a parent who joined through the login's own link (`parent_removed`); anyone else is refused ("You can only remove a parent you added."). `POST /account/children/:id/remove` takes the child off the login's own list: with another parent linked only the login's link goes, and it is refused while the login pays for a lesson or class of the child's.
- Every parent of a child sees and changes the child's lessons (`Family`; spec, "Parents and children", piece 4d). `/home`, `/home/lessons/:id` and its cancel, move, request and take-back routes, `/home/requests/:id` and a group class's `POST /g/:code/leave` work for the login that pays and for every other parent of the child the lesson, weekly request or place is for (a `GuardianLink` to a learner with no login); for anyone else they are "not found". For a parent who doesn't pay, the lesson's page adds the row "Paid by" with the payer's name, the cancel page names who pays ("Lisa pays S$80 and gets no credit"), and a request to move the lesson says who asked ("Tom asked to move this lesson"). The lesson's `payer` never changes: a late cancellation is charged to them, and they are told (`lesson_changed_by_parent`). Approving a payment (`/account/pay/:lesson_id`) and confirming a lesson link stay with the payer.
- `GET /account/holidays` is "Holidays" (`Student::HolidaysPage`, `StudentHolidays`; spec, "Student holidays", 9 Dec 2026): the holidays set for the login and their children that haven't ended, and the form that adds one, with `starts_on` and `ends_on` (dates, `YYYY-MM-DD`) and, for a login with more than one person to choose from, `learner_ids[]` (the login's own learner and their children). `GET /account/holidays/review` with those says what the holiday would change and changes nothing (`StudentHolidays::Plan`, `Student::HolidayReview`); `POST /account/holidays` sets it (`StudentHolidays::Set`), one `StudentHoliday` for each learner, covering every coach, and goes back to the page saying "Your holiday, Sat 19 Dec – Sat 9 Jan, is set. Daniel has been told." Each week of an active weekly lesson in the dates becomes a skipped week (reason `student_holiday`), its lesson cancelled when it is made; every other booked lesson in the dates that hasn't started is cancelled the same way (cancellation reason `student_holiday`: free before the coach's window closes, charged inside it, never a penalty point); waiting bookings in the dates are taken back; places in group classes in the dates are given up, and a weekly class makes its later weeks in the dates without the learner (`GroupClasses::ExtendWeekly`). Refusals go back to the form with their sentence: dates that aren't today or later with the last not before the first, nobody ticked ("Tick who is away."), or a holiday of the same person sharing a day ("Chloe already has a holiday in those dates.").
- Each holiday on "Holidays" can be removed or have its dates changed (`StudentHolidays::Change`, `Student::HolidayChangeReview`; spec, "Details of removing or changing a student holiday"), also one a coach set, which covers that coach's lessons only and whose coach is told even when nothing comes back (Joshua, 9 Dec 2026). `GET /account/holidays/:id/remove` asks first and changes nothing; `POST /account/holidays/:id/remove` removes it. `GET /account/holidays/:id/change` with `starts_on` and `ends_on` asks first; `POST` to the same address changes the dates. A holiday that isn't the login's own or a child's is "not found". In the days removed (from today on), each week of a weekly lesson the holiday skipped comes back when it starts more than 24 hours later, wasn't a late cancellation, and the coach's time is still free: its cancelled lesson is confirmed again, and a week with no lesson is made by `Series::Extend`. A week whose time the coach gave away stays skipped with reason `taken`, and one the coach is away for with reason `holiday`. A member of a weekly class gets the place back in each week's class that is open, more than 24 hours away and not full. One-off lessons, places in one-off classes and bookings taken back stay as they are. Days the new dates add are set as a new holiday is. A holiday that has started keeps its first day and, removed, ends the day before today. The page then says, for example, "The holiday is removed. 3 weekly lessons are back on. Daniel has been told." Refusals go back to the list with their sentence: `holiday_over`, `invalid_date` and `holiday_overlaps`.
- `GET /home/history` is "Lesson history" (`Student::History`, `Student::PaymentLine`; spec, "Lesson history", 11 Dec 2026): the family's lessons and group classes that have ended, and booked ones that were cancelled, newest first by month, 20 to a page (`?page=2`), each with how it was paid. A lesson opens `/home/lessons/:id`, which then has a Payment row and leads back here.
- `GET /home/weeks/:id` is a skipped week's page (`Student::SkippedWeekPage`, `SkippedWeeks`; spec, "Picking another time for a skipped week", 9 Dec 2026): the home lists each skipped week of a running weekly lesson the login pays for, or a child's, under "Skipped weeks" until 4 weeks after it, while no other time for it waits or is booked. The page shows suggestions (`Suggestions::OtherTimes`), then the coach's free times as long as the weekly lesson for the next 4 weeks. `POST /home/weeks/:id` with `times[]` (ISO 8601) and an optional `note` asks (`SkippedWeeks::Ask`): one booking (`created_via` `skipped_week`, `make_up_series_id` and `make_up_usual_starts_at` naming the week) at the weekly lesson's rate, place and settings, offering each time (`booking_times` when several, up to the coach's limit for a move, or 12), held on the card as a booking is, and the coach is told (`booking_requested`, with `skipped_date` and, when several, `times`). It then opens the lesson's page. Refusals go back to the page with their sentence (`book_times`, `too_many_times`, `slot_not_offered`, `text_too_long`, card refusals), or to the home for `week_not_open`. A week that isn't the login's, or can't have another time picked any more, is "not found".
- On `POST /:slug/book`, `learner_id` is empty for the person themself, one of their children's ids, or `new` with `child_name` and `child_birth_year` for a child named on the form (`Children.find_or_add`): a name the login already has is that child; a new child needs a birth year. On `POST /l/:code/confirm`, a link marked for a child also takes `birth_year`, required with the child's name.
- `POST /home/lessons/:id/take_back`: the person who asked takes back a booking the coach hasn't answered (`Requests::TakeBack`): it is cancelled with the reason `request_withdrawn`, always free, its hold is let go, and it leaves the coach's Requests list. `GET /home/requests/:id` is a weekly request's own page (it has no lesson until the coach accepts), and `POST /home/requests/:id/take_back` takes the whole request back. Each goes to `/home` saying "You took your request back. Nothing is charged."; one that is no longer waiting goes back to its page with "That request isn't waiting for an answer any more."
- `GET /chat/:slug[?before=<message id>]`: the student's chat with that coach (`Chat::StudentView`). Signed out: the sign-in. Signed in: a page of 30 messages, oldest first, with "Seen", HiCoach's messages by name and the cards; the box to write in, or the block notice. Opening the latest page reads the chat (the coach's screen gets the live signal `{"event": "read", "by": "student"}`). The coach themself is told to answer in the app. A lesson link page has "Message Daniel" too.
- `POST /chat/:slug/messages` (`text`): sends a message as the student (`Chat::Post`); the first one makes the chat. Refused (empty, over 2,000 characters, blocked): the page again with the reason and what was typed, `422`, and nothing is made.
- `GET /chat/:slug/messages`: the latest messages alone, which the open page swaps in when the live connection says something changed. Signed out, it sends the browser back to the chat page.
- `POST /chat/:slug/live_ticket`: `{"ticket": "...", "id": "<conversation id>"}` for the page's live connection (`/cable?ticket=`, then subscribe to `ChatChannel` with that id, as the coach app does). `404` until there is a chat, `403` signed out. These two allow 120 requests a minute from one address.
- `POST /chat/:slug/report` (`reason`): "Report this chat" from the student's side (`reported_by` is `student`). `POST /chat/:slug/block` and `DELETE /chat/:slug/block`: the student blocks the coach, or lifts their own block.

## Notifications recorded (not delivered yet)

The journeys record who is to be told what as `Notification` rows (`kind`, the person, the lesson, series or holiday, and `data`); nothing reads them over the API yet, and `sent_at` stays empty until the notifications slice delivers them by push, email or in the app. Every kind and when it is recorded:

| `kind` | Who | When |
|---|---|---|
| `booking_accepted` | The payer | The coach accepts a booking. `group_class_id` is there when it asked for a group class, which the booking became |
| `booking_declined` | The payer | The coach declines a booking, or a holiday declines it |
| `time_taken` | The payer | Their waiting request lost the time to another the coach accepted (with the time they wanted) |
| `request_expired` | The payer | A booking or series request nobody answered by its deadline |
| `series_accepted`, `series_declined` | The payer | The coach answers a series request (`series_accepted` has `group_class_id`, the first week, when the request asked for a weekly group class; it lists the skipped dates, and for a series that stops where a weekly class starts, `last_at`, `lessons`, `class_from` and `line`) |
| `week_skipped` | The payer | A series week is skipped (taken at acceptance, a series change, or the coach skipping it, or a coach holiday that was set before the series was accepted or that a later extension reaches), with `reason`, `usual_date` and the week's time; not when a holiday is being set, which tells each payer once with `coach_holiday` |
| `reschedule_proposed` | The payer | The coach proposes a new time or a series change |
| `reschedule_accepted`, `reschedule_declined` | Whoever asked; when a parent asked about a lesson another parent pays for, both | The other side answers a reschedule request (a holiday declining a student's request also sends `reschedule_declined`) |
| `reschedule_withdrawn` | The payer | The coach's own waiting proposal is withdrawn because the coach accepted another request for that time |
| `lesson_cancelled_by_coach` | The payer | The coach cancels a lesson, or "This and all future lessons": one notification, listing every lesson cancelled in `lessons` |
| `reschedule_lapsed` | Whoever asked | Nobody answered a reschedule request by its deadline, so the lesson stays as booked; with `starts_at` and `ends_at` (the time asked for), `lesson_starts_at` and `scope` |
| `coach_holiday` | Each payer affected, once | The coach sets a holiday, with `starts_on`, `ends_on`, `resume_on` and `skipped_dates` |
| `coach_holiday_removed` | Each payer with lessons back on, once | The coach removes a holiday, with `starts_on`, `ends_on` (`null` when removed whole, else the day before it was removed), `back_dates` and `cancelled_dates` (`[]`) |
| `coach_holiday_changed` | Each payer with lessons back on or newly cancelled, once | The coach changes a holiday's dates, with the new `starts_on` and `ends_on`, `back_dates` and `cancelled_dates` |
| `lesson_needs_approval`, `lesson_hold_failed`, `lesson_hold_lost`, `lesson_unpaid` | The payer (`lesson_hold_failed`: the coach too) | Also emailed to the payer (`emailed_at` on the notification), unless they stopped reminder emails at `hicoach.app/emails/stop/CODE` |
| `cancellation_waived`, `weather_waived`, `lesson_credit_given` | The payer | The coach waives, or changes a waiver, or gives credit back for a lesson that was taught, with `minutes` and `previous_minutes` |
| `lesson_cancelled_account_off` | The coach and the payer, whichever account is not switched off | HiCoach cancelled a lesson, or ended a weekly lesson, because an account was switched off (spec, "Accounts that are switched off"). Nothing is charged. One for a lesson on its own (`lesson_id` set) and one for a weekly lesson (`recurring_series_id` set), with `starts_at` (the first lesson cancelled, or the weekly lesson's first time when none was made yet), `weekly`, `learner_name`, `coach_name` and `lessons`, `[{"starts_at", "ends_at"}]` for every lesson cancelled. The words for it are "HiCoach cancelled this lesson. Nothing is charged.": never whose account was switched off. In the app only: no email |
| `lesson_changed_by_hicoach` | The coach and the payer | HiCoach's staff changed an upcoming lesson's day and time, length or place, after both sides agreed: `scope` (`this_lesson` or `all_later`), `lessons` (how many were changed), `skipped_dates` (weeks of a weekly lesson the new time couldn't have, usual dates), `starts_at`, `ends_at` and `location_name` now, and `was_starts_at`, `was_ends_at` and `was_location_name` before. The staff's reason isn't sent |
| `credit_extended` | The payer | HiCoach's staff extended a batch of their credit's expiry, with `coach_name`, `sport_name`, `minutes_left`, `expires_on` and `previous_expires_on`: "HiCoach extended your tennis credit with Daniel Reyes to Sun 28 Feb." |
| `link_confirmed` | The coach | The student confirmed a lesson link, with `starts_at`, `learner_name` and `payer_name` (the series for a series link) |
| `lesson_hold_failed` | The payer and the coach | The hold on the payer's card for a lesson was declined, or still wasn't placed 24 hours before the lesson (or when its free cancellation ended, if earlier), so the lesson was cancelled, with `starts_at`, `ends_at`, `learner_name`, `payer_name` and `series_ended` (true when it was the series' third failed hold, which ends the series) |
| `lesson_hold_lost` | The payer and the coach | A lesson lost its hold after its deadline and couldn't be held again, once for each hold lost, with `starts_at`, `ends_at`, `amount_cents`, `coach_name` and `learner_name` |
| `lesson_needs_approval` | The payer | The bank wants the payer to approve the hold for a lesson, sent once, with `starts_at`, `ends_at`, `amount_cents`, `coach_name` and `approve_by` (after which the lesson is cancelled as a failed hold) |
| `lesson_unpaid` | The payer | A lesson went ahead and its card payment didn't go through at its end, so it is owed and the payer can't book until it is paid, with `starts_at`, `ends_at`, `amount_cents` and `coach_name` |
| `link_taken` | The coach | A lesson link closed because the coach accepted another booking for the time, with `starts_at`, `ends_at` and `learner_name` |
| `link_declined` | The coach | The student declined a lesson link (the series for a weekly one), once, with `starts_at`, `learner_name`, `payer_name` (who declined) and `line`: "Lisa declined the lesson on Wed 16 Dec, 5:00 pm." or "Lisa declined the weekly lesson, Thursdays at 9:00 am." |
| `parent_joined` | The parent who sent the link | Someone joined as a parent of their child through "Add another parent", with `learner_name` and `parent_name` (who joined) |
| `parent_removed` | The parent removed | The parent who added them removed them as a parent of the child, with `learner_name` and `parent_name` (who removed them) |
| `lesson_changed_by_parent` | The parent who pays | Another parent of the child changed a lesson or weekly request they pay for, with `change` (`cancelled`, `asked_to_move`, `accepted_move`, `declined_move`, `took_back` or `asked_for_another_time`, which also has `skipped_date`), `parent_name` (who did it), `learner_name` and `starts_at`; for `cancelled` also `ends_at`, `scope` and `lessons` as on `lesson_cancelled_by_student`; for the moves `new_starts_at`, and for a weekly change `scope` and `until_on` |
| `student_holiday_set` | Each coach the holiday changes something with; and a parent who pays for a lesson another parent's holiday cancels. For a holiday a coach set for one student: the student's login, or every parent of a child | A student, a parent or a coach set a holiday: `starts_on`, `ends_on`, `set_by_name`, `waived` (only for a coach's holiday: `true` when the late charges were waived), `learner_names` (who is away, of this coach's or payer's), `lessons` (each cancelled lesson's `starts_at`, `ends_at`, `learner_name` and `charged`), `skipped_dates` (weeks of a weekly lesson with no lesson made yet) and `classes` (each group class place given up: `group_class_id`, `title`, `starts_at`, `learner_name`) |
| `student_holiday_removed`, `student_holiday_changed` | Each coach the change does something with (and the coach of a coach's holiday, always); and a parent who pays when another parent made the change. When a coach changes their holiday for a student: the student's login, or every parent of a child | A student, a parent or a coach removed a holiday or changed its dates: `was_starts_on`, `was_ends_on`, `starts_on` and `ends_on` (the dates now; both null when the holiday is removed whole), `changed_by_name`, `learner_names`, `back_dates` (the dates of the weekly lessons back on), `back_classes` (each weekly class place back: `group_class_id`, `title`, `starts_at`, `learner_name`), `waived` (only for a coach's holiday), and, for days the new dates add, `lessons`, `skipped_dates` and `classes` as in `student_holiday_set` |
| `class_joined` | The coach | Students joined a group class, with `group_class_id`, `title`, `starts_at`, `learner_names`, `payer_name`, and how full it now is (`joined`, `capacity`). `pays_monthly` is `true` when they pay monthly |
| `class_taken` | The coach | A group class closed because its time was booked before anyone joined, with `group_class_id`, `title` and `starts_at` |
| `class_left` | The coach | A student gave up a place in a group class, with `group_class_id`, `title`, `starts_at`, `learner_name`, `payer_name`, `every_week` (the entire series of a weekly class), how full that class now is (`joined`, `capacity`), and `late_charge_cents`, what they pay for cancelling late (else `null`). `last_day` is until when someone who stopped paying monthly keeps their place (else `null`). `account_switched_off` is `true` when HiCoach gave the place up because the student's account was switched off (nothing is charged; the key is absent otherwise) |
| `class_late_charge` | The payer | A place in a class was given up late, so it is paid for when the class ends, with `group_class_id`, `place_id`, `title`, `starts_at`, `learner_name`, `coach_name` and `amount_cents` |
| `class_place_taken` | The payer | Someone else took the place they cancelled late (or the time, for a class everybody had left), so they pay nothing, with the same fields but no `amount_cents` |
| `class_weather_stopped` | Each payer, for each place | Weather stopped a class partway, with the fields of `class_late_charge` (`amount_cents` is what they now pay), `stopped_at` and `played_minutes` |
| `class_place_given` | The payer | The waiting list gave them a place (`GroupClasses::GivePlaces`), with `group_class_id`, `place_id`, `wait_id` (their place in line), `title`, `starts_at`, `learner_name`, `coach_name`, `every_week` (a place in every week of a weekly class), `free_until` (it can be given up free until then, however late that is) and `amount_cents` (the most it can cost, while payments are on). Also emailed. The coach gets `class_joined` with `waiting_list` `true` |
| `class_place_missed` | The payer | A place opened when they were next, and it went to the next in line, with the same fields but no `place_id`, `free_until` or `amount_cents`, and `reason`: `declined`, `no_card`, `owed` or `approval`. They are off the list. Also emailed |
| `class_wait_ended` | Each payer in line, once | The class they were waiting for was cancelled, with `group_class_id`, `title`, `starts_at`, `reason` (as on `class_cancelled`), `every_week` and `learner_names` |
| `class_month_unpaid` | The payer | A month of a weekly class wasn't paid on the 1st, with `group_class_id`, `class_month_id`, `title`, `starts_at` (its first class), `month`, `learner_name`, `payer_name`, `coach_name`, `amount_cents`, `pay_by` and `reason` (`approval`, `no_card` or the bank's own code). Also emailed |
| `class_month_lost` | The payer and the coach | That month still wasn't paid at `pay_by`, so the student's place every week is given up, with the same fields but no `amount_cents`, `pay_by` or `reason`. Also emailed to the payer |
| `class_cancelled` | Each payer with a place, once | Group classes were cancelled: by the coach (`reason` `coach`, with the why the coach picked as `detail`, if any, or the `note` typed in an older app; or `weather`), by a holiday (`holiday`) or by a check for too few students (`too_few`), or by the student who started the class (`starter`; that student isn't told), or by HiCoach because the coach's account, or the account of the student who started the class, was switched off (`account_switched_off`; nobody is charged), with `group_class_id` and `title` (the first class), `starts_at` (a list, one per class cancelled that the payer had a place in), `learner_names` and `every_week` (the coach cancelled this and all future classes). `month_back_cents` is what a payer who pays monthly gets back for them, off the next month or to the card |
| `class_too_few` | The coach | A check for too few students cancelled a class, with `group_class_id`, `title`, `starts_at`, `joined`, `min_students`, `weekly` and `check` (`night_before` for the 8 pm check, `window` for the one when the cancellation window closes) |
| `class_place_lost` | The payer and the coach | A student's place in a class was given up because its payment couldn't be held, with `group_class_id`, `place_id`, `title`, `starts_at`, `learner_name`, `payer_name`, `coach_name`, `weekly_ended` (it was the third time, so they left the weekly class), and how full the class now is (`joined`, `capacity`). Also emailed to the payer |
| `class_needs_approval` | The payer | The bank wants the payer to approve the hold for a place in a class, sent once, with `group_class_id`, `place_id`, `title`, `starts_at`, `learner_name`, `amount_cents`, `coach_name` and `approve_by`. Also emailed |
| `class_unpaid` | The payer | A class went ahead and the card payment for a place didn't go through at its end, so it is owed, with `group_class_id`, `place_id`, `title`, `starts_at`, `ends_at`, `learner_name`, `amount_cents` and `coach_name`. Also emailed |
| `price_rise` | The payer | A new rate rises their recurring class (the series), with `rate_cents`, `previous_rate_cents` and `starts_on` |
| `price_drop` | The payer | A new rate lowers their recurring class from its next lesson, with `rate_cents` and `previous_rate_cents` |
| `price_rise_kept` | The payer | The coach raised the sport's rate for new bookings and their recurring class, cheaper than the new rate, wasn't picked: `rate_cents` (kept), `new_booking_rate_cents`, `previous_new_booking_rate_cents`, and `next_rate_cents` and `next_rate_on` when an earlier rise for the class is still to come (otherwise `null`) |
| `price_rise`, `price_rise_kept`, `price_rise_cancelled`, `rate_rise_for_new_bookings` | The payer | Also emailed, one email a person for each change (`emailed_at`), unless they stopped reminder emails. `price_rise` and `price_drop` carry `cancelled_rate_cents` when they replace a rise the payer was told of; such a `price_drop` is emailed too, any other isn't |
| `price_rise_cancelled` | The payer | A rise planned for their recurring class is called off, or replaced by a change that leaves its rate as it is, with `rate_cents` (kept) and `cancelled_rate_cents` |
| `rate_rise_for_new_bookings` | The payer | The coach raised a sport's rate while the payer has one-off lessons booked or asked for, which keep their price: `sport_id`, `rate_cents`, `previous_rate_cents` and `lessons` (`lesson_id`, `starts_at`, `rate_cents`) |
| `weather_reported` | The payer | The coach reports weather, with `stopped_at`, `played_minutes` and `unplayed_minutes` |
| `student_weather_reported` | The coach | A student or parent reports weather on the lesson, with `stopped_at` (`null` before the start: it asks for a weather cancellation) and `answer_by` |
| `weather_report_accepted` | The student, or both parents of a child | The coach agrees to the weather report, or an hour passes after the lesson with no answer; with `stopped_at` and `answered` (`false` when no answer came) |
| `weather_report_declined` | The student, or both parents of a child | The coach says no to the weather report; with `stopped_at` and `answered` |
| `no_show_reported` | The coach | A student or parent reports that the coach didn't show up, with `answer_by` |
| `no_show_withdrawn` | The coach | The report is taken back before the coach answered |
| `no_show_accepted` | The student, or both parents of a child; the coach too when no answer came | The coach agrees, or the lesson's day ends with no answer; with `answered` (`false` when no answer came) |
| `no_show_declined` | The student, or both parents of a child | The coach says the lesson went ahead; with `answered` |
| `lesson_disagreed` | The other side: the coach, or the student or both parents of a child | One side disagrees about a lesson |
| `lesson_disagreement_answered` | The side that disagreed | The other side sends its reply |
| `lesson_disagreement_files_added` | The other side | One side adds photos or PDFs to what it has sent |
| `lesson_disagreement_decided` | Both sides | HiCoach decides |

A reschedule request that lapses at its deadline tells the side that asked (`reschedule_lapsed`, decided 7 Dec 2026). One that lapses because its lesson was cancelled tells nobody on its own: the cancellation's notification covers it.

## Development login (sample week)

In development, `bin/rails db:seed` loads the design's sample world: Daniel Reyes the coach, his students, lessons, four waiting requests, a holiday (Thu 24 - Sun 27 Dec), earnings, a withdrawal and three chats (all read; nobody has a WhatsApp number). Every date is moved by whole weeks so the sample Saturday (12 Dec 2026) becomes this week's Saturday (Singapore); weekdays and clock times stay as designed.

```
SAMPLE_COACH_PASSWORD='choose-a-password' bin/rails db:seed
```

Sign in as `daniel@example.sg` (the coach) or `lisa.moh@example.sg` (a parent, for the student side) with that password. The seed refuses to run without `SAMPLE_COACH_PASSWORD`, and running it again replaces the sample data instead of adding to it. In every other environment (test, CI, production) `db:seed` does nothing. Never put the password in a file that is committed.

## Server configuration

| Environment variable | Meaning |
|---|---|
| `DEVISE_JWT_SECRET_KEY` | Signs the tokens. Secret Manager in production |
| `GOOGLE_CLIENT_IDS` | Comma-separated Google OAuth client ids a Google token may be issued for |
| `APPLE_CLIENT_IDS` | Comma-separated Apple client ids. It must hold both the app bundle id `com.app.hiCoach` (the audience of iOS tokens) and the Services ID (the audience of Android's web sign-in tokens) |
| `GOOGLE_WEB_CLIENT_ID` | The Google web client id the student pages' "Continue with Google" button uses (also in `GOOGLE_CLIENT_IDS`). Unset: no Google button |
| `APPLE_WEB_CLIENT_ID` | The Apple Services ID the student pages' "Continue with Apple" button uses (also in `APPLE_CLIENT_IDS`); its return URL is `WEB_BASE_URL/auth/apple`. Unset: no Apple button |
| `WEB_BASE_URL` | Where the student pages live, for links and booking page addresses, for example `https://staging.hicoach.app`. Unset: `https://hicoach.app` |
| `MEDIA_BUCKET` | The private Cloud Storage bucket for coaches' photos and videos. Unset: development and tests keep them in memory; production answers `503 media_unavailable` |
| `MEDIA_SIGNER` | The service account that signs the upload and viewing links: the one the backend runs as, with `roles/iam.serviceAccountTokenCreator` on itself. Needed with `MEDIA_BUCKET` |
| `GOOGLE_MAPS_API_KEY` | The Google Maps key for place search, allowed the Places API and the Routes API only (`docs/deploy/staging.md`, step 8). Unset: place search answers `503 places_unavailable` |
| `DATA_GOV_SG_API_KEY` | Optional. NEA's forecasts and rain readings on data.gov.sg answer without a key (6 requests in 10 seconds); a key sent with each request allows more. NEA is read in production only |
| `GOOGLE_CALENDAR_CLIENT_ID`, `GOOGLE_CALENDAR_CLIENT_SECRET` | The Google OAuth web client for connecting coaches' Google Calendars (`docs/deploy/staging.md`, step 11); its redirect URI is `WEB_BASE_URL/calendar/google/return`. Unset: connecting answers `503 calendar_off` |
| `COACH_APP_URL` | Where the coach app is, for sending a coach back after Google's page. Unset: `https://coach.hicoach.app` |
| `CORS_ORIGINS` | Comma-separated addresses of pages allowed to call the API from a browser, for example `https://coach.hicoach.app` (the coach app in the browser). Unset: none. Covers paths under `/api/` only |

If a client id list is empty, every token for that provider is refused.
