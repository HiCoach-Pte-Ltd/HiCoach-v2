# HiCoach v1: what the code says about the data move to v2

12 Dec 2026. Written from the v1 source code only (the Rails backend and the Flutter app). No live
database, AWS account or Stripe account was looked at, and nothing in the v1 code was run. A second
reader checked the first draft against the code; its 44 points were each re-checked and are folded in.

How to read it:

- Sections 1 and 9 are for Joshua and can be read on their own.
- Every number that depends on real data is marked "needs the live database". Section 8 has the
  counting queries that answer them.
- "From code" means it was read in the code but not confirmed against data.
- File paths are relative to the v1 backend root. Paths that start with `v2:` are in this repository's
  `backend/` folder, as it is on `main` (schema version 2026_12_11_180000).

---

## 1. Summary for Joshua

### What v1 is

A Ruby on Rails backend (the API the phone app calls, plus the admin panel) on a PostgreSQL database.
It runs on AWS in Singapore, keeps uploaded files in one AWS storage bucket, takes card payments
through Stripe, sends push through Firebase and email through an ordinary mail server. The phone app is
Flutter. Background work (charging cards, creating weekly lessons, paying coaches) is done by timed
jobs.

### What data it holds

50 tables. The ones that matter:

- accounts: one login per person, plus a coach profile or a student profile
- coach availability: weekly hours, blocked dates
- bookings: one row per lesson, and also one row per package purchase
- weekly lessons
- packages on sale and credit wallets
- Stripe records: saved cards, charges, transfers to coaches
- chats, reviews, favourites, penalty points, promo codes, notifications
- uploaded files: photos, coach videos, certificates, chat media

There are no children or parents in v1. One student is one login.

### What must move

Accounts and logins, coach profiles and rates, weekly hours and blocked dates, upcoming lessons, weekly
lessons, credit balances with their expiry, packages on sale, chat text, reviews, favourites, promo
codes, coach photos and videos, and payment history for the books. Saved cards move through Stripe's
card export to Airwallex, not through the database. Coach payout accounts and push tokens do not move
(already decided in the spec).

### The numbers

None of these can be read from code. Each needs the live database (or Stripe, where it says so).

| Number | Status | What the code tells us instead |
|---|---|---|
| Users, coaches, students | 948 users, 58 coaches, 716 students (8.2 to 8.7, 18 Dec 2026) | A user can have both a coach and a student profile; duplicates are possible because the database does not forbid them |
| Live weekly lessons | 10, of which 3 have no week booked in 3 weeks (18 Dec 2026) | "Live" means status `processing` and not soft-deleted. Some of these are probably stuck (see risk 1) |
| Upcoming lessons at cutover | 10 on 18 Dec 2026: 1 by card, 9 on credit | A weekly lesson has at most its next week booked, so the count is smaller than in v2 |
| Credit hours students still hold | 176.5 hours in 29 live wallets (18 Dec 2026) | One balance per student per coach, in hours, with one expiry date |
| Saved cards, and how many are usable | 57 cards, 51 users (18 Dec 2026); cards issued outside Singapore need Stripe | v1 does not store the card's country |
| Money still owed to coaches | 1 transfer, $110.40 (18 Dec 2026); check in Stripe | v1 does not keep Stripe's ID for transfers or refunds |
| Students charged and not refunded | none flagged (18 Dec 2026); check in Stripe | A code fault makes this likely (see risk 5) |
| Size of the files to copy | 1,043 files, 165 MB (18 Dec 2026) | Only original files are listed there; resized copies in the bucket are not |
| The live platform fee | 8% (18 Dec 2026) | Default in code is 10%. v1 has charged 8% since Jan 2026 (8.51). v2 replaces it with 3.6% + S$1 (3.6% + S$0.50 + S$0.50 an hour on a package; docs/requirements.md, Fees and payments, Decided 11 Dec 2026) |

### Biggest risks for the move

1. **Weekly lessons are stored thinly, and some are probably stuck.** v1 keeps one row per weekly
   lesson with a time of day in UTC and a "next time" pointer. The actual lesson is only booked 32 to 56
   hours ahead. A skipped week leaves no record and a moved week keeps no trace of its usual time.
   From code, any weekly lesson that starts before 8:00am Singapore time and ends at or after it could
   not be re-booked by v1 at all, and a weekly lesson whose pointer has fallen into the past is never
   picked up again. Both still look live. Section 4 has the import rule and the list of cases a person
   must check.
2. **v2 books further ahead.** v2 creates 4 weeks of lessons. On import day each weekly lesson will
   reserve up to 4 weeks of credit where the student has credit, or one card hold (v2 holds a card 6
   days before a lesson, not 4 weeks).
3. **Credits have no history, and v2 handles them differently.** A v1 wallet is one number. v1 deletes
   expired wallets every hour, and deletes a coach's wallets when the coach's account is switched off,
   with no record. v1 takes credit off at booking; v2 keeps the full amount and records what each lesson
   reserves. v2 also re-checks credit every time a lesson or cancellation is saved, so the import has
   to write its rows in a way that does not trigger that (section 3, "Import rule for credits").
4. **Coaches were already paid for package credits.** v1 pays the coach the whole package price at the
   first weekly payout after purchase. Imported credit must not earn the coach a second time. v2
   already behaves this way for credit that has no purchase record, so the rule is simply to import it
   without one.
5. **Wrong refunds and free credit in v1's data** (money faults, from code):
   - a student charged for a lesson that was already cancelled is never refunded automatically, and the
     coach is probably paid for it too;
   - some credit balances include hours that were never paid for, and some coaches were paid for
     lessons that were never charged (the cause is in the private notes, because it can be repeated
     on the live app);
   - a refund made in the Stripe dashboard on an upcoming lesson makes v1 cancel the lesson as if the
     student had cancelled, which can add credit on top of the refund.
   These need counting and checking in Stripe before balances are imported.
6. **Stripe money in flight on cutover night.** Card holds and charges are timed jobs held in memory
   storage (Redis), not in the database. v1 has no server-side maintenance switch: its timed jobs keep
   running whatever the app shows. If they are not stopped before the final copy, v1 keeps creating
   weekly bookings, placing new Stripe holds and deleting wallets after the data was copied
   (section 5).
7. **v2 has no place yet for several things the spec says are kept:** reviews, favourites, promo codes
   and banners, payment history, and smaller items. They are listed as spec gaps in section 3 and as
   questions in section 9.

### What surprised us

- The default platform fee in code is 10%, not the 7% in the spec. The live setting decides.
- The spec says v1 creates weekly lessons 14 days ahead. The code books them 32 to 56 hours ahead.
- The spec says a weekly lesson ends after 3 failed payments. In the code a failed charge adds no
  strike. A strike is a week v1 could not book because the student had no usable card.
- One failing weekly lesson can stop the nightly job for every weekly lesson after it, with nothing
  shown to anyone.
- Disputes: v1 has admin screens for disputes but no code that creates one, so those tables are
  probably empty.
- Hot Slots (removed in v2) are woven into bookings; past ones still import as ordinary lessons.
- v1 has no server-side maintenance mode.

### Security

Security weaknesses were found in the live v1 app and reported to Joshua privately on 12 Dec 2026; the
details are kept in the private HiCoach-v1 repository (docs/security-notes.md).

What matters for the move itself:

- Apple and Google sign-in identities stored by v1 must be re-verified by v2, not trusted as they are
  (question 9.12).
- Every v1 key, password and signing secret is to be changed at cutover, as the cutover plan already
  says.
- Developer test accounts may exist in production and must be left out of the import (query 8.8).

---

## 2. Tables in v1

Source: `db/schema.rb`, version 2026_05_25_110854, 50 tables, 79 migrations. All primary keys are UUIDs
except `allowlisted_jwts` (bigint) and `users_roles` (no key). All times are stored in UTC
(`config/application.rb`). Statuses are plain text columns (the `enumerize` gem), never integers.

### In use

| Table | What it holds | Key relations | Notes |
|---|---|---|---|
| users | One row per login: email, password hash, first and last name, Apple and Google IDs, notification settings (jsonb), time zone, `active`, `deleted_at`, `deactivate_at` | has one coach, one student, one stripe_credential; many payment_methods | Columns no code uses: `facebook_uid`, `otp_secret`, `consumed_timestep`, `otp_required_for_login`; `payment_provider` is always "stripe" |
| roles, users_roles | Role names (admin, coach, student) and who has which | users_roles has no primary key and no foreign keys | One role per user is intended (`app/models/user.rb` replaces all roles when one is given) |
| allowlisted_jwts | Sign-in tokens still valid | user | Purged daily. Not for import |
| coaches | Coach profile: bio, date of birth, gender, phone, hourly rate, languages[], age_ranges[], verified, rating, hidden_from_search, penalty totals, deleted_at | belongs to user; has schedule, packages, bookings, wallets, locations, experiences, reviews | |
| students | Student profile: date of birth, gender, phone, deleted_at | belongs to user; has bookings, wallets, locations, recurring lessons | |
| schedules | One per coach: buffer minutes between lessons, "same time every day" switch | coach | |
| weekly_availabilities | Coach's weekly hours: weekday name, start and end as full datetimes (only the time of day matters) | schedule | |
| daily_availabilities | Hours used when "same time every day" is on | schedule | |
| specific_date_availabilities | One calendar date per row: blocked (`unavailable = true`) or with special hours; has its own `time_zone` text | schedule | |
| specific_date_availability_slots | The special hours for such a date | specific_date_availability | |
| lesson_sessions | The coach's calendar as generated 1-hour slots about 2 months ahead, with a status and, when booked, the student | coach, student (nullable) | Generated data, rebuilt and destroyed by jobs. Not a source of truth for the import |
| bookings | One row per booked lesson or per package purchase: student, coach, status, price (`sub_total`), fee (`tax`), promo, start time, cancel details, Stripe intent ID, `weekly_repeat`, refund text, `short_id` (the reference users see), deleted_at | student, coach, lesson_package (nullable), payment_transaction (nullable) | The central table |
| booking_items | Lines of a booking: one per 1-hour slot, or one for the package or hot slot; price, credits (float hours), minutes, and a jsonb snapshot of the slot | booking; polymorphic `bookable` (LessonSession, LessonPackage, HotSlot) | |
| recurring_lessons | One row per weekly lesson (section 4) | coach, student | |
| recurring_lesson_items | Links a weekly lesson to each booking it produced | recurring_lesson, booking (nullable) | Status is written as `paid` for every booking, even one still waiting for the coach. It does not mean the lesson was paid |
| lesson_packages | Packages a coach sells: name, credits (hours), discount %, status, deleted_at | coach | No price column: price is the coach's current hourly rate x credits, less the discount |
| wallets | Credit balance per student per coach: available and total credits (float hours), unit_price, expired_at | student, coach; no unique index on the pair | Expired rows are deleted hourly |
| payment_transactions | Stripe money records: amount in cents, currency, intent ID, charge ID, type, status, parent row | user (payer), coach, polymorphic `payable` (the booking) | `stripe_transfer_id`, `stripe_payout_id`, `payout_status` are never written |
| payment_methods | Saved cards: Stripe payment-method ID, brand, last 4, expiry, default, active | user | |
| stripe_credentials | Per user: Stripe customer ID (payers), Stripe Express account ID and KYC flags (coaches) | user; no unique index | Old card columns here are leftovers |
| cancellation_reasons, cancellation_reason_translations | Editable list of reasons shown when cancelling, with wording per role | bookings | Reference data |
| cancellation_requests | A student's late weather cancellation waiting for the coach's answer | booking, coach, student | |
| hot_slots | Discounted last-minute slots | lesson_session, coach | Feature removed in v2 |
| demerits | One row per penalty event | coach, booking | |
| reviews | Rating 1 to 5 and comment, with photos | author (user), coach, booking (optional) | Deleted when the coach's account is switched off |
| favorites | A user's favourite coaches | user, coach | Booking a coach adds them automatically |
| conversations, participants, messages, message_reads | Chat threads, who is in them, messages (text may be empty when only files were sent), who has seen what | users | Includes user-to-admin chats |
| notifications | In-app notification list | user | |
| notification_tokens | Push tokens | user | Not for import (spec) |
| locations | Addresses with latitude and longitude: a coach's (up to 5), a student's (up to 5), and a copy of the student's default address on each booking | polymorphic | No Google place ID |
| promotions, promotion_usages | Promo codes and how often each student used one | | No screen or API creates a code; rows come from seeds or by hand |
| promotion_banners | Banner images shown to students | | Same: nothing in the app creates them |
| categories, categorizations | Six fixed coach tags and which coach has which | | Reference data |
| experiences | Coach's "playing" and "coaching" texts: description. The columns were seen on 2 Jan 2027; that resource holds the kind and experienceable is the coach is a guess | experienceable (a coach) | |
| achievements | Bullet points on a package | lesson_package | |
| platform_settings | Key and value settings: commission_rate, payout_schedule, late_policy, terms, privacy policy, community guidelines | | `platform_fee_percentage` exists but no calculation uses it |
| active_storage_blobs, active_storage_attachments | Rails' file records: one blob per file, one attachment linking it to a record | polymorphic | |

### Looks dead

| Table | Why |
|---|---|
| disputes, dispute_messages, dispute_actions | No code or API route creates a dispute; the admin actions are unfinished stubs and the detail page is an empty file. Probably zero rows: needs the live database (8.49) |
| active_storage_variant_records | Variant tracking is switched off (`config/initializers/active_storage.rb`). Resized images are still made, so untracked copies can sit in the bucket |
| action_text_rich_texts | No model uses rich text |

A `subscriptions` table was dropped in migration `20250725051452_drop_subscriptions_table.rb`.

Two jobs exist but are never scheduled or called: `app/jobs/bookings/destroy_unpaid_bookings_job.rb` and
`app/jobs/bookings/mark_capture_bookings_job.rb`. Because the first never runs, abandoned package
checkouts (bookings stuck in status `booked`) probably pile up: needs the live database (8.21).

---

## 3. Mapping to v2

v2 has ideas v1 does not: a learner separate from the payer (children and parents), a sport on every
lesson, package and credit, a cancellation window per coach, and Airwallex records. v1 is tennis only,
one student per login.

### Accounts

