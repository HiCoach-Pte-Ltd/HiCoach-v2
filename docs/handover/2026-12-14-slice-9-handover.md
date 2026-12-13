# Handover: slice 9 (calendars: Apple Calendar through the iPhone), 14 Dec 2026

For Joshua, and for the next Claude Code session. Read `CLAUDE.md` first. The plan, with a Progress note for
every piece, is `docs/superpowers/plans/2026-12-13-slice-9-calendars.md`. This file was written on 14 Dec 2026,
after piece 7b was tried on the test site and piece 8 went to the lawyer as a draft.

## 1. Where things stand

Slice 9 is built apart from one pull request. Pieces 1 to 7b are merged (#387 to #394), and each was tried on the
test site as far as the test site allows. Piece 8, the privacy policy's Apple Calendar section, is draft pull
request #395 for the lawyer. It is not merged without Joshua's word, because a merge that touches `website/**`
publishes hicoach.app.

Nothing has run on an iPhone. The Swift that talks to the iPhone's calendar
(`mobile/ios/Runner/AppDelegate.swift`) has never been compiled. Its first compile is the Codemagic iOS build.
Google Calendar, built before this slice, has still never met a real Google account.

## 2. What was built

| Piece | What it does | Pull request |
| --- | --- | --- |
| 1 | The server holds "Apple Calendar is on, on this iPhone" and the times that iPhone says its person is busy. Those times block lesson times for a coach and show as "Busy for you" to a student | #387 |
| 2 | The server says what the iPhone's HiCoach calendar should hold: what to write, what to take away, whether to make the calendar again | #388 |
| 3 | The words for an iPhone's calendar, on the server and on hicoach.app (the page's Apple state with Turn off) | #389 |
| 4 | The app reaches the iPhone's calendar through a platform channel. No screen | #390 |
| 5 | Apple Calendar on the coach's calendar screen, with the calendars that block lesson times and Schedule's "Busy · Apple Calendar" label | #391 |
| 6 | Apple Calendar on the student's calendar screen | #392 |
| 7a | The booking answer carries the calendar card's words after a first booking (server) | #393 |
| 7b | The card after a first booking, in the app | #394 |
| 8 | The privacy policy's Apple Calendar section, for the lawyer | #395 (draft) |

How it works, in short:

- Apple Calendar is offered in the iPhone app only. A person uses Google Calendar or Apple Calendar, not both,
  and Apple Calendar on one iPhone at a time. Turning one on while the other is on asks first.
- An iPhone's connection is a row in `calendar_connections` with `provider` `iphone`, tied to the sign-in it was
  turned on in. Signing out, turning it off, a password change and the 30 days running out all end it.
- The app sends only the start and end of each busy time, from the chosen calendars. Events that are free,
  all-day, declined or cancelled are left out. What an event is called or says never leaves the phone.
- The HiCoach calendar on the iPhone is written by `GoogleCalendar::WriteLessons`, run against a stand-in client
  (`PhoneCalendars::Phone`), so Google and Apple follow the same rules. A coach's event deleted or moved on the
  phone is put back, and the coach is told. A student's deleted event stays deleted.
- The phone catches up when the app opens or comes to the front, every 15 minutes while it is open, and on a push.
  Nothing happens while the app is closed.
- A coach's default calendar blocks lesson times to start with, and he can tick others. The ticks stay on the
  phone, per login. A student uses the default calendar only.

Choices 1 to 17 in the plan are written into the spec under "Slice 9's choices", each "Recommended: Claude's
choice, 13 Dec 2026". Four were changed while building, and the spec has the changed text:

- Choice 9: signing in again on the iPhone finds Apple Calendar off, and turning it on is one tap. The app can't
  tell "signed out with it on" from "turned off on hicoach.app meanwhile".
- Choice 6: an event its organiser cancelled isn't busy.
- Choice 16: hicoach.app's page is titled "Apple Calendar" and says what turning off does above Turn off.
- Choice 15: the iPhone's button says "Choose a calendar", and the card stays on the screen the booking lands on
  until it is closed or the button is tapped. It never comes back on its own.

## 3. How it was checked

Every piece has tests, was merged with the automatic checks passing, and had a review on a second model. The
pull requests list the deliberate breaks, each caught by a test. Totals at the last merge: the backend suite
3,715 runs and the app's 1,679 tests, with no failures.

Tried on the test site after each merge:

- Pieces 1 to 3, through the API as Daniel (coach) and Lisa (student):
  - Piece 1: Daniel's turn-on got `409 calendar_other_on` while his sample Google connection was on, and `200`
    with `replace`. His busy hour showed in Schedule and made that start not free on Lisa's booking page. A bad
    span got `422`. Lisa sending to Daniel's phone got `404`. Turning off got `204`, and signed out got `401`.
  - Piece 2: Daniel's first sync put 16 lessons and the confirming sync had nothing to do. An event he deleted was
    put back and his bell read "Back in your Apple Calendar". Lisa's deleted event stayed deleted with no notice.
    Windows line endings in the notes counted as unchanged.
  - Piece 3: with Apple Calendar on, Daniel's calendar screen and Schedule said "Apple Calendar connected", and
    "on another iPhone" showed for a sign-in that did not turn it on.
