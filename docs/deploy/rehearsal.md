# The rehearsal copy's home on Google Cloud

Written 12 Dec 2026. **Not run.** The script on this page was written without access to HiCoach's
Google Cloud project. It passes two checks of its wording (`bash -n` and `shellcheck`), and its steps
were tried on a developer machine against a stand-in for Google Cloud and a made-up database. No
`gcloud` command in it has been run for real. Running it is Joshua's step, because it creates things
that are billed.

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

## Opening the rehearsal site

Today there is little to see. The rehearsal v2 is empty until an import has run, and the button that
runs the import isn't built yet. One page shows that the site and its database work:

**1.** In Cloud Shell, paste this line and press Enter. Leave it running.

```sh
gcloud run services proxy hicoach-backend-rehearsal --region asia-southeast1 --port 8080
```

What you should see: a line saying it is listening on port 8080 (to confirm on screen). The first time, it may ask to install a small part of Google's tools; answer `Y`.

**2.** Click "Web Preview" at the top right of Cloud Shell, then "Preview on port 8080" (to confirm on screen).

**3.** In the new tab, add `/up` to the end of the address and press Enter.

What you should see: a plain green page.

**4.** Back in Cloud Shell, press Ctrl and C to stop.

Signing in to the site through this door has not been tried and may be refused. The site compares the
address in the browser with its own before it accepts a form, and through this door the two differ. That
is for the next pull request, with the import button.

Anyone else who finds the site's address gets "Forbidden" from Google before the site is reached.

## Between rehearsals

```sh
bash rehearsal.sh stop      # the database machine off; only its storage is billed
bash rehearsal.sh start     # on again, a few minutes
bash rehearsal.sh status    # what exists, and the numbers Claude asks for
bash rehearsal.sh site      # put the test site's newest code on the rehearsal site
```

While the machine is off, the rehearsal site can't start and `load` refuses to run.

## Deleting everything, after cutover

```sh
bash rehearsal.sh destroy
```

It lists what it will delete and asks you to type `hicoach-rehearsal`. Anything else stops it. It
deletes the site, the database machine with both databases, the bucket, the key pair, the rehearsal
secrets and the private network. It doesn't touch the test site, the live v2 or anything on AWS.

What `destroy` leaves behind:

- **No backup of the data.** The database machine takes no backups while it exists, takes no last backup when it is deleted, and keeps none afterwards (`--no-backup`, `--no-final-backup`, `--no-retain-backups-on-delete`). `destroy` sets the last two again just before it deletes the machine. Those options are in `gcloud` 570.0.0's help; what Google does with them has not been seen on the real project. To check after `destroy`: in the Google Cloud console, Cloud SQL, "Backups" should list nothing for `hicoach-rehearsal` (to confirm on screen).
- **Perhaps the empty private network, for some days.** Google can hold the network's link to Cloud SQL after the machine is gone. If the last lines say a network part is "in use", run `destroy` again a week later. The network holds no data and costs nothing.
- **The name `hicoach-rehearsal`.** Google may not let a new database machine take a deleted one's name for about a week (from memory, to confirm on screen).

## What the rehearsal site is given, and what it is not

This is the list that keeps the site from reaching a real person. v2 talks to an outside service only
when it has that service's setting. Checked against v2's code on 12 Dec 2026; the file and line are for
whoever reviews this.

Given, and nothing else:

| Setting | What it is |
| --- | --- |
| `DATABASE_URL`, `CACHE_DATABASE_URL`, `QUEUE_DATABASE_URL`, `CABLE_DATABASE_URL` | Where the site's four databases are, on the private network. No password is in them. |
| `HICOACH_DATABASE_PASSWORD` | The site login's password, from Secret Manager (`backend/config/database.yml:92`). |
| `SECRET_KEY_BASE`, `DEVISE_JWT_SECRET_KEY`, and the three `ACTIVE_RECORD_ENCRYPTION_` keys | The site's own keys, made new for the rehearsal. They are not the test site's and not v1's. |

Not given:

| What could reach someone | Setting left out | What follows | Where in the code |
| --- | --- | --- | --- |
| Email | `SMTP_ADDRESS`, `SMTP_USERNAME`, `SMTP_PASSWORD` | No mail server is known, so nothing is sent. | `backend/app/services/emails.rb:11`, `backend/config/environments/production.rb:65` |
| Card holds, charges, payouts | `AIRWALLEX_CLIENT_ID`, `AIRWALLEX_API_KEY`, `AIRWALLEX_LIVE`, `AIRWALLEX_WEBHOOK_SECRET` | Payments are off. | `backend/app/services/payments.rb:122` to `129` |
| Google Calendar | `GOOGLE_CALENDAR_CLIENT_ID`, `GOOGLE_CALENDAR_CLIENT_SECRET` | Calendars are off. | `backend/app/services/google_calendar.rb:83` to `90` |
| Maps | `GOOGLE_MAPS_API_KEY` | Place search and distances are off. | `backend/app/services/places.rb:67`, `backend/app/services/trips.rb:37` |
| Weather | `DATA_GOV_SG_API_KEY` | NEA's forecast and rain check need no key, so the code would still try them; the network stops that, see below. | `backend/app/services/rain.rb:55` |
| Photos and videos | `MEDIA_BUCKET`, `MEDIA_SIGNER` | No file storage. | `backend/app/services/media_store.rb:27` |
| Push notifications | none exists | Not built in v2 yet. | |
| Timed jobs: holds, charges, reminders, weekly lessons booked ahead, payouts | `SOLID_QUEUE_IN_PUMA` | No job worker and no timetable runs. A job that is queued waits and is never carried out. | `backend/config/puma.rb:38` |
| The sample week | `HICOACH_STAGING`, `SAMPLE_COACH_PASSWORD` | The made-up people can't be loaded into it. | `backend/lib/tasks/staging.rake:12` |
| Sign-in with Google or Apple | `GOOGLE_WEB_CLIENT_ID`, `APPLE_WEB_CLIENT_ID`, `GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS` | The buttons are hidden. Staff can't sign in to the admin panel on the rehearsal site yet. | `backend/app/controllers/web/base_controller.rb:85`, `backend/app/controllers/admin/base_controller.rb:59` |
| Links to the site | `WEB_BASE_URL`, `CORS_ORIGINS`, `ADMIN_HOST` | A link the site builds points at hicoach.app. Nothing is sent, so no such link leaves the site. | `backend/app/services/web_address.rb:8` |
| The v1 copy | `V1_DATABASE_URL` | The site doesn't know where the v1 copy is. Only the import will be told. | `backend/lib/tasks/v1_import.rake:10` |

Two more locks:

- **No way out.** The site sends everything into the private network (`--vpc-egress all-traffic`), and that network has no gate to the internet. Even with a key added by mistake, the site could not reach a mail server, Airwallex or Google. It reaches the database machine and nothing else.
- **Google sign-in at the door.** The site is deployed with `--no-allow-unauthenticated`. The Google account that runs set-up is given the right to open it. The project's owners have it too.

What the import's own lock needs: nothing. `Import::V1::Quiet` is switched on by the import itself for
its whole run (`backend/app/services/import/v1/run.rb:32`, `quiet.rb:18`). While it is on, queueing a
job, sending an email, any web request and any live message stop the run
(`backend/config/initializers/v1_import_quiet.rb`, lines 11 to 48). The import opens the v1 copy
read-only and checks that before every read (`backend/app/services/import/v1/source.rb:14` and `27`). On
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

1. The GitHub button "Run the rehearsal import". The account that runs it will be given the secret `rehearsal-v1-database-url`.
2. The step that replaces every email address and phone number in the rehearsal v2 straight after an import.
3. Putting new code on the rehearsal site from GitHub. Until then, `bash rehearsal.sh site` copies the test site's.
4. Signing in to the rehearsal site, for Joshua and for staff.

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
8. `gcloud run services proxy` in Cloud Shell, and whether the site accepts a sign-in through it.
9. That deleting the network's link to Cloud SQL works straight after the machine is deleted.
10. The monthly cost. Billing shows the real figure after the first week.
11. That Cloud Shell's `gcloud` waits without a limit with `gcloud sql operations wait --timeout=unlimited`, and that a load started with `--async` prints the name of its operation. Both are in `gcloud` 570.0.0's help. The 10-minute limit they replace could not be reproduced on a developer machine.
12. That Cloud Shell's `gcloud` honours `CLOUDSDK_CORE_DISABLE_FILE_LOGGING`. Tried with `gcloud` 570.0.0 only.
13. That `--no-final-backup` and `--no-retain-backups-on-delete` are accepted for the smallest machine size, and that Cloud SQL, "Backups" is empty after `destroy`.
14. The words of Cloud SQL's error when a load fails. The script cuts them down to the error's kind and the start of PostgreSQL's error line, up to the first quote mark or bracket. Whether what is left is enough to find the cause has not been tried on the real thing.
15. Whether Cloud SQL for PostgreSQL takes the database setting `log_error_verbosity=terse`, which would keep the row's line and value (the CONTEXT and DETAIL lines) out of Cloud SQL's log. The script does not set it: Google's own list of settings could not be opened from where this was written, and a setting Cloud SQL refuses would stop the database machine from being made. Other sites that check Cloud SQL set-ups name it as a Cloud SQL setting, which is not Google saying so. Even with it, the error line itself can hold a value.
16. That Cloud Logging keeps Cloud SQL's database log for 30 days in this project, and who in the project can read it.
