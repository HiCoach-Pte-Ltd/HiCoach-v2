# The rehearsal copy of v1: the agreed plan

Written 12 Dec 2026 and agreed by Joshua the same day. The first copy was made and loaded on 12 Dec
2026: Claude ran the AWS steps with the limited login (`docs/migration/rehearsal-aws-steps.md`) and
Joshua ran the loading step in Cloud Shell (`docs/deploy/rehearsal.md`). The copy's home on Google Cloud
now holds v1's 52 tables. Everything made on AWS for it was deleted afterwards. No import has been run on
the copy.

## The decision

The spec's cutover plan says to rehearse the move on a copy of the live database on Google Cloud.
This page says how that copy is made, where it sits, who can reach it, what it costs, and how
it is kept from emailing, messaging or charging anyone.

What it holds up: only the rehearsal on real data. The import script is being built and tested on
made-up data in the meantime (`docs/superpowers/plans/2026-12-12-v1-import.md`).

## Agreed, in short

1. A backup file is made from one of v1's own nightly snapshots, not from the live database. It is
   locked with a key only Google Cloud can open and put in a private Google Cloud bucket.
2. It is loaded into a new, private database on Google Cloud that only the import can read.
3. The import writes into a separate "rehearsal" copy of v2 that has no keys for email, payments or
   calendars and no way out to the internet, so it cannot reach anyone. Every email address is
   replaced with a made-up one and every phone number is blanked by the import itself, in the same
   step that writes the rows (built 12 Dec 2026, not yet run on Google Cloud).
4. Only Joshua can open the rehearsal site. The test site with the sample people stays as it is and
   never holds real data.
5. Cost: about US$15 to US$25 a month while it exists. It is deleted after cutover.

## 1. How the copy is made

v1's database is PostgreSQL on Amazon RDS in Singapore. RDS keeps automatic snapshots, and v1's
deploy takes one too (`docs/migration/v1-findings.md`, section 6).

| Choice | How | For | Against |
| --- | --- | --- | --- |
| **A (recommended)** | Restore the newest snapshot to a small temporary RDS machine. Make a backup file from it (`pg_dump`). Delete the machine. | The live database is never touched or slowed. Can be repeated any day. | One temporary machine on AWS for about an hour (a few US cents). Someone with AWS access has to do it. |
| B | Make the backup file straight from the live database, at about 3am. | No new machine on AWS. | Reads every table of the live database once. It doesn't lock anyone out, but it is extra load on the system people are using. |
| C | Wait, and rehearse only on made-up data until cutover night. | Nothing moves and nothing is spent. | The first time the import meets real data is the night it matters. The spec decided against this. |

Joshua agreed to this plan on 12 Dec 2026. Its recommended choice is A, and the steps are written for A.

How it is carried out:

- The backup file is encrypted before it leaves the temporary machine and deleted once it is loaded.
  No copy is kept on anyone's laptop. When Claude does the AWS steps, the locked file waits for under
  a day in a temporary private bucket on AWS before Joshua's command moves it to the private Google
  Cloud bucket. By hand, it goes straight to the Google Cloud bucket.
- Who does the AWS steps. This page first said "The AWS steps are done by the v1 developer or by
  Joshua. Claude changes nothing on AWS." There are now two ways:
  - By hand. Joshua agreed to this on 12 Dec 2026: "Yes, I'll do the AWS steps with written steps".
    The line above holds as it is.
  - Claude does them with a limited login that Joshua makes and can switch off. He then asked about
    this: "How do we set up the limited login for you?". For the temporary copies only, it
    replaces the line above. **Confirmed by Joshua on 12 Dec 2026:** he answered "yes" to the
    question quoted in `docs/migration/rehearsal-aws-steps.md`. It covers a temporary copy, one
    helper machine with its firewall group and one bucket, all named or labelled
    `hicoach-rehearsal`, and nothing else on AWS.
- v1's own database, snapshots, buckets and settings are never changed, by either way. Only new,
  temporary things named `hicoach-rehearsal-` are created and deleted.
- Only the database is copied for a rehearsal. Photos and videos stay on AWS until cutover night; a
  rehearsal checks that the import knows which files it will need, without copying them.
- v1's keys and passwords (Stripe, email, Firebase) are not in the database and are not copied.

## 2. Where it sits

Everything is in Singapore (`asia-southeast1`), in HiCoach's existing Google Cloud project.

