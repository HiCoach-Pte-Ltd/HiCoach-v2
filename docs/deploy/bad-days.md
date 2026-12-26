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
  money that a page of the admin panel tells you to settle there (Disagreements, Unpaid): mark it as settled on that page straight after. The other
  exception is the day the database goes back ("The data is gone or wrong", below).
- **Never ask a student to pay again** because a payment looks stuck. Wait until the service is back and an hour has passed.
- **Never mark a lesson paid or a payment settled** on Unpaid unless you know the money arrived.
- **Never delete or edit anything in the database**, and never go back to an older copy of it alone ("The data is gone or wrong", below).
- **Never start a second jobs worker** to catch up. One is right, and it catches up by itself.

## Something is seriously wrong, and people are still paying

Close HiCoach first (admin panel, **Close HiCoach**), then tell Claude. The order after that is in `cutover.md`, "When v2 is open
and something serious is wrong".

## Airwallex is down

- **What you see.** An "Error report:" email that says "Airwallex can't be reached", within about 70 minutes: one, and one more each
  day it lasts. Students who pay read "Your card couldn't be checked right now. Try again in a minute." Staff decisions that move money say nothing is decided yet.
  With about 90 lessons or more waiting for a hold, a red line stands on the admin pages too: "Card holds last checked 33 min ago. The check is running now but takes long, usually because Airwallex
  doesn't answer". There is nothing to do for it. In the first 5 minutes after the jobs stop it can say so as well: `/up/jobs` has the last word.
- **What HiCoach does.** Holds, charges, refunds and Sunday's payouts wait, and are tried again every 5 to 10 minutes. When Airwallex
  gives no answer at all and many wait, holds and charges are tried again within half an hour. When it is back they all happen, once. A package that was renewing is asked about again within the hour.
- **Slow, not gone.** Payouts cut off half-way are finished within about an hour, and people read the same sentences more often. The "Error report:" can come more than once a day, because each answer in between counts as
  "it is back".
- **What you do.** Look at Airwallex's status page. If it is up, its key may have been refused: send Claude the email's line. The day
  after, open Payouts and Unpaid. Both should look like any other day.
- **If it lasts past a deadline.** A lesson whose card should be held by then isn't cancelled: HiCoach tries until 12 hours before it, and
  then asks the coach whether to teach it. A place in a class is given up at 7 pm the night before, or 12 hours before the class.
  With many waiting, each of these can come half an hour later, or more.
  Everyone is told that HiCoach couldn't reach the bank and that nothing is wrong with the card. It never ends a weekly lesson.

## The jobs stop

- **What you see.** The `/up/jobs` alert, within about 10 minutes. On every admin page, after half an hour: "Card holds last checked 40 min ago: lessons may go
  unheld." The site itself works, so nobody else notices.
- **What HiCoach does.** Nothing until they run again: no charge, no reminder, no payout, and no hold for lessons booked earlier. A booking made now for a lesson
  within 6 days is still held on the card at once: the site does that itself. Then it catches up in some minutes. A
  job cut off in the middle runs again within about 20 minutes. "Your lesson is tomorrow" isn't sent once it is wrong, nor is "approve by 8:00 am" after 8:00.
- **What you do.** Run the live workflow again with the jobs `on` (`live.md`, step 6). If they stop again, go back a version.
- **What to expect.** Other notices that waited go out all at once when the jobs start. Start them at 3 am and most wait until 8 am: only one about
  something in the next 12 hours rings in the night. So start them at once, at any hour.
- **Not longer than 20 hours,** and back on before the first class of the day. After that a lesson can be taught with no card to pay for it: the
  student then owes it. A class that should have been cancelled waits on the **Unpaid** page until staff ask the coach whether it was held (`cutover.md`, "The jobs off for longer").

## The data is gone or wrong, and HiCoach must go back to an earlier time

The last thing to try, never alone: **tell Claude first.** If only some things are wrong, don't go back. Claude reads the right values from a copy made beside
the live database (`live.md`, step 8) and repairs those. Go back only when the data is gone, or wrong nearly everywhere.

**What you see.** People's lessons, coaches or credit are missing, or wrong for everybody. Or Google says that the database is gone.

