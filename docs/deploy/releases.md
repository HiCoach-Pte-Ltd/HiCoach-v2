# Releases and the phones that haven't updated

The server changes at once. A phone changes days later, when its owner updates the app. So for a while each new server
answers old apps, and for some minutes during a release the old and the new server, and the old jobs worker, run side by
side on the same database. These rules keep that safe. They come from trying it on 23 Dec 2026: the apps and servers of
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
5. **A job's name and arguments keep working for one release,** and a new argument has a default. The old worker runs for
   some minutes after the new server starts. A job it doesn't know fails, and `LostJobs` runs it once more on the new worker.
   So a job that moves money must be safe to run twice. Each one was made to fail at every line it passes and run again
   (2,797 failures, 23 Dec 2026, against test payments): nothing was taken, held, sent, refunded or earned twice.
6. **The server is released before the app.** An app never needs a server that isn't live yet.
7. **Each store release raises the version name** (below).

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