| v1 | v2 | Notes |
|---|---|---|
| users | users | `email` as is; check for addresses that differ only by upper and lower case (8.4). `first_name` + `last_name` become `name`; v2 requires a name and v1 allows both blank, so a fallback rule is needed (question 9.14). `encrypted_password` copies as is: both sides use Devise bcrypt with no pepper, so existing passwords keep working; rehearse this. Roles: v1 role rows become v2's `roles` list. `settings`, `time_zone`, sign-in tracking: no place, not needed |
| users.google_uid, apple_uid | users.google_uid, apple_uid | v2 has unique indexes on both and v1 has none, so duplicates would stop the import (8.4). v2 must verify each Apple or Google sign-in itself and not treat a stored v1 ID as proof (question 9.12) |
| users with `deleted_at` | not live accounts | v1 "deletes" by renaming the email to a marker form and blanking the social IDs (`app/operations/auth/profile_deletion_operation.rb`). Their past lessons and payments still point at them. Follow `docs/data-retention.md`, "Closed accounts" |
| users with `deactivate_at` or `active = false` | decision needed | v1 has three "off" states. v2 `users` has no such column; `booking_stops` is the nearest idea (question 9.15) |
| admin users | staff_members | v2 keys staff by email |
| students | learners, with the same user as payer | One learner per student, `user_id` set, `name` from the user. `dob` to `birth_year` only if wanted. `gender`: no place. `phone_code` + `phone_number` become `users.whatsapp_number`; v1 does not validate the number, so some will not fit v2's format (8.7) |
| coaches | coach_profiles + coach_sports | `bio` as is. `hourly_rate` (decimal dollars) x 100 becomes `coach_sports.hourly_rate_cents` for Tennis. `verified` becomes `verified_at` (v1 has no date). `slug` is required and unique in v2; v1 has none, so one is generated. Photo: the user's avatar becomes `photo_key`. Videos: v1 has two (`intro`, `student_showcase`), v2 has one `video_key`. `dob`, `gender`, `languages`, `age_ranges`, certificates: no place. `rating` and `hidden_from_search` are worked out in v2 |
| every coach and student pair that has a booking, a wallet or a weekly lesson | **coach_students** | v2's "the coach's Students" list (`v2: app/models/coach_student.rb`). One row per pair: `payer_id` is the student's user, `learner_id` their learner, `joined_on` the Singapore date of their first booking with that coach, `invited_by_coach` false. Without these rows the coach's student list, earnings by student and student holidays are empty. (Added after the second reading.) |
| a user with both a coach row and a student row | one user, coach_profile + learner | Possible in v1; count needs the live database (8.5) |

### Availability

| v1 | v2 | Notes |
|---|---|---|
| schedules + weekly_availabilities | weekly_availabilities (weekday 1 to 7, start_minute, end_minute, Singapore time) | v1 stores the time of day in UTC and the weekday as a name. From code the name is the local weekday while the time is UTC (`app/models/lesson_session.rb`, scope `exact_time_and_weekday_with`), so 7am Monday in Singapore is "monday" with 23:00. Check the hour spread before fixing the rule (8.40) |
| daily_availabilities (coaches with `same_time_everyday`) | weekly_availabilities | Seven rows, one per weekday |
| specific_date_availabilities, blocked | coach_holidays (date range, `set_at` required) | One day each; merge neighbours. v1 checked a block against the UTC date of the lesson start, so for lessons before 8am v1 looked at the previous day. v2 checks real overlap, which is the right behaviour but can differ from what v1 did |
| specific-date rows with special hours | single_date_hours | Built 24 Dec 2026 (spec gap 7) |
| schedules.buffer_time_minutes | coach_profiles.travel_minutes (nearest idea) | v1 values: 0 to 30 in steps of 5 |
| lesson_sessions | not imported | Generated calendar |

### Lessons

| v1 | v2 | Notes |
|---|---|---|
| bookings where `lesson_package_id IS NULL` | lessons | `starts_at` = `bookings.start_at`. v1 has no end column: use start + the sum of `booking_items.duration_minutes`, or the latest `end_time` in the items' snapshot. Do not rely on `lesson_sessions` for old bookings. `payer_id` = the student's user, `learner_id` = their learner, sport = Tennis. `rate_cents`: v1 stores no hourly rate per booking; work it out from `sub_total` and the minutes. `cancellation_window_hours`: v1 has one platform setting (`late_policy`, default 24). `court_booker` = "student" (spec). `location_name` from the booking's own address copy; `place_id` stays empty. `created_via` = `series` for weekly bookings, else `student_booking` |
| booking status | lesson status | `waiting_for_confirmation` to `waiting_for_coach`; `upcoming` to `confirmed`; `completed` to `completed`; `cancelled` to `cancelled`; `cancellation_pending` has no match and is best cleared before cutover; `booked` is an unpaid checkout and is not imported; `refunded` can only be set by hand in the admin panel |
| a booking that was moved | lessons.original_starts_at, times_rescheduled | v1 overwrites the time and keeps no record, so a move is only visible on weekly occurrences (section 4). A moved v1 booking keeps its old price per slot and its fee is recalculated at the current rate. Its timed hold and charge are not moved with it (from code), so a moved card lesson may have been held and charged at the old time |
| cancel fields on bookings | cancellations | v2 needs `reason` from a fixed list and `inside_window`. Mapping: v1 reason type `failed_card` to `failed_hold`; a request the coach never answered (cancelled by the overdue job) to `no_answer_from_coach`; cancelled with its weekly lesson to `series_cancelled`; otherwise `student` or `coach` by who cancelled. Two cautions: do not record past v1 weather cancellations as `weather` (question 9.6), and `failed_hold` on a weekly occurrence counts towards v2 ending that series (question 9.7) |
| bookings.short_id | no place | The booking reference users and support see. Spec gap 13 |
| bookings.promotion_code, promotion_rate, tax, tax_percentage | no place on a lesson | History only |
| hot-slot bookings | lessons | Past ones as history. Any still open at cutover need a decision; they are at most 72 hours ahead |
| recurring_lessons, recurring_lesson_items | recurring_series, lessons | Section 4 |
| cancellation_requests (pending) | nearest: student_weather_reports | Not mapped. Simplest is to have none open at cutover |
| demerits | penalty_points | v2 reasons: `late_cancellation` becomes `cancelled_within_24_hours`, `other` becomes `added_by_staff`. One point per lesson in v2. v1 resets 30 days after the last point, v2 counts 14 days, so only recent ones matter |

### Packages and credits

| v1 | v2 | Notes |
|---|---|---|
| lesson_packages | packages | `credits` becomes `hours`; v2 allows 2 to 100 only (8.31). `price_cents`: v1 stores no price, so it is worked out from the coach's current rate and the discount; v2 also checks the price against its fee rule. `status`: `active` stays, `inactive` becomes `paused`; skip soft-deleted rows. `payout` = "upfront" matches what v1 does. `name`, `description`, thumbnail, achievements: no place |
| bookings with `lesson_package_id` and status `completed` | package_purchases, or history only | v1 marks a purchase "completed" when the card is charged. v2's `intent_id` is Airwallex-shaped and unique. Question 9.3 |
| wallets | credit_batches, plus credit_uses for upcoming credit lessons | See the rule below |

**Import rule for credits.** This replaces the draft's rule. It is written against how v2 behaves:

- v2 runs `Credits::Settle` whenever a lesson is saved with a new status or time, whenever a
  cancellation, weather report or credit refund is saved, and at each lesson's end before the card is
  charged (`v2: app/models/lesson.rb`, `cancellation.rb`, `app/jobs/card_charges_job.rb`).
- Settle makes an open lesson reserve credit "as far as the credit goes", whatever way the lesson was
  paid in v1, and gives new 52-week credit for a cancellation with reason `weather`
  (`v2: app/services/credits/settle.rb`).
- So creating lessons or cancellations the normal way during the import would change balances.

The rule:

1. **Batches first.** One `credit_batches` row per v1 student and coach pair. Add duplicate wallets for
   the same pair together and keep the latest expiry.
2. **Minutes.** Batch minutes = v1 `available_credits` x 60, rounded to whole minutes, plus the minutes
   of step 4. Do not use `total_credits`.
3. **Other fields.** `sport` = Tennis. `expires_on` = `expired_at` as a Singapore date. `added_at` is
   required in v2: use the wallet's `updated_at`. `package_purchase_id` stays empty: this is what stops
   v2 paying the coach again (`v2: app/services/packages/earn.rb` pays only when the batch has a
   purchase). `source` must be one of v2's values; `package` is the closest (question 9.4). `lesson_id`
   stays empty.
4. **Open credit lessons.** For each v1 booking paid by credit that is still open
   (`waiting_for_confirmation`, `upcoming`, `cancellation_pending`): write one `credit_uses` row,
   status `reserved`, for exactly the imported lesson's length in minutes, and set
   `lessons.reserved_credit_minutes` to the same number. The use must equal the lesson's length, or
   Settle will take more or give some back the next time it runs.
5. **Insert without callbacks.** Lessons, cancellations and uses are written with `insert_all` (or
   plain SQL), not `create!`. Nothing in v2's booking, cancelling or settling code runs during the
   import. Because validations are skipped too, the importer must itself meet every NOT NULL and value
   list. If the admin panel should show a history line for imported lessons, the importer writes the
   `lesson_events` row itself.
6. **Past lessons get no credit rows.** v1 has no ledger, so there is nothing to record for them.
7. **Check before extending weekly lessons.** For every student, v2 "credit left" (batch minutes less
   reserved uses) must equal v1 `available_credits` x 60. Run this check before step 9 of the weekly
   rule in section 4, because that step makes weekly lessons reserve up to 4 weeks of credit and the
   numbers will then differ on purpose.

What this rule cannot fix, and Joshua should know:

- **Card payers who also hold credit.** In v1 a lesson is paid by card or by credit, chosen at booking.
  In v2 every lesson uses credit first. A v1 student who pays by card but has credit with that coach
  will see that credit used for their imported lessons, at the latest when each lesson ends. This is
  v2's decided rule, not an import fault (question 9.5).
- **v1 expiry is one date for the whole wallet**, pushed to 52 weeks from now by every purchase and
  every refund (`app/helpers/booking_helper.rb`, `app/operations/bookings/student_refund_operation.rb`).
  v2 keeps one date per batch. The imported batch simply carries v1's date.
- **Balances may already be wrong in v1** (section 7, "Money faults"). The import carries what v1 shows.
- **Unpaid package transfers.** A coach whose Stripe account was not connected has not been paid for
  packages sold; the row stays `pending` (8.33). That money is owed outside the import.

### Payments

| v1 | v2 | Notes |
|---|---|---|
| payment_methods + stripe_credentials.customer_id | payment_cards + users.airwallex_customer_id | Not a database copy. They are the lookup key for Stripe's card export; v2 rows are made from what Airwallex returns (section 5) |
| stripe_credentials, coach side | nothing | Coaches enter a bank account in v2 (spec) |
| payment_transactions | no place | v2's money tables are Airwallex-shaped (`payment_card_id` required). Spec gap 4 |
| platform_settings | none | v2 fees are in code (`v2: app/services/fees.rb`). The terms, privacy and guidelines texts live here in v1 |

### Chats, reviews, the rest

| v1 | v2 | Notes |
|---|---|---|
| conversations + participants | conversations (one per coach and person, unique) | Import two-person coach and student threads only; merge when the same pair has more than one (8.43). Admin chats: no place |
| messages | messages | `content` becomes `body`. v2 requires text and allows 2,000 characters at most (8.44). Messages with only a photo have no text: skip them or use a placeholder. Media is not carried (decision 20). `sent_by` from the sender's role |
| message_reads | conversations.coach_read_at, person_read_at | Latest `seen_at` per side |
| reviews, favorites, promotions, promotion_usages, promotion_banners | no place | Spec gaps 1 to 3 |
| notifications | not imported (suggested) | Different shape; v2 keeps 90 days |
| notification_tokens | none | Decided: registered again in v2 |
| locations of coaches and students | no place as address books | v2 `places` needs a Google place ID, which v1 never stored. Only the text goes into `location_name` |
| experiences, achievements, categories | no place | Categories could become `coach_profiles.tags` |
| disputes | disagreements | Probably empty in v1 |
| hot_slots, cancellation_reasons, allowlisted_jwts | none | |

### No place in v2 yet: spec gaps for Joshua to decide

The spec says each of the first four is kept. v2's schema on `main` has no table for them.

1. Reviews and ratings.
2. Favourite coaches.
3. Promo codes, how often each student used them, and banners.
4. Payment history: Stripe charges, refunds and transfers to coaches, and past package purchases.
5. Coach extras: languages, age groups, experience texts, certificates, the second video, the six tags.
6. Saved addresses of students and coaches, with their coordinates.
7. A coach's special hours on a single date.
8. Each user's notification switches.
9. Account states: switched off by an admin, and self-deleted.
10. A fitting "where it came from" value for imported credit.
11. Admin-to-user support chats.
12. Package name, description, picture and bullet points.
13. The booking reference (`short_id`) users and support quote.

Not a gap after all (changed since the draft): a "coach already paid" flag for imported credit is not
needed (rule step 3), and a strike counter for weekly lessons is not needed because v2 counts failed
holds from its cancellation records (section 4).

---

## 4. Weekly lessons

### How v1 stores them

Files: `app/models/recurring_lesson.rb`, `app/models/recurring_lesson_item.rb`,
`app/operations/recurring_lessons/create_recurring_lesson_operation.rb`,
`app/operations/recurring_lessons/create_recurring_lesson_booking_operation.rb`,
`app/jobs/recurring_lessons/schedule_job.rb`, `config/schedule.yml`.

**recurring_lessons**, one row per weekly lesson:

- `coach_id`, `student_id`.
- `status`: `processing` (running) or `cancelled`. `deleted_at` is set when the coach's account is
  switched off or deleted, or the student deletes their account, without changing the status. So "live"
  means `status = 'processing' AND deleted_at IS NULL`. An admin switching off a student does not stop
  that student's weekly lessons.
- `interval`: the only code that creates a row writes `weekly`.
- `recurrence_times`: a jsonb list with one entry per booked 1-hour slot,
  `{"start_time": "HH:MM", "end_time": "HH:MM"}`, in UTC, with no date and no weekday.
- `start_time` (column): the start of the very first lesson. The model defines a method with the same
  name that returns something else, so read the raw column.
- `next_time`: the UTC instant of the next week's first slot. Set to the first lesson + 1 week, then
  moved on a week at a time.