**What HiCoach does.** It forgets everything after the time you go back to. **Airwallex forgets nothing.** So these happen, and HiCoach says none of it:

| In the lost hours | After going back |
|---|---|
| A lesson or a package was paid | HiCoach thinks that it wasn't. The card pays **again**, for some by itself as soon as the jobs are on |
| A card was held | It is held a second time. The first hold stays until the bank drops it, about 7 days |
| A payout was sent | It is on the Payouts page again. Approved again, the coach is paid **twice** |
| A lesson was cancelled | It is booked again, and charged when it ends |
| Money went back to a student: a coach was removed, say | The coach and the packages are there again. The student has the money **and** the credit |
| A lesson or a class was booked | It is gone. The coach may come and the student not, or two people get the same hour |
| A card was changed | HiCoach has the old one. The lesson can be cancelled because that card doesn't work |
| A coach changed their bank account | HiCoach has the old one, which Airwallex was told to delete. The payout most likely fails **(not checked)** |
| Somebody joined | They join again and add their card again |
| A new password, a sign-out, an account closed or switched off | All undone. **A phone that was signed out is signed in again** |
| Chats, reviews, notes, photos added | Gone |
| Emails and notices that waited at that time | They go out a second time |

Two things go right by themselves: a hold from before that time that was charged in the lost hours counts as paid, once. And money given back in
the lost hours isn't sent a second time, whatever you press: HiCoach asks Airwallex first, and says how much already went back.

**What you do, in this order.** The jobs stay off until step 9.

1. **Switch the jobs `off`** (the top of this page), and approve no payout.
2. **Close the site**, so that nobody books or pays into the wrong data. People see an error page, and the apps say that something went wrong. In Cloud Shell:

   ```sh
   gcloud run services update hicoach-live-web --project hicoach-live --region asia-southeast1 --ingress internal
   ```

3. **Choose the time with Claude:** the last minute when all was well, at most 7 days ago. **Write it down**: steps 4 and 6 both ask for it, and it must be the same. Every hour further back is more to put right by hand.
4. **Make the database as it was then**, beside the damaged one (10 to 15 minutes or more). The damaged one stays: the lost hours can still be read in it.

   ```sh
   (
   read -r -p "Go back to, Singapore time (like 2026-12-24 14:05): " at
   [ -n "$at" ] && back=$(date -u -d "$at +0800" +%Y-%m-%dT%H:%M:%SZ) || { echo "That isn't a time. Paste this again."; exit 1; }
   echo "In Google's time that is $back"
   gcloud sql instances clone hicoach-live hicoach-live-2 --project hicoach-live --point-in-time="$back"
   )
   ```

   If Google says that `hicoach-live` isn't there, stop: a deleted database comes back another way. Tell Claude. If it says that it takes longer than
   expected, it goes on by itself. Wait until this says `RUNNABLE`, before step 5:

   ```sh
   gcloud sql instances describe hicoach-live-2 --project hicoach-live --format='value(state)'
   ```

5. **Point HiCoach at it.** GitHub → HiCoach-v2 → **Settings → Secrets and variables → Actions → Variables → New repository variable**. Name `LIVE_CLOUD_SQL`, value
   `hicoach-live:asia-southeast1:hicoach-live-2`. Then run **Live** as in the top of this page, with the jobs `off`. This also opens the site again.
   It worked when the run is green and its page says "Jobs: OFF". Red? Look for a typing mistake in the value, and run it again. Step 6 says which database is used.
6. **Ask what Airwallex did since.** It only reads. The first line gets the newest `live.sh`: an older one doesn't know this.

   ```sh
   curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/live/setup.sh -o live.sh
   bash live.sh lost-hours
   ```

   It asks for the time of step 3. It stops when HiCoach still uses the damaged database, and says `TOO EARLY` when that time can't be right: then give nothing
   back, and run it again with the right one.

