# Bad days: what you see, what HiCoach does, what you do

## A wrong amount is charged, lessons are cancelled or wrong messages go out: switch the jobs off now

It is safe: what waits stays in the database. GitHub's own button names are from memory.

1. On GitHub open HiCoach-v2 → **Actions → Live**. **Is a run going, with a yellow dot at the top of the list? Cancel that one first:** open it, press
   **Cancel workflow**, and wait until the list says it is cancelled. Otherwise your press waits behind it, for up to 45 minutes. Leave it only if it is your own press of `off`.
2. Press **Run workflow**. Branch `main`. Type `RELEASE LIVE`. **The jobs**: `off`. Leave **Which version** empty: the version that is live stays. Press the green **Run workflow**.
   The jobs go first of all.
3. Open `https://api.hicoach.app/up/jobs`. Within 5 minutes it must say "Jobs are not running." A red run is fine if this page says so.
4. **It doesn't, or GitHub doesn't work?** Open `https://console.cloud.google.com/run/worker-pools?project=hicoach-live`, then **hicoach-live-jobs → Delete** **(the clicks aren't
   checked)**. Look at the page of step 3 again.
5. Approve no payout, and tell Claude what you saw. What this doesn't stop, and when the jobs must be back: `cutover.md`, "When v2 is open and something serious is wrong".

## Every other day

For Joshua. How you are told of a problem is in `live.md`, "Watching it". Going back to an older version is in `live.md`,
"Going back to the version before". This page is what to do in between.

**Most bad days need nothing from you.** HiCoach asks Airwallex what happened before it takes, sends or gives back
any money, so it can stop anywhere and carry on without doing it twice. The danger is a person helping by hand.

## Never, on any of these days

- **Never charge, refund or pay anyone in Airwallex's own pages.** HiCoach may not know you did it, and can do it again. The exception is
  money that a page of the admin panel tells you to settle there (Disagreements, Unpaid): mark it as settled on that page straight after.
- **Never ask a student to pay again** because a payment looks stuck. Wait until the service is back and an hour has passed.
- **Never mark a lesson paid or a payment settled** on Unpaid unless you know the money arrived.
- **Never delete or edit anything in the database**, and never go back to an older copy of it alone (`live.md`).
- **Never start a second jobs worker** to catch up. One is right, and it catches up by itself.

## Airwallex is down

- **What you see.** An "Error report:" email that says "Airwallex can't be reached", within about 70 minutes: one, and one more each
  day it lasts. Students who pay read "Your card couldn't be checked right now. Try again in a minute." Staff decisions that move money say nothing is decided yet.
- **What HiCoach does.** Holds, charges, refunds and Sunday's payouts wait, and are tried again every 5 to 10 minutes. When Airwallex is
  back they all happen, once. A package that was renewing is asked about again within the hour.
- **What you do.** Look at Airwallex's status page. If it is up, its key may have been refused: send Claude the email's line. The day
  after, open Payouts and Unpaid. Both should look like any other day.
- **The one unfair part.** A lesson whose card must be held by a deadline is cancelled at that deadline, even when it was Airwallex's
  fault. The student and the coach are told that HiCoach couldn't reach the bank, that nothing was charged and that nothing is
  wrong with the card. The student can book again once Airwallex is back.

## The jobs stop

- **What you see.** The `/up/jobs` alert, within about 10 minutes. On every admin page, after half an hour: "Card holds last checked 40 min ago: lessons may go
  unheld." The site itself works, so nobody else notices.
- **What HiCoach does.** Nothing until they run again: no charge, no reminder, no payout, and no hold for lessons booked earlier. A booking made now for a lesson
  within 6 days is still held on the card at once: the site does that itself. Then it catches up in some minutes. A
  job cut off in the middle runs again within about 20 minutes. "Your lesson is tomorrow" isn't sent once it is wrong, nor is "approve by 8:00 am" after 8:00.
- **What you do.** Run the live workflow again with the jobs `on` (`live.md`, step 6). If they stop again, go back a version.
- **What to expect.** Other notices that waited go out all at once when the jobs start. Start them at 3 am and most wait until 8 am: only one about
  something in the next 12 hours rings in the night. So start them at once, at any hour.
