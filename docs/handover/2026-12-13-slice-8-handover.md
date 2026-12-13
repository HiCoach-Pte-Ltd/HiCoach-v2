# Handover: slice 8 (notifications), 13 Dec 2026

For Joshua, and for the next Claude Code session. Read `CLAUDE.md` first. The plan, with a Progress note for
every piece, is `docs/superpowers/plans/2026-12-13-slice-8-notifications.md`. This file was written on 13 Dec
2026, after piece 12 was tried on the test site.

## 1. Where things stand

Slice 8 is built and merged. All 12 pieces are on `main`, and each was tried on the test site as far as the
test site allows. No notice has reached a real phone yet. That waits on Joshua's steps in section 5.

## 2. What was built

| Piece | What it does | Pull request |
| --- | --- | --- |
| 1 | The server records the phone each sign-in uses | #366 |
| 2 | The app asks once for notifications and tells the server the phone | #367 |
| 3 | The server sends through Firebase, or only records what it would send. The admin panel shows "Phone notices" | #368 |
| 4 | The app opens the right screen when a notice is tapped, and reads fresh data when one arrives in front | #369 |
| 5a | Words for every kind of notice | #376 |
| 5b | New chat messages arrive as a push, unless the chat is open | #377 |
| 6 | Reminders for requests waiting on an answer, every minute | #378 |
| 7 | The student's lesson reminder and the coach's 8 pm daily briefing | #379 |
| 8 | The alarm when the app is closed: full-screen on Android, time-sensitive on iPhone | #380 |
| 9 | The briefing screen | #381 |
| 10 | The Notifications settings screen and the briefing switch | #382 |
| 11 | Someone whose phone got the push does not get the urgent email too | #383 |
| 12 | The list of notices, and a bell with the unread number on both Homes | #384 |

## 3. How it was checked

Every piece has tests and was merged with the automatic checks passing. The review fixes for each piece are
in the plan's Progress notes.

Tried on the test site, through the API and in the browser, as Daniel (coach) and Lisa (student):

- Pieces 1, 3, 5a, 5b, 6, 7, 10 and 11: the calls answered as expected, including the refusals (the wrong
  person, a bad value, signed out). The details are in the plan's Progress notes.
- Pieces 2, 8 and 9, in the published coach app in the browser: no notifications question and no phone sent
  to the server there, signing in and out cleanly, and the briefing's address sending the browser to Home.
- Piece 12, 13 Dec 2026, 16:36 UTC. Daniel's unread number was 62. Lisa asked for a lesson and it went to 63.
  Daniel's list had 30 rows and a next page, newest first, and the top row was the booking request, opening
  Requests. Daniel declined, and Lisa's list showed "Lesson not booked", on the student side. Opening a row
  brought the number down once and a second open left it alone. Lisa could not mark Daniel's row (404). Odd
  page values answered 200 and signed out answered 401. At 390px the bell shows on both Homes ("Notifications,
  62 unread" for Daniel), opens the list with unread dots, and a tapped row opens the right screen and lowers the
  number. The only console errors were the known CORS errors on the sample photos.

## 4. What was only covered by tests

The test site has no Firebase and no phone, so these were never seen working for real:

- A push reaching a phone, on Android or iPhone, with the app closed, open or in the background.
- The alarm over the lock screen, its sound, and silent mode.
- The briefing screen from the 8 pm push, and the Android 14 full-screen question.
- A push arriving while the app is open, and the bell's number changing then.
- The reminder times and the 8 pm briefing running on the clock. The tests cover the timing rules. The test
  site's pushes are "recorded only".
- The admin panel's "Phone notices" (staff sign in with Google only, so it can't be opened headless).
- VoiceOver and TalkBack.

## 5. What waits on Joshua

The exact steps are in the roadmap's "Things only Joshua can do". In the order they are needed:

1. Firebase's six values into the Codemagic group `hicoach_app_config`, so a test build can start Firebase.
2. "Push Notifications" and "Time Sensitive Notifications" on the App ID `com.app.hiCoach` in the Apple
   developer account. Without them Codemagic's iOS signing fails.
3. An APNs key in Firebase, if the live app has only a certificate there. Without it iPhones get nothing.
4. `docs/deploy/staging.md`, step 12, so the test site sends through Firebase. Until then its pushes are
   "recorded only".
5. Google Play's full-screen notice declaration, before any Android build with the alarm goes to Google Play.
6. A Codemagic test build on a real iPhone and Android phone. Then allow notifications and have Daniel get a
   booking request with the app closed, with the sound on and on silent. That is the first real try of
   slice 8.

## 6. Decisions made for Joshua

Each is marked Recommended in the spec's "Slice 8's choices" and listed under "Decisions made for Joshua" in
the roadmap. He can change any of them. Four questions are new and are in the roadmap's "Questions for
Joshua":

- Requests waiting for weeks are reminded every 4 hours. Should that slow down?
- Over the lock screen, the briefing and the request alarm show names. Is that fine?
- If putting the urgent email in the queue fails after it was claimed, the email is lost rather than sent
  twice. Should it be the other way round?
- On a 390px phone the coach's header wraps "Good morning, Mei" to two lines now that the bell sits there.
  Keep it, or change the layout?

The coach Home overflowing at 2x text is still open under "To fix".

## 7. What later slices must carry

- Slice 15 (the move from v1): "Add your card to keep your lesson" for cards that did not move is built on
  this slice's push and urgent email. At cutover the live server's service account needs the same Firebase
  role as the test site's (step 12).
- Slice 15's clean-up jobs must delete notices and push records after 90 days (`docs/data-retention.md`). The
  list only shows the last 90 days, but nothing deletes the rows yet.
- Not built, and nothing settles it: a notice when a saved card's permission ends.
- Not built: emailing a new chat message. The spec says two things, and the roadmap asks Joshua.
- Any new kind of notice needs words in `Push::Words`, a side, and a line in the tests that walk every kind.
- The notices list uses offset pages (a `shortcut:` comment). Move to a cursor if a login gets thousands of
  rows.

## 8. Workspace gotchas

- `git checkout db/schema.rb` after a migrate check throws away hand edits to that file. Commit or copy the
  edit first.
- Any new call Home makes needs a reply in `session_test`'s expired-token test, or that test fails.
- Timer-based mobile tests can fail when the backend suite runs at the same time on one machine. Run them
  apart before calling a failure real.
- In this Riverpod setup an invalidated `AsyncNotifier` keeps the same instance. A late async result needs its
  own counter, or it overwrites a newer one.
