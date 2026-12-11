# The rehearsal copy of v1: a plan for Joshua

Written 12 Dec 2026. Nothing here has been done. It needs Joshua's yes first, because it moves real
people's data to a new place and costs a little money.

## The decision

The spec's cutover plan says to rehearse the move on a copy of the live database on Google Cloud.
This page says how that copy would be made, where it sits, who can reach it, what it costs, and how
it is kept from emailing, messaging or charging anyone.

What it holds up: only the rehearsal on real data. The import script is being built and tested on
made-up data in the meantime (`docs/superpowers/plans/2026-12-12-v1-import.md`).

## Recommended, in short

1. The v1 developer makes a backup file from one of v1's own nightly snapshots, not from the live
   database, and puts it in a private Google Cloud bucket.
2. It is loaded into a new, private database on Google Cloud that only the import can read.
3. The import writes into a separate "rehearsal" copy of v2 that has no keys for email, payments or
   calendars, so it cannot reach anyone, and where every email address and phone number is replaced
   with a made-up one straight after the import.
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

Either way:

- The backup file is encrypted before it leaves AWS, sent over an encrypted connection to a private
  Google Cloud Storage bucket in Singapore, and deleted from the bucket once it is loaded. No copy is
  kept on anyone's laptop.
- The AWS steps are done by the v1 developer or by Joshua. Claude changes nothing on AWS.
- Only the database is copied for a rehearsal. Photos and videos stay on AWS until cutover night; a
  rehearsal checks that the import knows which files it will need, without copying them.
- v1's keys and passwords (Stripe, email, Firebase) are not in the database and are not copied.

## 2. Where it sits

Everything is in Singapore (`asia-southeast1`), in HiCoach's existing Google Cloud project.

| Piece | What | Holds |
| --- | --- | --- |
| The v1 copy | A new Cloud SQL machine, `hicoach-rehearsal`, with no public address. One database on it, `v1_copy`. | v1's data as it was. Only read. |
| Rehearsal v2 | A second database on the same machine, `v2_rehearsal`. | What the import writes. Emptied and filled again on every rehearsal. |
| Rehearsal site | A Cloud Run service, `hicoach-backend-rehearsal`, running the same v2 code as the test site. | Nothing of its own. |

The test site (`hicoach-backend-staging`, coach.hicoach.app) is not touched. It keeps its made-up
people and its shared sample password, and never sees real data.

v1's own code is never started on the copy. That matters: v1 running on a copy would try to charge
cards and send reminders. Only the import reads the copy.

## 3. Who can reach it

- Joshua's Google account.
- The rehearsal site's own service account (a robot login made inside Google Cloud; no password to
  leak).
- The import, started by a button in GitHub ("Run the rehearsal import"), which prints counts only:
  how many rows per table were read, written and skipped, and why. Never a name, number or address.
- Nobody else. The database has no public address. The rehearsal site is set to "require sign-in
  with Google Cloud", so a coach or student who somehow found its address could not open it, even
  though their old password would otherwise work there. Joshua opens it from Cloud Shell with one
  command, written down for him when it is set up.
- The admin panel on the rehearsal site keeps Google sign-in for HiCoach staff only.

Claude reads the counts the import prints and the results of the checks. Claude does not need, and
will not be given, a login to the copy itself.

## 4. How nothing reaches a real person

v2 only talks to an outside service when it has that service's key. The rehearsal site is given none
of them. Each line below was checked in v2's code on 12 Dec 2026.

| What could reach someone | How it is off on the rehearsal site |
| --- | --- |
| Email | No mail server address is set, so v2 sends nothing (`Emails.on?`). |
| Card holds and charges, payouts | No Airwallex keys, so payments are off (`Payments.on?`). When a rehearsal needs to try a payment, it gets Airwallex's **test** keys only, which cannot touch a real card. The live switch (`AIRWALLEX_LIVE`) is never set. |
| Stripe | v2 has no Stripe code. v1's Stripe keys are not copied. |
| Push notifications | Not built in v2 yet. v1's phone tokens are not imported, so there is nothing to send to. When push is built (slice 8) it gets the same kind of switch, and the rehearsal site gets no Firebase key. |
| WhatsApp | v2 never sends a WhatsApp message itself. It only shows links a person taps. |
| Google Calendar | No calendar key, so it is off (`GoogleCalendar.on?`). v1 has no calendar connections to import. |
| Timed jobs (holds 6 days ahead, charges at a lesson's end, reminders) | The rehearsal site runs with its timed jobs off. They are turned on only for a rehearsal step that needs them, with test keys. |
| The import itself | It is built so that it cannot queue a job, send mail or call a payment service, and a test fails if it ever does. |

One more safeguard, on top of the switches: straight after each import, every email address in the
rehearsal v2 is replaced with a made-up one that cannot receive mail (ending `.invalid`), and every
phone number is blanked. If a key were ever added by mistake, there would still be nobody real to
reach. Joshua's own v1 account is left as it is, so he can check that an existing login still works.

## 5. What it costs

Rough figures, in Singapore, from Google's price list as read for `docs/deploy/staging.md`:

- The Cloud SQL machine: about US$10 to US$15 a month for the smallest one. It can be stopped between
  rehearsals, and then only its storage is billed (well under US$5 a month).
- The rehearsal site: billed only while it is awake; expected to stay within the free allowance or a
  few US dollars a month.
- The bucket for the backup file: a few US cents.
- AWS: the temporary machine for choice A, a few US cents an hour, and a few cents to send the file
  out.

About US$15 to US$25 a month in all, for the weeks between the first rehearsal and cutover. After
cutover the v1 copy and the rehearsal site are deleted. The real numbers show in Billing after the
first week.

## 6. When the copy is deleted

- The backup file: as soon as it has been loaded.
- The v1 copy and the rehearsal v2: once cutover is done and checked. The spec already keeps the AWS
  original, read-only, for 30 days after cutover.
- Each new rehearsal replaces the last copy; old ones are not kept.

## 7. What Joshua is asked

1. **Yes or no to this plan.** Recommended: yes, with choice A.
2. **Who does the AWS steps:** the v1 developer (recommended, they know the account) or Joshua with
   written steps.
3. **The Google Cloud set-up** (the new database machine, the rehearsal site, the bucket) is a script
   for Cloud Shell, like the test site's. It is written once Joshua says yes. Running it is his step,
   because it creates things that are billed.

Not asked here, and Joshua's alone: whether HiCoach's privacy policy or terms need a line about
moving data from AWS to Google Cloud. Both are in Singapore. That is legal wording.

## What a rehearsal then looks like

1. A fresh copy is made and loaded (sections 1 and 2).
2. The import runs once as a dry run, which only counts, then for real. It is timed.
3. Contact details are replaced (section 4).
4. The checks from the cutover's go or no-go list are run: a coach's next 4 weeks match v1, a sample
   of credit balances and expiry dates match, weekly lessons are all there, and the counts add up.
5. What didn't match is fixed in the import, and the rehearsal is run again. Rehearsals repeat until
   one passes with nothing to fix.