- **Not longer than 20 hours,** and back on before the first class of the day. After that a lesson can be taught with nobody paying, or a class
  charged that should have been cancelled, and HiCoach doesn't say so (`cutover.md`, "The jobs off for longer").

## The site or the database is down

- **What you see.** The `/up` alert if the site is down. **If only the database is gone, `/up` stays green**: you get the "Error report:" email and
  the `/up/jobs` alert instead. People read "Something went wrong at HiCoach. Try again in a minute. If you were booking or paying, look at your lessons first: it may have gone through."
  If the database is there but frozen, that page comes after 35 to 45 seconds, and the app says so itself after 15.
- **What HiCoach does.** When the database is back, pages work at once and the jobs start again within seconds. A booking cut off in the middle
  lapses, and the student is told.
- **What you do.** If it began with a release, go back a version. If not, look at Google Cloud's status page, then send Claude the lines.

## A release goes wrong

A release first stops the old jobs, then changes the database, starts the new version and stops the old one, and last starts the new jobs. For some
minutes the old web server runs on the new database, and no jobs run at all. They catch up by themselves.

**The new version doesn't start**

- **What you see.** The Live run on GitHub is red. If a setting is missing, its log says "HiCoach didn't start: Not set:" and the name.
- **What HiCoach does.** The version before keeps showing its web pages. The database may have been changed already, and that does it no harm. **The
  jobs are off** when the run's summary says so: no lesson is charged and no notice goes out.
- **What you do.** If the jobs are off, start them within 20 hours and before the first class of the day: `releases.md`, "Red, and the jobs are off".
  Send Claude the sentence, and release again once it is put right.

**It starts, but gives errors**

- **What you see.** An "Error report:" email within a minute, then at most one an hour. `/up` can stay green, so open Home, a coach's page and
  the admin panel yourself after every release.
- **What you do.** If one thing fails and the rest works, send Claude the line and wait for a fix. If people can't open pages, book or pay, go
  back a version (`live.md`, "Going back to the version before"). The database stays as it is.
