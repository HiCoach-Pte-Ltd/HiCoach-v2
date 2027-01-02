# The rehearsal copy's home on Google Cloud

Written 12 Dec 2026, brought up to date 25 Dec 2026. **Joshua has run most of it for real:** `setup` on 12 Dec, `load` on 12 and
17 Dec, `counts` on 18 Dec, the import with its check on 21 and 22 Dec, when every number passed, and `site`, `open` and `import empty` on
2 Jan 2027. No page says that `link` or `destroy` has been run, and some steps below say "not run". Running it is Joshua's step, because it creates things that are billed.

The import replaces every email address and phone number on the rehearsal site ("The import replaces every contact", below). It did so
on Google Cloud on 22 Dec 2026.

The plan is `docs/migration/rehearsal-copy-plan.md`. The AWS side is
`docs/migration/rehearsal-aws-steps.md`. The script is `deploy/rehearsal/setup.sh`.

## What it makes

Everything is in Singapore (`asia-southeast1`), in the project `hicoach-app`, and has "rehearsal" in its
name. The test site (`hicoach-backend-staging`, `hicoach-staging`) is only read, for the name of the
code it runs.

| Piece | Name | What it is for |
| --- | --- | --- |
| A private bucket | `hicoach-rehearsal-` and the project's number | Holds the locked backup file while it is loaded. Nobody outside the project can read it. Anything left in it is deleted after about 3 days. Google runs that clean-up about once a day, so it can be a day late. |
| An encryption key pair | secrets `rehearsal-copy-private-key` and `rehearsal-copy-public-key` | The public half locks the backup file on AWS. Only the private half opens it. The private half stays in Secret Manager (Google's safe for passwords and keys) and is never shown. |
| A private network | `hicoach-rehearsal` | Where the database machine and the rehearsal site sit. It has no way out to the internet. |
| A database machine | Cloud SQL `hicoach-rehearsal`, PostgreSQL 17, the smallest size | No public address. It can't be deleted by mistake. It keeps no backups of its own, because a copy is always made again from v1, and it is set to leave none behind when it is deleted. |
| The v1 copy | database `v1_copy` | v1's data as it was. Only read. |
| A read-only login | `v1_reader` | The import's login. It can only read: it is given the right to read `v1_copy`'s tables and no right to change anything. |
| The site's login | `v2_rehearsal` | The rehearsal site's own login for its own databases. |
| The rehearsal v2 | database `v2_rehearsal`, with `v2_rehearsal_cache`, `v2_rehearsal_queue` and `v2_rehearsal_cable` beside it | What the import writes. The site makes these four itself the first time it starts. The three small ones are the code's own working space and hold nobody's data. |
| The rehearsal site | Cloud Run `hicoach-backend-rehearsal` | The same v2 code as the test site, with almost every setting left out. Google sign-in is needed to open it. |

Cost: about US$15 to US$25 a month while it exists, nearly all of it the database machine. `stop`
switches the machine off between rehearsals, and then only its storage is billed.

## Set-up (Joshua, about 30 minutes, mostly waiting)

**1.** Open console.cloud.google.com and pick the `hicoach-app` project.

**2.** Click the Cloud Shell icon, a `>_` at the top right.

What you should see: a dark window at the bottom with a line ending in `$`. If it asks to "Authorize", click it.

**3.** Paste this line and press Enter. It fetches the script.

```sh
curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/rehearsal/setup.sh -o rehearsal.sh
```

What you should see: nothing, and a new line ending in `$`.

**Stop if** it prints a line with `404` or `curl:`. The script isn't on the main branch yet. Tell Claude.

**4.** Paste this line and press Enter.

```sh
bash rehearsal.sh setup
```

What you should see: "This makes the rehearsal copy's home on Google Cloud, in project hicoach-app", the cost, and "Type yes to go on:".

**5.** Type `yes` and press Enter.

What you should see: headings that start `==`, one for each piece. "The database machine hicoach-rehearsal (this is the slow part, about 15 minutes)" stays on screen the longest. Press Enter now and then so Cloud Shell doesn't close the window for being idle.

**Stop if** a line starts `STOPPED:` or `ERROR:`. The script stops by itself. It is safe to run again: what exists is kept and no password or key is changed. If it stopped while the database machine was being made, wait 10 minutes first. Send Claude the line. During set-up no data has been copied yet, so the line holds no secret and nobody's details.

**6.** Wait for the end.

What you should see: "What exists (no secrets are shown)" with four lines, "Numbers for Claude" with four lines, then the public half of the key between a `BEGIN` line and an `END` line, a line "Key check:" with 40 letters and digits, and last "Set-up is finished. No password or private key was shown, and none needs copying."

If the list says "SKIPPED: couldn't read the test site's image", everything but the site is made. Tell Claude, then run `bash rehearsal.sh site`.

**7.** Copy from the `BEGIN` line to the `END` line and paste it to Claude. Send the "Key check:" line and the four "Numbers for Claude" lines too.

The public half is not a secret. It can only lock a file. `bash rehearsal.sh key` shows it again.

### What the script keeps off Cloud Shell's disk

`gcloud`, Google's command tool, normally writes every command it runs to a log folder on Cloud Shell's
disk, with the command's options. Two of this script's commands carry a password or the signed upload
link as an option. So the script switches that log off for everything it runs
(`CLOUDSDK_CORE_DISABLE_FILE_LOGGING=1`). Tried with the real `gcloud` 570.0.0 on a developer machine:
with the switch on, the log folder gained no file.

If `setup` or `status` ends with a line that starts `NOTE:`, older logs on your Cloud Shell hold such a
line from a command typed before. The note gives the one command that deletes those old logs, which
nothing needs.

While one of those two commands runs, for a second or two, its options can be seen in Cloud Shell's
list of running programs. Only your own Cloud Shell user can see that list.

## Loading a copy of v1

The copy is made on AWS first: `docs/migration/rehearsal-aws-steps.md`. Then, in Cloud Shell:

```sh
bash rehearsal.sh load
```

It asks for the block of download addresses Claude gave you (short lines of letters and digits).
Paste all of it at once and press Enter until it moves on. It doesn't show, but each line is counted. If the file was sent by hand with an upload link, press Enter without pasting.

What `load` does, in order:

1. It reads the small status file first. If the copy did not end cleanly on AWS, it stops.
2. It copies each locked part from Amazon straight into the private bucket and checks its size and fingerprint there. A part that arrived damaged stops everything before anything is opened.
3. It fetches the private key into memory, opens the parts as one stream and rewrites the backup as a list of database commands. The opened data is never written to Cloud Shell's disk. It goes, compressed, to a second place in the private bucket.
4. It empties `v1_copy`, asks Cloud SQL to load that file, and waits for Cloud SQL with no time limit. A big copy can take an hour. The opened file is deleted only once Cloud SQL has finished with it, whether the load went well or not.
5. It gives `v1_reader` the right to read the copy's tables.
6. It deletes the locked parts and the opened file from the bucket.
7. It prints the number of tables and the number of rows in each. Never a row.

What you should see at the end:

```
== Loaded. These are counts only; send them to Claude
Tables: 61
Rows in all: 184220
Rows per table:
  public.users 3012
  ...
Encrypted file: 734003200 bytes in 1 part(s)
Time taken: 14 min 5 s
The encrypted file and the decrypted copy are deleted from the bucket.
```

The numbers above are made up. Send Claude yours.

**Stop if** a line starts `STOPPED:`. It says what happened and what to do. Send Claude that one line and nothing else on the screen.

- If Cloud SQL can't load the file, the line gives only the kind of error and the start of PostgreSQL's own error line, cut at the first quote mark or bracket. Cloud SQL's full message can quote a row of real data, so the script never puts it on the screen and writes none of it to Cloud Shell's disk. `v1_copy` may then be half filled: don't use it. The opened file is deleted and the locked parts stay. Run `load` again when Claude has read the line; it empties `v1_copy` and starts over.
- Google itself keeps that full message, inside the project. The script can't stop this. Cloud SQL writes its database log to Cloud Logging (Google's store of logs, kept 30 days by default), and for a failed load that log holds the error line and, by default, the line and value of the row it stopped at. The failed load's own record also keeps the error; `gcloud sql operations describe` shows it. Both can be read by whoever may read logs and Cloud SQL in the project `hicoach-app`: its owner, and anyone the owner has given that right. Neither leaves the project. Don't copy either into a chat.
- If the window closes while Cloud SQL is loading, Cloud SQL carries on. The opened file is left in the private bucket for it. Open Cloud Shell again and run `load` 10 minutes later. While Cloud SQL is still busy, `load` says so, starts nothing and deletes nothing. Once Cloud SQL has finished, `load` deletes the opened file and starts over.

