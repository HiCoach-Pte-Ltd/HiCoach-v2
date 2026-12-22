# Cutover night: moving v1's data into v2

The order of work on the night v2 replaces v1, for the data only. The whole plan (stores, the money
switch, the weeks before and after) is "Cutover plan" in `docs/requirements.md`. What v1 must stop
doing, and why, is "Cutover night: what to stop, in what order" in `docs/migration/v1-findings.md`,
section 5. The import itself is `docs/superpowers/plans/2026-12-12-v1-import.md`.

**Not run.** Nothing here has been run on a real copy of v1. The commands have run on the made-up v1
of the tests only. The times in "How long each step took" are empty until the rehearsal.

**Not written yet.** The live v2 on Google Cloud does not exist (`.github/workflows/` has no deploy for
it). The steps below say what must happen; the exact clicks for the live site are added when it is
set up. Claude never changes v1 and never deploys: the v1 steps are Joshua's, or a person he names.

## Before the night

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
   `crosses_8am_singapore`, `slots_not_back_to_back`, `first_booking_never_accepted`,
   `latest_booking_off_pattern`): check each with its coach. They do not move; the coach books them
   again in v2.

A dry run of the import on a fresh copy (`docs/deploy/rehearsal.md`) prints all of these counts.

Apple Pay on hicoach.app needs `docs/deploy/staging.md`, step 13, done again in the real Airwallex account once
v2 answers on that address. Leave `AIRWALLEX_APPLE_PAY` off until then: cards work without it.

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
   (`docs/deploy/rehearsal.md`, "Loading a copy of v1"). The import refuses a login that can write.
5. **v2 holds no earlier import.** If a try was made before, empty v2 first: build its database again
   (`bin/rails db:drop db:create db:schema:load`, then the staff list). There is no command that
   removes only imported rows.
6. **A dry run, then the real run.** Read the dry run's report before the real one.

   ```bash
   V1_DATABASE_URL=postgres://... bin/rails v1:import
   ```

   ```bash
   V1_DATABASE_URL=postgres://... WRITE=1 bin/rails v1:import
   ```

   Either stops, with nothing written, if a table's numbers do not add up or a moved student's credit
   differs from v1's.
7. **Book the moved weekly lessons 4 weeks ahead.** A dry run, then the real run.

   ```bash
   bin/rails v1:fill_forward
   ```

   ```bash
   WRITE=1 bin/rails v1:fill_forward
   ```

8. **The numbers of the go or no-go check.**

   ```bash
   V1_DATABASE_URL=postgres://... bin/rails v1:check
   ```

   It writes nothing. Each line starts `ok` or `NO`; a `NO` line names the v2 coach ids to look at. It
   ends "Every number passes." or "NO-GO". Then a person does the rest of the checklist in
   `docs/requirements.md` ("Go or no-go check"): an email login and a Google login both work, a
   sample of credit balances, a test card, a test payout.
9. **Go:** the person running the cutover turns v2's job workers and scheduler on, then v2 is
   released in the stores. **No-go:** v2 is not released, v1's database is made writable again and its
   API and jobs are turned back on, and v2 is emptied (step 5) before the next try.

Files (photos and videos) and saved cards are pieces 10 and 11 of the import plan. Neither is built:
files need read access to v1's storage, and cards need the list Airwallex returns.

## What the check's lines mean

| Line | Fails when |
|---|---|
| v1's bookings for the next 4 weeks | a booking v1 holds is not a lesson in v2 with the same coach and start, and the import recorded no reason for leaving it out |
| weeks of moved weekly lessons | a week of the next 4 has neither a lesson nor a skipped week: the fill forward has not run |
| two lessons on one date | a moved weekly lesson has two lessons on one Singapore date |
| not a week v2 recognises | a lesson is tied to a week its weekly lesson does not have |
| moved credit | a moved balance has more reserved or used than it holds |
| bookings v1 still owes a refund on | any are left: settle them in v1 first |

The `note` lines fail nothing. They list what the import left for a person to settle ("Before the
night", above).

## How long each step took

Filled in at the rehearsal.

| Step | Time |
|---|---|
| Restoring the copy | |
| Dry run of the import | |
| The import | |
| The fill forward | |
| The check | |

## After the night

- The read-only copy of v1 is the record for everything the import left out: lessons of people who
  closed their v1 account (Joshua, 21 Dec 2026), bookings refunded by hand, v1's payment history. The
  spec keeps the AWS copy 30 days; an archive copy is then kept for the retention period
  (`docs/data-retention.md`; the findings, section 5).
- `v1_imports`, and the Google and Apple ids kept aside, have no keeping time yet. That row of
  `docs/data-retention.md` is approved text and waits for Joshua.
