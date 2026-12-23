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
3. **The server never starts demanding something new in a request.** Without it, the server does what it did before, or
   refuses with a sentence the person can act on. The app shows the server's own sentence.
4. **A migration only adds.** Taking away, renaming or demanding a column takes two releases: first the code stops using
   it, then it goes. `backend/test/db/release_safe_migrations_test.rb` stops the rest.
5. **A job's name and arguments keep working for one release,** and a new argument has a default. A job the old server asked for
   may run on the new worker. On the test site the jobs run inside the old server too, for some minutes. A job it doesn't know
   fails, and `LostJobs` runs it once more on the new one.
   So a job that moves money must be safe to run twice. Each one was made to fail at every line it passes and run again
   (2,797 failures, 23 Dec 2026, against test payments): nothing was taken, held, sent, refunded or earned twice.
6. **The server is released before the app.** An app never needs a server that isn't live yet.
7. **Each store release raises the version name** (below).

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

## Each store release

1. Raise the version name in `mobile/pubspec.yaml`, the part before the `+` (2.0.0, then 2.0.1 or 2.1.0). Codemagic raises only the
   build number. "App versions" in the admin panel compares names, so it can't tell two builds of one name apart. The
   first v2 release is 2.0.0, above v1's 1.1.3 (`joshua-steps.md`, O).
2. Write down the version the build was made from (the 40 letters and numbers of its commit). Going back needs it.
3. Write the record of what this app reads again, on that commit, once older apps are no longer let in:
   `REMEMBER_RELEASED_APP=1 bin/rails test test/lib/released_app_test.rb`, in `backend/`.
4. In the first release after the first three months, take the line "Had the old HiCoach app? Sign in the same way as before."
   off the sign-in screen (`mobile/lib/features/auth/sign_in_screen.dart`).
5. Raise "Oldest version allowed" (`joshua-steps.md`, K) only once the new version is in that store for everyone.

## Every press of "Live" is a release, also when you only switch the jobs

**Actions → Live** always does four things in this order: it stops the old jobs, prepares the database, changes the web server, then starts
the new jobs. With
**Which version** left empty it takes whatever the test site runs at that minute, and Claude merges at all hours. So "jobs `off`" with an empty
box can put code on the live server that nobody has tried there.

**On the night of the move, and in any emergency, type the version. The same one each time.**

- **Where it is:** Actions → Live → the newest green run → its summary, "Version:" and 40 letters and numbers. Copy all 40.
- **For the night** it is the version of the last dress rehearsal. Write it on paper beforehand. It must not be older than the version the app
  in the stores was built from.

**Have these ready before the night. Each is an answer you can't find at 2 am:**

| What | Where it comes from |
|---|---|
| The version above | The last dress rehearsal |
| The script `rehearsal.sh`, fetched new that day. An older one can stop at every `live import` with "Not understood: ." | `joshua-steps.md`, "Four things that come back in many steps" |
| `bash rehearsal.sh live setup`, done the day before, and its key with Claude | `live.md`, "The night" |
| Whoever stops the old app, awake, with a phone number | You |
| The block of download addresses for the last copy. **It works for one hour,** so it is made on the night, when you are ready to paste it. Too late? Ask for a new block: the copy itself is still there | Claude, once the copy is uploaded |
| The test app at an address of its own. Without it the last step, coach.hicoach.app, stops red | `staging.md`, step 2 |

The numbers after `import empty` (`rows=`, `people=`, `settled=`) can't be prepared: the refusal itself names them.

**What you see, and what to do.** Acted out on 23 Dec 2026 with the draft of the workflow against a stand-in for Google, stopped at each step:

| The run | What is true then | What you do |
|---|---|---|
| Green, "Jobs: OFF." | The jobs are off | Open `https://api.hicoach.app/up/jobs`: "Jobs are not running." Go on |
| Green, "Jobs: on, and running." | Everything runs the version in the summary | Compare the 40 letters with your paper |
| "Skipped" | Nothing happened | The two words `RELEASE LIVE` or the branch weren't right. Press again |
| Red, or you stopped it, with the jobs `off` | The summary says whether the jobs are off or may still be on | May they be on? Press again with the same words. `import empty` and the import refuse while the jobs are on |
| Red, and the summary says "THE JOBS ARE OFF" | The old jobs were stopped and the new ones didn't start. No lesson is charged and no notice goes out. The site itself works | Below, "Red, and the jobs are off" |
| Red at "The jobs worker", with the jobs `on` | The jobs count as on but don't answer | Press again. If it is red twice, copy the red line to Claude |
| Red: "No version to release" | Nothing was changed | The box was empty while the test site was being released, or fewer than 40 letters were typed. Type all 40 |

**Red, and the jobs are off.** Who sees it: whoever pressed the button, in the run's summary; and the `/up/jobs` alert emails staff within about
10 minutes. Press **Live** again with the same version and the jobs **`on`**. Not `as they are`: there are none to keep, so they would stay off.
If it is red again, press it with the version before, the jobs `on`, and send Claude the red line. Nothing is harmed within 20 hours, if
they are back before the first class of the day (`bad-days.md`, "The jobs stop"). Until then nobody gets the email that sets a new password.

**Nothing on this button can only be done once.** Pressed again with the same version, each stop came out as if it had never happened. What can't be
taken back on the night is in `cutover.md`, "Going back": the emails once the jobs are on, a payout, and the release in the stores.
If a paste in Cloud Shell stops: `cutover.md`, "If a step stops halfway".

