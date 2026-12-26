# Releases and the phones that haven't updated

The server changes at once. A phone changes days later, when its owner updates the app. So for a while each new server
answers old apps, and for some minutes during a release the old and the new server run side by side on the same database.
These rules keep that safe. They come from trying it on 23 Dec 2026: the apps and servers of
16, 22 and 23 Dec against each other, on Claude's machine, in a browser. Nothing here was tried on a phone or on the live server.

## Seven rules for a change

1. **The API only adds.** A key, an address or a kind of value the app in the stores reads stays, and a key never starts
   being null. What is new gets a new name. `backend/test/lib/released_app_test.rb` stops the rest.
2. **A new word goes under a new key** when the app knows only some words of the old one: status, state, kind, scope,
   blocked, sent_by. An older app that meets a word it doesn't know there can't open the whole screen.
   No test stops this one. The first app refuses an unknown word in a lesson's `status` and `court_booker`, a move's
   `status`, `requested_by` and `scope`, the `state` of a time in the coach's picker, a request's `kind`, and the `state` of
   a card on the student's Home and Lessons. A new kind of request for the coach goes in a list of its own, as `class_no_show_reports`
   does. An older app doesn't show it, so whatever waits there must also end by itself.
3. **The server never starts demanding something new in a request.** Without it, the server does what it did before, or
   refuses with a sentence the person can act on. The app shows the server's own sentence.
   A check of what the person was shown (`shown`, `seen_starts_on`, `shown_place`) runs only when the app sends it.
4. **A migration only adds.** Taking away, renaming or demanding a column takes two releases: first the code stops using
   it, then it goes. `backend/test/db/release_safe_migrations_test.rb` stops the rest.
   A step may fill a new column, but never changes what an old one holds or means: the older jobs may run again after it, and would charge by
   the new meaning. That takes two releases too. No test stops this one.
5. **A job's name and arguments keep working for one release,** and a new argument has a default. A job the old server asked for
   may run on the new worker. On the test site the jobs run inside the old server too, for some minutes. A job it doesn't know
   fails, and `LostJobs` runs it once more on the new one.
   So a job that moves money must be safe to run twice. Each one was made to fail at every line it passes and run again
   (2,797 failures, 23 Dec 2026, against test payments): nothing was taken, held, sent, refunded or earned twice.
   An email's arguments count too. The old server may have queued one without the new argument, and then only a default helps: run once
   more, it fails again. The other way round, an old worker must be able to read what the new server queues, or fail so that `LostJobs`
   runs it on the new one. No test stops this.
6. **The server is released before the app.** An app never needs a server that isn't live yet.
7. **Each build handed to people raises the version name** (below), a test build too. The first test build is 2.0.0 (28), and the
   first store build is 2.0.1, so that "Oldest version allowed" can move the test phones to it. If another test build is made first,
   that one is 2.0.1 and the store's is 2.0.2. (Recommended: Claude's choice, 25 Dec 2026)

### Why the old jobs stop first

Tried on 23 Dec 2026: the server of 16 Dec beside the one of 23 Dec, on one database, with test payments and clocks 30 seconds apart.
Nothing was held, charged, refunded or paid out twice. But the older one didn't know what the newer one had begun to keep:

| What the older one did | What came of it |
|---|---|
| Its jobs renewed a package | It couldn't save the new one, had already marked the old one as renewed, and nobody tried again or told the student |
| Its jobs held and charged a lesson with a promo code | S$80 taken, not S$72 |
| Its jobs charged a lesson with a promo code that the newer one held | The student paid S$72, and the coach got S$68.40, not S$76.12 |
| It used credit that had been paid back | An hour was used again, and the coach was paid S$76.37 for it |
| Its web server was told of a dispute of a package | It answered Airwallex and kept nothing: a dispute of S$160 that HiCoach never heard of |
| Its web server was asked for a booking or a package | An error, and nothing was taken |

Every live version is newer than all of these, so none can happen there again as it did here. The next new thing can. Stopping the old jobs
first ends the first three for good. The old web server still answers for some minutes, so:

**After each release, look for a dispute HiCoach doesn't show.** In Airwallex, open the disputes, and compare those of today with **Disputes** in the
admin panel **(the clicks in Airwallex aren't checked)**. One is missing? Send Claude its id, not the student's name.

### Release at a quiet hour

Press **Live** when few people use HiCoach and no lesson is about to end, late in the evening for example. From the press until the run is
green, **staff decide no disagreement, give no refund and let nobody off what they owe.** The older server doesn't know what the newer one
has just begun to keep. Tried on 25 Dec 2026: with S$40 of S$80 let go on the newer one, the older one still took S$80.

Wait until the run is green before you go to bed: a red one can leave the jobs off, and classes the next day need them (`bad-days.md`, "The jobs stop").
Is something being charged wrongly right now? Don't wait for a quiet hour: do what `bad-days.md` says, at once.

**Nobody exports the live database, or runs a long search in it, during a release.** A step that changes a table waits until nobody is in the middle of
using it, and everybody who asks for that table then waits behind it. So a step waits 3 seconds, lets everybody through for 5, and tries again, 10 times
(`backend/config/initializers/patient_migrations.rb`). Tried on 26 Dec 2026 on Claude's machine: with a search left open for 15 seconds nobody waited longer
than 3, and the step was done by itself. Without a search, 13 steps on 57,000 made-up lessons took 2.5 seconds in all, and nobody noticed.

**Refused 10 times, the step stops the release**, after a bit more than a minute. The run is red at "Prepare the database", nothing of that step is kept,
and the version before goes on. The jobs were stopped before it, and the run starts the ones of the version before again. End the search and press **Live** again. Can't you find it? Ask Claude.

**Google's own backup each night, about 3 am:** Google's page "Cloud SQL backups overview" couldn't be opened from Claude's machine. Extracts of it say that a
backup takes the whole disk, and later ones only what changed. They don't say whether it makes a table wait **(not checked)**.

The first live release can't meet this: there is no older v2 server there.

## Each store release

1. Raise the version name in `mobile/pubspec.yaml`, the part before the `+` (2.0.1, then 2.0.2 or 2.1.0). Codemagic raises only the
   build number. "App versions" in the admin panel compares names, so it can't tell two builds of one name apart. The
   first v2 release is 2.0.1, above v1's 1.1.3 (`joshua-steps.md`, O).
2. Write down the version the build was made from (the 40 letters and numbers of its commit). Going back needs it.
3. Write the record of what this app reads again, on that commit, once older apps are no longer let in:
   `REMEMBER_RELEASED_APP=1 bin/rails test test/lib/released_app_test.rb`, in `backend/`.
4. In the first release after the first three months, take the line "Had the old HiCoach app? Sign in the same way as before."
   off the sign-in screen (`mobile/lib/features/auth/sign_in_screen.dart`).
5. Raise "Oldest version allowed" (`joshua-steps.md`, K) only once the new version is in that store for everyone.

**The first store release** also ends an allowance: the test build 2.0.0 (28), on Joshua's own phones only, can't ask "I'm 18 or over",
so the server makes an account for someone new who comes from it without the tick. The store app always asks. Once the store app is on
those phones, Claude takes the allowance out, in one pull request:

- `backend/app/controllers/api/v1/sessions_controller.rb`, at the end: `def adult? = !params.key?(:adult) || params[:adult] == true`
  becomes `def adult? = params[:adult] == true`, and the three lines of comment above it go.
- `backend/test/integration/api/v1/sessions_test.rb`: the test "an app that can't ask, and so sends no `adult`, still makes an
  account" now expects `409 adult_needed` and no new account.
- `docs/api/README.md`, "POST /api/v1/sessions/google": the sentence that starts "Without `adult` nobody is asked" goes.

**To check:** on the test site, build 28 can't make a new account any more, and somebody who has one still signs in.

## Trying an app that is out against a newer server

Claude does this in a copy of the code, before a release that changes many answers:

1. **What the app asks.** Take `backend/test` from the commit the app was built from, and run `test/integration/api` against
   the new server. Read each failure. Changed words and a second press that now answers as the first are fine. A refusal
   where there was none, or a key that is gone, isn't.
2. **What the app reads.** Keep every answer the new server's own tests get, and read each with the older app's models.

Done on 24 Dec 2026 with the app of 1cc4c5111 and the server of f05a56d21, about an hour of merges later: 1,244 tests of the
app's requests, 19 that read differently, none that harms. The app read all of about 5,600 answers. Some small answers (a link
to open, "done") were only compared by reading the code. Not tried on a phone.