7. **Put each line right.** This is the one day when you do it by hand in Airwallex's web app. Look up the payment's id there:
   - `CANCEL IT`: cancel the payment. The money on the card is free again.
   - `GIVE BACK`: refund exactly that amount. HiCoach then takes it once more, once. If the card says no by then, the lesson shows as owed.
   - `WAIT`: somebody may still be paying it. Cancel it, or run step 6 again in an hour.
   - `LOOK AT IT`: nothing was held or taken. Cancel it if Airwallex shows a button for that. If not, leave it: it doesn't stop you.
   - `HOLD BACK`: in the admin panel, **Payouts → Hold back**, **every** payout to that coach, whatever the amount, with the reason "Sent already" and the transfer's id.
     A bigger one has the same money in it. If none is on the page yet, look again before you approve anything. Release none until Claude has entered the sent
     one in HiCoach. Until then that coach's wallet says that the money is still to come.
   - `MAKE KNOWN`: a student got money back, and HiCoach doesn't know it. Do nothing in Airwallex. Do it in the admin panel **now**, before you tell people:
     until then the student can use the credit that was paid back. Ask Claude why each one went back: the damaged database still says it.

     | Why it went back | What you do |
     |---|---|
     | A coach was removed | Remove the coach again. It is safe: the money isn't sent twice. Once the jobs are on, each student's refund "didn't go through". Never send it again. After half an hour: **Disagreements → Settled another way?**, "Went back in the lost hours", **Yes, HiCoach paid it** |
     | You decided a disagreement, and the line says "for a package" | First remove the coach again, or switch the coach off again, as it was. Then decide the same as the first time, and settle the refund as above |
     | You decided any other disagreement | The line says "HiCoach hasn't charged it here yet"? **Wait until the jobs have**, or HiCoach pays for it. Then, on **Disagreements**, choose **Leave it as it is**, and the same one who pays as the first time. Not there any more? The student or the coach can send it again within 48 hours of the lesson's end. After that, tell Claude |
     | HiCoach gave it back by itself (a distance charge, say), or you had sent a failed one again | Wait until the jobs are on. If it then "didn't go through" on Disagreements, settle it as above. If it doesn't come, tell Claude |
     | Anything else | Tell Claude, who writes it down |

     One that you did again leaves the list. One that waits for the jobs stays, and so does one that came to another amount this time. They don't stop you.

   Then run step 6 again, until it says "Nothing is left" or "The payments are right". **One that is forgotten is charged twice.**
8. **Tell people**, with the text below. Give them some hours to do again what is lost, cancelled lessons above all.
9. **Run step 6 once more, just before the jobs go on.** A payment that somebody had open can finish after the list said "Nothing is left". Put right what it names now.
   Then **switch the jobs `on`**: at most 20 hours after step 1, and before 8 pm if there are classes the next day ("The jobs stop", above).
10. **The two mornings after**, an "Error report:" says "Airwallex and HiCoach differ" and lists the payments, refunds and payouts of the lost hours. That is right. Send
    it to Claude, who looks for one that step 6 didn't name. It writes out 20, and every refund, and counts the rest. It lists no holds.

`bash live.sh check` and Google's alerts still look at the old database, `hicoach-live`. Claude changes them after. Delete the old one only when Claude says so.

**The text to send**, to all coaches and students (fill in the times). HiCoach has no button that writes to everybody: ask Claude for the way.

> A fault made HiCoach lose what happened between [2:05 PM] and [5:30 PM] on [Thursday 24 December]. We are sorry. Please open HiCoach and look at your lessons.
> Whatever you did in that time, do it again: a lesson booked, moved or cancelled, a package bought, a card or bank account added, a new password. If you
> joined in that time, please join again. A payment you made in that time goes back to your card. That can take some days.
> If you had cancelled a lesson and can't cancel it free now, write to us and we will put it right.

To put such a lesson right before it is charged: ask the coach to cancel it with the reason **I'm not able to make it**. The student then pays nothing. ("The student asked to cancel" would
charge a late one.) Less than 24 hours before the lesson the coach gets a penalty point for it: take it away on the coach's page in the admin panel.

Airwallex most likely keeps its fee on money that is given back (3.3% + S$0.50, so S$13.70 on S$400). HiCoach pays it, neither the student nor
the coach (M223, your answer of 24 Dec).