- `demerit_points`: strikes. At 3 the weekly lesson is cancelled. See "What a strike is" below.
- No weekday column, no end date, no place, no price.

**recurring_lesson_items**, one row per week that became a booking: `recurring_lesson_id`, `booking_id`,
`status`. Both places that write a row set `paid`, even for a first booking the coach has not accepted.
`cancelled` is set when the booking is cancelled. `pending` is only the column default.

**How weeks are made.**

1. The student books slots with "repeat weekly" on. This makes a normal booking (`weekly_repeat` true,
   waiting for the coach) and, in the same step, the weekly-lesson row with status `processing`, before
   the coach has answered.
2. Later weeks are not bookings. v1 only marks the coach's generated calendar slots as `recurring` so
   nobody else can book them.
3. Every day at 16:00 UTC (midnight in Singapore) a job looks at each live weekly lesson whose
   `next_time` falls between today 00:00 UTC and the end of the day after tomorrow. For each it makes
   that week's booking, already `upcoming` with no coach approval, paid by credit if the first booking
   was by credit and the wallet has enough, otherwise by card. It then moves `next_time` on a week.
4. So each week is booked between 32 and 56 hours before it starts, and the card hold follows 23.5
   hours before the start. At any moment a weekly lesson has at most its next week as a real booking.
5. If the step fails (date blocked, time outside the coach's hours, slot taken, no card), nothing is
   recorded and `next_time` still moves on a week.

Review note on point 4: the second reader worked this out as 56 to 80 hours. The job that runs on day D
takes every `next_time` up to the end of day D+2, so a week is first picked up by the run two days
before its UTC date, which is 32 hours plus the lesson's UTC time of day (`schedule_job.rb`, lines
12 to 16). The draft's "0 to about 3 days" was also wrong.

**What a strike is.** A strike is added only when the nightly job cannot book the week because the
student has no usable card, or the first booking was by credit and there is now neither enough credit
nor a card (`schedule_job.rb`; `create_recurring_lesson_booking_operation.rb`). A failed card hold or
charge happens later, in a different job. It cancels that one booking and switches the card off, and
adds no strike. The strike then comes the following week, because the card is off. Strikes never reset.

**Skips, moves and cancellations.**

- Skipped week: no record. Either the booking was made and then cancelled (booking `cancelled`, item
  `cancelled`), or it was never made (nothing at all).
- Moved week: the booking's slots and `start_at` are overwritten. The usual time is not kept.
- Cancelling the weekly lesson: status `cancelled`; only bookings still waiting for the coach are
  cancelled with it. A week already `upcoming` stays booked.
- First booking declined or never answered: only the item is marked cancelled. From code the weekly
  lesson stays `processing` and keeps making bookings every week.
- Price: each week is priced at the coach's rate on the day it is booked.

**Four faults in v1 that the import must expect** (from code; confirm with the queries in section 8):

1. **Lessons around 8:00am Singapore time cannot be re-booked.** Each "HH:MM" is put on the UTC date of
   `next_time` (`app/helpers/date_time_helper.rb`, `parse_time_for_date`). 8:00am in Singapore is 00:00
   UTC. A single 7:00 to 8:00am lesson is stored as 23:00 to "00:00", and its end is rebuilt 23 hours
   before its start. A two-hour 7:00 to 9:00am lesson gets its second hour a day early. This affects
   every weekly lesson that starts before 8:00am and ends at or after it, including one that ends
   exactly at 8:00. The availability check compares times of day only, so these weeks most likely fail
   as "outside the coach's hours", which adds no strike. Such weekly lessons look live but may have
   produced no bookings since their first week (8.12, 8.58).
2. **A weekly lesson whose `next_time` is in the past is never picked up again.** The job only looks
   two days ahead and never behind. If the job misses three daily runs, the row stays `processing`
   forever (8.57).
3. **One failing row stops the rest.** The job has a single error handler around the whole loop
   (`schedule_job.rb`, lines 41 to 44). An error on one weekly lesson ends that night's run for every
   one after it, which is one way fault 2 happens.
4. **A weekly booking can exist with no occurrence record.** The step that records the occurrence and
   moves `next_time` on swallows its own errors and the caller ignores the result
   (`create_recurring_lesson_operation.rb`, line 17;
   `create_recurring_lesson_booking_operation.rb`, line 170). The booking is still saved (8.54).

Review note on fault 4: the second reader added that the same week could then be booked twice the next
day. From code that is unlikely: the week's calendar slots are already marked as taken, so the second
attempt finds no free slot and fails. The missing record is the real risk.

### How v2 stores them

`recurring_series`: weekday 1 to 7, `start_minute` and `duration_minutes` in Singapore time, `starts_on`,
status, rate, payer, learner, sport, place, court booker. Lessons are real rows made 28 days ahead by
`Series::Extend`, which only works on a series whose status is `active`. Each lesson carries
`recurring_series_id` and `series_usual_starts_at` (unique per series). A week that already has a
lesson in any status, matched on exactly that value, is never made again. A skipped week is a
`series_weeks` row, which needs a `reason` from a fixed list. Card holds are placed 6 days before a
lesson. A series ends after 3 lessons cancelled with reason `failed_hold`, counted over its whole life
(`v2: app/services/payments/hold_failed.rb`).

### The import rule

Order matters. Steps 1 to 8 write rows without callbacks (see the credit rule, step 5). Step 9 is the
first time v2's own code runs.

**Step 1. Pick the rows.** A v1 weekly lesson is a candidate when `status = 'processing'`,
`deleted_at IS NULL`, `interval = 'weekly'`, and both the coach's and the student's accounts are live
(not deleted, not switched off).

**Step 2. Set aside the ones a person must check.** Do not import these automatically. Put them on a
list with the reason:

- a. `next_time` is earlier than today 00:00 UTC: stopped in v1 (fault 2).
- b. Its times cross 00:00 UTC: any slot whose `end_time` is "00:00" or earlier than its `start_time`,
  or any later slot that starts earlier than the first (fault 1).
- c. Its slots are not back to back.
- d. It is more than 3 weeks old and no week was booked in the last 3 weeks.
- e. Its latest booking that was not cancelled is on a different Singapore weekday than the pattern, or
  starts more than 30 minutes away from it.
- f. Its first booking was declined, cancelled or never answered, and no later week was ever booked
  (question 9.8).

**Step 3. Work out the time.** Convert `next_time` to Singapore time. `weekday` is its ISO weekday
(Monday = 1). `start_minute` is hour x 60 + minute. `duration_minutes` is the total length of
`recurrence_times`, where an end of "00:00" means midnight. This is the full slot. Real v1 lessons can
start up to 30 minutes later because of the coach's buffer; that shows on each booking, not on the
pattern (question 9.9).

**Step 4. Set the series fields.**

- `status` = `active`. v1 treats every such row as running.
- One exception: when the only booking is the first one and it is still waiting for the coach, import
  the series as `waiting_for_coach` with that lesson `waiting_for_coach`. When the coach accepts in v2,
  v2 confirms the lesson and creates the following weeks itself.
- `starts_on` = the Singapore date of the first lesson (the raw `start_time` column), or the earliest
  imported week's usual date if that is earlier. It must not be later than any imported week, or v2
  will not recognise that week as part of the series.
- `payer` = the student's user, `learner` = their learner, `sport` = Tennis, `repeats` = "weekly",
  `court_booker` = "student".
- `rate_cents` = the coach's current hourly rate (v1 locks no rate).
- `cancellation_window_hours` = v1's `late_policy` value.
- `location_name` = the student's default address text, which is what v1 copies onto each week's
  booking.

**Step 5. Attach the weeks that exist.** Every booking linked through `recurring_lesson_items` becomes
a lesson of the series. Also look for bookings with `weekly_repeat = true` and no item row (fault 4),
and attach each to its series when coach, student, Singapore weekday and time match. Any that match no
series import as one-off lessons.

**Step 6. Give each attached lesson its week.** `series_usual_starts_at` must be exactly the value v2
works out: midnight Singapore time on the week's usual date, plus `start_minute`
(`v2: app/services/series/occurrences.rb`). Use that formula, or call `Series::Occurrences#for_usual`
and check the answer is not nil. A value that is off by one minute makes v2 create a second lesson for
that week, which would also reserve credit a second time.

- Which week a booking belongs to: for the first booking, the week of the raw `start_time` column. For
  every later one, the first usual start after the item's `created_at` (v1 books each week 32 to 56
  hours before it). Do not read the week off the booking's own time, because the booking may have been
  moved.
- A lesson whose real start differs from its usual start was moved: set `original_starts_at` to the
  usual start and `times_rescheduled` to 1. No `series_weeks` row is needed. v2 knows the week is taken
  from the lesson itself.
- A cancelled week imports as a cancelled lesson with its `series_usual_starts_at`. That is what stops
  v2 from creating the week again.
- If two bookings fall in the same week, attach the first and import the other as a one-off lesson.
  v2 allows one lesson per series week.

**Step 7. Mark the weeks v1 skipped.** A usual start between now and `next_time` that has no booking is
a week v1 tried and could not book. Write a `series_weeks` row with status `skipped` so v2 does not
book it at under two days' notice. `reason` is required and must be one of v2's values (question 9.10).
Weeks from `next_time` onward are left for v2.

**Step 8. Import blocked dates as coach holidays** before step 9, so v2 skips those weeks itself.

**Step 9. Fill forward.** Run `Series::Extend` for each imported `active` series (v2's daily
`ExtendSeriesJob` does the same). It creates each missing week up to 28 days ahead as a confirmed
lesson. It sends nothing itself, but every lesson it creates goes through v2's normal code: credit is
reserved where the payer has credit with that coach, and a history line is written.

**Step 10. What happens to money after step 9.**

- Credit: a student with credit has up to 4 weeks reserved at once. In v1 at most one week was taken.
  Some students will run short of credit sooner than they expect (question 9.2).
- Card: v2 holds a card 6 days before a lesson, so each card-paid weekly lesson gets at most one new
  hold at import, on the lesson inside the next 6 days.
- A lesson that starts within 24 hours of cutover is already past v2's deadline for having its hold.
  If the payer's card moved to Airwallex and the hold cannot be placed at once, v2 cancels the lesson
  on its next 5-minute check (`v2: app/jobs/card_holds_job.rb`). If the payer has no Airwallex customer
  at all, v2 leaves the lesson alone (question 9.11).

**Step 11. Check.**

- Credit: done before step 9 (credit rule, step 7).
- Schedule: for every coach, v2's lessons for the next 4 weeks match v1's upcoming bookings plus v1's
  `recurring` calendar marks. This is the spec's go/no-go item.
- No series has two lessons on the same Singapore date.
- Every attached lesson's `series_usual_starts_at` is one v2 recognises.

Weekly lessons with `status = 'cancelled'` or `deleted_at` set are not imported as series. Their past
bookings import as ordinary past lessons.

Review notes on this rule:

- The second reader said v1 books later weeks as `upcoming` while week 1 still waits for the coach.
  From code the two cannot overlap: a request the coach has not answered is cancelled after 24 hours or
  at its start time (`app/jobs/bookings/cancel_overdue_booking_job.rb`), and week 2 is booked at the
  earliest 4.7 days after week 1 starts. What does happen is case f in step 2: the first booking was
  declined and v1 kept the weekly lesson running anyway.
- The draft's step "write a moved week row" and its "notifications switched off" are gone. The second
  reader was right on both: the row needs a reason the draft did not give and is not needed, and
  `Series::Extend` has no notification switch.

---

## 5. Stripe

### What v1 does with Stripe

Files: `app/gateways/stripe_gateway.rb`, `app/controllers/api/v1/payments/stripes_controller.rb`,
`app/operations/payments/**`, `app/jobs/bookings/*capture*`,
`app/jobs/bookings/payout_completed_or_full_capture_bookings_job.rb`, `config/initializers/stripe.rb`.

- **Model:** "separate charges and transfers". Students are customers on HiCoach's own Stripe account
  and charges land on HiCoach's balance. HiCoach later sends a Transfer to the coach's Express account,
  and Stripe pays the coach's bank on a weekly schedule.
- **Saved cards:** added with a SetupIntent; a webhook then writes the `payment_methods` row. A failed
  hold or charge sets the card `active = false`.
- **Lesson paid by card:** nothing at booking. A timed job creates the hold 23.5 hours before the
  lesson and saves its ID in `bookings.payment_intent_id`; another captures it 30 minutes after the
  start. Both sit in Sidekiq's scheduled queue in Redis, keyed by booking ID. They are not in the
  database.
- **Package:** charged at once.
- **Records:** `payment_transactions` rows of type `authorised` (hold), `captured` (charge),
  `transferred_to_coach` (child row, `pending` then `succeeded`) and `refund` (child row).
- **Fee:** `bookings.tax` = price after promo x `commission_rate` %. The coach gets the price less
  that.
- **Paying coaches:** a weekly job (Sunday 05:00 UTC for the `weekly` setting,
  `app/models/platform_setting.rb`) sends a Transfer for every booking that is completed, or charged in
  full after a late cancel, and not yet transferred. For a package the coach's row is created at the
  charge and paid by the next weekly run, if the coach's Stripe account is connected. If not, the row
  stays `pending`.
- **IDs that are thrown away:** the Transfer's Stripe ID and the Refund's Stripe ID are returned and
  never stored. Matching v1's records to Stripe has to go through the charge or intent ID.
- **Refunds:** always the full charge. Refund rows are dated to the lesson's start, not to when the
  refund happened.
- **Webhook events handled:** account updates, charge failed, captured, refunded and succeeded,
  setup intent succeeded, payment method attached, payment intent succeeded and
  amount-capturable-updated. There is no handler for card disputes (chargebacks); those are visible
  only in the Stripe dashboard.

### Columns that hold Stripe references

| Column | Holds |
|---|---|
| stripe_credentials.customer_id | Stripe customer (payer) |
| stripe_credentials.account_id, and the flags beside it | Stripe Express account (coach) and its state |
| payment_methods.payment_method_id (unique) | Stripe card |
| bookings.payment_intent_id (unique) | The hold or charge for that booking |
| bookings.payment_authorized, is_full_capture, wait_refund, is_refund, refund_amount, payment_type | Payment state |
| payment_transactions.payment_intent_id, charge_id, metadata | Charge records |
| payment_transactions.stripe_transfer_id, stripe_payout_id, payout_status | Always empty |
| users.payment_provider | Always "stripe" |