- Pieces 4 to 7b, in the browser at coach.hicoach.app as Daniel and Lisa. The Apple part correctly does not show
  there. The screens were as before, no call went to the iPhone calendar endpoints, and the only console errors
  were the known CORS errors on the sample photos. Piece 5 also checked Schedule's `busy_label` on the server.
- Piece 7a: a sample person's booking answer carried `calendar_offer: null`, since the sample people have booked
  before.

Design checks are in the pull requests for pieces 3, 5, 6 and 7b. Keyboard focus was checked in the code only.

## 4. What was only covered by tests

The test site has no iPhone, no real first booking and no Google keys, so these were never seen working for
real. Each is covered only by tests, with `FakePhoneCalendar` standing in for the phone:

- The Swift EventKit code compiling, and everything it does.
- The iOS permission question, the "Add events only" answer, and "Open Settings".
- The HiCoach calendar appearing in Apple's Calendar app, with the right titles, places, notes and times (written
  in Singapore time), and being made again when the person deletes it.
- A busy event in the phone's own calendar blocking a time for Daniel and showing as "Busy for you" for Lisa.
- Signing out taking the HiCoach calendar off the phone, and the retry when access was refused at that moment.
- The catch-up on opening, on coming to the front, every 15 minutes and on a push.
- The first-booking card for a new account (a new account needs Google or Apple sign-in, which can't be done
  headless), and its stay-and-go rules.
- hicoach.app's Apple page and the privacy section at 390 and 1280 as a person sees them. Piece 3's check was
  headless screenshots. Piece 8's pull request says the page was rendered locally without its styles.
- VoiceOver, and a keyboard on the new screens.
- Google Calendar with a real Google account, still.

## 5. What waits on Joshua

The exact steps are in the roadmap's "Things only Joshua can do". In the order they are needed:

1. A Codemagic iPhone test build, then trying it on a real iPhone. This is the first compile of the Swift and the
   first real try of pieces 4 to 7b. As Daniel: turn on Apple Calendar, book and accept a lesson, move it, cancel
   it, delete an event in the HiCoach calendar, add a busy event in the phone's own calendar and see the time
   crossed out on the booking page. Then as Lisa, and sign out.
2. The lawyer's check of #395, then Joshua's word to merge it. A merge publishes hicoach.app.
3. App Store Connect's App Privacy answers, before the first App Store release with Apple Calendar: the app sends
   HiCoach the times a person is busy in their calendar, linked to their account, for the app's function, not for
   tracking.
4. Google Calendar's keys (`docs/deploy/staging.md`, step 11, then `STAGING_GOOGLE_CALENDAR`), his earlier step.
   Without them there is no real try of Google. After that, connect a Google account of his once in the coach app
   and on hicoach.app/account/calendar, then submit HiCoach for Google's approval of the Calendar permission. Until
   it is approved, at most 100 Google accounts can connect.

The test site's sample Daniel and Lisa no longer have their sample Google connections, because the trials turned
Apple Calendar on and off. A sample reload restores them.

## 6. Decisions made for Joshua

Each is marked Recommended in the spec's "Slice 9's choices" and listed under "Decisions made for Joshua" in the
roadmap. He can change any of them. Three need his eye:

- With Apple Calendar, a busy event Daniel adds on his iPhone blocks lesson times only after he next opens
  HiCoach, so a student can ask for that time meanwhile. Daniel can still decline. The screen says so (choice 8).
  A silent push could narrow the gap, but iOS decides when it runs. It is not built.
- Signing in again on the iPhone finds Apple Calendar off (choice 9, amended). Is one tap to turn it on again fine?
- The iPhone's card button says "Choose a calendar". The spec worded only the card's title.

## 7. What later slices must carry

- Slice 15 (the move from v1): its clean-up jobs must delete busy times and calendar rows when an account closes.
  The plan lists this as not in slice 9.
- `docs/data-retention.md` lists Google Calendar's tokens only. Busy times and the events written, Google's and
  the iPhone's, have no row. The policy is approved, so slice 9 did not edit it.
- At cutover the live backend needs its own Google OAuth client with the live return address. That goes in the
  cutover plan.
- The app's sync runs on a push (slice 8). A change to how pushes reach the app must keep it running.
- Not built, and only if Joshua wants it: a silent push that wakes the iPhone to bring its calendar up to date
  while the app is closed. Not built: busy times from an Android phone's own calendars, and event names on Schedule.
- Known limits, each marked `shortcut:` in the code: a first sync whose answer is lost while the phone already
  had an old HiCoach calendar can leave an earlier connection's events there; two events with one key; an edit
  made in the seconds between the two syncs is written again as HiCoach had it, without a notice.
- If the sign-in ends between disconnecting Google and saving the iPhone row, the person is left with neither
  calendar and turns one on again. Low risk.

## 8. Workspace gotchas

- GitHub's checks run on Linux, so a Swift mistake shows only in the Codemagic iOS build. Read that build's log
  first when it fails.
- A trial on the test site that turns Apple Calendar on replaces the sample Google connection of that person.
  Load the sample world again afterwards if the connection is wanted.
- The website's checks build `privacy.html` from `website/build.py`. Edit `build.py` and rebuild. Do not edit the
  built page by hand.