- **The oldest version that may be started again** on a newer database is `ced67f007` (pull request #951, 24 Dec 2026), on the test site too. The
  first live version is newer. So on the live site, never go back to before the first live release. An older one can't read what newer ones
  write, and money can go wrong:
  - before #551, nobody can book or buy a package;
  - before #929, a refund staff settled by hand (by PayNow, say) shows as failed, and **Send again** sends it to the card as well;
  - before #907, one class no-show report that waits for its answer stops the charge for **every** lesson. Release the newer version again, and
    the lessons that waited are charged;
  - before #951, a student who just bought their package by hand can be told that it didn't renew, with a link to buy it again.

  A later pull request that can't be gone back from says so and changes this line.
- If Claude's pull request says "in two parts", release the first part, wait until it runs, then the second.

**What people notice in a good release.** Nearly nothing. A booking or payment under way is finished if it takes under 10 seconds. One that is cut off
shows an error, and pressing again doesn't pay twice. Open pages and chats go on. For a moment a page can come without its colours: reload it.

## One of the smaller services is down

You do nothing for these, unless it lasts a day. Where the table says that you hear, it is one "Error report:", which says what doesn't work, and another each day while it lasts.

| Down | What people notice | What HiCoach does |
|---|---|---|
| Email | A code for a password doesn't come | Tries an email for about 11 hours, about every hour, so it comes late and once. A code is tried for a quarter of an hour; after that the person asks for another. You hear after a quarter of an hour |
| Sign-in with Google or Apple | "Google sign-in isn't available right now. Try again in a minute." Whoever is signed in stays signed in, and an email and password still work | Works again within seconds of Google or Apple answering. You hear after 10 minutes. **You can't sign in to the admin panel while Google is down** |
| Push (Firebase) | Phones stay quiet. The notices are in the app | Tries each 4 times, then leaves it: it doesn't come later. You hear at the first one given up. What a student could lose a lesson over is emailed after 5 minutes |
| Google Calendar | A lesson shows late in the coach's calendar, or a busy hour is missed. One slow calendar holds up the others for a minute at most | Tries every 15 minutes. You hear after an hour. **A coach can be booked over something in their own calendar meanwhile** |
| Place search (Google Maps) | "Place search isn't working right now. Type the place instead." | A typed place works for a booking, with no distance charge if the distance can't be measured. Changing a lesson's place can have to wait |
| Weather | No rain notice | Tries every 5 minutes. Coaches can still report rain |
| Photos and files | "Uploads aren't working right now. Try again soon." A coach's photo can be missing | Everything else works. You hear after 10 minutes |

**"No email goes out: Amazon refuses HiCoach's mail password."** This one doesn't pass by itself. You get it at the first refused email. The emails wait about 11
hours for the right password, then go by themselves, within about an hour. Put it in within that time. In Cloud Shell, paste this and then the password, which
doesn't show as you paste **(the paste is not tried yet)**:

```sh
(
read -r -s -p "The live SMTP password: " v; echo
[ -n "$v" ] || { echo "Nothing pasted. Paste this block again."; exit 1; }
printf %s "$v" | tr -d '[:space:]' | gcloud secrets versions add live-smtp-password --project hicoach-live --data-file=-
)
```

Then run the **Live** workflow as for a release, because the servers read the password only when they start. A wrong user name is put right the same way, with
`live-smtp-username`.

**While Google sign-in is down, for staff.** The admin panel has no other way in.

- **Who can still act:** anyone who is already signed in to it, in that browser. They stay signed in, and every page works. So nobody presses Sign out or closes
  that browser until Google is back. Ask the others which of them still has it open, and send them what can't wait.
- **Nobody is signed in:** wait. Charges, holds, refunds already asked for, approved payouts and notices go on by themselves. Approving a payout, deciding a
  disagreement and switching an account off wait until someone can sign in.
- **A bank dispute with its last day today** is answered on Airwallex's own website, which has its own sign-in (`docs/staff-handbook.md`, "The bank took a payment back").
- **Coaches and students** with an email and password use HiCoach as always, and so does everybody who is signed in already.

## How this was checked

Claude acted these days out on its own machine, with stand-ins for the services: a week of lessons, a class, a package, a refund and payouts, with Airwallex
down for 1 hour and for 26 hours, its answers lost, its messages doubled, out of order or never sent, and the server stopped at each of its 33 calls. The jobs
worker was killed and the database taken away for real. In the end nobody was charged twice, and no money was lost.
`backend/test/slow/bad_days.rb` is that week, and four of its worst days run with every pull request.

A release was acted out as well (23 Dec 2026): ten steps with money, each killed before every question it asks the database, 549 places and two ways each. Nothing
was paid twice or lost. A job cut off by the stop ran again on the new worker a second later. The version before each of the last twelve changes to the
database (#723 to #1204) ran its own tests on the changed one: about 5,400 to 6,400 each. Four failed, and none of them means that the older version stops working.

Each of the smaller services was failed in tests as well (23 Dec 2026): a morning without email from 7 am to 1 pm, one without Google
Calendar, and Google's and Apple's sign-in keys, Firebase and the photo storage not answering.

The jobs program was run for real with its 10 threads (23 Dec 2026): 300 pushes and 200 emails waited at a Firebase and an Amazon that took 20 seconds for each,
then 50 lessons had to be charged, 20 holds placed and 30 codes sent. The charges began within a second and the last was made after 27 seconds; in one queue in
order of arrival that was after 14 and a half minutes. At most 3 emails and codes go at a time (a code before the emails), 3 pushes, and 1 calendar or weather check, so
at least 2 of the 10 places stay free for charges, holds and payouts. When Amazon takes 20 seconds for each code, the last of 30 people who asked in the same
moment waits about 3 and a half minutes. With Amazon, Firebase, Google Calendar and Apple all saying nothing, charges and holds still began within a second. A
second group of 3 threads for the urgent ones was tried and isn't used: a release at the busiest time would open 188 of the 190 database connections there are for
HiCoach.

Not tried: the live server, Google's own alerts, a real phone, and Airwallex itself.