### Money faults in the code

From code; confirm each with data and in Stripe. These are facts about the data, and the import and the
cutover must allow for them.

1. **Failed charges are never marked failed.** The `charge.failed` handler writes a column that does
   not exist, so it raises an error each time Stripe sends the event, when a payment row exists for it
   (`app/operations/payments/webhooks/stripe/charge_failed_operation.rb`).
2. **A refund made in Stripe cancels the lesson as the student.** The `charge.refunded` handler tries to
   set a status that is not allowed, which is silently rejected. It then runs the normal cancel code on
   any booking not yet cancelled, as if the student had cancelled
   (`charge_refunded_operation.rb`). Those rules can add credit as well, so the student gets the money
   back and credit.
3. **Charged for a cancelled lesson, never refunded.** When a charge arrives for a booking that is
   already cancelled, v1 sets `wait_refund`. The automatic refund then calls two methods that do not
   exist and fails every time (`update_payment_transaction_operation.rb`, lines 112 to 118). Before it
   fails, it has already queued the coach's transfer. So these students were charged and not refunded,
   and the coach was probably paid. A booking waiting on a weather decision also gets the flag without
   being a refund case (8.56).
4. **Credit and coach pay for lessons that were never charged.** One cancellation path in v1 leaves
   credit hours in the student's wallet for a card-paid lesson whose card was never charged, and in
   some cases also pays the coach for it. What triggers it, and the two queries that count it, are in
   the private notes, because the same thing can be repeated on the live app. For the move it means:
   some balances are higher than what was paid for, and Joshua decides whether they stand (question
   9.16).
5. **`refund_amount` text does not prove a refund.** "$x" is also written when nothing was charged, for
   example a card booking cancelled while waiting for the coach. Check `is_refund` together with a
   `refund` row.
6. **Refunds may not pull the coach's transfer back.** v1 asks Stripe to reverse the transfer on a
   refund. With separate charges and transfers Stripe may not do that; I could not settle this from
   code. Check a real refunded lesson in Stripe.

### What the switch to Airwallex needs

1. **Card export.** The spec's plan fits the code: all cards are saved on HiCoach's own Stripe account,
   so one export covers everyone. The database gives the join afterwards: user, then
   `stripe_credentials.customer_id`, then `payment_methods.payment_method_id`. What Airwallex returns
   goes into `users.airwallex_customer_id` and `payment_cards.consent_id`.
2. **One active card per user.** v2 allows one; v1 allows several with a default flag. Rule: the v1
   default active card becomes the active one (question 9.13).
3. **Cards v1 switched off** (`active = false` after a failed charge) are still in Stripe's export. Do
   not make them active in v2.
4. **Stripe and the database can disagree.** The webhook is the only writer of card rows. Reconcile
   the export's customer list with `stripe_credentials` before import.
5. **Cards issued outside Singapore.** The spec asks these students for a Singapore card. v1 does not
   store the card's country, so the count comes from Stripe, not the database.
6. **Merchant-initiated use.** v1 charges with the student absent, so ask Stripe for the original
   transaction reference, as the spec says.
7. **Refunds of Stripe charges after cutover** are made in Stripe, by hand.
8. **Accounting records.** Because v1 stores no transfer, payout or refund IDs, export Stripe's own
   reports (charges, refunds, transfers, payouts, fees) for the 7-year retention. The database alone is
   not a complete money record.
9. **Fee.** v1's fee is a percentage stored per booking. v2's is 3.6% + S$1. Old bookings keep their
   old fee as history.

### Cutover night: what to stop, in what order

v1's backend has no maintenance switch. Whatever the phone app shows, the API, the timed jobs and the
webhook keep working. The spec's cutover stage "put the old app into maintenance mode" therefore needs
these steps on the server as well:

1. **Stop new work.** Block the API for the app (or take it offline) so no booking, cancellation or
   card can be added.
2. **Switch off the scheduled jobs** (`config/schedule.yml`) before the final copy. If they stay on:
   - the weekly-lesson job (16:00 UTC, one hour before a 1am Singapore window) creates new bookings;
   - the overdue job cancels bookings, the wallet job deletes wallets, the calendar job changes slots,
     all after the copy was taken;
   - so the copy goes stale without anyone noticing.
   Keep only "mark completed lessons" until the last lesson before cutover has ended.
3. **Let the charges for lessons before cutover finish.** Their capture jobs run 30 minutes after each
   lesson's start, and the coach's transfer row is only created when Stripe's webhook comes back. So
   Sidekiq and the webhook stay up until every lesson that started before cutover shows as captured.
4. **Run the coach payout job once by hand** (its own slot is Sunday 1pm Singapore time), so no
   transfer is left `pending` for a coach with a connected Stripe account.
5. **Switch off Sidekiq, and delete nothing in it.** Its scheduled queue holds the hold, charge and reminder jobs of
   every card lesson still to come. They are only in Redis, not in the database, so keep Redis as it is. Switched
   off, it places no hold and takes no charge.
6. **Take the final copy**, and write down the minute it began. Then make the v1 database read-only. A booking made between the two is in v1 and not
   in v2, and v2's check can't see it: the query in `docs/deploy/cutover.md`, "If something is wrong at a step", does.
7. **Switch off v1's Stripe webhook.** After this point a refund made in Stripe must not reach v1
   (money fault 2).

Only after "Go", and before v2's jobs are switched on:

8. **Release Stripe holds for lessons after cutover.** Lessons starting within about 24 hours already
   have one (8.35). v2 will hold again through Airwallex; without the release the student is held
   twice. **Write down each one first** (lesson, student, amount): if the night still turns back, these lessons have to be charged by hand.

And only the morning after v2 is released in the stores, not on the night:

9. **Clear the timed jobs for lessons after cutover** in Sidekiq's scheduled queue, so v1 can never charge for a lesson v2
   charges for, even if somebody starts Sidekiq again. Until then Sidekiq stays off, so none of them runs. Left in place they
   are the way back: once they are deleted, the old app takes no money for any card lesson already booked.

Steps 8 and 9 stood before the copy until 23 Dec 2026, and step 9 on the night itself until later that day. Walking a no-go on paper showed why they can't: once those jobs are
deleted and the holds are gone, the old app opens again but never takes the money for any card lesson already booked, and
nothing in its database brings the jobs back. **After a no-go** undo 7, 6, 5, 2 and 1, in that order. Jobs that came due
while Sidekiq was off should run when it starts (that is how Sidekiq works; not tried on v1).

Before cutover night, not during it: check and settle the `wait_refund` bookings, the
`cancellation_pending` bookings and the pending transfers of coaches with no Stripe account.

### What keeps running on v1 after cutover, and for how long

| What | Until |
|---|---|
| v1 Sidekiq and Stripe webhook | The same night: until the last pre-cutover lesson is captured and the final payout job has run (steps 3 and 4). Then off |
| v1 database and files, read-only | 30 days (spec), then the archive copy for the retention period |
| HiCoach's Stripe account | Through the card dispute period (spec). Refunds and disputes are handled by hand in the Stripe dashboard, since v1 never handled disputes in code |
| Coaches' Stripe Express accounts | Until every coach's Stripe balance has been paid out by Stripe's own weekly schedule. Expect one to two weeks after the last transfer |
| Firebase project | Stays: v2 uses it, and the old app's "Update required" screen reads its setting from it |
| v1 API for the old app | Off. The old app only needs Firebase to show "Update required" |

---

## 6. What else on AWS must move

### AWS

| Piece | What the code shows | What must move |
|---|---|---|
| Servers | Docker containers on Elastic Beanstalk (web, background jobs, nginx), built and deployed by the vendor's GitLab CI (`ci/production.yml`, `docker-compose.yml`, `Dockerfile`) | Nothing; v2 runs on Cloud Run |
| Secrets | Read from AWS Secrets Manager at deploy | Nothing is copied. Read the list once to know which outside accounts exist, then change every value |
| Database | RDS PostgreSQL, with a snapshot before each deploy. Extensions: `pgcrypto`, `plpgsql` | The data, by the import script |
| Files | Rails Active Storage on one S3 bucket (`config/storage.yml`) | See the table below |
| Redis | Background job queues and timers, live chat, cache | Nothing to copy, but the timed jobs must be drained first (section 5) |
| Email | Plain SMTP with settings from the environment. The code does not show which mail provider | The sending domain's DNS records when v2 sends from the same address |
| Queues, functions, CDN | None used in the code | None |
| Staging | Separate, on the vendor's own servers, with local disk storage | None |

### Files

All through Active Storage. Object names in the bucket are random; the meaning is in
`active_storage_attachments.record_type` and `name`. Copy original files only
(`active_storage_blobs.key`). Resized copies in the bucket are not listed anywhere and are not needed.
v2's `photo_key` and `video_key` take the new object names in Google Cloud, not v1's IDs.

| Attached to | Name | What | Move? |
|---|---|---|---|
| User | avatar | Profile photo. New users get an automatic placeholder picture, flagged in the file's metadata | Real photos yes. Placeholders no |
| Coach | intro, student_showcase | Videos, mp4 or mov, up to 100 MB each | One of them (v2 has one video) |
| Coach | certificates | Images or PDFs | No place in v2 |
| LessonPackage | thumbnail | Image | No place in v2 |
| HotSlot | thumbnail | Image | No |
| PromotionBanner | banner | Image | No place in v2 yet |
| Category | icon | SVG | No |
| Review | attachments | Photos | No place in v2 yet |
| Message | attachments | Chat photos, videos, files | No (decision 20) |
| DisputeMessage | attachment | File | Probably none exist |

### Scheduled jobs (`config/schedule.yml`, times in UTC)

| When | Job | What |
|---|---|---|
| every 5 min | Sessions::UpdateExpiredSessionsJob | Marks past calendar slots expired; destroys slots that are not exactly 1 hour |
| every 5 min | HotSlots::UpdateExpiredHotSlotsJob | Expires hot slots |
| every 5 min | Bookings::MarkCompletedBookingsJob | Marks ended lessons completed |
| every 15 min | Bookings::CancelOverdueBookingJob | Cancels requests the coach has not answered in 24 hours or by the start time |
| hourly | Wallets::DeleteExpiredWalletsJob | Deletes expired wallets |
| hourly | Promotions::UpdateExpiredPromotionsJob | Expires promo codes |
| hourly at :15 | Schedules::CleanupBlockedDateLessonSessionsJob | Removes slots on blocked dates |
| daily 00:00 | file and token clean-up | Housekeeping |
| daily 02:00 | Coaches::ResetDemeritsJob | Clears penalty points 30 days after the last one |
| daily 16:00 | Coaches::CreateAvailabilitiesJob | Extends each coach's calendar |
| daily 16:00 | RecurringLessons::ScheduleJob | Books the coming week of each weekly lesson |
| Sunday 05:00 | Bookings::PayoutCompletedOrFullCaptureBookingsJob | Stripe Transfers to coaches |
| per booking, timed | CreateCapturePaymentJob, CapturePaymentJob, ReminderSessionJob | Hold 23.5 h before, charge 30 min after the start, reminders 13 h (student) and 2 h (coach) before. In Redis only |

### Other outside services

| Service | Where | Note |
|---|---|---|
| Stripe | Backend and app | Section 5 |
| Firebase Cloud Messaging | Backend sends push; app receives | v2 keeps Firebase. Tokens are not carried |
| Firebase Analytics, Remote Config | App only | Remote Config holds the force-update version the cutover plan relies on |
| Google Sign-In, Sign in with Apple | App gets the token, backend signs the person in | Question 9.12 |
| Google Maps and Places | App only. The backend has a Places library that no code uses | New keys for v2 |
| Geocoding | Backend, `geocoder` gem with no configuration, so its built-in default provider; fills city and country on addresses | Nothing to move |
| Placeholder avatars | Backend fetches a generated picture for each new user from an outside site | Nothing to move. Not carried to v2 |
| Sentry | Backend and app | New project for v2 |
| AppsFlyer | App only | Decide whether v2 keeps install tracking |
| GitLab CI | The vendor's GitLab | Access to end after cutover |

Twilio and WhatsApp are not in the code.

---

## 7. Odd data the import must handle

### Money

- **Mixed units.** `bookings.sub_total`, `bookings.tax`, `booking_items.price`, `coaches.hourly_rate`
  and `wallets.unit_price` are decimal dollars. `payment_transactions.amount` is integer cents. v2 is
  cents everywhere.
- **Float credits.** Wallet and booking-item credits are floats in hours, rounded to 2 decimals in
  code. Values like 0.33 can exist; converting to whole minutes needs a rounding rule (0.33 h is 20
  minutes).
- **`bookings.refund_amount` is text**: "$45.0", "No Refund", "No Charge", "No Credits", "1 hour and 30
  minutes", "45 minutes", or empty. A "$" value means "would have been refunded", not that money moved
  (section 5, money fault 5).
- **Price is not locked.** Package price and each weekly booking use the coach's rate on the day.
  `wallets.unit_price` is overwritten with the current rate on each purchase or refund.
- **Currency.** `payment_transactions.currency` is free text. Expect "SGD", possibly in other spellings
  (8.32).
- **Fee.** `bookings.tax` is HiCoach's commission, not GST.
- **Money faults.** Section 5 lists six. The ones that change balances: credit that was never paid for,
  charged and not refunded, and refund plus credit.
- **Coach switched off means students' credits deleted.** `app/models/user.rb` and
  `profile_deletion_operation.rb` delete the coach's wallets. No refund is made in code. A student who
  deletes their own account loses their wallets the same way.

### Times