## Before a release that changes money

Ask Claude to run the worlds, each with two new seed numbers: `backend/test/slow/worlds/README.md`. A made-up HiCoach lives
for weeks, and every cent is compared with what the stand-in for Airwallex took, gave back and sent. It takes about 2 hours
on Claude's machine and touches nothing outside it.

**Then the old and the new server side by side,** when there is an older one on live. Claude writes the few scripts for it again; they aren't kept here:

1. Run a world for some days with the older version's code, stop it at midnight, and keep what it holds in memory (its people, the clock, the
   stand-in for Airwallex, the waiting jobs).
2. Run `bin/rails db:migrate` with the newer code on that same database.
3. Go on with the newer code, with a second process of the older code on the same database. Both use one clock, one stand-in for Airwallex and
   one queue. For 4 or 5 days of the world each request goes to one of them at random. The jobs run on the newer one, as on live, and in
   some runs on both, as on the test site.
4. Then the newer code alone, until the world's books are compared.
5. The worlds don't press everything, so also compare by hand: `git diff OLD NEW -- backend/app/jobs backend/app/mailers` for changed
   arguments, and for each new column, what the older code does without knowing it.

Done on 25 Dec 2026 with 1798b35918 and 46d2639f5c: six worlds, 7,781 requests while both answered, every cent right. Step 5 found what the
worlds didn't: an email with a new argument, and the S$80 above. Not tried: Google's own switch from one to the other, and real Airwallex.

**Going back, and forward again.** Done on 26 Dec 2026 with 57ec7af589 and the oldest version tried on the test site, 3d1bce099d (`bad-days.md`):
two worlds, a week on the newer, a week on the older and two weeks on the newer again. Each switch was made with money held on cards and payouts asked for or
on their way, and in one world with packages half paid. Every sum was the same just before and just after a switch, and every cent was right at the
end. A world shows no fault that was repaired since and that it doesn't press: those come back for as long as the older version runs.

## Every press of "Live" is a release, also when you only switch the jobs

**For a wrong charge, when each minute counts:** the first lines of `bad-days.md`.

**Actions → Live** goes in this order: with the jobs `off` they are taken away first of all, else the old jobs stop first ("Why the old jobs stop first"). Then it prepares the
database, changes the web server, and starts the new jobs if there were any or you asked for `on`. One run at a time: a second press waits until the first is over.

**An email saying that HiCoach's jobs don't run is expected during a release.** The jobs are away for some minutes, and that alert looks every minute. It
matters only if the run is red, or if it hasn't cleared some minutes after a green run.

**Which version**, the box:

- **Empty:** the version that is live now. So switching the jobs on or off changes no code.
- **`newest`:** what the test site runs at that minute. For the first release, and for each one that brings something new.
- **40 letters and numbers:** that version. They are in Actions → Live → a green run → its summary, "Version:". Copy all 40.

**On the night of the move type the version, the same one each time.** It is on the list in `cutover.md`, "Have beside you on the night".

**What you see, and what to do.** Acted out on 23 Dec 2026 with the draft of the workflow against a stand-in for Google, stopped at each step:

| The run | What is true then | What you do |
|---|---|---|
| Green, "Jobs: OFF." | The jobs are off | Open `https://api.hicoach.app/up/jobs`: "Jobs are not running." Go on |
| Green, "Jobs: on, and running." | Everything runs the version in the summary | Compare the 40 letters with your paper |
| "Skipped" | Nothing happened | The two words `RELEASE LIVE` or the branch weren't right. Press again |
| Red, or you stopped it, with the jobs `off` | Its summary says which: "the jobs were switched off before it stopped", or "**THE JOBS MAY STILL BE ON**". With the second, cards may still be charged | Look at `https://api.hicoach.app/up/jobs`. If they are on, press again. `import empty` and the import refuse while they are |
| Red, and the summary says "THE JOBS ARE OFF" | The old jobs were stopped, or were being stopped, and the new ones didn't start. No lesson is charged and no notice goes out. The site itself works | Below, "Red, and the jobs are off" |
| Red, and the summary says "The database step stopped, so nothing was released" | The version before goes on, and its jobs are on again. The database may have been changed all the same, which does it no harm. Acted out on 26 Dec 2026 against the stand-in | Look at `https://api.hicoach.app/up/jobs` once more after 5 minutes. Then nothing is urgent. Copy the red line to Claude, and release again once it is put right |
| Red at "The jobs worker", with the jobs `on` | The jobs count as on but don't answer | Press again. If it is red twice, copy the red line to Claude |
| Red: "There is no version …" | Nothing was changed, and the jobs still run if they did. With the jobs `off` they are off already | A letter is wrong. Copy all 40 from the summary of the last green run |
| Red: "No version to release", or "Couldn't see which version is live" | No code was changed. With the jobs `off` they are off already | Type all 40. For the very first release type `newest`, and if the test site is being released just then, wait and press again |

**Red, and the jobs are off.** Who sees it: whoever pressed the button, in the run's summary; and the `/up/jobs` alert emails staff within about
10 minutes. Press **Live** again with the same version and the jobs **`on`**. Not `as they are`: there are none to keep, so they would stay off.
**Don't press "Re-run"**, GitHub's own button on the red run: it repeats what was asked the first time, so after `as they are` the run turns green and the
jobs stay off.
If the run stopped at "The old jobs stop", the old jobs may still be running and charging: `https://api.hicoach.app/up/jobs` says so.
If it is red again, press it with the version before, the jobs `on`, and send Claude the red line. Nothing is harmed within 20 hours, if
they are back before the first class of the day (`bad-days.md`, "The jobs stop"). Until then nobody gets the email that sets a new password.

**Nothing on this button can only be done once.** Pressed again with the same version, each stop came out as if it had never happened. What can't be
taken back on the night is in `cutover.md`, "Going back": the emails once the jobs are on, a payout, and the release in the stores.
If a paste in Cloud Shell stops: `cutover.md`, "If a step stops halfway".

## Going back to an older server

An older app on a newer server is what the rules protect. **A newer app on an older server is not protected.** Tried with
the app of 23 Dec on the server of 22 Dec: the coach's Home, a student's lesson page, packages, children and closing an
account didn't open. So:

- **Never go back past the version the app in the stores was built from.** Release a fix instead.
- **Put coach.hicoach.app back too,** by ticking it in the same run. It is always the newest app, so it breaks first.
- **To know before you go back,** Claude takes the newer app's `released_app_test.rb` and `released_app.json` (written on
  the commit that app was built from) into the older version's code and runs the test. It lists every key and address
  that app would miss. Nothing listed means that nothing the examples show is missing.

`live.md`, "Going back to the version before", has the steps. How far back you may go is in `bad-days.md`, "A release goes wrong".

## A fault in the app

A rehearsal on paper, 23 Dec 2026: on day 3 after the move, chat closes the iPhone app each time it is opened. Nothing was uploaded.
The times come from where the last column says. Those marked "not checked" are not promises.

