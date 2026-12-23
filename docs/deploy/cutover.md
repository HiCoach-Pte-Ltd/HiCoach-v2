# Cutover night: moving v1's data into v2

The order of work on the night v2 replaces v1, for the data only. The whole plan (stores, the money
switch, the weeks before and after) is "Cutover plan" in `docs/requirements.md`. What v1 must stop
doing, and why, is "Cutover night: what to stop, in what order" in `docs/migration/v1-findings.md`,
section 5. The import itself is `docs/superpowers/plans/2026-12-12-v1-import.md`.

**Rehearsed once, for the commands of steps 6 to 8.** On 21 and 22 Dec 2026 Joshua ran the import, the
fill forward and the check on a real copy of v1 (the snapshot of 17 Dec), and every number passed ("The
first rehearsal", below). The rest of the night has not been rehearsed: stopping v1, taking the final
copy, files, saved cards, and the sign-ins and payments a person tries at the end.

**The live v2 on Google Cloud does not exist yet.** How it is made, and the exact pastes for the live site that go with the
steps below, are drafted in `docs/deploy/live.md`. None of it has been run. Claude never changes v1 and never deploys: the v1 steps are Joshua's, or a person he names.

## Before the night

**A week before: tell people.** Joshua sends the announcement himself, by email from hello@hicoach.app and by WhatsApp
from HiCoach's number, one message for each person. The drafts for coaches and for students and parents, with the
blanks to fill in and what to check first, are in `docs/deploy/announcement.md`. Nothing in v2 sends them.

**Five weeks before: ask for the saved cards.** Stripe and Airwallex need about 4 weeks between them
(`docs/deploy/joshua-steps.md`, Q). What it changes that night:

| | Moved | Not moved |
|---|---|---|
| **Cards** | Step 7 reads Airwallex's list. A student whose card is in it has nothing to do. Send "The card moved" to them and "The card didn't move" to the rest. | Leave the cards out of step 7. Everyone who pays by card adds it again: send "The card didn't move" to all. |
| **Photos and videos** | Coaches keep their photo and intro video. Keep the lines "PHOTOS, moved". | Coaches add both again in the app. Keep the lines "PHOTOS, not moved". |

Neither stops the night. Both can still be done on a later day, and a card or photo someone added in v2 by then stays.

**When Airwallex's list is back: look each card up.** On a server with the live Airwallex keys, well before the night. It
only asks Airwallex, writes nothing and prints counts: how many cards were found, belong to the customer in the list, may
be charged without the person there, have expired, and aren't from Singapore.

```bash
bash rehearsal.sh live cards-lookup
```

The list is put in Google Cloud first, once: `docs/deploy/joshua-steps.md`, Q, step 5.

First compare "rows in the list" with the number of rows Airwallex says it sent, because a list with whole rows missing
looks right in every other way. Then "ready" should be close to that number. If it isn't, send Claude what it printed. The
people who aren't ready are asked for a new card, so the sooner this runs, the sooner they can be told.

Settle these in v1, by hand, in the week before. The import leaves each of them out and counts it,
and `v1:check` fails while v1 still owes a refund.

1. **Bookings v1 still owes a refund on** (`wait_refund`). Refund each in Stripe and clear it in v1's
   admin panel. The count: `SELECT status, is_refund, count(*) FROM bookings WHERE wait_refund GROUP BY 1, 2;`
   (`bash rehearsal.sh counts` runs the findings' count queries on the copy).
2. **Cancellations waiting for an answer** (`cancellation_pending`), **weather requests still open**
   and **hot slots still open**: answer each in v1.
3. **Bookings v1 never finished or cancelled after their end.**
4. **Credit lessons whose wallet has expired or has no expiry date**: a person decides with the
   student.
5. **Transfers still pending for coaches with no Stripe account.**
6. **Weekly lessons the import sets aside** (the report's reasons `next_time_in_the_past`,
   `crosses_8am_singapore`, `slots_not_back_to_back`, `slots_not_readable`, `latest_booking_off_pattern`): check each with its coach. They do not move; the coach books them
   again in v2.
7. **Tables the import could not read** (`v1_columns_not_as_expected`, for reviews, favourites and coach tags):
   none of that table moves. Ask Claude to add v1's column name (the import plan, piece 14) and run it again. The coaches'
   line can say `hidden_from_search_v1_columns_not_as_expected`: the coaches move, but every hidden one would show in Find a coach.

A dry run of the import on a fresh copy (`docs/deploy/rehearsal.md`) prints all of these counts.

Apple Pay on hicoach.app needs `docs/deploy/staging.md`, step 13, done again in the real Airwallex account once
v2 answers on that address. Leave `AIRWALLEX_APPLE_PAY` off until then: cards work without it.
Google Pay is the same with step 14 and `AIRWALLEX_GOOGLE_PAY`.
PayNow for packages is the same with step 15, item 1, and `AIRWALLEX_PAYNOW`. Leave it off until it has been tried on the
test site: nothing about it has been yet.

Crash reports: put `SENTRY_DSN` on the live backend, the same value as the test site's `STAGING_SENTRY_DSN`
(`docs/deploy/joshua-steps.md`, N), once the privacy policy says so (N, "Before you start"). Without it nothing breaks,
and a live error is only in the server's log.

Ending Sign in with Apple when an account closes: put `APPLE_TEAM_ID`, `APPLE_SIGN_IN_KEY_ID` and `APPLE_SIGN_IN_KEY`
on the live backend (`docs/deploy/joshua-steps.md`, P). Without them accounts close as before, and HiCoach stays on
the person's list at Apple.

## The night, in order

1. **v1: stop new work, stop its timed jobs, clear the timed jobs and Stripe holds for lessons after
   cutover, let the last charges finish, run the coach payout once** (the findings, section 5, steps
   1 to 6).
2. **v1: take the final copy, then make v1's database read-only** (step 7). Switch off v1's Stripe
   webhook (step 8).
3. **v2: job workers and the scheduler are off.** They stay off until step 9. Once the import's rows
   are saved, `CardHoldsJob`, `CardChargesJob`, `ExtendSeriesJob`, `PayoutsJob` and `LapseRequestsJob`
   would hold and charge cards, book weeks, pay coaches and lapse requests.
4. **Restore the copy and give it the read-only login** (`v1_reader`), as the rehearsal does
   (`docs/deploy/rehearsal.md`, "Loading a copy of v1"). The import refuses a login that can write. On the live server:
   `bash rehearsal.sh live load`. The commands of steps 6 to 8 have a live form too (`docs/deploy/live.md`, "The night").
5. **v2 is empty.** It holds the store reviewers' two sign-ins, and an earlier try's import if there was one. Empty it with
   `bash rehearsal.sh live import empty` (`docs/deploy/live.md`, "The night"), then put the staff list back. It runs
   `bin/rails v1:empty`, which refuses when the jobs are on, or a person or money is there that this night doesn't expect.
   Not `db:drop`: the database refuses it while the web server is connected (tried 23 Dec 2026). No command
   removes only imported rows. A copy imported before 23 Dec 2026 (pull request #723) needs importing
   again too: it didn't write down which lessons came as booked, so a lesson within 24 hours of the import
   is cancelled there instead of going ahead.
6. **A dry run, then the real run.** Read the dry run's report before the real one.

   ```bash
   V1_DATABASE_URL=postgres://... bin/rails v1:import
   ```

   ```bash
   V1_DATABASE_URL=postgres://... WRITE=1 bin/rails v1:import
   ```

   Either stops, with nothing written, if a table's numbers do not add up or a moved student's credit
   differs from v1's.
7. **Let moved credit pay for the lessons already booked, and book the moved weekly lessons 4 weeks ahead.** One command
   does both. A dry run, then the real run. It says how many lessons that were booked on a card are now paid with credit.

   ```bash
   bin/rails v1:fill_forward
   ```

   ```bash
   WRITE=1 bin/rails v1:fill_forward
   ```

   **Then the saved cards**, if Airwallex has sent its list back (`docs/deploy/joshua-steps.md`, Q). A dry run, then the
   real run, on a server with the live Airwallex keys: v2 asks Airwallex about each card first, and writes only those
   Airwallex says it may charge. About 60 cards should take less than a minute **(not measured: Airwallex can't be reached
   from Claude's machine)**. Read every "left out" line before the real one, and compare "cards in Airwallex's list" with the number of
   rows Airwallex says it sent: a list with whole rows missing looks right in every other way.

   ```bash
   V1_DATABASE_URL=postgres://... V1_CARDS_LIST=/path/list.csv bin/rails v1:cards
   ```

   ```bash
   V1_DATABASE_URL=postgres://... V1_CARDS_LIST=/path/list.csv WRITE=1 bin/rails v1:cards
   ```

   - `airwallex_not_asked`: Airwallex didn't answer about those cards. Run the same command again. Cards already written stay.
   - "Airwallex can't be asked about any card now": nothing was written. Run it again later, on another day if need be. It
     is no reason to stop the night: until then those people are asked for a card like anyone whose card didn't move.
   - "stopped and nothing was written": run it again once. If it says so again, tell Claude.

   The list stays in Google Cloud and never goes into the repository or a chat. The last lines give, by v2 login id, the
   people who have a lesson to come that needs a card and have none: they are the ones HiCoach asks each day. The line above
   them also has people whose lessons their credit pays for, or who have none booked. A second list, for cards added after Stripe's
   export, is read the same way on any later day. After a no-go, `v1:empty` counts these cards among its rows of cards: they are
   safe to delete, because the same list gives them back at the next try.

   **Then one real card, your own, before the go.** With the jobs still off, sign in to v2 as a student whose card moved
   just now: yourself, if you had one in v1. Ask a coach who is helping you for a lesson in 2 to 5 days that is paid by
   card. What you should see: v2 takes the request without asking for your card or for your bank's approval, and
   Airwallex's dashboard shows the lesson's price as held, not taken **(not checked: what the dashboard calls it)**. Then
   cancel the request in v2, and cancel the held payment in the dashboard: v2 lets a hold go by itself only once its jobs
   run. A bank that says no here is a reason to stop and look before anyone else's card is tried.

8. **The numbers of the go or no-go check.**

   ```bash
   V1_DATABASE_URL=postgres://... bin/rails v1:check
   ```

   It writes nothing. Each line starts `ok` or `NO`; a `NO` line names the v2 coach ids to look at. It
   ends "Every number passes." or "NO-GO". Then a person does the rest of the checklist in
   `docs/requirements.md` ("Go or no-go check"): an email login and a Google login both work, a
   sample of credit balances, a test card, a test payout.
   **Look at the note "lessons with no card that are cancelled with nobody asked" before "Go".** It gives how
   many would be cancelled at the first run of the jobs, how many more in the day after the import, and the
   time the jobs must be running by. No saved card has moved, and a lesson must have its card held 24 hours
   before it starts, or by the end of its free cancellation if that is earlier. The first run of the jobs
   cancels, free, every lesson already past that time, and its student was never asked for a card. For
   example: the import runs at 1 am, the jobs start at 5 am, and a lesson at 4 am the next day is cancelled.
   A lesson that starts within 24 hours of the import is safe: it goes ahead, and its student is asked to
   pay at once.
9. **Go, as soon as the check passes.** Start the jobs soon after the import and well before the time in that
   note, so students have time to add a card. The person running the cutover turns v2's job workers and scheduler on, then v2 is
   released in the stores. If a store may still review the app, make the reviewers' two sign-ins again
   (`bin/rails reviewers:reset`; `docs/deploy/joshua-steps.md`, O, item 3), after the check above so its
   counts stay v1's. **No-go:** v2 is not released, v1's database is made writable again and its
   API and jobs are turned back on, and v2 is emptied (step 5) before the next try.
9b. **Coaches' photos and videos**, once v1's files are copied (`docs/deploy/joshua-steps.md`, R). After step 8 and before
   the release if there is time. It can also be run on a later day, and again. `V1_FILES_DIR` is the folder with the copies.

   ```bash
   V1_DATABASE_URL=postgres://... V1_FILES_DIR=/path bin/rails v1:files
   ```

   ```bash
   V1_DATABASE_URL=postgres://... V1_FILES_DIR=/path WRITE=1 bin/rails v1:files
   ```

   The first is a dry run: it opens and checks every file and keeps none. Read its "left out" lines. `not_in_the_folder`
   means a file wasn't copied, `broken_file` that the copy isn't what v1 has.
10. **After a go: coach.hicoach.app sends students and parents to hicoach.app.** First open
    `https://hicoach.app/home` in a browser and see v2's sign-in page: until v2 answers there, a student
    would be sent to a page that doesn't exist. Then publish the coach app for the browser, built with
    both of these:

    ```bash
    flutter build web --release --dart-define=API_BASE_URL=<the live API's address> --dart-define=STUDENTS_ON_WEBSITE=true
    ```

    - Where it goes: the `flutter build web` line of the workflow that publishes the live
      coach.hicoach.app. That workflow isn't written yet. The one that publishes it today is
      `.github/workflows/staging.yml` (the step "Build the coach app for the browser"), which is the test
      site: leave `STUDENTS_ON_WEBSITE` out of it, so testers keep the student side in the browser.
    - Not in `codemagic.yaml`: the phone apps ignore it.
    - To check: sign in as a student at coach.hicoach.app and land on hicoach.app/home. Sign in as someone
      who is both a coach and a student and stay. To undo it, publish again without the value.

Files (photos and videos) and saved cards are pieces 10 and 11 of the import plan. Files are step 9b. Cards need the list
Airwallex returns, which step 7 reads.

## What the check's lines mean

| Line | Fails when |
|---|---|
| v1's bookings for the next 4 weeks | a booking v1 holds is not a lesson in v2 with the same coach and start, and the import recorded no reason for leaving it out |
| weeks of moved weekly lessons | a week of the next 4 has neither a lesson nor a skipped week: the fill forward has not run |
| two lessons on one date | a moved weekly lesson has two lessons on one Singapore date |
| not a week v2 recognises | a lesson is tied to a week its weekly lesson does not have |
| moved credit | a moved balance has more reserved or used than it holds |
| bookings v1 still owes a refund on | any are left: settle them in v1 first |

The `note` lines fail nothing. One gives how many people have a lesson to come that needs a card and have none: the
people HiCoach asks from the go on. The others list what the import left for a person to settle ("Before the
night", above).

## How long each step took

From the first rehearsal. Each time is from starting the job to its end.

| Step | Time |
|---|---|
| Restoring the copy | not timed for the 17 Dec copy; the 12 Dec one took 5 min 32 s |
| Dry run of the import | 32 s |
| The import | 45 s |
| Dry run of the fill forward | 26 s |
| The fill forward | 28 s |
| The check | 24 s |

## The first rehearsal (21 and 22 Dec 2026)

On the copy of 17 Dec, loaded into `v1_copy`. The dry run was on 21 Dec, the rest on 22 Dec, with the code
the rehearsal site had on 21 Dec.

| | In v1 | Moved | Left out |
|---|---|---|---|
| Logins | 948 | 768 | 180: 84 closed, 91 never confirmed, 3 staff, 2 test |
| Coaches | 58 | 29 | 29: 28 deleted, 1 whose login did not move |
| Students | 716 | 658 | 58: 56 deleted, 2 whose login did not move |
| Credit balances | 30 | 26 | 4: 3 empty, 1 whose coach did not move |
| Packages on sale | 26 | 17 | 9: 6 deleted, 3 outside 2 to 100 hours |
| Weekly lessons | 38 | 5 | 33: 28 not running, 2 never accepted, 3 whose next time has passed |
| Upcoming bookings | 4 | 4 | 0 |
| Past bookings | 824 | 816 | 8: 6 still open after their end, 1 closed account, 1 whose student did not move |
| Chats | 515 | 249 | 266: 172 with staff, 70 with no text to move, 24 where a person did not move |
| Messages | 4,395 | 4,030 | 365: 332 in those chats, 33 with no text |

- The fill forward made 17 lessons for the 5 weekly lessons and reserved 1,020 minutes of credit for them.
- The check: 4 of 4 upcoming bookings the same in v2; 18 weeks of weekly lessons, each with a lesson; no
  date with two lessons; no balance with more taken than it holds; no refund owed. "Every number passes."
- All 768 email addresses were replaced and all 658 phone numbers blanked.
- **The age of the copy changes the counts.** v1's copy stands still and the clock does not. The 3 weekly
  lessons whose next time has passed are only this: the same test on the same copy found none on 18 Dec
  (query 8.57), 2 on 21 Dec and 3 on 22 Dec. On the night the copy is fresh, so expect them to move. Run a
  rehearsal within a day of taking its copy.
- The 2 never accepted move from now on, waiting for their coach's answer (Joshua, 22 Dec 2026). A coach has
  at least a week from the import to answer; after that the request lapses and the student is told. Tell
  those coaches once v2 is live.
- No wallet lacked an expiry date, and no upcoming credit lesson lacked a usable wallet.

## After the night

- The read-only copy of v1 is the record for everything the import left out: lessons of people who
  closed their v1 account (Joshua, 21 Dec 2026), bookings refunded by hand, v1's payment history. The
  spec keeps the AWS copy 30 days; an archive copy is then kept for the retention period
  (`docs/data-retention.md`; the findings, section 5).
- Coaches the old app hid from its search come in out of Find a coach (`stays_out_of_find_a_coach` in the import's
  report). They aren't told. Any of them who wants new students turns on "Show me in Find a coach" in Settings.
- `v1_imports`, and the Google and Apple ids kept aside, have no keeping time yet. That row of
  `docs/data-retention.md` is approved text and waits for Joshua.