- All `datetime` columns are UTC instants. Singapore has no daylight saving, so +8 is exact.
- Half-naive values: `recurring_lessons.recurrence_times` (UTC "HH:MM" text); weekly and daily
  availability start and end (a datetime whose date part means nothing);
  `specific_date_availabilities.date` (a local date with a `time_zone` text beside it, default "UTC");
  `lesson_sessions.date` (named date, is a datetime equal to the slot's start).
- `users.time_zone` is free text from the phone, default "UTC". Some server code uses the requesting
  user's zone to decide which calendar day a slot is on, so a coach whose phone was on another zone may
  have slots and blocked dates a day off.
- `payment_transactions.created_at` is overwritten with the lesson's start time, on charge rows
  (`create_transaction_operation.rb`) and on refund rows (`refund_payment_operation.rb`). It is not
  when the payment or refund happened.
- `wallets.expired_at` is the end of a UTC day, which is 7:59am the next day in Singapore.

### Statuses and their values

| Column | Values in code |
|---|---|
| bookings.status | booked, upcoming, refunded, completed, cancelled, cancellation_pending, waiting_for_confirmation |
| bookings.payment_type | card, credit |
| lesson_sessions.status | paid, booked, pending, expired, hot_slot, recurring, cancelled, available, unavailable ("paid" is what a booked slot gets) |
| recurring_lessons.status / interval | processing, cancelled / weekly, monthly, yearly |
| recurring_lesson_items.status | paid, pending, cancelled |
| payment_transactions.transaction_type | authorised, captured, transferred_to_coach, refund |
| payment_transactions.status | requires_capture, pending, succeeded, failed, processed |
| lesson_packages.status | active, inactive (nullable) |
| hot_slots.status | booked, expired, cancelled, completed, available, confirming |
| cancellation_requests.status | pending, approved, rejected |
| cancellation_reasons.reason_type | standard, due_to_weather, failed_card |
| disputes.status | pending, investigating, resolved, closed |
| demerits.reason | late_cancellation, other |
| coaches.gender, students.gender | male, female, other; the model defaults to male, so "male" may only mean "never asked" |
| coaches.age_ranges[] | all, age_1_6, age_7_12, age_12_18, age_19_plus |
| users roles | admin, coach, student |

There is no database check on any of these, and an admin can set a booking's status by hand, so
unexpected values are possible (8.53).

### Soft deletes and "off" states

- `deleted_at` on users, coaches, students, bookings, lesson_packages, lesson_sessions, hot_slots and
  recurring_lessons. It is not applied automatically; each query has to remember to filter.
- Users have three off states: `deleted_at` (self-deleted, email renamed), `deactivate_at` (admin),
  `active = false`.
- `participants.deleted` hides a chat for one person and is switched back by any new message.
- Hard deletes that lose history: expired wallets; a switched-off or deleted coach's reviews, wallets
  and favourites (which also changes the `coaches.rating` average); a deleted user's notifications and
  tokens.

### Missing rules in the database

- **No unique index where the code assumes one:** `coaches.user_id`, `students.user_id`,
  `stripe_credentials.user_id`, `schedules.coach_id`, `wallets (student_id, coach_id)`,
  `platform_settings.key`, `notification_tokens.token`, `users.google_uid`, `users.apple_uid`,
  `participants (user_id, conversation_id)`, `recurring_lesson_items.booking_id`.
- **Polymorphic links with no foreign key**, so orphans are possible: booking_items.bookable,
  locations.locationable, reviews (both links), payment_transactions.payable, favorites.favoritable,
  demerits (both links), hot_slots.slotable, promotions.promotable, cancellation_requests.cancellable,
  notifications.recipient, categorizations.categorizable, experiences, achievements, all file
  attachments.
- **Plain links with no foreign key:** bookings.cancellation_reason_id,
  payment_transactions.recipient_id and parent_transaction_id, categorizations.category_id, both
  columns of users_roles.
- **Nullable where it matters:** bookings.start_at, lesson_sessions.student_id and times,
  recurring_lesson_items.booking_id, lesson_packages.credits, name and discount_rate,
  wallets.available_credits, expired_at and unit_price, coaches.hourly_rate, promotions.code.
- **Validations are skipped in many places** (`save(validate: false)`, `update_column`, `update_all`,
  `insert_all`), so model rules such as "a student must have a phone" do not guarantee the data.
- **A likely wrong link name:** `Category has_many :coaches ... source_type: 'Service'`
  (`app/models/category.rb`). Check what `categorizations.categorizable_type` really contains (8.49).

### The same thing stored twice

- A booking is both "a lesson" and "a package purchase".
- Card details are in `payment_methods` and in old columns of `stripe_credentials`.
- A lesson's time is in `bookings.start_at`, in `lesson_sessions`, and in `booking_items.metadata`.
- An address is in the student's list and copied onto each booking.
- Penalty points are rows in `demerits` and a running total on `coaches`.
- Rating is rows in `reviews` and an average on `coaches`.
- Promo use is counted on `promotion_usages` and on `promotions`.

### Test data

The seed scripts (`db/seeds/`) create made-up coaches, students, an admin, bookings, chats and reviews
on the company's own email domain. If they were ever run on production, those accounts exist there and
should be left out of the import (8.8). No database dump and no real people's data were found in the
source.

---
## 8. Questions only the live database can answer

57 read-only queries for PostgreSQL (numbered to 8.59; two are kept in the private notes). They return numbers only: no names, emails, phone numbers, IDs or
free text. Three columns that are free text in v1 (phone country code, two time-zone columns) are
grouped so that an unexpected value shows as "other". Query 8.50 returns four settings that are numbers
or a schedule word.

### Row counts from the first copy (12 Dec 2026)

The first rehearsal copy was loaded on Google Cloud on 12 Dec 2026 from one of v1's own snapshots.
The loading script printed these counts and nothing else: 52 tables, 47,157 rows in all. The 52 are the
50 tables of v1's schema plus Rails's own two (`schema_migrations`, with 79 rows for the 79 migrations,
and `ar_internal_metadata`). The queries below were run on the second copy on 18 Dec 2026; what they
found is under "What the counts found" at the end of this section.

| Table | Rows |
|---|---|
| achievements | 17 |
| action_text_rich_texts | 0 |
| active_storage_attachments | 1,039 |
| active_storage_blobs | 1,039 |
| active_storage_variant_records | 0 |
| allowlisted_jwts | 66 |
| ar_internal_metadata | 2 |
| booking_items | 960 |
| bookings | 920 |
| cancellation_reason_translations | 5 |
| cancellation_reasons | 3 |
| cancellation_requests | 14 |
| categories | 6 |
| categorizations | 163 |
| coaches | 58 |
| conversations | 514 |
| daily_availabilities | 129 |
| demerits | 4 |
| dispute_actions | 0 |
| dispute_messages | 0 |
| disputes | 0 |
| experiences | 182 |
| favorites | 240 |
| hot_slots | 0 |
| lesson_packages | 26 |
| lesson_sessions | 14,019 |
| locations | 1,738 |
| message_reads | 8,780 |
| messages | 4,390 |
| notification_tokens | 739 |
| notifications | 6,904 |
| participants | 1,028 |
| payment_methods | 57 |
| payment_transactions | 300 |
| platform_settings | 6 |
| promotion_banners | 2 |
| promotion_usages | 0 |
| promotions | 0 |
| recurring_lesson_items | 332 |
| recurring_lessons | 38 |
| reviews | 5 |
| roles | 3 |
| schedules | 58 |
| schema_migrations | 79 |
| specific_date_availabilities | 66 |
| specific_date_availability_slots | 82 |
| stripe_credentials | 112 |
| students | 714 |
| users | 944 |
| users_roles | 774 |
| wallets | 30 |
| weekly_availabilities | 570 |

What the counts already settle:

- `disputes`, `dispute_messages` and `dispute_actions` are empty, as the code suggested (8.49).
- `promotions` and `promotion_usages` are empty: no promo code exists to move.
- `hot_slots` is empty.
- `reviews` has 5 rows and `favorites` 240, for the review and favourite features Joshua asked to be
  built in v2 (9.1).
- `wallets` has 30 rows: at most 30 credit balances to move (expired ones are deleted hourly in v1).
- `recurring_lessons` has 38 rows; how many are still running is query work, not a count.
- `users` has 944 rows against 58 coaches and 714 students; who is active is query work too.

How to run them safely: use a login that can only read (a role with SELECT only, or start the session
with `SET default_transaction_read_only = on;`). Run them on a read replica if one exists, or on a
copy restored from a snapshot, not on the live database at a busy time; v1 takes a snapshot before
every deploy, so restoring one is the safest route. Set `SET statement_timeout = '30s';` first, so a
query that turns out heavy stops by itself. Run one at a time and look at each result before the
next. The queries marked "scans ... once" read a whole table and are the ones to leave for a quiet
hour. Before sharing results, check that nothing but counts, dates and the grouped values came back.

On the rehearsal copy they are run by `bash rehearsal.sh counts` (`docs/deploy/rehearsal.md`, "The counts
Claude asks for"). `deploy/rehearsal/setup.sh` holds a copy of the block below: change both together.

```sql
-- 8.1 Size of every table without scanning (planner estimates) and its disk size
SELECT c.relname AS table_name, c.reltuples::bigint AS approx_rows,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS size
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public' AND c.relkind = 'r' ORDER BY c.reltuples DESC;

-- 8.2 Users by state
SELECT count(*) AS users,
       count(*) FILTER (WHERE deleted_at IS NOT NULL) AS deleted,
       count(*) FILTER (WHERE deactivate_at IS NOT NULL) AS deactivated,
       count(*) FILTER (WHERE active IS NOT TRUE) AS inactive,
       count(*) FILTER (WHERE confirmed_at IS NULL) AS never_confirmed,
       count(*) FILTER (WHERE coalesce(first_name,'') = '' AND coalesce(last_name,'') = '') AS no_name,
       count(*) FILTER (WHERE google_uid IS NOT NULL) AS with_google,
       count(*) FILTER (WHERE apple_uid IS NOT NULL) AS with_apple,
       count(*) FILTER (WHERE facebook_uid IS NOT NULL) AS with_facebook,
       min(created_at)::date AS first_signup, max(created_at)::date AS last_signup
FROM users;

-- 8.3 Users by role, and users with no role
SELECT coalesce(r.name, '(no role)') AS role, count(DISTINCT u.id) AS users
FROM users u LEFT JOIN users_roles ur ON ur.user_id = u.id LEFT JOIN roles r ON r.id = ur.role_id
GROUP BY 1;

-- 8.4 Would v2's unique indexes reject anything? (emails differing only by case, repeated social IDs)
SELECT 'email_case' AS what, count(*) AS groups FROM (SELECT 1 FROM users GROUP BY lower(email) HAVING count(*) > 1) x
UNION ALL SELECT 'google_uid', count(*) FROM (SELECT 1 FROM users WHERE google_uid IS NOT NULL GROUP BY google_uid HAVING count(*) > 1) x
UNION ALL SELECT 'apple_uid', count(*) FROM (SELECT 1 FROM users WHERE apple_uid IS NOT NULL GROUP BY apple_uid HAVING count(*) > 1) x;

-- 8.5 Profiles per user: duplicates, both kinds, none
SELECT count(*) FILTER (WHERE c > 1) AS users_with_2plus_coach_rows,
       count(*) FILTER (WHERE s > 1) AS users_with_2plus_student_rows,
       count(*) FILTER (WHERE c >= 1 AND s >= 1) AS users_with_both,
       count(*) FILTER (WHERE c = 0 AND s = 0) AS users_with_neither
FROM (SELECT u.id, (SELECT count(*) FROM coaches WHERE user_id = u.id) AS c,
                   (SELECT count(*) FROM students WHERE user_id = u.id) AS s FROM users u) x;

-- 8.6 Coaches: states and gaps
SELECT count(*) AS coaches,
       count(*) FILTER (WHERE deleted_at IS NOT NULL) AS deleted,
       count(*) FILTER (WHERE hidden_from_search) AS hidden,
       count(*) FILTER (WHERE verified) AS verified,
       count(*) FILTER (WHERE hourly_rate IS NULL OR hourly_rate <= 0) AS no_rate,
       count(*) FILTER (WHERE hourly_rate <> round(hourly_rate, 0)) AS rate_with_cents,
       count(*) FILTER (WHERE demerit_points > 0) AS with_penalty_points,
       count(*) FILTER (WHERE coalesce(phone_number,'') = '') AS no_phone,
       min(hourly_rate) AS min_rate, max(hourly_rate) AS max_rate
FROM coaches;

-- 8.7 Students: states and gaps; phone country codes (codes only; anything that is not a short code is
--     grouped as 'other', because the column is free text and could hold a whole number)
SELECT count(*) AS students, count(*) FILTER (WHERE deleted_at IS NOT NULL) AS deleted,
       count(*) FILTER (WHERE dob IS NULL) AS no_dob,
       count(*) FILTER (WHERE dob > current_date - interval '18 years') AS under_18,
       count(*) FILTER (WHERE coalesce(phone_number,'') = '') AS no_phone
FROM students;
SELECT CASE WHEN phone_code ~ '^\+?[0-9]{1,4}$' THEN phone_code ELSE 'other' END AS code, count(*)
FROM students GROUP BY 1 ORDER BY 2 DESC;

-- 8.8 Seed or test accounts on the company's own domain (count only). The private notes name a few
--     developer test addresses; whoever runs this counts those too and does not write them down here.
SELECT count(*) FROM users WHERE email ILIKE '%@hicoach.com';

-- 8.9 Time zones users have saved (free text from the phone, so unusual values are grouped as 'other')
SELECT CASE WHEN time_zone ~ '^[A-Za-z_]+/[A-Za-z_]+$|^[+-][0-9]{2}:[0-9]{2}$|^UTC$' THEN time_zone ELSE 'other' END AS zone,
       count(*) FROM users GROUP BY 1 ORDER BY 2 DESC;

-- 8.10 Weekly lessons: how many, in what state
SELECT status, "interval", (deleted_at IS NOT NULL) AS soft_deleted, count(*),
       min(next_time) AS earliest_next, max(next_time) AS latest_next
FROM recurring_lessons GROUP BY 1, 2, 3 ORDER BY 4 DESC;

-- 8.11 Live weekly lessons: shape of the stored times. next_time_in_past includes lessons booked for
--      later today; 8.57 counts the ones v1 has stopped booking for good.
SELECT jsonb_array_length(recurrence_times) AS slots, count(*),
       count(*) FILTER (WHERE next_time < now()) AS next_time_in_past,
       count(*) FILTER (WHERE next_time > now() + interval '8 days') AS next_time_over_a_week_away,
       count(*) FILTER (WHERE demerit_points > 0) AS with_strikes
FROM recurring_lessons WHERE status = 'processing' AND deleted_at IS NULL GROUP BY 1 ORDER BY 1;

-- 8.12 Live weekly lessons that start before 08:00 Singapore time (UTC weekday differs), and ones whose
--      times cross 00:00 UTC, which v1 could not re-book (section 4, fault 1). Corrected after the
--      second reading: a slot that ends at exactly 00:00 UTC counts too.
SELECT count(*) FILTER (WHERE extract(hour FROM next_time) >= 16) AS start_before_8am_sgt,
       count(*) FILTER (WHERE EXISTS (
         SELECT 1 FROM jsonb_array_elements(recurrence_times) t
         WHERE t->>'start_time' < (recurrence_times->0->>'start_time')
            OR t->>'end_time' = '00:00'
            OR t->>'end_time' < t->>'start_time')) AS crosses_utc_midnight
FROM recurring_lessons WHERE status = 'processing' AND deleted_at IS NULL;

-- 8.13 Live weekly lessons: Singapore weekday and start hour spread (sanity check of the conversion)
SELECT extract(isodow FROM next_time AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore') AS sgt_weekday,
       extract(hour FROM next_time AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore') AS sgt_hour, count(*)
FROM recurring_lessons WHERE status = 'processing' AND deleted_at IS NULL GROUP BY 1, 2 ORDER BY 1, 2;

-- 8.14 Live weekly lessons with a problem partner or no history
SELECT count(*) FILTER (WHERE c.deleted_at IS NOT NULL OR cu.deleted_at IS NOT NULL OR cu.deactivate_at IS NOT NULL) AS coach_gone,
       count(*) FILTER (WHERE s.deleted_at IS NOT NULL OR su.deleted_at IS NOT NULL OR su.deactivate_at IS NOT NULL) AS student_gone,
       count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM recurring_lesson_items i WHERE i.recurring_lesson_id = r.id)) AS no_items
FROM recurring_lessons r
JOIN coaches c ON c.id = r.coach_id JOIN users cu ON cu.id = c.user_id
JOIN students s ON s.id = r.student_id JOIN users su ON su.id = s.user_id
WHERE r.status = 'processing' AND r.deleted_at IS NULL;

-- 8.15 Live weekly lessons whose first booking was never accepted (still waiting, or cancelled) and
--      that have no later paid occurrence
SELECT fb.status AS first_booking_status, count(*)
FROM recurring_lessons r
JOIN LATERAL (SELECT b.status, i.id FROM recurring_lesson_items i JOIN bookings b ON b.id = i.booking_id
              WHERE i.recurring_lesson_id = r.id ORDER BY i.created_at LIMIT 1) fb ON true
WHERE r.status = 'processing' AND r.deleted_at IS NULL
  AND NOT EXISTS (SELECT 1 FROM recurring_lesson_items i2 JOIN bookings b2 ON b2.id = i2.booking_id
                  WHERE i2.recurring_lesson_id = r.id AND i2.id <> fb.id AND b2.status IN ('upcoming','completed'))
GROUP BY 1;

-- 8.16 Same student, same coach, more than one live weekly lesson (fine if different days; shows scale)
SELECT n AS live_series_per_pair, count(*) FROM (
  SELECT count(*) AS n FROM recurring_lessons WHERE status = 'processing' AND deleted_at IS NULL
  GROUP BY coach_id, student_id) x GROUP BY 1 ORDER BY 1;

-- 8.17 Occurrence records
SELECT status, (booking_id IS NULL) AS no_booking, count(*) FROM recurring_lesson_items GROUP BY 1, 2;
SELECT count(*) AS bookings_linked_twice FROM (SELECT 1 FROM recurring_lesson_items WHERE booking_id IS NOT NULL
  GROUP BY booking_id HAVING count(*) > 1) x;

-- 8.18 Is this week's occurrence already a booking? (how far ahead v1 really has bookings)
SELECT count(*) AS live_series,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM recurring_lesson_items i JOIN bookings b ON b.id = i.booking_id
                 WHERE i.recurring_lesson_id = r.id AND b.status = 'upcoming' AND b.start_at > now())) AS with_an_upcoming_booking
FROM recurring_lessons r WHERE r.status = 'processing' AND r.deleted_at IS NULL;

-- 8.19 Bookings by kind, status and how paid
SELECT CASE WHEN lesson_package_id IS NOT NULL THEN 'package purchase'
            WHEN weekly_repeat THEN 'weekly lesson' ELSE 'one-off lesson' END AS kind,
       status, payment_type, (deleted_at IS NOT NULL) AS soft_deleted, count(*),
       min(created_at)::date AS first, max(created_at)::date AS last
FROM bookings GROUP BY 1, 2, 3, 4 ORDER BY 1, 5 DESC;

-- 8.20 Open lessons at this moment (what cutover has to carry live)
SELECT status, payment_type, count(*),
       count(*) FILTER (WHERE payment_intent_id IS NOT NULL) AS with_stripe_intent,
       min(start_at) AS earliest, max(start_at) AS latest
FROM bookings
WHERE lesson_package_id IS NULL AND deleted_at IS NULL
  AND status IN ('waiting_for_confirmation','upcoming','cancellation_pending') GROUP BY 1, 2;

-- 8.21 Booking gaps
SELECT count(*) FILTER (WHERE start_at IS NULL) AS no_start,
       count(*) FILTER (WHERE sub_total = 0) AS zero_price,
       count(*) FILTER (WHERE status = 'booked' AND created_at < now() - interval '1 day') AS stale_unpaid_checkouts,
       count(*) FILTER (WHERE status = 'upcoming' AND start_at < now() - interval '1 day') AS upcoming_but_in_past,
       count(*) FILTER (WHERE status = 'cancelled' AND (cancelled_at IS NULL OR cancelled_user_id IS NULL)) AS cancelled_without_details,
       count(*) FILTER (WHERE coalesce(promotion_code,'') <> '') AS used_promo,
       count(*) FILTER (WHERE wait_refund) AS waiting_refund,
       count(*) FILTER (WHERE is_full_capture) AS charged_in_full_after_late_cancel,
       count(*) FILTER (WHERE short_id IS NULL) AS no_short_id
FROM bookings;

-- 8.22 Shapes of the refund text. A dollar amount means "would have been refunded"; it is also written
--      when nothing was charged. Read it together with is_refund and a refund row.
SELECT CASE WHEN refund_amount IS NULL OR refund_amount = '' THEN '(empty)'
            WHEN refund_amount ~ '^\$' THEN 'dollar amount'
            WHEN refund_amount ~ '(hour|minute)' THEN 'hours and minutes'
            WHEN refund_amount IN ('No Refund','No Charge','No Credits') THEN refund_amount
            ELSE 'other' END AS shape, status, payment_type, count(*)
FROM bookings GROUP BY 1, 2, 3 ORDER BY 4 DESC;

-- 8.23 (kept in the private notes: counts the unpaid credit of section 5, money fault 4)

-- 8.24 Bookings with no lines, lessons with no address copy                       (scans booking_items once)
SELECT count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM booking_items i WHERE i.booking_id = b.id)) AS no_items,
       count(*) FILTER (WHERE lesson_package_id IS NULL AND NOT EXISTS
           (SELECT 1 FROM locations l WHERE l.locationable_type = 'Booking' AND l.locationable_id = b.id)) AS lesson_without_location
FROM bookings b;

-- 8.25 Booking lines by type, and lines whose slot no longer exists               (scans booking_items once)
SELECT i.bookable_type, count(*),
       count(*) FILTER (WHERE i.bookable_type = 'LessonSession' AND s.id IS NULL) AS slot_gone,
       count(*) FILTER (WHERE i.metadata IS NULL) AS no_snapshot,
       count(*) FILTER (WHERE i.bookable_type = 'LessonSession' AND i.duration_minutes NOT IN (60)) AS not_60_minutes
FROM booking_items i LEFT JOIN lesson_sessions s ON i.bookable_type = 'LessonSession' AND s.id = i.bookable_id
GROUP BY 1;

-- 8.26 Lesson lengths (minutes per lesson booking)                                 (scans booking_items once)
SELECT total_minutes, count(*) FROM (
  SELECT sum(i.duration_minutes) AS total_minutes FROM booking_items i
  JOIN bookings b ON b.id = i.booking_id WHERE b.lesson_package_id IS NULL GROUP BY b.id) x
GROUP BY 1 ORDER BY 2 DESC LIMIT 30;

-- 8.27 Wallets: how many, live or expired, and bad values
SELECT count(*) AS wallets,
       count(*) FILTER (WHERE expired_at > now()) AS live,
       count(*) FILTER (WHERE expired_at IS NULL) AS no_expiry,
       count(*) FILTER (WHERE available_credits IS NULL) AS null_balance,
       count(*) FILTER (WHERE available_credits < 0) AS negative,
       count(*) FILTER (WHERE available_credits > total_credits) AS more_than_total,
       count(*) FILTER (WHERE available_credits > 0 AND expired_at > now()) AS live_with_credit,
       count(*) FILTER (WHERE (available_credits * 60)::numeric % 30 <> 0) AS not_half_hour_steps,
       round(sum(available_credits) FILTER (WHERE expired_at > now())::numeric, 2) AS live_hours_total,
       min(expired_at)::date AS earliest_expiry, max(expired_at)::date AS latest_expiry
FROM wallets;

-- 8.28 More than one wallet for the same student and coach
SELECT n AS wallets_per_pair, count(*) FROM (SELECT count(*) AS n FROM wallets GROUP BY student_id, coach_id) x
GROUP BY 1 ORDER BY 1;

-- 8.29 Live credit whose coach is gone or hidden
SELECT count(*) AS wallets, round(sum(w.available_credits)::numeric, 2) AS hours
FROM wallets w JOIN coaches c ON c.id = w.coach_id JOIN users u ON u.id = c.user_id
WHERE w.expired_at > now() AND w.available_credits > 0
  AND (c.deleted_at IS NOT NULL OR c.hidden_from_search OR u.deleted_at IS NOT NULL OR u.deactivate_at IS NOT NULL);

-- 8.30 Credit already taken by open credit lessons (to add back per the rule in section 3)
SELECT count(DISTINCT b.id) AS open_credit_lessons, round(sum(i.credits)::numeric, 2) AS hours_taken,
       count(DISTINCT b.id) FILTER (WHERE NOT EXISTS (SELECT 1 FROM wallets w
              WHERE w.student_id = b.student_id AND w.coach_id = b.coach_id)) AS lessons_with_no_wallet
FROM bookings b JOIN booking_items i ON i.booking_id = b.id
WHERE b.payment_type = 'credit' AND b.deleted_at IS NULL
  AND b.status IN ('waiting_for_confirmation','upcoming','cancellation_pending');

-- 8.31 Packages on sale
SELECT status, (deleted_at IS NOT NULL) AS soft_deleted, count(*),
       count(*) FILTER (WHERE credits IS NULL OR credits <= 0) AS bad_hours,
       count(*) FILTER (WHERE credits < 2 OR credits > 100) AS outside_v2_range_2_to_100,
       min(credits) AS min_hours, max(credits) AS max_hours,
       count(*) FILTER (WHERE coalesce(discount_rate, 0) > 0) AS discounted
FROM lesson_packages GROUP BY 1, 2;

-- 8.32 Payment records by type and status, with totals in cents
--      The first rehearsal (17 Dec 2026) found a column here that v1 does not have, so the less
--      certain columns are read by name through to_jsonb, which gives NULL for a missing one, and
--      the second query lists the columns the table really has.
SELECT p.transaction_type, p.status, to_jsonb(p)->>'currency' AS currency, count(*),
       sum(p.amount) AS cents,
       count(*) FILTER (WHERE p.payment_intent_id IS NULL) AS no_intent,
       count(*) FILTER (WHERE to_jsonb(p)->>'charge_id' IS NULL) AS no_charge_id,
       count(*) FILTER (WHERE to_jsonb(p)->>'stripe_transfer_id' IS NOT NULL) AS has_transfer_id,
       min(p.created_at)::date AS first, max(p.created_at)::date AS last
FROM payment_transactions p GROUP BY 1, 2, 3 ORDER BY 1, 2;
SELECT string_agg(column_name, ' ' ORDER BY ordinal_position) AS columns
FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'payment_transactions';

-- 8.33 Money still owed to coaches, and charges with no transfer or refund yet
SELECT count(*) AS pending_transfers, sum(amount) AS cents
FROM payment_transactions WHERE transaction_type = 'transferred_to_coach' AND status = 'pending';
SELECT count(*) AS captured_without_child, sum(p.amount) AS cents FROM payment_transactions p
WHERE p.transaction_type = 'captured' AND p.status = 'succeeded'
  AND NOT EXISTS (SELECT 1 FROM payment_transactions c WHERE c.parent_transaction_id = p.id);

-- 8.34 Payment records pointing at nothing
SELECT count(*) FILTER (WHERE b.id IS NULL) AS booking_gone,
       count(*) FILTER (WHERE p.parent_transaction_id IS NOT NULL AND par.id IS NULL) AS parent_gone
FROM payment_transactions p
LEFT JOIN bookings b ON p.payable_type = 'Booking' AND b.id = p.payable_id
LEFT JOIN payment_transactions par ON par.id = p.parent_transaction_id;

-- 8.35 Open Stripe holds (to cancel and re-hold at cutover)
SELECT count(*), min(b.start_at) AS earliest, max(b.start_at) AS latest
FROM bookings b JOIN payment_transactions t ON t.payment_intent_id = b.payment_intent_id
WHERE t.status = 'requires_capture' AND b.status = 'upcoming' AND b.start_at > now();

-- 8.36 Saved cards
SELECT provider, active, is_default, count(*) AS cards, count(DISTINCT user_id) AS users,
       count(*) FILTER (WHERE expiry_month BETWEEN 1 AND 12 AND expiry_year >= 2000
                          AND make_date(expiry_year, expiry_month, 1) < date_trunc('month', now())) AS expired,
       count(*) FILTER (WHERE NOT (expiry_month BETWEEN 1 AND 12) OR expiry_year < 2000) AS odd_expiry
FROM payment_methods GROUP BY 1, 2, 3;
SELECT cards_per_user, count(*) FROM (SELECT count(*) AS cards_per_user FROM payment_methods WHERE active GROUP BY user_id) x GROUP BY 1 ORDER BY 1;
SELECT count(*) AS users_with_2plus_default FROM (SELECT 1 FROM payment_methods WHERE active AND is_default GROUP BY user_id HAVING count(*) > 1) x;

-- 8.37 Stripe links per user
SELECT count(*) AS rows, count(DISTINCT user_id) AS users,
       count(*) FILTER (WHERE customer_id IS NOT NULL) AS with_customer,
       count(*) FILTER (WHERE account_id IS NOT NULL) AS with_coach_account,
       count(*) FILTER (WHERE stripe_connected) AS connected,
       count(*) FILTER (WHERE payouts_enabled) AS payouts_enabled,
       count(*) FILTER (WHERE last_4 IS NOT NULL) AS with_old_card_fields
FROM stripe_credentials;
SELECT kyc_status, count(*) FROM stripe_credentials WHERE account_id IS NOT NULL GROUP BY 1;
SELECT 'customer' AS what, count(*) FROM (SELECT 1 FROM stripe_credentials WHERE customer_id IS NOT NULL GROUP BY customer_id HAVING count(*) > 1) x
UNION ALL SELECT 'account', count(*) FROM (SELECT 1 FROM stripe_credentials WHERE account_id IS NOT NULL GROUP BY account_id HAVING count(*) > 1) x;

-- 8.38 Cards with no Stripe customer on record, and students with open card lessons but no usable card
SELECT count(*) FROM payment_methods pm
WHERE NOT EXISTS (SELECT 1 FROM stripe_credentials sc WHERE sc.user_id = pm.user_id AND sc.customer_id IS NOT NULL);
SELECT count(DISTINCT s.user_id) FROM bookings b JOIN students s ON s.id = b.student_id
WHERE b.payment_type = 'card' AND b.status IN ('waiting_for_confirmation','upcoming') AND b.start_at > now()
  AND NOT EXISTS (SELECT 1 FROM payment_methods pm WHERE pm.user_id = s.user_id AND pm.active);

-- 8.39 Coaches with open lessons or live weekly lessons but no working Stripe account
--      (they are owed money through a route that is closing)
SELECT count(DISTINCT c.id) FROM coaches c
WHERE EXISTS (SELECT 1 FROM bookings b WHERE b.coach_id = c.id AND b.status = 'upcoming' AND b.start_at > now())
  AND NOT EXISTS (SELECT 1 FROM stripe_credentials sc WHERE sc.user_id = c.user_id AND sc.account_id IS NOT NULL AND sc.payouts_enabled);

-- 8.40 Availability: which mode, and how the stored hours are spread (checks the UTC reading)
SELECT same_time_everyday, buffer_time_minutes, count(*) FROM schedules GROUP BY 1, 2 ORDER BY 3 DESC;
SELECT weekday, extract(hour FROM start_time) AS utc_start_hour, count(*) FROM weekly_availabilities GROUP BY 1, 2 ORDER BY 1, 2;
SELECT count(*) AS coaches_without_schedule FROM coaches c WHERE NOT EXISTS (SELECT 1 FROM schedules s WHERE s.coach_id = c.id);
SELECT count(*) AS coaches_with_2plus_schedules FROM (SELECT 1 FROM schedules GROUP BY coach_id HAVING count(*) > 1) x;

-- 8.41 Blocked dates and special hours
SELECT unavailable,
       CASE WHEN time_zone ~ '^[A-Za-z_]+/[A-Za-z_]+$|^[+-][0-9]{2}:[0-9]{2}$|^UTC$' THEN time_zone ELSE 'other' END AS zone,
       count(*), count(*) FILTER (WHERE date >= current_date) AS in_future
FROM specific_date_availabilities GROUP BY 1, 2 ORDER BY 3 DESC;

-- 8.42 Calendar slots by status (uses no index; lesson_sessions may be the biggest table, run once)
SELECT status, (deleted_at IS NOT NULL) AS soft_deleted, count(*),
       count(*) FILTER (WHERE start_time > now()) AS in_future
FROM lesson_sessions GROUP BY 1, 2 ORDER BY 3 DESC;

-- 8.43 Chats: how many people per thread, and threads that include an admin
SELECT people, count(*) AS threads FROM (SELECT count(*) AS people FROM participants GROUP BY conversation_id) x GROUP BY 1 ORDER BY 1;
SELECT count(DISTINCT p.conversation_id) AS threads_with_admin
FROM participants p JOIN users_roles ur ON ur.user_id = p.user_id JOIN roles r ON r.id = ur.role_id WHERE r.name = 'admin';
SELECT count(*) AS coach_student_pairs_with_2plus_threads FROM (
  SELECT 1 FROM (SELECT conversation_id, min(user_id::text) AS a, max(user_id::text) AS b FROM participants
                 GROUP BY conversation_id HAVING count(*) = 2) t GROUP BY a, b HAVING count(*) > 1) x;

-- 8.44 Messages                                                                    (scans messages once)
SELECT count(*) AS messages, count(*) FILTER (WHERE coalesce(content,'') = '') AS no_text,
       count(*) FILTER (WHERE length(content) > 2000) AS over_v2_limit_of_2000,
       min(created_at)::date AS first, max(created_at)::date AS last,
       count(*) FILTER (WHERE created_at > now() - interval '2 years') AS within_2_years
FROM messages;

-- 8.45 Files: what kind, how many, how big
SELECT a.record_type, a.name, count(*) AS files, pg_size_pretty(sum(b.byte_size)) AS total_size,
       count(*) FILTER (WHERE b.metadata LIKE '%robohash%') AS auto_avatars
FROM active_storage_attachments a JOIN active_storage_blobs b ON b.id = a.blob_id GROUP BY 1, 2 ORDER BY sum(b.byte_size) DESC;
SELECT service_name, count(*), pg_size_pretty(sum(byte_size)) FROM active_storage_blobs GROUP BY 1;
SELECT count(*) AS blobs_not_attached FROM active_storage_blobs b
WHERE NOT EXISTS (SELECT 1 FROM active_storage_attachments a WHERE a.blob_id = b.id);
SELECT count(*) AS users_with_2plus_avatars FROM (SELECT 1 FROM active_storage_attachments
  WHERE record_type = 'User' AND name = 'avatar' GROUP BY record_id HAVING count(*) > 1) x;

-- 8.46 Reviews
SELECT reviewable_type, sourceable_type, rating, count(*) FROM reviews GROUP BY 1, 2, 3 ORDER BY 1, 2, 3;
SELECT count(*) AS reviews_of_missing_coach FROM reviews r
LEFT JOIN coaches c ON r.reviewable_type = 'Coach' AND c.id = r.reviewable_id WHERE c.id IS NULL;

-- 8.47 Favourites, penalty events, promo codes, hot slots
SELECT favoritable_type, count(*), count(DISTINCT user_id) AS users FROM favorites GROUP BY 1;
SELECT reason, count(*), count(*) FILTER (WHERE created_at > now() - interval '30 days') AS last_30_days FROM demerits GROUP BY 1;
SELECT active, (expires_at > now()) AS not_expired, count(*), sum(used_count) AS uses FROM promotions GROUP BY 1, 2;
SELECT count(*) AS promo_usage_rows FROM promotion_usages;
SELECT count(*) AS banners, count(*) FILTER (WHERE active) AS active FROM promotion_banners;
SELECT status, count(*), count(*) FILTER (WHERE expires_at > now()) AS still_open FROM hot_slots GROUP BY 1;

-- 8.48 Addresses
SELECT locationable_type, count(*), count(*) FILTER (WHERE latitude IS NULL OR longitude IS NULL) AS no_position,
       count(*) FILTER (WHERE coalesce(display_name,'') = '' AND coalesce(address,'') = '') AS no_text,
       count(*) FILTER (WHERE upper(coalesce(country_code,'SG')) <> 'SG') AS outside_sg
FROM locations GROUP BY 1;

-- 8.49 Tables expected to be empty or tiny
SELECT 'disputes' AS t, count(*) FROM disputes UNION ALL SELECT 'dispute_messages', count(*) FROM dispute_messages
UNION ALL SELECT 'dispute_actions', count(*) FROM dispute_actions
UNION ALL SELECT 'action_text_rich_texts', count(*) FROM action_text_rich_texts
UNION ALL SELECT 'active_storage_variant_records', count(*) FROM active_storage_variant_records
UNION ALL SELECT 'cancellation_requests_pending', count(*) FROM cancellation_requests WHERE status = 'pending'
UNION ALL SELECT 'categories', count(*) FROM categories UNION ALL SELECT 'experiences', count(*) FROM experiences
UNION ALL SELECT 'achievements', count(*) FROM achievements;
SELECT categorizable_type, count(*) FROM categorizations GROUP BY 1;

-- 8.50 Platform settings: the numbers only (fee, late-cancel hours, payout rhythm) and duplicate keys
SELECT key, value FROM platform_settings WHERE key IN ('commission_rate','platform_fee_percentage','late_policy','payout_schedule');
SELECT key, count(*) FROM platform_settings GROUP BY 1 HAVING count(*) > 1;

-- 8.51 Fee actually charged over time (did the rate change?)
SELECT tax_percentage, count(*), min(created_at)::date AS first, max(created_at)::date AS last
FROM bookings WHERE payment_type = 'card' GROUP BY 1 ORDER BY 3;

-- 8.52 Notifications and push tokens (size only)          (scans notifications once; may be a big table)
SELECT type, count(*) FROM notifications GROUP BY 1 ORDER BY 2 DESC;
SELECT platform, count(*), count(DISTINCT user_id) AS users FROM notification_tokens GROUP BY 1;

-- 8.53 Any status values the code does not know
SELECT 'bookings' AS t, status, count(*) FROM bookings WHERE status NOT IN
  ('booked','upcoming','refunded','completed','cancelled','cancellation_pending','waiting_for_confirmation')
  OR status IS NULL GROUP BY 2
UNION ALL SELECT 'payment_transactions', status, count(*) FROM payment_transactions WHERE status NOT IN
  ('requires_capture','pending','succeeded','failed','processed') OR status IS NULL GROUP BY 2
UNION ALL SELECT 'recurring_lessons', status, count(*) FROM recurring_lessons WHERE status NOT IN ('processing','cancelled') OR status IS NULL GROUP BY 2;

-- 8.54 Weekly bookings with no occurrence record (section 4, fault 4)
SELECT b.status, count(*) FROM bookings b
WHERE b.weekly_repeat AND b.lesson_package_id IS NULL
  AND NOT EXISTS (SELECT 1 FROM recurring_lesson_items i WHERE i.booking_id = b.id)
GROUP BY 1;

-- 8.55 (kept in the private notes: counts coach pay for uncharged lessons, section 5, money fault 4)

-- 8.56 Bookings flagged "waiting for refund", by status (section 5, money fault 3). The cancelled ones
--      are students who were probably charged and not refunded; check each in Stripe.
SELECT status, is_refund, count(*) FROM bookings WHERE wait_refund GROUP BY 1, 2;

-- 8.57 Weekly lessons v1 has stopped booking: still "live" but next_time is before today (section 4, fault 2)
SELECT count(*) AS stopped_in_v1, min(next_time)::date AS oldest
FROM recurring_lessons
WHERE status = 'processing' AND deleted_at IS NULL AND next_time < date_trunc('day', now());

-- 8.58 Live weekly lessons more than 3 weeks old with no week booked in the last 3 weeks
SELECT count(*) FROM recurring_lessons r
WHERE r.status = 'processing' AND r.deleted_at IS NULL AND r.created_at < now() - interval '21 days'
  AND NOT EXISTS (SELECT 1 FROM recurring_lesson_items i
                  WHERE i.recurring_lesson_id = r.id AND i.created_at > now() - interval '21 days');

-- 8.59 Students who pay by card but hold credit with the same coach (question 9.5):
--      open card lessons, then live weekly lessons whose first booking was by card
SELECT count(DISTINCT (b.student_id, b.coach_id)) AS pairs, count(DISTINCT b.id) AS open_card_lessons
FROM bookings b JOIN wallets w ON w.student_id = b.student_id AND w.coach_id = b.coach_id
WHERE b.payment_type = 'card' AND b.lesson_package_id IS NULL AND b.deleted_at IS NULL
  AND b.status IN ('waiting_for_confirmation','upcoming') AND b.start_at > now()
  AND w.available_credits > 0 AND w.expired_at > now();
SELECT count(*) AS card_weekly_lessons_with_credit FROM recurring_lessons r
JOIN wallets w ON w.student_id = r.student_id AND w.coach_id = r.coach_id
JOIN LATERAL (SELECT b.payment_type FROM recurring_lesson_items i JOIN bookings b ON b.id = i.booking_id
              WHERE i.recurring_lesson_id = r.id ORDER BY i.created_at LIMIT 1) f ON true
WHERE r.status = 'processing' AND r.deleted_at IS NULL AND f.payment_type = 'card'
  AND w.available_credits > 0 AND w.expired_at > now();
```

Not answerable from the database at all:

- how many timed hold, charge and reminder jobs sit in Redis;
- what Stripe holds that v1 never recorded: cards, transfers, payouts, disputes, card countries;
- the bucket's real size including leftover resized images;
- which mail provider is used.

### What the counts found (18 Dec 2026)

Run by Joshua with `bash rehearsal.sh counts` on the second rehearsal copy (v1's snapshot of 17 Dec
2026, 52 tables, 46,420 rows), at 02:17 Singapore time on 18 Dec 2026. 56 of the 57 queries answered.
8.32 failed on a column v1 does not have; it has since been rewritten so a missing column cannot stop
it, and it also lists the table's columns. The full output is kept in Joshua's Cloud Shell, in
`v1-counts-2026-12-18-0217.txt`. The numbers the move depends on:

| What | Count | Query |
|---|---|---|
| Users; deleted; never confirmed | 948; 84; 91 | 8.2 |
| Coaches; deleted; hidden | 58; 28; 34 | 8.6 |
| Students; under 18 | 716; 120 | 8.7 |
| Emails or sign-in IDs v2's unique indexes would reject | 0 | 8.4 |
| Live weekly lessons (8 student and coach pairs have one, 1 pair has two) | 10 | 8.10, 8.16 |
| Live weekly lessons v1 has stopped booking | 0 | 8.57 |
| Live weekly lessons over 3 weeks old with no week booked in the last 3 | 3 | 8.58 |
| Open lessons now: card; credit | 1; 9 | 8.20 |
| Unpaid checkouts older than a day (bookings stuck in `booked`) | 35 | 8.21 |
| Lessons flagged "waiting for refund" (money fault 3) | 0 | 8.21, 8.56 |
| Late cancellations charged in full | 2 | 8.21 |
| Wallets; live; live hours in all | 30; 29; 176.5 | 8.27 |
| Credit hours already taken by open credit lessons | 9 | 8.30 |
| Transfers to coaches still pending | 1, $110.40 | 8.33 |
| Charges with no transfer or refund after them | 0 | 8.33 |
| Open Stripe holds | 0 | 8.35 |
| Saved cards; users with a card | 57; 51 | 8.36 |
| Coaches with a Stripe account; with payouts switched on | 13; 0 | 8.37 |
| Coaches with open or weekly lessons but no working Stripe account | 1 | 8.39 |
| Hot slots and promo codes | none | 8.47 |
| Status values the code does not know | none | 8.53 |
| Files in the bucket | 1,043, 165 MB | 8.45 |
| Platform settings: fee, late-cancel hours, payout rhythm | 8%, 24, daily | 8.50 |
| Students paying by card who also hold credit with the same coach | 0 | 8.59 |

The two queries kept in the private notes (8.23 and 8.55, money fault 4) are not part of the helper and
were not run.

---

## 9. Questions for Joshua, and the answers so far

Each has a recommendation, written from v1's code before anyone answered. Since 12 Dec 2026 each also
has an answer line under it:

- "Decided (Joshua, 12 Dec 2026)" is Joshua's own answer, in his words.
- "Recommended: Claude's choice, 12 Dec 2026" means Claude took the recommendation so the import can be
  built. It stands until Joshua changes it.
- 9.16 to 9.19 were about real money and real people at the move, so they waited for the counts from
  the rehearsal copy. Joshua answered them together on 18 Dec 2026, with the counts in front of him:
  "Decided (Joshua, 18 Dec 2026)".

Joshua also said on 12 Dec 2026: "V1 shouldn't be touched. I don't care about V1. All edits and
improvements will be done on v2". So no answer below asks for a change to v1's code or its live system.
Where a recommendation says to do something in v1 or in Stripe before cutover (9.16 to 9.19), that is
his to decide.

**9.1 Reviews, favourites, promo codes and payment history have no table in v2 yet.** The spec says all
four are kept.
Recommendation: decide each one before the import is written. Reviews and favourites are small to add
and users would notice them missing. Promo codes have no screen in v1 that creates them, so check how
many are live (8.47) before building anything. Payment history could stay in the read-only v1 copy and
the Stripe reports instead of being imported, which avoids forcing Stripe-shaped rows into
Airwallex-shaped tables.
Decided (Joshua, 12 Dec 2026): "For question one regarding the reviews, favorites, and promo codes and
payment history, I want you to build them for version two. But I don't think there's a need for payment
history because we already have the lesson history which shows all the payment records." So:

- Reviews, favourites and promo codes are built in v2 (slice 11; the spec already keeps them). v1's are
  imported once v2 has their tables.
- v1's payment history is not imported. Stripe's own records stay readable in Stripe (spec, Data
  migration).
- Each moved lesson carries its price and whether it was paid, so the lesson history reads right. That
  is a requirement on the import's pieces for lessons (pieces 7 and 8 of the plan).

**9.2 Weekly students with credit will have up to 4 weeks reserved on day one.** In v1 only the coming
week was taken.
Recommendation: accept it, since it is how v2 works for everyone, and tell these students in the
cutover message so "credit left" does not look like a loss.
Decided (Joshua, 12 Dec 2026): "For question two, this is correct, but if the student books the weekly
lesson with no credit and using credit card, then it will show that they are using credit card to pay
for all those four lessons. However, if they later purchase a package, those lessons should reflect that
they are using credits for the purchase." So up to 4 weeks are reserved, as v2 does. His second sentence
is a new rule for v2, decided and not built yet: lessons already booked on a card show and use credit
from a package bought later (`docs/requirements.md`, "Charging and credits", point 6). Reserving it at
once, the soonest lesson first, is Claude's choice there, not Joshua's words.

**9.3 Past package purchases: import as records, or keep as history only?**
Recommendation: history only. The credit that is left moves as a balance (section 3). v2's purchase
records are tied to Airwallex payments and to renewing and coach earnings, none of which apply to a v1
purchase.
Recommended: Claude's choice, 12 Dec 2026: history only, as recommended.

**9.4 What "where it came from" value should imported credit carry?** v2 allows package, weather,
waiver, refund or decision. v1 cannot tell bought credit from credit given back.
Recommendation: `package`, with no purchase attached. Adding a new value such as "moved from the old
app" is cleaner for support and costs a small change to v2.
Recommended: Claude's choice, 12 Dec 2026: the second of the two options above, the new value, "moved
from the old app", not `package`, which the recommendation puts first. It is a small change
to v2 and is listed as a piece of its own in `docs/roadmap.md`. The import's credit piece waits for it.

**9.5 Students who pay by card but also hold credit with that coach.** v1 let them keep paying by card.
v2 always uses credit first.
Recommendation: accept v2's rule and say so in the cutover message. Count how many are affected first
(8.59).
Recommended: Claude's choice, 12 Dec 2026: v2's rule, credit first, as recommended.

**9.6 How should past weather cancellations be recorded?** In v2 the reason `weather` means "charged,
and the lesson's length given back as credit", and v2 gives that credit whenever such a record is
saved. v1's weather credit is already inside the wallet balance.
Recommendation: record them under who cancelled (`coach` or `student`) with "weather" in the note, so
no second credit can ever be given for them.
Recommended: Claude's choice, 12 Dec 2026: as recommended. Recorded under who cancelled, with "weather"
in the note.

**9.7 Should card failures from v1 count towards ending a weekly lesson in v2?** v2 ends a weekly
lesson after 3 lessons cancelled for a failed hold, counted over its whole life. v1's strikes meant
something else (a week not booked for lack of a card) and never reset.
Recommendation: start every imported weekly lesson at zero. In practice: do not record a v1 card
failure on a weekly occurrence with the reason `failed_hold`; use the note instead. Also correct the
spec's line about the current app (section 10).
Recommended: Claude's choice, 12 Dec 2026: every imported weekly lesson starts at zero, as recommended.

**9.8 Weekly lessons the coach never accepted.** When a coach declines or ignores the first booking, v1
keeps the weekly lesson running and books later weeks anyway.
Recommendation: where later weeks were booked and taught, treat it as running and import it. Where no
later week was ever booked, do not import it as a weekly lesson. The count comes from 8.15.
Recommended: Claude's choice, 12 Dec 2026: as recommended. Moved if later weeks were taught, otherwise
not. Changed by the next line.
Decided (Joshua, 22 Dec 2026): "Move both to v2", about the 2 the first rehearsal left out. A weekly lesson
with only a first booking that came to nothing moves too, waiting for the coach's answer.

**9.9 Which start time is "the" time of a weekly lesson?** v1 stores the full slot (10:00 to 11:00). A
coach's buffer can make a given week start later (10:10 to 11:00) and cost less.
Recommendation: the full slot for the weekly lesson, the real times for weeks already booked. v2 has
its own travel-time rule.
Recommended: Claude's choice, 12 Dec 2026: the full slot, as recommended.

**9.10 Weeks v1 tried and could not book.** Up to one per weekly lesson at cutover: no booking exists,
and the lesson would be under two days away.
Recommendation: skip that week in v2 instead of booking it at short notice. The import's author picks
the recorded reason from v2's list; "the coach's choice" is the nearest.
Recommended: Claude's choice, 12 Dec 2026: skipped, as recommended.

**9.11 Lessons in the first 24 hours after cutover, and the 2-week grace.** v2 cancels a card-paid
lesson that has no hold 24 hours before it starts. A lesson imported inside that window arrives without
one. Separately, the spec gives students whose card did not move 2 weeks of grace; no code for that
was found in v2 on `main`. Today v2 leaves a lesson alone when its payer has no Airwallex customer at
all, and cancels it when the payer has one but the hold fails.
Recommendation: build the grace rule before the rehearsal, and include "imported lessons inside 24
hours" in it. Test both cases in the rehearsal.
Recommended: Claude's choice, 12 Dec 2026: as recommended. The grace rule is built before the first
rehearsal, as a piece of its own in `docs/roadmap.md`.

**9.12 Apple and Google sign-in identities.** v2 must check each Apple or Google sign-in itself.
Recommendation: import the stored IDs, and on a person's first Apple or Google sign-in in v2 accept the
match only when the email in the verified sign-in equals the account's email. Otherwise confirm with an
email code once. The reasons are in the private notes.
Recommended: Claude's choice, 12 Dec 2026: as recommended, and built the same day (the import plan's
piece 2, part 1).

**9.13 Students with several saved cards.** v2 keeps one active card.
Recommendation: the v1 default card that is still switched on. The others are not carried.
Recommended: Claude's choice, 12 Dec 2026: as recommended.

**9.14 Accounts with no name.** v2 requires one.
Recommendation: use the part of the email before the "@" and ask for a name at first sign-in. Count
first (8.2).
Recommended: Claude's choice, 12 Dec 2026: as recommended. Changed on 23 Dec 2026 (question P34): a login with no
name is "New student" until its owner gives one, and only a coach's is still the start of the email (piece 1).
Asking for a name at first sign-in is a piece of its own in `docs/roadmap.md`.

**9.15 Accounts an admin switched off, and self-deleted accounts.**
Recommendation: self-deleted accounts follow "Closed accounts" in `docs/data-retention.md` (kept only
as anonymised records). Switched-off accounts are imported but cannot book or sign in; that needs a
place in v2, which today has none for a whole account.
Recommended: Claude's choice, 12 Dec 2026: as recommended, and as the switched-off piece builds it (the
import plan's piece 2, part 2). Joshua added one rule for a switched-off account on 12 Dec 2026:
"Charges should no longer be possible". So it gets no holds, no charges and no renewals.

**9.16 Students charged for a cancelled lesson and not refunded; credit that was never paid for.** Both
come from v1 code faults (section 5).
Recommendation: count them now (8.21, 8.56, and the two queries in the private notes), check each
charged case in Stripe and refund
before cutover. For the free credit, let it stand: taking credit back from students at the move would
cost more goodwill than it saves.
Counts (18 Dec 2026): no lesson is flagged "waiting for refund" (8.21, 8.56), so money fault 3
has not happened in v1's data so far. 2 late cancellations were charged in full, which is v1's
late-cancel rule working as meant. The free credit of money fault 4 is counted only by the private
queries, which were not run.
Decided (Joshua, 18 Dec 2026): as recommended. Any student found charged and not refunded is
refunded before cutover; credit that was never paid for stands and is imported as it is.

**9.17 Coaches owed money who never connected a Stripe account.** Their transfers stay pending and
will not be paid by the last payout run.
Recommendation: list them from 8.33 and 8.39 and pay them by bank transfer before the Stripe account is
wound down.
Counts (18 Dec 2026): 1 transfer is pending, $110.40 (8.33). 13 coaches have a Stripe account and
none has payouts switched on (8.37); 1 coach with open or weekly lessons has no working account (8.39).
Decided (Joshua, 18 Dec 2026): as recommended. The coach owed $110.40 is paid by bank transfer before
the Stripe account is wound down.

**9.18 Weekly lessons on the "check by hand" list** (section 4, step 2).
Recommendation: once the counts are in, a person looks at each with the coach. If the list is long,
the simplest fair rule is to cancel the stuck ones in v1 before cutover and tell both sides to book
again in v2.
Counts (18 Dec 2026): 10 live weekly lessons; 3 are over 3 weeks old with no week booked in the
last 3 weeks (8.58), and none has been stopped by v1 (8.57).
Decided (Joshua, 18 Dec 2026): not as recommended. The 3 weekly lessons with no week booked for over
3 weeks move to v2 as they are, as live weekly lessons, like the other 7. The import does not cancel
or flag them.

**9.19 Hot-slot bookings and weather cancellations still open at cutover.**
Recommendation: have none. Stop new hot slots three days before cutover and settle open weather
requests by hand.
Counts (18 Dec 2026): v1 has no hot slots (8.47). Weather cancellations are not counted on their own.
Decided (Joshua, 18 Dec 2026): as recommended. New hot slots stop 3 days before cutover, and any open
weather request is settled by hand.

**9.20 Coaches with two videos.** v2 has one.
Recommendation: carry the intro video.
Recommended: Claude's choice, 12 Dec 2026: the intro video, as recommended.

---

## 10. Differences between v1's code and docs/requirements.md

| Where in the spec | What it says | What the code shows |
|---|---|---|
| Recurring lessons, "Current app" | Each weekly lesson is created 14 days ahead | Booked 32 to 56 hours ahead (`app/jobs/recurring_lessons/schedule_job.rb`) |
| Recurring lessons, "Current app" | The series is cancelled after 3 failed payments | After 3 weeks that could not be booked because the student had no usable card. A failed charge only switches the card off |
| Payments, "The current app's fee" | An admin setting, default 7% | The default in code is 10% (`app/models/platform_setting.rb`). The live setting decides: needs the live database (8.50) |
| Data migration, files row | Chat media on S3 is copied to Google Cloud storage | Decision 20 and the chat section say chat photos and videos are not carried. The table row looks out of date |
| Cutover plan | "Put the old app into maintenance mode, so no new bookings are made" | v1's backend has no maintenance switch. The timed jobs keep making bookings, placing Stripe holds and deleting wallets until they are stopped on the server (section 5) |
| Cutover plan, go/no-go | "A sample of students' credit balances and expiry dates match v1" | True only before v2 extends weekly lessons. After that, weekly students with credit have up to 4 weeks reserved, by design. The check needs a fixed place in the order (section 3, credit rule, step 7) |
| Cutover plan, cards that don't transfer | 2 weeks of grace | No code for it was found in v2 on `main` (question 9.11). This is a v2 gap, noted here because the cutover depends on it |
| Cutover plan, keys | Names where a signing file and a keys document sit | That does not match the copy we read. Details are in the private notes |
| "Kept from the current app" | The admin panel's dispute log | v1 has no working way to create a dispute, so there is probably nothing to carry (8.49) |
| "Kept from the current app" | Promo codes and banners | v1 has no screen or API to create either; rows exist only if someone added them by hand |
| Charging, "Current app, for reference" | Credits taken at booking; cards held about 23.5 hours before and charged 30 minutes after the start | Matches the code |
| Travel time, "Current app" | 5 to 30 minutes in steps of 5 | Matches (0 is also allowed) |
| Penalty points | The current app resets after 30 days | Matches |
| Payments, "Current app" | Cards are Stripe payment-method IDs; coaches are Stripe Express accounts | Matches |