| Piece | What | Holds |
| --- | --- | --- |
| The v1 copy | A new Cloud SQL machine, `hicoach-rehearsal`, with no public address. One database on it, `v1_copy`. | v1's data as it was. Only read. |
| Rehearsal v2 | A second database on the same machine, `v2_rehearsal`, with three small ones the code keeps beside it for its own working space. | What the import writes. Emptied and filled again on every rehearsal. |
| Rehearsal site | A Cloud Run service, `hicoach-backend-rehearsal`, running the same v2 code as the test site. | Nothing of its own. |

The test site (`hicoach-backend-staging`, coach.hicoach.app) is not touched. It keeps its made-up
people and its shared sample password, and never sees real data.

v1's own code is never started on the copy. That matters: v1 running on a copy would try to charge
cards and send reminders. Only the import reads the copy.

## 3. Who can reach it

- Joshua's Google account.
- The rehearsal site's own service account (a robot login made inside Google Cloud; no password to
  leak).
- The import, to be started by a button in GitHub ("Run the rehearsal import", not built yet), which
  prints counts only: how many rows per table were read, written and skipped, and why. Never a name,
  number or address.
- Nobody else. The database has no public address. The rehearsal site is set to "require sign-in
  with Google Cloud", so a coach or student who somehow found its address could not open it, even
  though their old password would otherwise work there. Joshua opens it from Cloud Shell with one
  command (`docs/deploy/rehearsal.md`, "Opening the rehearsal site").
- The admin panel on the rehearsal site has no staff sign-in yet. This page first said it "keeps
  Google sign-in for HiCoach staff only"; that is not set up, and the site's Google sign-in buttons
  are hidden. It comes with the import button.

Claude reads the counts the import prints and the results of the checks. Claude is not given a login
to the copy on Google Cloud. The limited AWS login (confirmed by Joshua on 12 Dec 2026) can make a temporary
copy on AWS and a locked backup file from it. It cannot open the file: only the private key in Google
Secret Manager does. The login's limits and its risk are in `docs/migration/rehearsal-aws-steps.md`.

## 4. How nothing reaches a real person

v2 only talks to an outside service when it has that service's key. The rehearsal site is given none
of them. Each line below was checked in v2's code on 12 Dec 2026; the file and line of each are in
`docs/deploy/rehearsal.md`.