Each load replaces the copy from the last rehearsal.

If `bash rehearsal.sh status` prints a line that starts "NOTE: an opened (decrypted) copy of the data is
still in the private bucket", a load lost touch with Cloud SQL before it could delete that file. The
note says what to do: the next `load` deletes it, and when nothing is reading it the note gives the one
command that deletes it now. Left alone, Google deletes it about 3 days after it was made.

For the by-hand AWS steps, `bash rehearsal.sh link` prints the one-time upload line. If a file from an
earlier upload is still in the bucket, it says so and asks before deleting it. Type `replace` to delete
that file and get a new line. Anything else keeps the file, and no line is made.

## The import replaces every contact

Built 12 Dec 2026. Run on Google Cloud on 22 Dec 2026: all 768 email addresses were replaced and all 658 phone numbers blanked.

A rehearsal's import leaves no real email address and no real phone number in the rehearsal v2. If a
key were ever added to the site by mistake, there would still be nobody real to reach. The code is
`backend/app/services/import/v1/contact_scrub.rb`.

**How it is run.** There is no separate command, and nothing to remember to run afterwards. On the
rehearsal site the import itself (`bin/rails v1:import`) replaces the contacts as its last step, inside
the same database transaction that writes the imported rows. Both are kept or neither is. So the
rehearsal v2 never holds a real address, not even for a second, and a failure half way leaves it as it
was. A dry run counts what would be changed and changes nothing.

