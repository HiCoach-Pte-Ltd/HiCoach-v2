# Bad days: what you see, what HiCoach does, what you do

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

- **What you see.** An "Error report:" email that says "Airwallex can't be reached", within about 70 minutes. Students who pay
  read "Your card couldn't be checked right now. Try again in a minute." Staff decisions that move money say nothing is decided yet.
- **What HiCoach does.** Holds, charges, refunds and Sunday's payouts wait, and are tried again every 5 to 10 minutes. When Airwallex is
  back they all happen, once. A package that was renewing is asked about again within the hour.
- **What you do.** Look at Airwallex's status page. If it is up, its key may have been refused: send Claude the email's line. The day
  after, open Payouts and Unpaid. Both should look like any other day.
- **The one unfair part.** A lesson whose card must be held by a deadline is cancelled at that deadline, even when it was Airwallex's
  fault. The student reads "We couldn't hold the payment. Check your card, then book again." Tell those students it wasn't
  their card, and to book again.

## The jobs stop

- **What you see.** The `/up/jobs` alert, within about 10 minutes. On every admin page, after half an hour: "Card holds last checked 40 min ago: lessons may go
  unheld." The site itself works, so nobody else notices.
- **What HiCoach does.** Nothing until they run again: no charge, no reminder, no payout, and no hold for lessons booked earlier. A booking made now for a lesson
  within 6 days is still held on the card at once: the site does that itself. Then it catches up in some minutes. A
  job cut off in the middle runs again within about 20 minutes. "Your lesson is tomorrow" isn't sent once it is wrong, nor is "approve by 8:00 am" after 8:00.
- **What you do.** Run the live workflow again with the jobs `on` (`live.md`, step 6). If they stop again, go back a version.
- **What to expect.** Other notices that waited go out all at once when the jobs start, at whatever hour. If you start them at 3 am, phones ring at 3 am.
  Start them all the same: a lesson not charged is worse.
- **Not longer than a day.** After about 25 hours a lesson can be taught with nobody paying, and HiCoach doesn't say so (`cutover.md`, "The jobs off for longer").

## The site or the database is down

- **What you see.** The `/up` alert if the site is down. **If only the database is gone, `/up` stays green**: you get the "Error report:" email and
  the `/up/jobs` alert instead. People read "Something went wrong at HiCoach. Try again in a minute. If you were booking or paying, look at your lessons first: it may have gone through."
  If the database is there but frozen, that page comes after 35 to 45 seconds, and the app says so itself after 15.
- **What HiCoach does.** When the database is back, pages work at once and the jobs start again within seconds. A booking cut off in the middle
  lapses, and the student is told.
- **What you do.** If it began with a release, go back a version. If not, look at Google Cloud's status page, then send Claude the lines.

## A release goes wrong

For some minutes the older version runs on the newer database. Claude tried this with two older versions. The one from the evening
before worked. The one from two days before refused every booking, because a change in between made something required.

- **What you do.** Read "What doesn't go back" in `live.md` before you release. If Claude's pull request says "in two parts", release the first part, wait
  until it runs, then the second.
- **Never** go back past a pull request that says it can't be gone back from.

## One of the smaller services is down

You do nothing for these, unless it lasts a day.

| Down | What people notice | What HiCoach does |
|---|---|---|
| Email | A code for a password doesn't come | Tries an email for about 4 hours, a code for a quarter of an hour, then sends you an "Error report:" |
| Push (Firebase) | Phones stay quiet. The notices are in the app | Tries 4 times, then an "Error report:". What a student could lose a lesson over is emailed after 5 minutes |
| Google Calendar | A lesson shows late in the coach's calendar, or a busy hour is missed | Tries every 15 minutes. **A coach can be booked over something in their own calendar meanwhile** |
| Place search (Google Maps) | "Place search isn't working right now. Type the place instead." | A typed place works for a booking, with no distance charge if the distance can't be measured. Changing a lesson's place can have to wait |
| Weather | No rain notice | Tries every 5 minutes. Coaches can still report rain |
| Photos and files | "Uploads aren't working right now. Try again soon." | Everything else works |

## How this was checked

Claude acted these days out on its own machine, with stand-ins for the services: a week of lessons, a class, a package, a refund and payouts, with Airwallex
down for 1 hour and for 26 hours, its answers lost, its messages doubled, out of order or never sent, and the server stopped at each of its 33 calls. The jobs
worker was killed and the database taken away for real. In the end nobody was charged twice, and no money was lost.
`backend/test/slow/bad_days.rb` is that week, and four of its worst days run with every pull request.

Not tried: the live server, Google's own alerts, a real phone, and Airwallex itself.