A coach gave a lesson that was booked in the lost hours? The student gets the money back, and HiCoach pays the coach by hand, once they say that they gave it (Q70, the same day).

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
  back a version (`live.md`, "Going back to the version before"). The database stays as it is. **Never run its steps backwards** (`db:rollback`,
  `db:migrate:down`): that throws away what was written since. Credit that somebody gave up by closing their account, for example, would count as credit again.
- **The oldest version that may be started again** on a newer database is `3d1bce099d` (pull request #2000, 25 Dec 2026), on the test site too. The
  first live version is newer. So on the live site, never go back to before the first live release. An older one can't read what newer ones
  write, or brings back a fault that is repaired, and money can go wrong:
  - before #1997, packages renew by themselves although staff have that switched off: the card of whoever had it on is charged;
  - before #2000, credit that somebody gave up by closing their account counts as open again: its coach can't close, and a coach who has closed isn't
    paid what is in their wallet, while staff are told to remove them;
  - before #1613, a student pays for the part of a lesson that staff had let go: "Pay now" takes S$80 where S$40 is owed;
  - before #1888 and #1892, an hour whose money went back to the card pays for the lesson once more if it is put on again;
  - before #1891, a refund that wasn't sent after all counts as sent: HiCoach bears what the bank takes, and the student reads that the money is
    going back;
  - before #1898, a refund for a bank's enquiry comes off the coach, although HiCoach still held that money;
  - before #1681, the wait after a coach's bank account changed is gone: the payout goes to the new account a Sunday early;
  - before #1695, a student who read "HiCoach gives the money back" is off staff's list for Stripe, so nobody sends it, and a lesson that is on
    again after a holiday is charged nothing. Copy staff's list first;
  - before #1877, a student who read "until 10 pm" can lose the lesson at the next run. Nothing is charged. Only while an approval is open after
    a stop of the cards;
  - before #1708, a dispute that ends meanwhile leaves HiCoach's fee wrong on the coach's yearly statement, also after coming forward again;
  - before #1781, somebody whose card was charged for a lesson link pays the distance charge of a place the coach picked later;
  - before #1876, a booking whose bank approval was closed with HiCoach can't be saved as ended;
  - before #1148, HiCoach opens again although staff closed it, and nobody is told: people can book and buy, and cards that staff had
    stopped are held and charged;
  - before #1546, money that the bank takes back comes off the coach, also what HiCoach still held of that payment;
  - before #1657, what a class didn't cost of money approved after it doesn't go back by itself: staff have to settle it;
  - before #1818, one report about a class place that nobody reported during the class breaks staff's Disagreements page for everybody;
  - before #937, one report about a class place breaks that page too, and the coach can withdraw the money it is about before staff decide;
  - before #1134, money taken early for a class place is kept whole: S$80 for a class that cost S$50, and all of it for a place given up in time;
  - before #1257, an hour given back for a lesson, and taken while the student's bank had the money, never comes back when HiCoach wins the dispute;
  - before #1573, money that staff sent back at Airwallex, and said the coach pays, comes off the coach again when the bank takes the payment back;
  - before #1561, a refund for a credit lesson with a coach who has left, which never arrived, is owed by the student when the bank takes the package's payment back;
  - before #1547, what HiCoach paid a coach because staff sent back too much isn't counted when the bank takes the payment back;
  - before #1237, an hour that came back when a coach cancelled isn't seen as part of its package when the bank takes that payment back;
  - before #1135, a distance charge that went back to the card counts as if it came off the coach's lesson;
  - before #1303, a class whose check for too few students never ran is charged while staff still have to ask the coach;
  - before #1555, money that HiCoach refunded for a bank's enquiry, and that the bank then takes too, comes off the coach twice;
  - before #1118, a class is charged while a student's report of rain still waits for the coach's answer;
  - before #1320, a refund that staff recorded for a bank's enquiry doesn't stay off the coach's wallet;
  - before #1318, a lesson that staff made longer than its credit can be cancelled or left unpaid, not owed;
  - before #979, the other students pay for a class that the coach missed;
  - before #1672, a new price or place that a weekly class's students were told of never starts;
  - before #1746, two lessons stopped by weather that pay for each other with their credit stop the charge for **every** lesson.
    Release the newer version again, and the lessons that waited are charged;
  - before #1744, a lesson that weather stopped can be paid twice, by card and with credit;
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
| Email | A code for a password doesn't come | Tries an email for about a day (25 hours at least), about every hour, so it comes late and once. A code is tried for a quarter of an hour; after that the person asks for another. You hear after a quarter of an hour |
| Sign-in with Google or Apple | "Google sign-in isn't available right now. Try again in a minute." Whoever is signed in stays signed in, and an email and password still work | Works again within seconds of Google or Apple answering. You hear after 10 minutes. **You can't sign in to the admin panel while Google is down** |
| Push (Firebase) | Phones stay quiet. The notices are in the app | Tries each 4 times, then leaves it: it doesn't come later. You hear at the first one given up. What a student could lose a lesson over is emailed after 5 minutes |
| Google Calendar | A lesson shows late in the coach's calendar, or a busy hour is missed. One slow calendar holds up the others for a minute at most | Tries every 15 minutes. You hear after an hour. **A coach can be booked over something in their own calendar meanwhile** |
| Place search (Google Maps) | "Place search isn't working right now. Type the place instead." | A typed place works for a booking, with no distance charge if the distance can't be measured. Changing a lesson's place can have to wait |
| Weather | No rain notice | Tries every 5 minutes. Coaches can still report rain |
| Photos and files | "Uploads aren't working right now. Try again soon." A coach's photo can be missing | Everything else works. You hear after 10 minutes |

**"Many password tries from one connection."** Nothing is down, and signing in goes on. A phone network that many people share can set it off, most of all in
the first week. Do nothing the first time. If it comes day after day, tell Claude.

**"No email goes out: Amazon refuses HiCoach's mail password."** This one doesn't pass by itself. You get it at the first refused email. The emails wait about a
day for the right password, then go by themselves, within about an hour. Put it in within that time. In Cloud Shell, paste this and then the password, which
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

Airwallex silent for hours was run on the same program (25 Dec 2026, 10 times faster than life). With 80 lessons to charge and 60 cards to hold, the runs piled up, took all 10 places,
and a code waited over 28 minutes. With one run of each at a time a code waits 2 seconds (with twice as many waiting, up to 2 and a half minutes), and when Airwallex is back every lesson is charged once. The week above
also ended right with Airwallex silent for 6 hours, or the jobs off for 5, from 30 moments each. A web server still answers in a second while 30 people
a minute book and wait 20 seconds each for Airwallex. At 60 a minute on one server everybody waits, up to half a minute.

Going back to an earlier time was tried on Claude's machine (24 Dec 2026), **not on Google Cloud**: a real PostgreSQL was put back to an exact second, and phones,
codes and waiting jobs were looked at on it. Then the week above was put back by 1 hour and by 20 hours, at 38 moments each, with a stand-in for Airwallex that
remembered everything. In the order above, all 76 ended with each card charged once, nothing left held and no payout sent twice. With step 7 left out,
13 of the 38 that went back 20 hours ended wrong (`backend/test/slow/set_back.rb`). Not tried: steps 2, 4 and 5 at Google and GitHub (how to try them once: `not-seen-yet.md`), the names of Airwallex's buttons, and whether
its list shows a payment within minutes.

The services failed one after the other in one made-up fortnight (26 Dec 2026, 8 coaches, 70 students, 6 runs): Airwallex gone for 3 hours in the
middle of Sunday's payouts, then a day of 20 seconds an answer with one in four lost, then a day in which 4 in 10 requests arrived twice and its messages came late and in the wrong
order; email gone for 24 hours; Firebase gone for an evening; the database failing in a busy hour; the jobs off for 5 hours. Every sum was equal at the end, and
nobody was charged, refunded or paid twice. The payouts were finished within 65 minutes of Airwallex answering again, slow as it was. After the
database and the jobs, all had caught up in about 10 minutes. The emails were the one fault: about 50 each time never went, because HiCoach gave up after 11 hours. It tries
for a day now: in the last 3 runs none was lost, and all had gone about an hour after email was back. Somebody whose card is missing can then get two days' reminders in one morning. An email that
isn't true any more by the time it leaves isn't sent: a request already answered, a lesson that is over, yesterday morning's list to you.

Not tried: the live server, Google's own alerts, a real phone, and Airwallex itself.
