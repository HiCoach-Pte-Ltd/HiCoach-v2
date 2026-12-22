# Handover: slice 7 (the student and parent app), 17 Dec 2026

For Joshua, and for the next Claude Code session. Read `CLAUDE.md` first. The plan, with a Progress note for
every piece, is `docs/superpowers/plans/2026-12-11-student-app.md`. The plan for the website half is
`docs/superpowers/plans/2026-12-08-slice-7-student-side.md`. This file was written on 17 Dec 2026, the day
piece A5 (the card and the bank's approval in the app) was merged as #437. A5 was the last piece.

## 1. Where things stand

Slice 7 is built. A student or parent can do in the phone app what they can do on hicoach.app: look, book, change
a lesson, pay, message the coach, manage children and holidays, and report a problem. All ten pieces of the
app's plan (A1 to A10) and piece 7 (links that open the app) are merged.

Nothing has run on a real phone. The card screens, the bank's approval step and links that open the app have only
met tests and a browser build. Section 4 says what that means. The first real try is a Codemagic test build on
Joshua's phone, then the card trial in section 5.

Some pieces were tried on the test site, in the published app in a browser at 390px wide, as Lisa and Daniel.
Pieces A5 and most of A7 (merged 16 and 17 Dec) were not. Section 3 lists which.

## 2. What was built

The website half came first (8 to 12 Dec). The app's screens use the same services, so the website and the app
say the same things.

| Piece | What it does | Pull requests |
| --- | --- | --- |
| Website, pieces 1 to 6e | hicoach.app's student side: Home, cancelling, moving, booking from a coach's page, children and a second parent, holidays, another time for a skipped week, weather, "My coach didn't show up", Report, History | #90, #102, #104, #108, #114, #119, #121, #131, #135, #140, #142, #144, #149, #155, #202, #208, #210, #232, #234, #236, #238 |
| Website, new look, pieces 1 to 7 | The pages look like the app: four tabs, a lesson's page, the chat, a coach's booking page, Account pages, links, group classes, payments, sign-in | #335, #339, #341, #343, #344, #345, #347, #349 |

The app, piece by piece:

| Piece | What it does | Pull requests |
| --- | --- | --- |
| A1 | The drawings: 15 screens, then 2 more and simpler words, then the accept and decline screens. Joshua agreed them before any app code was written | #241, #244, #271 |
| A2 | The server says which side a login has (coach, student or parent, or new). A new person is asked once. Four student tabs, a changeover between sides, and the last side kept on the phone | #270 (server), #274 (screens) |
| A3 | Home, Lessons (Coming up, History) and a lesson's page, with "Waiting for you" at the top of Lessons | #276 (server), #290 (screens) |
| A4 | Changing a lesson: cancel (the cost is said first), move, answer the coach's request, take a request back, and the weekly lesson's choices | #300 (server), #303 (screens) |
| A5 | "Your card": see the saved card, add or change it, pay what is owed. "Approve your payment": the bank's step for a lesson or a class place, inside Airwallex's own card screen. Every button that used to open hicoach.app for a card now opens these | #426 (server, with four money fixes), #437 (screens) |
| A6 | Booking: length first, times on the hour and half hour, the custom time, the details step and the money line, the weekly question, and the weekly request's own page | #305, #307, #308, #310, #311, #313, #314, #315 |
| A7 | What the coach sends: decline (#317, #324), accept (#414, #425), a group class's page, leaving and the waiting list (#325, #326), joining a class (#435, #439), "Your packages" and auto-renew (#427, #431), buying a package from its link (#444, #447), package notices opening the app (#450) | as listed |
| A8 | Messages: the list, the chat, "Seen", report and block, and the live connection | #328 (server), #330 (screens) |
| A9 | Account: the tab and "Your children" (#333, #336), Holidays (#350, #352), another time for a skipped week (#353, #354), Google Calendar (#355, #356) | as listed |
| A10 | When something goes wrong: weather (#357, #358), "My coach didn't show up" (#359, #360), Report with photos and PDFs (#361, #362) | as listed |
| Piece 7 | Links that open the app, and Android's install referrer (a Google Play link that names a coach opens that coach after a fresh install and sign-in) | #364 |
| After | Fixes found in review: large text and screen reader fixes (#428), a moved lesson keeps its times and a report sent twice shows the lesson (#453), the class sheet marks who has a place (#455) | #428, #453, #455 |

Apple Calendar on the student's calendar screen (#392, #394) belongs to slice 9. Find a coach, reviews and
favourites in the app belong to slice 11.

How it works, in short:

- The app calls `/api/v1/student/...`. That API calls the same services as hicoach.app's pages. The app shows the
  sentences it is given and works out no money, credit, deadline or sentence itself.
- A login that isn't the right person's lesson gets `404 not_found`, as on the website. Tom, Chloe's second
  parent, can act on a lesson Lisa booked. Anything that books, pays or cancels was tested sent twice.
- The card number never reaches HiCoach. Airwallex's own screen (`airwallex_payment_flutter`, version 0.4.0)
  takes it. The app sends back only an id, and the server asks Airwallex whether it worked.
- The card screen can't open in a browser. In the browser build, "Your card" and "Approve your payment" show one
  line that links to the same page on hicoach.app.
- A refusal that used to say "do this on hicoach.app" for a card, a lesson owed or a bank's approval now opens
  the app's own screen (`cardScreenFor` in `mobile/lib/app/web_links.dart`).
- When Tom's lesson is held on Lisa's card and her bank wants approval, Tom sees the line and no button.

## 3. How it was checked

Every piece has tests, was merged with the automatic checks passing, and had a review on a second model. The
pull requests list the deliberate breaks, each caught by a test. At #437's merge, the backend suite ran 4,218
tests with no failures and the app's suite 1,918 tests, all passing.

Screens were checked at 390px wide, and at 200% text size where the pull request says so. The anti-slop
report is in each pull request.

Tried on the test site (the published app in a browser, as Lisa and Daniel), with what was reached:

- A2 to A4, 11 and 12 Dec: signing in, the four tabs, Home, Lessons, a lesson's page, cancelling, moving,
  Daniel's request.
- A6, 12 Dec: booking with the custom time, the weekly request's page, Daniel declining.
- A7, 12 Dec: declining a lesson the coach sent, a class's page and cancelling a place.
- A8, 12 Dec: the chat with Daniel answering live, "Seen", report and block.
- A9, 12 Dec: Account, children (add and remove), Holidays (set and remove), another time for a skipped week
  with Daniel declining, Google Calendar's screen as Google's return opens it.
- A10, 13 Dec: weather before the start, "My coach didn't show up" with a take-back, and Report with words only.
  A cancelled lesson that still showed an old weather "no" was found there and fixed the same day.
- The website pages, 12 and 13 Dec: phone and computer width, keyboard order, no sideways scroll. Piece 7's
  web part (the "The HiCoach app" box with the two store buttons) was tried signed out.

Tried a different way:

- Joining a class in the app (16 Dec): in the browser build at phone width against a local server.

Not tried on the test site: A5 (the card and the bank's approval), accepting a lesson in the app, buying a
package, "Your packages", and the 16 Dec class changes. They have tests and review only.

## 4. What was only covered by tests

The test site has no phone, no real Airwallex card form and no file storage. These were never seen working for
real:

- Airwallex's card screen on an iPhone or Android phone: adding a card, paying what is owed, closing it halfway.
- The bank's approval step opening and coming back to the app, and what happens when the network drops right after
  the bank approves (the person may have to type the card again).
- Whether Airwallex's form offers "save this card" on "Approve your payment", which the app doesn't want.
- What Airwallex's form shows for an amount of 0 when adding a card.
- Links that open the app: iPhone Associated Domains, Android's verified links, and the Google Play install
  referrer. They have met fakes in tests only.
- Photos and PDFs on a Report (no file storage on the test site). Asking for an upload link answers "Uploads
  aren't working right now."
- Google sign-in and Apple sign-in on the test site (not set up there). Google Calendar with a real Google account.
- Accepting a lesson, buying a package and turning auto-renew on, in the app, on the test site.
- Weather during a lesson (picking when play stopped), "Daniel did come", Tom reporting, and the 48 hours running
  out. Tests cover these.
- Keyboard order in the app, and VoiceOver and TalkBack. The app has Semantics labels, 44 to 48px tap targets
  and tests at 200% text, but no screen reader has been run. A5's pull request says visible focus was not checked
  by keyboard.
- The Android and iOS release builds of the card changes (no SDK on the build machine; the checks don't build
  them). Android's activity is now a `FlutterFragmentActivity` and `proguard-rules.pro` keeps Airwallex's classes.
  Both are unseen in a release build.
- Push opening these screens (slice 8) has never reached a phone.

## 5. What waits on Joshua

The exact steps are in the roadmap's "Things only Joshua can do". In the order they are needed:

1. A Codemagic test build on a real iPhone and a real Android phone. Everything on a phone starts here.
2. The card trial, as Lisa with Airwallex's test cards. Six checks:
   1. Add a card in "Your card". Nothing is taken, and a lesson can be charged later with Lisa not there.
   2. A card whose bank asks for approval opens the bank's step and comes back to the app.
   3. A card not issued in Singapore is turned away.
   4. Closing the card screen halfway saves nothing and takes nothing.
   5. On "Approve your payment", does the form offer "save this card"?
   6. What the form shows for an amount of 0.
   If check 1 or 2 fails, the plan says to stop and go back to Joshua. The website's page is the way out.
3. Try links on the same build: tap a booking page link and a lesson link, and install from a booking page's
   Google Play button on Android.
4. Turn on Associated Domains for `com.app.hiCoach` in the Apple developer account, so Codemagic's signing
   profile carries it. Without it the iOS build's signing can fail.
5. At the move to v2, keep `/.well-known/apple-app-site-association` and `/.well-known/assetlinks.json` served as
   they are. They come from the live Firebase setup, not from this repo, and nobody has checked them against v2's
   signing. Without them links open the browser.
6. The test site's file storage (`docs/deploy/staging.md`, step 5, then `STAGING_MEDIA_BUCKET`), to try photos
   and PDFs on a Report.
7. Airwallex's messages to the test site (`docs/deploy/staging.md`, step 9), to try refunds, disputes and payouts.
8. Try one refund in Airwallex's test system, and the other Airwallex checks listed in the roadmap, before launch.

### Questions for Joshua

These are open in the roadmap's "Questions for Joshua". The first three change what the app does.

- Airwallex's card screen took money that HiCoach only meant to hold for a lesson still ahead. Should HiCoach
  send it back at once and hold the card again? Recommended: yes. Until then staff see an error line and the
  payment stays "waiting for the bank".
- Should hicoach.app get the student app's shorter words too? Recommended: yes, as its own piece.
- Should a "Student didn't show up" button exist? Without it no-shows can't be counted.
- Which of the student pages' other 17 design findings should be fixed? (`docs/reviews/2026-12-09-student-pages-design-audit.md`.)
- A holiday has no maximum, and a last day in a far year (9999) can stall the server, on hicoach.app and in the
  app. Recommended: the last day within 1 year of the first.
- When Tom adds Chloe back for one week of a weekly class Lisa booked, should only that week be his? Today the whole
  class moves to Tom and Lisa is not told. Recommended: only that week.
- Should "Tell me when there's a place" need a saved card? As built it does.
- A student who paid a month of a group class keeps the place when the month ends and moves to paying per class
  without a notice. Monthly payments are taken out, so this matters only for old places. Keep it?
- Large text and the tab bars: the labels stop growing at 120% so "Messages" and "Account" stay whole. `docs/brand.md`
  says don't clamp text, so this waits for his word.

### Choices made for Joshua

These are written in `docs/requirements.md` as "Recommended: Claude's choice", dated 11 to 17 Dec. Each stands
until he changes it. Skim them by section:

- "Student screens in the phone app, 11 Dec 2026": the tab bars' text limit (16 Dec, above).
- "The length of a booked lesson", "A custom time" and "Simpler booking screens": how booking looks and works in
  the app and on hicoach.app (12 Dec).
- "A lesson the coach sends": the app's screen for it, declining, and accepting in the app (12 and 16 Dec).
- "Chat, 8 Dec 2026": the student's chat in the app, its server and its screens (12 Dec).
- "Student side, 8 Dec 2026": the Account tab and children, holidays, another time for a skipped week, Google
  Calendar, weather, "My coach didn't show up", Report with files (12 and 13 Dec), and whose card the bank
  approves when Tom books (16 Dec).
- "Group classes": the class page, the join sheet and the waiting list in the app (16 Dec).
- "Lesson packages": "Your packages", asking before a renewal charges the card, the package link screen, and
  where package notices open (16 Dec).
- "Payments": the words after a weather "no", and the credit line after a late cancellation (16 Dec).
- The card and the bank's approval in the app (16 and 17 Dec): the sentences the browser build shows, and a refusal
  that names the card page or an approval opening the app's own screen.
- "How the deep links were built" (13 Dec): which links open the app and which stay in the browser.

## 6. What later slices must carry

Open items on the student side, from the roadmap's "To fix" and the plan:

- A month of classes opened hicoach.app (nobody can pay monthly any more). A package's bank approval and "Bring a
  friend" are in the app since 22 Dec. The booking screen's "blocked" button before sending opens hicoach.app. A5's pull request lists these.
- Links in emails and push notices that point at `hicoach.app/account/card` (the urgent emails "Check your card"
  and "Pay now", in `backend/app/services/emails/urgent.rb`) open the browser, not the app. The app's address list
  (`appScreenFor`) leaves the card and payment pages out on purpose, and Android's verified links do too. On an
  iPhone the browser opens inside the app. Moving them in needs both lists changed and the live
  `apple-app-site-association` file to list the paths.
- Link and package pages send people to `/account/card?return_to=...` on hicoach.app. Those pages stay web pages.
- On an iPhone, coming back from the card page in Safari's view inside the app may not read the booking screen
  again, so a new card may not show until the screen is opened again. Not tried on a phone.
- On an iPhone, Google Calendar's way back to the app after connecting is a hicoach.app address, and every
  hicoach.app address now opens the app. Connecting a calendar on an iPhone hasn't been tried since.
- A student whose browser note ran out, and who comes back from Google's page in a browser where they aren't
  signed in, lands on the coach app's calendar screen. Rare.
- The app's `/explore` link opens on Android now. On an iPhone it opens only once the live
  `apple-app-site-association` file lists `/explore`.
- The student app's push gaps: opening the right screen from a notice was built in slice 8 and has never reached a
  phone. Any new kind of notice needs its words in `Push::Words` and its screen in the app's address list.
- Slice 15 (the move from v1): at cutover, everyone moved gets the student screens at once, and the live app's
  students install the new app. The sign-in at hicoach.app/home replaces the test site's address.
- The 17 findings of the student pages' design audit not yet picked.
- A hold that Airwallex's card screen turned into a charge is not sent back (question above).
- If the network drops after Airwallex approves but before the app tells the server, the person types the card
  again. A `save_card` session (amount 0) comes without `auto_capture`, so the app can't check it there. Confirm
  both after the card trial.

## 7. Workspace gotchas

- Airwallex's card screen can't be tested headless. Only a phone build shows it. Widget tests use a fake of the
  card form (`card_form.dart`) and a test checks the app refuses an answer with a missing `kind`, `environment`
  or `auto_capture`.
- The app's browser build is the coach app at coach.hicoach.app. The student side shows there, with a login that
  has a student side. Lisa signs in with the sample coach's password. A sample reload gives Lisa's lessons back.
- Chat's live connection doesn't pass through Claude's network, so the browser build falls back to asking every
  20 seconds. Open a chat from an ordinary browser once to see it live.
- A student's disagreement files can't be tried on the test site until its file storage is set up.
- Timer-based app tests can fail when the backend suite runs at the same time on one machine. Run them apart
  before calling a failure real.