| What could reach someone | How it is off on the rehearsal site |
| --- | --- |
| Email | No mail server address is set, so v2 sends nothing (`Emails.on?`). |
| Card holds and charges, payouts | No Airwallex keys, so payments are off (`Payments.on?`). When a rehearsal needs to try a payment, it gets Airwallex's **test** keys only, which cannot touch a real card. The live switch (`AIRWALLEX_LIVE`) is never set. |
| Stripe | v2 has no Stripe code. v1's Stripe keys are not copied. |
| Push notifications | Not built in v2 yet. v1's phone tokens are not imported, so there is nothing to send to. When push is built (slice 8) it gets the same kind of switch, and the rehearsal site gets no Firebase key. |
| WhatsApp | v2 never sends a WhatsApp message itself. It only shows links a person taps. |
| Google Calendar | No calendar key, so it is off (`GoogleCalendar.on?`). v1 has no calendar connections to import. |
| Timed jobs (holds 6 days ahead, charges at a lesson's end, reminders) | The rehearsal site runs with its timed jobs off. They are turned on only for a rehearsal step that needs them, with test keys. |
| Anything else on the internet | The site's network has no way out. It reaches its database and nothing else. A rehearsal step that needs Airwallex's test system needs that opened first, as a change to the set-up script. |
| The import itself | It is built so that it cannot queue a job, send mail or call a payment service, and a test fails if it ever does. |

One more safeguard, on top of the switches: every email address in the rehearsal v2 is replaced with a
made-up one that cannot receive mail (ending `.invalid`), and every phone number is blanked. If a key
were ever added by mistake, there would still be nobody real to reach. Joshua's own v1 account is left
as it is, so he can check that an existing login still works.

Built 12 Dec 2026, and not yet run on Google Cloud. How it is run, what it prints, when it refuses and
what becomes of each column are in `docs/deploy/rehearsal.md`, "The import replaces every contact". In
short:

- This page first said "straight after each import". It is built closer than that. The import does the
  replacing itself, as its last step, in the same database transaction that writes the rows. The
  rehearsal v2 never holds a real address, not even between two commands.
- It happens only where the site names its own database in `HICOACH_REHEARSAL_DATABASE`, which only the
  rehearsal site is given. It refuses the test site, any place where payments are live, a database
  with no import, and any deployed database whose name does not have "rehearsal" in it. The live v2 is imported without it, and nothing can run it there afterwards.
- The addresses to keep are given when the import is run (`V1_KEEP_EMAILS`), from a secret: at most 5,
  never written in the repository and never printed. A kept login keeps its email, name and WhatsApp
  number.
- It goes further than email and phone. The references that would let v2 place a hold on a person's
  saved card, send a payout to a coach's bank account or open a person's Google Calendar are replaced
  too, for everyone. With live Airwallex keys added by mistake, a rehearsal could otherwise hold a real
  card for a moved lesson.
- It leaves what people typed: chat messages, notes, names. Someone may have typed a number or an
  address there. v2 never sends to anything inside such text.
- A test fails when v2's database gains a column that could hold a contact and nobody has decided what
  a rehearsal does with it.

## 5. What it costs

Rough figures, in Singapore, from Google's price list as read for `docs/deploy/staging.md`:

- The Cloud SQL machine: about US$10 to US$15 a month for the smallest one. It can be stopped between
  rehearsals, and then only its storage is billed (well under US$5 a month).
- The rehearsal site: billed only while it is awake; expected to stay within the free allowance or a
  few US dollars a month.
- The bucket for the backup file: a few US cents.
- AWS, for each copy: the temporary database machine, a small helper machine and a temporary bucket
  for about an hour, and sending the file out. About 10 to 30 US cents a copy, from memory of Amazon's
  prices, not read from its price list.

About US$15 to US$25 a month in all, for the weeks between the first rehearsal and cutover. After
cutover the v1 copy and the rehearsal site are deleted. The real numbers show in Billing after the
first week.

## 6. When the copy is deleted

- The backup file: as soon as it has been loaded. A rule on each bucket also deletes anything left
  behind: after 1 day on AWS, after about 3 days on Google Cloud. Each clean-up runs about once a
  day, so it can be a day late.
- The temporary copy on AWS: as soon as the backup file is made.
- The v1 copy and the rehearsal v2: once cutover is done and checked. The spec already keeps the AWS
  original, read-only, for 30 days after cutover.
- Each new rehearsal replaces the last copy; old ones are not kept.
- The limited AWS login: its key is made inactive between rehearsals, and the login is deleted after
  cutover. It stops working by itself on 15 Jan 2027.

## 7. What Joshua was asked, and answered

1. **Yes or no to this plan.** Joshua agreed to the plan on 12 Dec 2026. The plan's recommended
   choice is A.
2. **Who does the AWS steps.** Joshua, 12 Dec 2026: "Yes, I'll do the AWS steps with written steps".
   Then: "How do we set up the limited login for you?". The written steps cover both ways. He confirmed
   Claude doing them with the limited login on 12 Dec 2026 ("yes"); by hand stays written as the other way.
3. **The Google Cloud set-up** is a script for Cloud Shell, like the test site's. Running it is his
   step, because it creates things that are billed.

Not asked here, and Joshua's alone: whether HiCoach's privacy policy or terms need a line about
moving data from AWS to Google Cloud. Both are in Singapore. That is legal wording.

## What a rehearsal then looks like

1. A fresh copy is made and loaded (sections 1 and 2).
2. The import runs once as a dry run, which only counts, then for real. It is timed.
3. Contact details are replaced by that same run, before anything is kept (section 4). Its counts are
   read: how many rows changed in each column, and that the keep list was found.
4. The checks from the cutover's go or no-go list are run: a coach's next 4 weeks match v1, a sample
   of credit balances and expiry dates match, weekly lessons are all there, and the counts add up.
5. What didn't match is fixed in the import, and the rehearsal is run again. Rehearsals repeat until
   one passes with nothing to fix.

## Progress

- 12 Dec 2026: plan agreed. Written and not run: the AWS steps for both ways, the limited login's
  policy, the by-hand script for AWS CloudShell, and the Google Cloud script (set-up, loading a copy,
  stop, start, delete).
- Next, in this order: Joshua's answer on which way the AWS steps are done; his set-up run on Google
  Cloud; the first copy. Then three pieces that are not built: the GitHub button "Run the rehearsal import", the
  step that replaces every email address and phone number after an import, and putting new code on
  the rehearsal site from GitHub.
- 12 Dec 2026: replacing every email address and phone number is built, inside the import (section 4).
  Tried on a made-up v1 and made-up people on a developer machine. Not run on Google Cloud. Before the
  first import on the real copy: `bash rehearsal.sh site` once, so the site has its new setting; the
  import button, which must carry that setting and the keep list; and Joshua's address for the keep
  list, stored as a secret and never in the repository.