**For a wrong charge, when each minute counts,** the button takes a few minutes, though the jobs `off` go first. Faster: `https://console.cloud.google.com`, project
`hicoach-live` → **Cloud Run → Worker pools → hicoach-live-jobs → Delete** **(the clicks aren't checked)**. What waits stays in the database. Then
press Live with the jobs `off` and the version typed.

## Going back to an older server

An older app on a newer server is what the rules protect. **A newer app on an older server is not protected.** Tried with
the app of 23 Dec on the server of 22 Dec: the coach's Home, a student's lesson page, packages, children and closing an
account didn't open. So:

- **Never go back past the version the app in the stores was built from.** Release a fix instead.
- **Put coach.hicoach.app back too,** by ticking it in the same run. It is always the newest app, so it breaks first.
- **To know before you go back,** Claude takes the newer app's `released_app_test.rb` and `released_app.json` (written on
  the commit that app was built from) into the older version's code and runs the test. It lists every key and address
  that app would miss. Nothing listed means that nothing the examples show is missing.

`live.md`, "Going back to the version before", has the steps, and the one release that must not be gone back past.

## A fault in the app

A rehearsal on paper, 23 Dec 2026: on day 3 after the move, chat closes the iPhone app each time it is opened. Nothing was uploaded.
The times come from where the last column says. Those marked "not checked" are not promises.

| When | Who | What | Where the time comes from |
|---|---|---|---|
| 0 min | A person writes in, or an "Error report:" email comes | Send Claude the words, the phone and the version (its student or coach page in the admin panel shows the version) | |
| 5 min | Any staff member | **App versions → The line on top of the app**, iPhones, up to version 2.0.0: "Chat isn't working on iPhones. For now, students use hicoach.app and coaches use coach.hicoach.app." It shows the next time each phone opens HiCoach | Tried in a browser |
| At once | Claude | Is it the server's answer that the app trips over? Then the server can be repaired alone, and no phone needs an update | |
| 1 to 2 hours | Claude, then Joshua | A repair on the server: the change and its checks (25 to 35 min), then **Actions → Live** (9 to 30 min on the test site, GitHub's queue included) | Measured on 23 Dec |
| 2 to 3 hours | Claude, then Joshua | A repair in the app: the change with a new version name (2.0.1), its checks (22 to 32 min), a build on Codemagic (about 45 min), and a try on a real phone from TestFlight | Measured, but the try |
| The same day | Joshua | Send it to Apple and to Google. **Apple:** also ask for an expedited review, with the steps that show the fault. **Google:** no such request is known (not checked) | |
| 1 to 2 days | Apple | Half of all apps are reviewed in under 24 hours, 9 in 10 in under 48 | Apple's review page, 23 Dec |
| Hours to some days | Google | Its review time was not confirmed | Not checked |
| Then | Joshua | Release to everyone at once, not in steps. On Apple that means no **Phased Release**, which takes 7 days | Apple's help |
| When it is in the store | Any staff member | Change the line: "Chat works again. Update HiCoach." Phones that update by themselves follow over days; how many was not measured | |
| Only if the old version does harm | Any staff member | Raise **Oldest version allowed** to 2.0.1 (`joshua-steps.md`, K), once it is in that store for everyone. Then take the line down | |

**A store can't put the version before back on a phone.** Google can stop a release that is on its way: who has it keeps it, and new
phones get the one before. **Never do that with the first v2 release:** the one before is the old app, which no longer works after the move.
Release a repair instead, and don't use steps for the first release for the same reason.
This is from extracts of Google's help; the page itself couldn't be opened from here on 23 Dec.

### What can be turned off from the server, today

| Part | When its service fails | What can be turned off at once | What can't |
|---|---|---|---|
| Card payments | The person reads that the card couldn't be checked and to try again. Nothing is taken twice (`bad-days.md`) | PayNow, Apple Pay and Google Pay, each alone, on hicoach.app: `LIVE_` settings in GitHub, then the Live workflow | Cards. Don't take the Airwallex keys away to stop them: refunds, held cards and payouts would stop too |
| Bookings | A refused booking says why. One cut off in the middle lapses and the student is told | Nothing. One coach can put a holiday in the app, so nobody books those days | All bookings. "Close HiCoach" (#1148) does it, and waits for Joshua (Q29) |
| Chat | "Couldn't load your messages." with **Try again**. The rest of the app works | Nothing | Chat alone. Use the line on top |
| Calendars | Google: tried again every 15 minutes, lessons go on. Apple: the phone writes them itself, the server plays no part | All of Google Calendar: `LIVE_GOOGLE_CALENDAR`, then the Live workflow. Lessons are then not written and busy hours not read, so a coach can be booked over something of their own | Apple Calendar on the phone. Each person can turn it off in Settings |
| One request of one broken version | | With a small server release: each phone app says its kind and version with every request (`X-HiCoach-App: ios 2.0.0 (41)`), so the server can refuse just that request, with a sentence and `"on_top": true`, which the app shows on top of the screen | A fault that never asks the server. Then only the line and an update help |

The line, the header and `on_top` work only in an app that has them, so they must be in the first v2 release.

### A phone too old for v2

v2 needs Android 7 or iOS 15. A phone below that can't get v2 from its store, and the old app stops on the night of the move.

- **Students and parents** use hicoach.app in the phone's browser. It is made of plain pages (not tried on a phone that old).
- **Coaches** use coach.hicoach.app on a newer phone or a computer. It doesn't open on an iPhone below iOS 15.6.
- **Coaches who sign in with Google or Apple** can't do that there yet: it asks for an email and a password. They write to hello@hicoach.app.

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