| When | Who | What | Where the time comes from |
|---|---|---|---|
| 0 min | A person writes in, or an "Error report:" email comes | Send Claude the words, the phone and the version (its student or coach page in the admin panel shows the version) | |
| 5 min | Any staff member | **App versions → The line on top of the app**, iPhones, up to version 2.0.1: "Chat isn't working on iPhones. For now, students use hicoach.app and coaches use coach.hicoach.app." It shows the next time each phone opens HiCoach | Tried in a browser |
| At once | Claude | Is it the server's answer that the app trips over? Then the server can be repaired alone, and no phone needs an update | |
| 1 to 2 hours | Claude, then Joshua | A repair on the server: the change and its checks (25 to 35 min), then **Actions → Live** (9 to 30 min on the test site, GitHub's queue included) | Measured on 23 Dec |
| 2 to 3 hours | Claude, then Joshua | A repair in the app: the change with a new version name (2.0.2), its checks (22 to 32 min), a build on Codemagic (17 to 22 min in December, then up to 30 at Apple), and a try on a real phone from TestFlight | Measured, but the try |
| The same day | Joshua | Send it to Apple and to Google. **Apple:** also ask for an expedited review, with the steps that show the fault. **Google:** no such request is known (not checked) | |
| 1 to 2 days | Apple | Half of all apps are reviewed in under 24 hours, 9 in 10 in under 48 | Apple's review page, 23 Dec |
| Up to 7 days, sometimes longer | Google | Its review | An extract of Google's help, 23 Dec |
| Then | Joshua | Release to everyone at once, not in steps. On Apple that means no **Phased Release**, which takes 7 days | Apple's help |
| When it is in the store | Any staff member | Change the line: "Chat works again. Update HiCoach." Phones that update by themselves follow over days; how many was not measured | |
| Only if the old version does harm | Any staff member | Raise **Oldest version allowed** to 2.0.2 (`joshua-steps.md`, K), once it is in that store for everyone. Then take the line down | |

**A store can't put the version before back on a phone.** Google can stop a release that is on its way: who has it keeps it, and new
phones get the one before. **Never do that with the first v2 release:** the one before is the old app, which no longer works after the move.
Release a repair instead, and don't use steps for the first release for the same reason.
This is from extracts of Google's help; the page itself couldn't be opened from here on 23 Dec.

### What can be turned off from the server, today

| Part | When its service fails | What can be turned off at once | What can't |
|---|---|---|---|
| Card payments | The person reads that the card couldn't be checked and to try again. Nothing is taken twice (`bad-days.md`) | PayNow, Apple Pay and Google Pay, each alone, on hicoach.app: `LIVE_` settings in GitHub, then the Live workflow. All cards, for what is booked and what is new: **Close HiCoach** with "Hold and charge no card for what is booked" ticked. It stops new bookings too | Cards alone, with bookings open. Don't take the Airwallex keys away to stop them: refunds, held cards and payouts would stop too |
| Bookings | A refused booking says why. One cut off in the middle lapses and the student is told | All new bookings and purchases: admin panel, **Close HiCoach** (`staff-handbook.md`). One coach can put a holiday in the app, so nobody books those days | One kind of booking alone |
| Chat | "Couldn't load your messages." with **Try again**. The rest of the app works | Nothing | Chat alone. Use the line on top |
| Calendars | Google: tried again every 15 minutes, lessons go on. Apple: the phone writes them itself, the server plays no part | All of Google Calendar: Claude gives you the line that takes the two `live-google-calendar-` keys out of Secret Manager, then the Live workflow. Lessons are then not written and busy hours not read, so a coach can be booked over something of their own | Apple Calendar on the phone. Each person can turn it off in Settings |
| One request of one broken version | | With a small server release: each phone app says its kind and version with every request (`X-HiCoach-App: ios 2.0.0 (41)`), so the server can refuse just that request, with a sentence and `"on_top": true`, which the app shows on top of the screen | A fault that never asks the server. Then only the line and an update help |

The line, the header and `on_top` work only in an app that has them, so they must be in the first v2 release.

### A phone too old for v2

v2 needs Android 7 or iOS 15. A phone below that can't get v2 from its store, and the old app stops on the night of the move.

- **Students and parents** use hicoach.app in the phone's browser. It is made of plain pages (not tried on a phone that old).
- **Coaches** use coach.hicoach.app on a newer phone or a computer. It doesn't open on an iPhone below iOS 15.6.
- **Coaches who sign in with Google or Apple** can't do that there until `joshua-steps.md`, X, is done: it asks for an email and a password. They write to hello@hicoach.app.

`announcement.md` tells people so a week ahead. The "Update HiCoach" screen says the first two.

### A phone with too little space

Android refuses the update long before the phone is really full: it keeps a reserve free. The update itself takes about 30 MB.
Tried on 23 Dec 2026 with our release build on an Android 11 emulator:

| Kept free by the phone | Refused with | Worked with |
|---|---|---|
| About 300 MB (a small phone) | 200, 280, 320 and 340 MB free | 400 MB free |
| 500 MB (what larger phones keep, from memory) | 500, 540 and 580 MB free | Not tried above 580 |

The app that was there stayed as it was. So `announcement.md` says: free about 1 GB, then try again, or use the browser. What Google Play
itself says then was not seen, and nothing was tried on an iPhone.