**How the import knows it is on the rehearsal site.** The site has one setting for it,
`HICOACH_REHEARSAL_DATABASE`, which holds the name of the site's own database (`v2_rehearsal`).
`bash rehearsal.sh site` sets it. Run that once before the first import, because the site was made
before this setting existed. `bash rehearsal.sh import` runs the site's own code with the
same setting. Nothing on the command line turns the replacing on or off.

**The keep list.** `V1_KEEP_EMAILS` holds the addresses to leave as they are, separated by commas:
Joshua's own, so he can check that an existing login still works. It takes at most 5 whole addresses.
It is given when the import is run, from a secret. It is not in this repository, and the import never
prints it. A login on the list keeps its whole row: email, name and WhatsApp number. Any other row
that holds a listed address keeps it too (the staff list, for one). A kept login's saved card, bank
account and calendar connection are still replaced, like everyone's.

**What it prints.** Columns and counts. Never an address, a number or a name. This is from a made-up
database on a developer machine:

```
contact scrub: every email and phone number not on the keep list was replaced or blanked.
  users.name: 1 changed
  users.email: 17 changed, 2 kept
  users.whatsapp_number: 9 changed
  users.airwallex_customer_id: 1 changed
  staff_members.email: 1 changed, 0 kept
  email_codes.email: 1 changed, 0 kept
  invited_students.mobile: 1 changed
  calendar_connections.google_account: 5 changed, 0 kept
  calendar_connections.access_token: 0 changed
  calendar_connections.refresh_token: 0 changed
  calendar_connections.hicoach_calendar_id: 0 changed
  calendar_connections.calendars: 0 changed
  calendar_connections.blocking_ids: 0 changed
  calendar_connections.phone_id: 0 changed
  payment_cards.consent_id: 1 changed
  payment_cards.payment_method_id: 1 changed
  coach_bank_accounts.recipient_id: 1 changed
  payouts.recipient_id: 0 changed
  push_devices.token: 0 changed
  keep list: 2 given, 2 found among the logins
```

It comes after the import's own counts. "kept" counts the rows whose address is on the keep list. The
last line says how many addresses were given and how many of them are a login in v2. If the second
number is smaller, an address was mistyped or that account was not moved.

**When it refuses.** Each of these stops the import with one plain line, and nothing is written:

| What it finds | Why it stops |
| --- | --- |
| `HICOACH_REHEARSAL_DATABASE` names another database than the one it is connected to | The setting was copied to another site, or the database address is wrong. |
| It runs on a deployed site (the live site, the test site and the rehearsal site all run the same way) and the database is not named exactly `v2_rehearsal` | No setting, right or wrong, can make it replace contacts in a deployed database that is not a rehearsal. |
| `AIRWALLEX_LIVE` is set, to anything | Payments are live only where real people sign in. |
| `HICOACH_STAGING` is set | That is the test site. Its sample logins must keep their addresses. |
| The database holds no import | There is nothing to replace. This is checked after the import's rows are written, inside the same transaction. |
| `V1_KEEP_EMAILS` is set and `HICOACH_REHEARSAL_DATABASE` is not | Someone expects contacts to be replaced where they would not be. |
| The keep list has more than 5 entries, or an entry that is not one whole address | A long list, or an entry such as "@gmail.com", would keep many real people. The line says which entry, not what it was. |
| The database has "rehearsal" in its name and `HICOACH_REHEARSAL_DATABASE` is not set | A rehearsal is never written with its contacts left in. |
| After the replacing, an address that is not on the keep list still does not end `.invalid`, or any column a rule replaces still holds what it held | The import checks its own work before it keeps anything. |
| The scrub is started on its own, or a second time, rather than as the last step of an import into an empty v2 | It is part of the import, never a command of its own. |

Where `HICOACH_REHEARSAL_DATABASE` is not set, the import replaces nothing. That is the live v2, the
test site and a developer's machine, and it is the plain import of cutover night. Once the live v2 holds
its import, a second import is refused, and the scrub refuses to run on its own or twice: it runs once,
as the last step of an import into an empty v2. The live v2 is also not named `v2_rehearsal`. So nothing
can replace the live site's contacts after cutover.

**What becomes of each column.** Every column of v2's database that can hold an email address, a phone
number, or a reference that reaches a person or their account outside v2:

| Column | What it holds | On the rehearsal site |
| --- | --- | --- |
| `users.email` | A login's email | Replaced with `user-` and the row's id, at `rehearsal.invalid`. Kept for a login on the keep list. |
| `users.name` | A login's name | Only where the name was made from the start of the email, which the import does for a v1 account with no name: replaced with `user-` and the row's id. Other names stay. |
| `users.whatsapp_number` | A person's WhatsApp number | Emptied. Kept for a login on the keep list. |
| `users.airwallex_customer_id` | The person's customer record at Airwallex, which holds their real details | Emptied. Kept for a login on the keep list. |
| `staff_members.email` | The staff list of the admin panel | Replaced with `staff-` and the row's id. An address on the keep list stays. |
| `email_codes.email` | An address a sign-in or password code was emailed to, for 15 minutes | Replaced with `code-` and the row's id. The code no longer works. |
| `pauses.let_in_emails` | Who may still sign in while HiCoach is closed for a short while | Emptied. |
| `invited_students.mobile` | The number of someone a coach meant to invite by WhatsApp | Emptied. |
| `calendar_connections.google_account` | The Google account a calendar is connected with, an address | Replaced with `calendar-` and the row's id. |
| `calendar_connections.access_token`, `refresh_token` | The keys to a person's Google Calendar | Emptied. v2 can then neither read nor write that calendar. |
| `calendar_connections.hicoach_calendar_id`, `calendars`, `blocking_ids` | The ids of the person's calendars. A calendar's id is often its owner's address. | Emptied. |
| `calendar_connections.phone_id` | The id the iPhone app made for a phone with Apple Calendar on | Replaced with `scrubbed-` and the row's id. The import writes none, since Apple Calendar is turned on from a sign-in on the phone. |
| `payment_cards.consent_id`, `payment_method_id` | The saved card at Airwallex: what a hold or a charge is placed with | The first becomes `scrubbed-` and the row's id, the second is emptied. Airwallex knows neither. The card's brand, last 4 digits and expiry stay. |
| `coach_bank_accounts.recipient_id`, `payouts.recipient_id` | The coach's bank account at Airwallex: where a payout is sent | Replaced with `scrubbed-` and the row's id. The bank's name and last 4 digits stay. |
| `push_devices.token` | A phone's push token at Firebase, which reaches that phone | Replaced with `scrubbed-` and the row's id. The import writes none, since v1's tokens are not moved. |

Left as they are, each for its reason:

| Column | Why it is left |
| --- | --- |
| `users.google_uid`, `apple_uid`, `v1_google_uid`, `v1_apple_uid` | An id Google or Apple gives at sign-in. Nothing can be sent to it, and a rehearsal checks that a moved login is found by it. |
| `card_payments.intent_id`, `class_months.intent_id`, `package_purchases.intent_id`, `card_refunds.airwallex_id`, `card_disputes.airwallex_id`, `card_disputes.recorded_refunds`, `payouts.airwallex_id` | The record of a past payment, refund, dispute or payout at Airwallex. It is not a way to start a new one, and v1 took its payments elsewhere, so the import writes none. |
| `calendar_events.google_event_id`, `written` | An event v2 wrote into a calendar. Without the connection's keys, which are emptied, v2 cannot open it at Google; an iPhone's is known by a key v2 made, which reaches nobody. |
| `allowlisted_jwts.jti` | A sign-in v2 gave out itself. |
| `places.google_place_id`, `address` | A place on Google Maps: a court, or where a coach sets out from. Nothing is sent to a street address. |
| `push_messages.push_device_id`, `address` | A push v2 tried to send: the phone's row, whose token is replaced, and the app screen the push opens. The import writes none. |
| `review_reports.handled_at`, `handled_by_id` | When staff dealt with a coach's report of a review, and which staff login. The name has "handle" in it, not a social handle. |
| `account_switches.apple_calendar_was_on` | Yes or no: whether Apple Calendar was on when staff switched the account off. |
| The JSON columns for prices, a lesson's history, notices, what a money job couldn't do and the weather forecast | v2 puts no address or number in them. |

Lesson links, package links and second-parent invitations hold a code and the ids of logins, and no
address or number of their own.

A test fails when v2's database gains a column that could hold a contact and nobody has decided about
it (`backend/test/services/import/v1/contact_columns_test.rb`). It looks at every column's name for words
such as "email", "phone", "token" or "account", and at every JSON column. The new column must then be
added to one of the two lists in the code, and to the tables above.

**What it does not do.**

- Words people typed are left: chat messages, notes, reasons, the name of an uploaded file. Someone may
  have typed a number or an address there. v2 never sends anything to what is inside such text.
- Names stay real, and so do a learner's birth year, photos and the place a coach sets out from. A
  rehearsal's checks compare them with v1.
- A column that holds a contact under a name the test's word list does not know, and that is not JSON,
  would be missed. The word list is in the test.
- The three small databases beside the rehearsal v2 (cache, queue, cable) are not touched. The import
  writes nothing to them. They can hold what someone typed into the rehearsal site itself.
- The v1 copy (`v1_copy`) holds the real contacts, as it must. The site has no address for it.
- After the replacing, a student has no WhatsApp number, so the student pages ask for one first. A
  coach's invite list shows its invited people with no number.

## Running the import

Added 21 Dec 2026. Joshua ran `dry`, `write`, `fill-dry`, `fill` and `check` for real on 21 and 22 Dec 2026,
and every number passed (`docs/deploy/cutover.md`, "The first rehearsal"). `empty` was run on 2 Jan 2027.

`bash rehearsal.sh import <step>` runs one step as a Cloud Run job, `hicoach-rehearsal-import`: the
rehearsal site's own code, on its private network, against its database. The job runs as an account of
its own, `hicoach-rehearsal-import`, the only one given `rehearsal-v1-database-url`. What it prints is
counts and v2 ids, never a name or an address, and the command shows it. It is run from Cloud Shell and
not from a GitHub button, so that no account outside Google Cloud can start something that reads the
copy.

Do them in this order. After each one, copy what is printed between the two blank lines, with the
"Step:" line under it, and paste it to Claude. Wait for Claude's answer before the next step.

1. Open [Cloud Shell](https://shell.cloud.google.com) and get the newest script and code:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/rehearsal/setup.sh -o rehearsal.sh
   ```

   If that says 404 (the repository is private), use the way you got `rehearsal.sh` the first time
   ("Set-up", above).

   ```bash
   bash rehearsal.sh start
   ```

   ```bash
   bash rehearsal.sh site
   ```

2. A dry run. It writes nothing.

   ```bash
   bash rehearsal.sh import dry
   ```

   What you should see: "v1 import: dry run. Nothing was written to v2." and a few lines of counts for
   each table.

   **Stop if** it says "The v1 import stopped". Paste that line to Claude: it holds no person's details.

3. The real run, only after Claude has read the dry run. It asks you to type `yes`.

   ```bash
   bash rehearsal.sh import write
   ```

   What you should see: the same counts, then the contacts replaced.

4. Book the moved weekly lessons 4 weeks ahead: a dry run, then the real one (type `yes`).

   ```bash
   bash rehearsal.sh import fill-dry
   ```

   ```bash
   bash rehearsal.sh import fill
   ```

5. The go or no-go numbers. It writes nothing.

   ```bash
   bash rehearsal.sh import check
   ```

   What you should see: lines starting `ok` or `NO`, then "Every number passes." or "NO-GO". A `NO`
   line is a finding, not a mistake of yours. What each line means: `docs/deploy/cutover.md`.
   The note "dates to come on which a coach had other hours in v1" has a line for each date whose hours didn't move, with the v2 coach id. Who
   it is can be seen in this site's admin panel ("Opening the rehearsal site", below), and in the rehearsal on the live server: `docs/deploy/cutover.md`, "The rehearsal, in clicks", line 8.

6. Whose credit in v1 didn't move. It writes nothing. Do it after step 5 when the check has a note "credit in v1 that didn't move".

   ```bash
   bash rehearsal.sh import credit
   ```

   What you should see: a line for each balance with the hours, the reason and ids, never a name. What to do with them:
   `docs/deploy/cutover.md`, "Before the night". Added 23 Dec 2026, not run on Google.

7. Who should have a saved card. It writes nothing, and it can be run at any time once a copy of v1 is loaded.

   ```bash
   bash rehearsal.sh import cards
   ```

   What you should see: "v1 saved cards. Nothing was written." and a few counts, then the v2 ids of the people who
   have no card in v2. On the rehearsal site that is everyone, because no card has moved. Added 23 Dec 2026, not run.

8. The names of the coaches' photos and videos to copy from v1's storage. It writes nothing. Needs step 2's import.

   ```bash
   bash rehearsal.sh import files | tee ~/v1-files.txt
   ```

   What you should see: "Files to copy from v1's storage: " and a number, then a line for each that starts "file: ". What
   to do with them: `docs/deploy/joshua-steps.md`, R. Added 23 Dec 2026, not run.

9. When you are done for the day:

   ```bash
   bash rehearsal.sh stop
   ```

To try again from the start, empty the rehearsal v2 first. It asks you to type `v2_rehearsal`, and
touches nothing else:

```bash
bash rehearsal.sh import empty
```

Each "Step:" line says how many seconds the step took. Those go into the table in
`docs/deploy/cutover.md`.

**Keeping a few addresses.** The import replaces every email address unless a secret named
`rehearsal-keep-emails` exists, holding up to 5 addresses separated by commas. It is not needed for
the steps above, nor for signing in.

Seen on the real runs: the job reaches the database over the private network, and its lines show in the
log within 15 seconds of its end. `db:schema:load` (`empty`) is allowed for the login `v2_rehearsal` (2 Jan 2027).

## Opening the rehearsal site

Built 1 Jan 2027. Joshua opened it on 2 Jan. Only Joshua gets in. Google refuses everybody else before the site is reached, and the site
then asks for a code that only Cloud Shell shows. **Never give anybody this code or a screenshot of these pages: the people are real.**

1. In Cloud Shell, with the newest script ("Running the import", step 1), and with the database switched on (`bash rehearsal.sh start`):

   ```bash
   bash rehearsal.sh open
   ```

   What you should see: your sign-in code. Copy it, then press Enter: the code leaves the screen. Then comes a line that it proxies to
   the site. If it asks to install something, type `y`. Leave it running.

2. Press **Web Preview** at the top right of Cloud Shell, then **Preview on port 8080**.
3. In the new tab, paste the code and press **Sign in**.
4. To check people: **Students**, **Coaches** and **Lessons** at the top. On a student's page, **See HiCoach as** opens HiCoach as that
   student sees it, in a new tab. On a coach's page, **Booking page** opens the page students book on.
5. To stop: in Cloud Shell press Ctrl and C, then `bash rehearsal.sh stop`.

What you press there changes the copy only. Nobody is emailed or charged, and the old app isn't touched ("What the rehearsal site is
given", below). Email addresses are made up and phone numbers are empty, because the import replaces them. Photos are missing, and
buttons for cards and payouts don't work. A link that starts with `rehearsal.invalid` leads nowhere on purpose. The coach app itself can't be opened on the copy. After `import empty` or a new `import write`, sign in again.

If step 3 shows "Forbidden", the Google account in Cloud Shell isn't the one that ran `bash rehearsal.sh site`.

How it is kept to this site: `backend/app/services/rehearsal_site.rb`. Only here are the address of a form and the site's own not
compared, because Cloud Shell shows the site under another address; the form's own token is still asked for.

## Between rehearsals

```sh
bash rehearsal.sh stop      # the database machine off; only its storage is billed
bash rehearsal.sh start     # on again, about 11 minutes (seen 17 Dec 2026)
bash rehearsal.sh status    # what exists, and the numbers Claude asks for
bash rehearsal.sh site      # put the test site's newest code on the rehearsal site
bash rehearsal.sh open      # your sign-in code, and the way to the site ("Opening the rehearsal site", above)
bash rehearsal.sh import dry   # one step of the v1 import ("Running the import", above)
bash rehearsal.sh counts    # the count queries of the v1 findings, on v1_copy (below)
```

While the machine is off, the rehearsal site can't start and `load` refuses to run.

## The counts Claude asks for

Added 17 Dec 2026, run on 18 Dec 2026. The answers are in `docs/migration/v1-findings.md`.

```sh
bash rehearsal.sh counts
```

It runs the 57 queries of `docs/migration/v1-findings.md`, section 8, on `v1_copy`, prints the answers
and saves them in Cloud Shell as `v1-counts-` and the date and time `.txt`. They are counts, dates,
table sizes and a few settings: no names, emails or phone numbers. Paste everything it printed to
Claude. Then switch the machine off with `bash rehearsal.sh stop`, because `counts` switches it on if it
was off.

How it works, because Cloud Shell can't reach a machine with no public address: Cloud SQL runs the
queries itself (its "export") and writes the answers as a small file into the private bucket. The script
reads that file and deletes it. The first time, it lets Cloud SQL's own account write into the bucket
and waits a minute for Google to apply that. All 57 go as one request, a minute or two. If that request
fails, each query goes on its own, about a minute each, and a query that fails is listed as "NOT
ANSWERED" with the start of its error, cut down as a failed load's is.

Cloud SQL runs these as its own login, not `v1_reader`, and with no time limit. The script sends only
queries that start with SELECT and stops before sending anything if one doesn't.

## Deleting everything, after cutover

```sh
bash rehearsal.sh destroy
```

It lists what it will delete and asks you to type `hicoach-rehearsal`. Anything else stops it. It
deletes the site, the database machine with both databases, the bucket, the key pair, the rehearsal
secrets and the private network. It doesn't touch the test site, the live v2 or anything on AWS.

The same script has a way for cutover night on the live server, `bash rehearsal.sh live ...`, with its own names, keys and
bucket. It is in `docs/deploy/live.md`, "The night". Without the word `live` the script never touches the live project.

What `destroy` leaves behind:

- **No backup of the data.** The database machine takes no backups while it exists, takes no last backup when it is deleted, and keeps none afterwards (`--no-backup`, `--no-final-backup`, `--no-retain-backups-on-delete`). `destroy` sets the last two again just before it deletes the machine. Those options are in `gcloud` 570.0.0's help; what Google does with them has not been seen on the real project. To check after `destroy`: in the Google Cloud console, Cloud SQL, "Backups" should list nothing for `hicoach-rehearsal` (to confirm on screen).
- **Perhaps the empty private network, for some days.** Google can hold the network's link to Cloud SQL after the machine is gone. If the last lines say a network part is "in use", run `destroy` again a week later. The network holds no data and costs nothing.
- **The name `hicoach-rehearsal`.** Google may not let a new database machine take a deleted one's name for about a week (from memory, to confirm on screen).

## What the rehearsal site is given, and what it is not

This is the list that keeps the site from reaching a real person. v2 talks to an outside service only
when it has that service's setting. Checked against v2's code on 12 Dec 2026; the file is for
whoever reviews this.

Given, and nothing else:

| Setting | What it is |
| --- | --- |
| `DATABASE_URL`, `CACHE_DATABASE_URL`, `QUEUE_DATABASE_URL`, `CABLE_DATABASE_URL` | Where the site's four databases are, on the private network. No password is in them. |
| `HICOACH_DATABASE_PASSWORD` | The site login's password, from Secret Manager (`backend/config/database.yml`). |
| `SECRET_KEY_BASE`, `DEVISE_JWT_SECRET_KEY`, and the three `ACTIVE_RECORD_ENCRYPTION_` keys | The site's own keys, made new for the rehearsal. They are not the test site's and not v1's. |
| `HICOACH_REHEARSAL_DATABASE` | The name of the site's own database, `v2_rehearsal`. It is how the import knows to replace every contact here, and it reaches no outside service (`backend/app/services/import/v1/contact_scrub.rb`). Added to the script on 12 Dec 2026; the site has it once `bash rehearsal.sh site` has run. |
| `REHEARSAL_SIGN_IN_CODE` | What Joshua types to sign in, from Secret Manager. `bash rehearsal.sh site` makes it the first time. Added 1 Jan 2027. |

Not given:

| What could reach someone | Setting left out | What follows | Where in the code |
| --- | --- | --- | --- |
| Email | `SMTP_ADDRESS`, `SMTP_USERNAME`, `SMTP_PASSWORD` | No mail server is known, so nothing is sent. | `backend/app/services/emails.rb`, `backend/config/environments/production.rb` |
| Card holds, charges, payouts | `AIRWALLEX_CLIENT_ID`, `AIRWALLEX_API_KEY`, `AIRWALLEX_LIVE`, `AIRWALLEX_WEBHOOK_SECRET` | Payments are off. | `backend/app/services/payments.rb` |
| Google Calendar | `GOOGLE_CALENDAR_CLIENT_ID`, `GOOGLE_CALENDAR_CLIENT_SECRET` | Calendars are off. | `backend/app/services/google_calendar.rb` |
| Maps | `GOOGLE_MAPS_API_KEY` | Place search and distances are off. | `backend/app/services/places.rb`, `backend/app/services/trips.rb` |
| Weather | `DATA_GOV_SG_API_KEY` | NEA's forecast and rain check need no key, so the code would still try them; the network stops that, see below. | `backend/app/services/rain.rb` |
| Photos and videos, pictures of IDs | `MEDIA_BUCKET`, `MEDIA_SIGNER`, `ID_BUCKET` | No file storage. | `backend/app/services/media_store.rb` |
| Push notifications | `FCM_PROJECT` | No push leaves the server. | `backend/app/services/push.rb` |
| Timed jobs: holds, charges, reminders, weekly lessons booked ahead, payouts | `SOLID_QUEUE_IN_PUMA` | No job worker and no timetable runs. A job that is queued waits and is never carried out. | `backend/config/puma.rb` |
| The sample week | `HICOACH_STAGING`, `SAMPLE_COACH_PASSWORD` | The made-up people can't be loaded into it. | `backend/lib/tasks/staging.rake` |
| Sign-in with Google or Apple | `GOOGLE_WEB_CLIENT_ID`, `APPLE_WEB_CLIENT_ID`, `GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS` | The buttons are hidden. Joshua signs in with a code ("Opening the rehearsal site"), and staff can't. | `backend/app/controllers/web/base_controller.rb`, `backend/app/controllers/admin/base_controller.rb` |
| Links to the site | `CORS_ORIGINS`, `ADMIN_HOST` | `WEB_BASE_URL` is `https://rehearsal.invalid`, which leads nowhere. So a full link shown on the copy, such as a class's, can't open the real hicoach.app, where somebody could be booked. | `backend/app/services/web_address.rb` |
| The v1 copy | `V1_DATABASE_URL` | The site doesn't know where the v1 copy is. Only the import will be told. | `backend/lib/tasks/v1_import.rake` |

Two more locks:

- **No way out.** The site sends everything into the private network (`--vpc-egress all-traffic`), and that network has no gate to the internet. Even with a key added by mistake, the site could not reach a mail server, Airwallex or Google. It reaches the database machine and nothing else.
- **Google sign-in at the door.** The site is deployed with `--no-allow-unauthenticated`. The Google account that runs set-up is given the right to open it. The project's owners have it too.

What the import's own lock needs: nothing. `Import::V1::Quiet` is switched on by the import itself for
its whole run (`backend/app/services/import/v1/run.rb`, `quiet.rb`). While it is on, queueing a
job, sending an email, any web request and any live message stop the run
(`backend/config/initializers/v1_import_quiet.rb`). The import opens the v1 copy
read-only and checks that before every read (`backend/app/services/import/v1/source.rb`). On
top of that, the login it will use, `v1_reader`, has no right in the database itself to change a row.

One thing to know: `v2_rehearsal` is an ordinary Cloud SQL login. The site is given no address for
`v1_copy`, but the database machine itself doesn't bar that login from connecting to it. Whether it
could read a table there has not been tried on Cloud SQL.

## Why it is built this way

- **gpg for the lock.** The file is locked on an AWS machine and opened in Google Cloud Shell, so the tool has to be on both without installing anything. `gpg` comes with Amazon Linux 2023 and with Cloud Shell. The key pair is an `ed25519` key with a `cv25519` half that does the locking, both named outright so that a newer `gpg` can't pick another kind. It is made so that files are written in the older format every `gpg` from 2017 on can read: without that, a new `gpg` writes a format an older one can't open. Tried on made-up data with gpg 2.4.4. The other choice was `openssl`, which needs two files for one lock and has no built-in check that the file arrived whole.
- **Loading through Cloud SQL's own import.** The database machine has no public address, so nothing in Cloud Shell can connect to it. Cloud SQL can load a file from a bucket by itself, but only a list of database commands, not the compact backup format. So Cloud Shell opens the backup, rewrites it as commands with `pg_restore`, and hands that to Cloud SQL. The other choices were a public address on the machine, which the plan rules out, and a one-off job next to the database, which has more parts that could not be tried from here.
- **One consequence.** The `pg_restore` in Cloud Shell must be at least as new as the `pg_dump` that made the file. v1 runs PostgreSQL 17 and Cloud Shell comes with `pg_restore` 16 (both read 12 Dec 2026), and Cloud Shell forgets installed packages when its session ends. So `load` and `link` install `pg_restore` 17 by themselves each time it is missing, and stop before anything is loaded if they can't. `status` prints both versions.

## Not built yet

These come in the next pull requests. The script marks the place of each with the word `PLACEHOLDER`.

1. Built 21 Dec 2026, as a command and not a GitHub button: `bash rehearsal.sh import` ("Running the import", above). Run on Google Cloud on 21 and 22 Dec 2026.
2. Built 12 Dec 2026: replacing every email address and phone number in the rehearsal v2. The import does it itself ("The import replaces every contact", above). Run on Google Cloud on 22 Dec 2026.
3. Putting new code on the rehearsal site from GitHub. Until then, `bash rehearsal.sh site` copies the test site's.
4. Built 1 Jan 2027: signing in to the rehearsal site, for Joshua only ("Opening the rehearsal site", above). Not yet run on Google.

## To confirm on screen, and not checked

Google's own help pages could not be opened from where this was written. The `gcloud` options were
checked against the help text built into `gcloud` 570.0.0.

1. The Cloud Shell icon, "Authorize", "Web Preview" and "Preview on port 8080".
2. How long Cloud Shell waits before it closes an idle window.
3. That Cloud Shell has `gpg`, `curl`, `openssl` and `python3`, and can install `pg_restore` 17 (the package `postgresql-client-17`). `setup` and `load` stop with a plain message if one is missing. `setup` ran for real on 12 Dec 2026, so the first four are known; the install has only been tried against a stand-in.
4. That `gcloud sql users set-password` works on a login made by a database command. If it doesn't, `setup` stops and says so, and `v1_reader` can't sign in at all.
5. That Cloud SQL's import accepts the file `pg_restore` writes, and stops at the first error. Newer `pg_restore` releases add two lines for another tool (`\restrict` and `\unrestrict`). They came with PostgreSQL's updates of August 2025 (13.22, 14.19, 15.14, 16.10 and 17.6). The script takes those two out before the file goes to Cloud SQL; tried on a made-up backup with `pg_restore` 16.15.
6. That a site whose traffic all goes into a network with no way out can still start. If it can't, `setup` shows an error at "The rehearsal site" and everything else is made.
7. That the one-time upload link works with its "only if no file is there" rule. By hand only.
8. `gcloud run services proxy` in Cloud Shell, and whether the site accepts a sign-in through it. Tried on Claude's machine only, behind a stand-in for Cloud Shell's address.
9. That deleting the network's link to Cloud SQL works straight after the machine is deleted.
10. The monthly cost. Billing shows the real figure after the first week.
11. That Cloud Shell's `gcloud` waits without a limit with `gcloud sql operations wait --timeout=unlimited`, and that a load started with `--async` prints the name of its operation. Both are in `gcloud` 570.0.0's help. The 10-minute limit they replace could not be reproduced on a developer machine.
12. That Cloud Shell's `gcloud` honours `CLOUDSDK_CORE_DISABLE_FILE_LOGGING`. Tried with `gcloud` 570.0.0 only.
13. That `--no-final-backup` and `--no-retain-backups-on-delete` are accepted for the smallest machine size, and that Cloud SQL, "Backups" is empty after `destroy`.
14. The words of Cloud SQL's error when a load fails. The script cuts them down to the error's kind and the start of PostgreSQL's error line, up to the first quote mark or bracket. Whether what is left is enough to find the cause has not been tried on the real thing.
15. Whether Cloud SQL for PostgreSQL takes the database setting `log_error_verbosity=terse`, which would keep the row's line and value (the CONTEXT and DETAIL lines) out of Cloud SQL's log. The script does not set it: Google's own list of settings could not be opened from where this was written, and a setting Cloud SQL refuses would stop the database machine from being made. Other sites that check Cloud SQL set-ups name it as a Cloud SQL setting, which is not Google saying so. Even with it, the error line itself can hold a value.
16. That Cloud Logging keeps Cloud SQL's database log for 30 days in this project, and who in the project can read it.
17. That the site carries `HICOACH_REHEARSAL_DATABASE` after `bash rehearsal.sh site`, and that the database the import is connected to there calls itself `v2_rehearsal`. If the two differ, the import stops and says so, and nothing is written.
18. What Cloud SQL's own log writes when one of the import's database commands fails. v2 switches its own log of those commands off for the whole import. The keep list is sent beside the commands, not inside their text, and PostgreSQL by default logs only the text of a failed command. The import's own commands that write people do carry their details in the text; that is the same case as the failed load above.
19. That `gcloud sql export csv --query` works on this machine for the counts, that Cloud SQL's account
    needs `roles/storage.objectAdmin` on the bucket for it (the script gives that), and that a query of
    about 35,000 characters is accepted as one request. If it isn't, `counts` falls back to one request
    per query.
