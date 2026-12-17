# Slice 7: the student screens in the phone app

Plan of 11 Dec 2026. Joshua answered its four questions the same day. The answers are in the spec,
`docs/requirements.md`, under "Student screens in the phone app, 11 Dec 2026". The rules for what
each screen does were settled for the website and are in the spec under "Student side, 8 Dec 2026".
This plan changes none of them.

**Goal:** a student or parent can do in the phone app everything they can do on hicoach.app today.

**How:** a JSON API under `/api/v1/student` calls the same services as the website's pages
(`backend/app/services/student`, `requests`, `reschedules`, `lessons`, `payments`, `chat`). The
Flutter app shows the sentences it is given. The rules and the wording stay in one place.

## What exists today

- Before this plan the app had coach screens only, and every login was made a coach at once. Piece
  A2 fixed this; it must be on people's phones before any student is asked to install the app.
- `GET /api/v1/me` gives a login's `roles`. They don't settle who someone is: someone whose only
  booking was asked for on a coach's booking page has no role yet.
- The website has every student page, and the services behind them write the sentences. Some
  sentences are in the views instead ("Your card" and the booking page, for example). The piece that
  needs one moves it into its service first, so the page and the app can't disagree.
- `Student::Home` gives each item the address of a web page. The app needs the kind of thing and its
  id as well, so that it can open its own screen.
- The app's chat, live connection, month and day pickers, lesson card, file picker and Google
  Calendar screens were built for coaches and can be used again.

## Pieces

Each is at least one pull request. A piece with server work and screens is two: the server first,
then the screens on a new branch from `main`. The order is Recommended, for Joshua to change.

1. **A1, the drawings.** Home, Lessons, a lesson's page, choosing a time to book, "Your card",
   Messages, Account, and the question a new person is asked. Phone size, in the coach app's style,
   on a canvas of their own beside area 1 (`design/`). The same sample week: Lisa Moh, her daughter
   Chloe, and Daniel Reyes. **No app code is written until Joshua has agreed the drawings.**
2. **A2, signing in and the two sides.** The server says which sides a login has
   (`Identity::Sides`: a coach profile; a lesson, request, link, class place, credit, child or chat
   as a student or parent). A login with neither is asked once. The four student tabs, the
   changeover in Account and in the coach's settings, and the last side used, kept on the phone.
   `BecomeCoach` runs only when someone picks "I'm a coach" or sets up coaching themselves.
   Server done 11 Dec 2026: `sides` on every user, and `POST /api/v1/student/profile`. The
   screens done 11 Dec 2026: the question, the four tabs, changing over, and the last side used. Home,
   Lessons and Messages say their content is on hicoach.app until A3 and A8.
3. **A3, looking.** Home, the Lessons tab (Coming up and History), and a lesson's page with nothing
   to press yet except opening the map. Server done 11 Dec 2026: `GET /api/v1/student/home`,
   `lessons`, `lessons/history` and `lessons/:id`, on the same records as the website
   (`Student::Agenda`, `Student::History`, `Student::LessonPage`), with the app's shorter words in
   `Student::App`. The screens done 11 Dec 2026. A lesson's page doesn't carry the coach's request, a
   report or a disagreement yet: A4 and A10 add them with their buttons. Until then each place says
   "on hicoach.app for now" (`student_page.dart`): A4 takes the line off a lesson's page, A5 off a
   payment, and A4 and A7 off "Waiting for you". Only a lesson's card opens something; A6 opens a
   weekly request, A7 a lesson link and a class, A9 a skipped week. Book and Message come to the
   coach's card with A6 and A8.
4. **A4, changing a lesson.** Cancel with its cost said first, move, answer the coach's request, take
   a request back, and the weekly lesson's choices.
5. **A5, the card.** First a trial on a real iPhone and a real Android phone with Airwallex's test
   keys (see "The card trial"). Then "Your card", paying what is owed, and approving a payment with
   the bank.
6. **A6, booking.** The length first (30 min, 1 h, 1 h 30 min or 2 h), then start times on the hour and
   the half hour (spec, "The length of a booked lesson, 11 Dec 2026"), or a custom time, with the
   coach's switch to turn those off (spec, "A custom time, 11 Dec 2026"); for me or a child, every
   week, the place, the price, and the weekly request's page. It comes after the card, because
   booking needs a saved card while payments are on. The server work (`Coach::FreeSlots`,
   `Requests::Book`) and hicoach.app's booking page change together, as a pull request of their own
   before the app's screens, so both always book the same way. A lesson keeps the length picked
   beside another lesson, after the coach's travel time.
7. **A7, what the coach sends.** Accepting or declining a lesson or a weekly lesson the coach made
   (spec, "A lesson the coach sends, 11 Dec 2026"; drawn), buying a package, and joining or leaving a
   group class. Declining is new: the server and hicoach.app's link page get it first, as a pull
   request of their own.
8. **A8, messages.** The student's side of the chat, with the coach app's chat screen: the lesson
   card and booking card, "Seen", report and block.
9. **A9, Account.** Children and "Add another parent", holidays, another time for a skipped week,
   Google Calendar, and the WhatsApp number.
10. **A10, when something goes wrong.** Weather, "My coach didn't show up", and Disagree with its
    photos and PDFs. Three pairs, each a server piece then its screen: (1) weather, (2) "My coach
    didn't show up", (3) Disagree with photos and PDFs. (1)'s server built 12 Dec 2026, its screen 13 Dec 2026;
    (2)'s server built 13 Dec 2026, its screen 13 Dec 2026; (3)'s server built 13 Dec 2026, its screen
    13 Dec 2026.

Then piece 7 of slice 7, links that open the app.

## The card trial

Joshua chose card screens in the app over opening the website's page (11 Dec 2026). Read that day:
Airwallex's own Flutter package, `airwallex_payment_flutter`, version 0.4.0 of 26 Aug 2026.

- Its guide shows saving a card that the business charges later (`RecurringWithIntentSession`,
  `NextTriggeredBy.Merchant`), which is what "Your card" does on the website.
- It has a card screen of its own (`presentCardPaymentFlow`). The app uses that one and never draws
  its own boxes for a card number. Airwallex says an app that takes the number itself must be
  certified for card security (PCI DSS). HiCoach's server and code still never see a card number.
- It works on iPhone and Android only, not in a browser.
- The guide doesn't mention the bank's approval step (3-D Secure).

The trial has to show four things before the screens are built. If one fails, the plan stops and
goes back to Joshua, with the website's page as the way out.

1. A card is saved with nothing taken, and HiCoach can charge it later without the student there.
2. When the bank asks for approval, it opens and comes back to the app.
3. `Payments::SaveCard` still turns away a card that wasn't issued in Singapore.
4. Closing the card screen halfway leaves nothing saved and nothing taken.

## Rules for every piece

- A new endpoint needs a signed-in login and uses `Family` to decide whose lessons it may show or
  change. Anything else answers `404 not_found`, as the website does. Each piece tests that a
  stranger and the coach get that answer, and that Tom can act on Chloe's lesson that Lisa booked.
- The app works out no money, credit, deadline or sentence. It formats nothing the API already wrote.
- Anything that takes money, books or cancels can be sent twice by a phone with a bad connection.
  Each of those endpoints is tested with the same request twice.
- The limits on requests a minute are the website's.
- Screens follow `docs/brand.md` and the anti-slop rules, and the drawings Joshua agreed.
- `docs/api/README.md` gets each new endpoint in the same pull request.

## Trying it before cutover

- The app's browser version shows the student side on the test site, so Joshua can try each piece at
  coach.hicoach.app as it is merged. "Your card" can't be tried there. It says to use hicoach.app.
- The sample parent, lisa.moh@example.sg, signs in there with the sample coach's password (A3).
- A5 needs the app installed on a phone, so it needs the Codemagic test build (roadmap, "Next, in
  order", 2).
- Nothing reaches the live app's students until cutover. They get the student screens all at once.

## Not in this plan

- Find a coach (slice 11). Where it sits in the app is settled with that slice.
- Push notifications, the alarm and the reminder schedule (slice 8).
- Apple Pay and Google Pay (slice 4, piece E). The Airwallex package has both, so A5 is built so
  they can be added.

## Waiting on Joshua

- The Codemagic test build, before A5. (The drawings are agreed, and Airwallex's test keys are in the test
  site since 9 Dec 2026.)

## Progress

- 11 Dec 2026: questions answered; this plan, the spec section and the roadmap written. Next: A1, the
  drawings.
- 11 Dec 2026: A1 drawn. Fifteen screens in `design/student/`, published at
  https://claude.ai/artifact/DjJfJcMLj1xogPEHFWybQg. Waiting for Joshua to agree them or change them.
- 11 Dec 2026: Joshua chose booking by length first (30 min, 1 h, 1 h 30 min or 2 h), with half-hour starts. Booking, Home and Lessons
  redrawn to match; the app and website are unchanged.
- 11 Dec 2026: from Joshua's comments on the canvas: "Who is it for?" on one line with an add-child
  icon, and a sixteenth screen that asks about a weekly lesson when "Repeat every week" is off.
- 11 Dec 2026: the drawings merged (PR 241). Then Joshua asked for fewer words and for a custom time:
  the booking screens redrawn simpler, and two screens added. Then the other 13 screens made
  simpler the same way. Still open: whether hicoach.app's pages get the
  shorter words too.
- 11 Dec 2026: the simpler drawings merged (PR 244). Joshua answered the travel-time question: a lesson
  keeps the length the student picked. Next: A2, on Joshua's go-ahead.
- 11 Dec 2026: A2 on Joshua's "Yes, start building": the server (PR 270), then the app's screens.
  Next: A3, the server first.
- 11 Dec 2026: A2's screens merged (PR 274). A3 on Joshua's "Yes, start": the server. Next: A3's
  screens.
- 11 Dec 2026: A3's server merged (PR 276). Its screens on Joshua's "Yes you can build the home and
  lesson screen". He also asked what happens to a request for a later date: Lessons now has "Waiting
  for you" at its top, and its drawing was changed to match. Next: A4, changing a lesson.
- 11 Dec 2026: A4's server: cancelling, moving, answering Daniel's request and taking a request back under
  `/api/v1/student/lessons/:id`, with the website's services and sentences (`Student::App::Changes`), and
  the lesson's page says which are open now. Next: A4's screens.
- 11 Dec 2026: A4's screens: a lesson's page shows the buttons the API offers, the coach's request with a
  button for each free time, and the family's own request with "Take back request"; the cancel sheet (what
  it costs first) and the move screen, each with the weekly lesson's choices. Home and Lessons are read
  again after each change. Next: A5, the card, after the Codemagic test build.
- 12 Dec 2026: A6's first half, on the server and hicoach.app: booking by length (`Requests::Book` with
  `length`, `Requests::Book.starts`, `Coach::FreeSlots#starts_to_book`), starts on the hour and the half
  hour, the first start after the travel gap, each start its own lesson, and the booking page's simpler
  layout (Length, the days, Morning, Afternoon and Evening, taken starts crossed out). Moving a lesson and
  another time for a skipped week start on the half hour too, on the website and in
  `GET /api/v1/student/lessons/:id/move`. Not yet: the custom time, the booking page's details step, a
  booking API for the app, and the app's booking screens.
- 12 Dec 2026: the custom time on the server and hicoach.app: `Requests::CustomTime` (15-minute steps,
  30 minutes to 2 hours, outside the weekly hours allowed, nothing of the coach's in the way, the travel
  time, notice and 4 weeks), `Requests::Book` with `custom`, the page `/:slug/custom` that asks
  `/:slug/custom/check` as the time changes, "Outside your weekly hours" on the coach's request, and the
  coach's `custom_times` setting with its switch in the coach app. Not yet: the booking page's details
  step, a booking API for the app, and the app's booking screens with the custom time.
- 12 Dec 2026: the booking page's details step on hicoach.app: "Place", "Court booking" and "Note" as
  three rows that open (`<details>`), and one money line above "Ask Daniel" that the page asks
  `/:slug/money` for as starts are picked. The line comes from `Requests::Book#held_cents`, which builds
  the same lessons `call` makes and asks `Payments::PlaceHold.due?` and `Lessons::Payment` as the hold
  does. Not yet: a booking API for the app, and the app's booking screens.
- 12 Dec 2026: A6's booking API, `/api/v1/student/coaches/:slug/booking` (`Student::App::Booking`, on
  `Student::BookingPage`, `Student::CustomTimePage` and `Requests::Book`): the screen, the custom time,
  the details step (the money line, its heading and the weekly question), the place's distance charge
  (`GET /api/v1/places` now gives each suggestion its ticket), and sending. `Requests::Book` with `again`
  answers the same request sent twice as the first, with one booking and one hold. A card, or a payment
  the bank wants approved, opens hicoach.app until A5. Not yet: the weekly request's own page in the
  app, and the app's booking screens.
- 12 Dec 2026: A6's booking screens in the app, without the custom time: "Book" on a coach's card on
  Home, the times (length, 4 weeks of days, Morning, Afternoon and Evening, taken starts that say why,
  "Busy for you"), the details step (sport, class, who it's for with a new child, "Repeat every week",
  the three rows with the place's suggestions and distance charge, the money line read again as the
  request changes), the weekly question, sending and each refusal where it belongs. A card, a lesson
  unpaid or a bank approval opens hicoach.app until A5. Choices are in the spec under "Simpler booking
  screens". Next: the custom time in the app.
- 12 Dec 2026: the custom time in the app: "Custom time" under the starts while the API gives
  `custom_label`, then Day, Starts and Ends as three rows that each open their list, the API asked again
  as the time changes (a late answer dropped), its answer and price, and "Next" only while the coach is
  free. The details step is the same, without "Repeat every week", and sends `day`, `starts` and
  `minutes`. Custom times switched off meanwhile goes back to the times, read again; a time gone or
  unreadable when sending goes back to the custom time. Choices are in the spec under "Simpler booking
  screens". Next: the weekly request's own page, then A5.
- 12 Dec 2026: the weekly request's page: the API. `GET /api/v1/student/weekly_requests/:id` gives hicoach.app's
  page (same words) shaped like a lesson's page, and `POST .../take_back` takes the whole request back, as
  hicoach.app does. Only the person who asked or a parent of the child can read it. Not yet: the screen in
  the app (the Home card of kind `weekly_request` already carries the id).
- 12 Dec 2026: the weekly request's page in the app, at `/my/requests/:id`, shown with the lesson page's
  screen: the status, when, what and who, the first line, the rows, the note and "Take back request". Its
  card on Home and Lessons opens it, and a booking that made only weekly requests opens the first one.
  Taking it back sends once, shows the server's sentence, and Home and Lessons are read again; "not
  waiting" shows the server's sentence and reads the page again. Choices are in the spec under "The phone
  app's weekly request page". Next: A5 when Joshua's test build exists, then A7.
- 12 Dec 2026: A7, declining: the server and hicoach.app. `LessonLinks::Decline` closes the link (a weekly
  one whole), charges nothing, gives no penalty point and tells the coach in the app (`link_declined`).
  hicoach.app's link page says "Accept", "Others can still book this time until you accept", and has a
  quieter "Decline" that asks once on its own page; afterwards it says "You declined this lesson" with
  "Message Daniel". The chat card says "Declined". For the app: `GET /api/v1/student/lesson_links/:code`
  (the link's page) and `POST .../decline`; accepting stays on hicoach.app until the app's screens. Choices
  are in the spec under "A lesson the coach sends, 11 Dec 2026". Next: the app's screens for a lesson the
  coach sent.
- 12 Dec 2026: A7, the app's screens for a lesson the coach sent, at `/my/links/:code`. Its "Waiting for you"
  card on Home and Lessons opens it, and "on hicoach.app for now" is gone from "Waiting for you". The screen
  shows the API's words: "Accept this lesson?" (`question`, new in the API) with Accept, which opens the link
  on hicoach.app, and Decline, which asks in a sheet, sends once, says the API's notice and goes back to Home
  or Lessons, read again. A link that can't be answered shows how it stands; a refused decline says the
  server's sentence and reads the link again. "Message Daniel" opens the chat on hicoach.app (`chat_url`, new)
  until A8. The API now answers a decline sent again by the one who declined as it did the first time. Not
  yet: accepting in the app (after A5), buying a package and joining or leaving a group class.
- 12 Dec 2026: A7, a group class's page: the server. `GET /api/v1/student/group_classes/:id` gives hicoach.app's
  class page (`GroupClasses::Page`, same words) for the class a `group_class` card opens, through
  `Student::App::ClassScreen`: the rows, what each student pays, who of the family has a place with the question
  "Cancel" asks, where each stands on the waiting list, and the website's words for joining, which opens
  hicoach.app. `POST .../leave` and `POST .../stop_waiting` give up a place and leave the line as hicoach.app does,
  with its notices, now kept in `GroupClasses::Leave#notice` and `GroupClasses::WaitingList::LEFT_NOTICE`. Each
  sent twice answers as the first time and charges and tells nothing more. Paying monthly is left out. Choices
  are in the spec under "Group classes", "The app's class page". Next: the class's screen in the app.
- 12 Dec 2026: A7, a group class's screen in the app, at `/my/classes/:id`. A `group_class` card on Home and
  Lessons (booked or on the waiting list) opens it. It shows the API's words in hicoach.app's order: how the
  class stands, each place in line with "Leave the waiting list", a payment the bank wants approved (opens
  hicoach.app), the description, rows and notes, "Add to the class" or "Join the waiting list" (open
  hicoach.app), and at the bottom "Message Daniel" with "Cancel Chloe's place" for each place that can be
  cancelled. Cancelling asks in a sheet with the API's question, cost and choices, sends once, says the notice,
  reads Home and Lessons again, and shows the class as it now reads or goes back when it is no longer the
  family's. Leaving the line sends at once, as hicoach.app does. A refusal says the server's sentence and reads
  the class again. Not yet: buying a package, joining a class in the app and accepting in the app (after A5).
- 12 Dec 2026: A8, the chat: the server. `/api/v1/student/chats` gives hicoach.app's chat page (`Chat::StudentView`,
  same words) by the coach's address: the Messages list with each chat's last line ("You: ...", "HiCoach: ...")
  and unread count, the unread total (also on Home as `unread_messages`), the chat screen with the reply time,
  30 messages a page with day labels, "Seen", the cards (with the lesson link's `code` and `web_url`), the
  blocked lines and the WhatsApp link, and `POST` read, messages, report and block, with hicoach.app's
  notices. The first message makes the chat. The rules both now share sit in `Chat::StudentChat` (finding the
  coach by an old address, who may write, sending) and `Chat::Report`; `Chat::Unread.for_person` and
  `total_for_person` count for the person. Without a WhatsApp number the app reads the chat and sends the
  person to hicoach.app to write (`number_needed`, with `web_url`). The live connection already served the
  person (`POST /api/v1/live_ticket`, `ChatChannel`); it is now documented and tested for them. Choices are in
  the spec under "Chat, 8 Dec 2026", "The student's chat in the app". Next: the Messages list and the chat
  screen in the app. Tried on the test site 12 Dec through the API as Lisa and Daniel: the list, the unread
  number, sending, Daniel's answer, Seen, report and block refusals, block and unblock.
- 12 Dec 2026: A8, the chat: the screens. The Messages tab lists each chat with the coach's photo, the last
  line, when and the unread count, with pull to refresh, and says how a chat starts when there is none. The
  tab shows the unread number from Home and the list, and it goes down when a chat is read. The chat, at
  `/my/chat/:slug`, has the coach's name, photo and reply time, the messages by day with "Seen", HiCoach's
  by name, "Earlier messages", the box to write in (2,000 characters), the WhatsApp line, and "Report or
  block". The lesson card's "Confirm" and "See the lesson" open the app's link screen, and the booking page
  card the app's booking screen. Blocked and no-number chats show the server's lines. While open it listens
  live, reads the chat again on each signal, marks it read when a message arrives, and asks every 20 seconds
  while the connection is down. "Message" on Home, a lesson's page, a lesson the coach sent and a class's
  page opens it. The parts are shared with the coach's chat (`chat_parts.dart`). Tried on the test site 12 Dec in
  the published app as Lisa, with Daniel answering through the coach API: the unread number on the tab and on
  Daniel's row, opening the chat, sending, Daniel's answer arriving without a reload with "Seen", "Report or
  block" opening, blocking and unblocking, the number gone after reading, and "Message" on Home's coach card
  (not tried there: sending a report, a lesson card's buttons, "Earlier messages", the state with no WhatsApp
  number, the 20-second fallback, tapping the WhatsApp line, and moving through the screen with a keyboard).
  Choices are in the spec under "The student's chat screens in the app".
- 12 Dec 2026: A9 is cut into five pieces: (1) Account and children, the server; (2) their screens, with
  changing the WhatsApp number; (3) holidays; (4) another time for a skipped week; (5) Google Calendar. A9, 1
  done: `GET /api/v1/student/account` gives the Account tab's rows in the drawing's order
  (`Student::App::AccountScreen`): the name, the children on one line, the next holiday's dates or "No holidays set.", Google
  Calendar's state (left out while it is switched off) and the WhatsApp number as shown; holidays and Google
  Calendar open hicoach.app until pieces 3 and 5. `/api/v1/student/children` is hicoach.app's "Your children"
  (`Student::App::ChildrenScreen`, on `Student::ChildrenPage`, `Children` and `ParentLinks`, same words):
  adding, changing and removing a child, "Add another parent" with the link still open, and removing a parent
  who joined through the login's link, each answering with hicoach.app's notice and the whole screen. The
  page's labels moved from the view into `Student::ChildrenPage`. Only the login's own children are found;
  Tom has what hicoach.app gives a second parent. Choices are in the spec under "Parents and children", "The
  app's Account tab and Your children". Next: A9, 2, the screens.
- 12 Dec 2026: A9, 1 tried on the test site 12 Dec through the API as Lisa and Daniel: Lisa's Account rows; the
  children screen with Chloe kept on the list; adding, changing and removing a child, with the Account line
  reading "Chloe and Ethan M" in between; the three refusals for a name used twice, no name and a year not
  offered; "Add another parent" giving a link and the same link when asked again; Chloe refused removal; Daniel
  refused another family's child with "That child isn't on your list."; signed out refused; Daniel's own tab
  with no child. Not tried there: Tom as a second parent and removing a parent, the 4-parent limit, a
  switched-off account, a holiday's dates, and the Google Calendar row (it is switched off on the test site).
- 12 Dec 2026: A9, 2 done: the Account tab is built from `GET /api/v1/student/account` in the server's words
  (the children's line, Holidays, Google Calendar when it is on, the WhatsApp number or "Add your number"), with
  the coach row and "Sign out" under it, loading, a failed state with "Try again" and pull to refresh. "Your
  children" (`/my/account/children`) shows each child with its name and year to change, remove (asked first in
  a sheet), the kept line, the parents, removing another parent (asked first), "Add another parent" with its
  hint, the open link with "Copy" and "Send on WhatsApp", the full line and "Add a child". Each change shows
  the server's notice and redraws from its answer; a refusal shows the server's sentence and keeps what was
  typed; the Account line is fresh on going back. The WhatsApp row opens the existing number screen
  (`/my/account/whatsapp-number`), which now scrolls at large text and comes back to Account after saving.
  Tried locally in the web build at 390x844 and at a 32px root font as Lisa; not tried on the test site yet.
  Choices are in the spec under "The app's Account tab and Your children", "Their screens in the app". Next:
  A9, 3, holidays.
- 12 Dec 2026: A9, 3 holidays: the server done; next: its screens. `/api/v1/student/holidays` is hicoach.app's
  "Holidays" (`Student::App::HolidaysScreen`, on `Student::HolidaysPage`, `HolidayReview`, `HolidayChangeReview`
  and the `StudentHolidays` services, same words): the list with who is away and who set each holiday, the
  form's labels, who can be picked and the earliest day; the preview and setting; the change preview for new
  dates or for removing, then `PATCH` and `DELETE`, each answering with hicoach.app's notice and the whole
  screen. Who is away moved from the web controller into `StudentHolidays.away`, and "Open the class" from
  the view into `HolidayChangeReview`. Each change was tested sent twice: a second set is refused, a second
  change with the same dates changes nothing, a second remove is not found. The Account row adds `api_path`;
  `web_url` stays until the screens ship. Not tried on the test site yet. Choices are in the spec under
  "Student holidays in the app's API".
- 12 Dec 2026: A9, 3 holidays: the screens done. The Account tab's Holidays row opens the app's own screen
  (`/my/account/holidays`) instead of hicoach.app; the app no longer reads the row's `web_url`. The screen
  shows the server's intro, each holiday with its dates, who is away and who set it, "Change dates" and
  "Remove holiday" where the server allows them, the empty state's words, and the add form: the coach's
  date grid (nothing before the earliest day), "Who is away?" ticks when the server asks, and "See what it
  changes". The review opens in a sheet with the server's lines and its own button and keep label; each
  change shows the server's notice and redraws from its answer. "Change dates" is
  `/my/account/holidays/:id/dates`, with a started holiday's first day kept. A refusal shows the server's
  sentence under the dates, under "Who is away?" or on the holiday, and keeps what was picked. Loading, a
  failed state with "Try again" and pull to refresh. The coach's review lines are shared as
  `HolidayReviewLines`; the coach's date grid no longer clips at 200% text. Widget tests only; not tried on
  the test site yet. Choices are in the spec under "The app's Holidays screens". Next: A9, 4, another time
  for a skipped week.
- 12 Dec 2026: A9, 3 holidays: the screens tried on the test site 12 Dec in the published app as Lisa at 390
  wide: the Account row opening the app's own screen, the empty state, the date grid, "Who is away?", the
  review sheet, setting a holiday for Lisa and Chloe and removing Lisa's (see the roadmap's Slice 7 row). Not
  tried there: changing dates, a holiday over booked lessons, a refusal, large text and a screen reader.
- 12 Dec 2026: A9, 4 another time for a skipped week: the server done; next: its screen.
  `/api/v1/student/skipped_weeks/:id` is hicoach.app's page for the week (`Student::App::SkippedWeekScreen`,
  on `Student::SkippedWeekPage` and `SkippedWeeks::Ask`, unchanged, same words): the title, the week's time,
  whose lesson and its length, the coach, the intro lines, how many times can be ticked, the suggestions as a
  day of their own, then the coach's free times by day in the move sheet's shape, the note and the button, or
  the none line and "Message Daniel". Asking answers with hicoach.app's notice, the booking's page and, when
  the bank wants to approve the hold, booking's `approve` (now shared as `Student::App::Booking.approve`).
  Reading the times sent moved from the web controller into `Student::SkippedWeekPage.times_sent`. A week of
  the family's that can't be picked for any more is `409 week_not_open`, another family's is `404`. Sent
  twice, the second is `week_not_open` and nothing is held, reserved or told twice (tested with a card hold
  and with a package's credit). The skipped-week card adds `api_path`. Not tried on the test site yet.
  Choices are in the spec under "Another time for a skipped week in the app's API".
- 12 Dec 2026: A9, 4 another time for a skipped week: the server tried on the test site 12 Dec through the API
  as Daniel and Lisa (see the roadmap's Slice 7 row).
- 12 Dec 2026: A9, 4 another time for a skipped week: the screen done. The skipped-week card on Lessons opens
  the app's own screen (`/my/weeks/:id`, `StudentSkippedWeekScreen`); before, it opened nothing. The screen
  shows the server's title, the week's time, the coach and whose lesson it is, the intro lines, "Suggested"
  first, then the coach's free times by day, picked with the move screen's buttons (now shared as
  `MoveTimesDay`, and its footer as `MoveFooter`, with the move screen unchanged), up to `max_times` or one
  time only; the note and "Ask Daniel", or the none line and "Message Daniel", which opens the app's chat.
  Asking shows the server's notice, opens the request's lesson page over Lessons and reads Home and Lessons
  again; `approve` opens hicoach.app's page as booking does. A refusal shows by the times, by the note or
  above the button, keeping what was ticked and typed; "No longer free" reads the times again;
  `week_not_open` and "not found" say the server's sentence and go back to Lessons. Loading, a failed state
  with "Try again", one request for a double tap, and 200% text at phone size. Widget tests only; not tried
  on the test site yet. Choices are in the spec under "The app's screen for it". Next: A9, 5, Google
  Calendar.
- 12 Dec 2026: A9, 4 another time for a skipped week: the screen tried on the test site 12 Dec in the published
  app as Lisa at 390 wide, with Daniel declining through the coach API (see the roadmap's Slice 7 row).
- 12 Dec 2026: A9, 5 Google Calendar: the server done; next: its screen. `/api/v1/student/calendar` is hicoach.app's
  "Google Calendar" (`Student::App::CalendarScreen`, on `Student::CalendarPage`, same words): the state, the
  status line, the account, the result the app was opened with in the page's words, and one of the page's three
  parts (connected with Disconnect, the connect button with the lost-access alert, or the switched-off lines with
  "See your lessons"), which part now chosen by `Student::CalendarPage#shown` for the page and the API.
  `POST .../connect {from}` answers Google's page (`GoogleCalendar.connect_url`, now used by hicoach.app and both
  APIs), or `503 calendar_off`. From the phone, the note says a student started there (`phone.student.`, outside
  the signature as `phone.` is), and Google's return sends them to `/calendar/google/phone?for=student`, which
  opens `com.app.hicoach://app/my/account/calendar`; a coach still gets the coach's screen. The return's checks
  are unchanged and tested for a student: a switched-off account's note, a note for one person with another
  signed in, a changed note. `DELETE` disconnects through `GoogleCalendar::Disconnect` and answers hicoach.app's
  notice (now `Student::CalendarPage::DISCONNECTED`) and the screen. The Account row adds `api_path`; `web_url`
  stays for older builds. Not tried on the test site yet. Choices are in the spec under "The student's Google
  Calendar in the app's API". Next: the screen, with `/my/account/calendar` added to the app's addresses from
  outside it (`_fromAppLink` in `mobile/lib/app/router.dart`).
- 12 Dec 2026: A9, 5 Google Calendar: the server tried on the test site 12 Dec through the API as Lisa and Daniel,
  where connecting is switched off (see the roadmap's Slice 7 row).
- 12 Dec 2026: A9, 5 Google Calendar: the screen done. The Account tab's Google Calendar row opens the app's own
  screen (`/my/account/calendar`, `StudentCalendarScreen`) and reads only its label and line. The screen sends
  the `?calendar=` it was opened with and shows the server's title, intro and result line, then one part: the
  account with the lessons line, the Apple Calendar line with "Google's page" and Disconnect (asked first in the
  sheet now shared as `SureSheet`, then the server's notice and the screen it answers); the status heading, the
  lost-access alert and the connect button (`{from: "phone"}` on a phone, `{}` in the browser build, opening
  Google's page with the coach screen's `openGoogleProvider`; `calendar_off` says the server's sentence); or
  the switched-off lines with "See your lessons", which opens the Lessons tab. Back in the phone app it reads
  again. `_fromAppLink` now also opens `/my/account/calendar` with one of the server's five results (any other
  is dropped); the coach side still goes to its Home from it, and an address that comes while the app signs
  back in opens once it has, for either side. Loading, a failed state with "Try again", one request for a
  double tap, 200% text at phone size, button labels and reduce motion are tested. Backend tests added for a
  note whose `phone.` prefix was changed either way (it connects only the note's own person; the prefix only
  picks the phone page) and for a coach disconnecting on the student endpoint (the coach side's connection
  ends). Widget tests only; not tried on the test site yet. Choices are in the spec under "The app's Google
  Calendar screen". All five pieces of A9 are built.
- 12 Dec 2026: A10 is cut into three pairs, each a server piece then its screen: (1) weather, (2) "My coach
  didn't show up", (3) Disagree with photos and PDFs. A10, 1 weather: the server done; next: its screen.
  `/api/v1/student/lessons/:id/weather` is hicoach.app's "Report weather" page (`Student::App::WeatherScreen`, on
  `Student::WeatherPage`, same words) with the top of the lesson's screen: before the start "Ask Daniel to cancel
  for the weather?" with "Ask to cancel", during the lesson "When did weather stop play?" with the times
  ("11:20 am · 30 min back") and "Report weather", the charge and credit line and until when Daniel can answer.
  `POST` reports through `Weather::StudentReport`, unchanged, and answers hicoach.app's notice and the lesson's
  screen. The lesson's screen adds `report_weather` (`label`, `api_path`) while hicoach.app shows the button; the
  lines after a report were already there. A lesson of the family's that can't be reported now is
  `409 not_reportable` with the report's sentence; another family's lesson and a coach's login are `404`. Reading
  `stopped_at` moved from the web controller into `Student::WeatherPage.stopped_at_sent` (a NUL is dropped, a
  non-string is no time), and the "Report weather" label into `Student::LessonPage::WEATHER_LABEL`. Sent twice,
  the second is `not_reportable` and nothing is reported, told or credited twice (tested also after Daniel
  agrees through the coach API). Not tried on the test site yet. Choices are in the spec under "A student's
  weather report in the app's API".
- 13 Dec 2026: A10, 1 weather: the server tried on the test site 13 Dec through the app's API as Lisa and Daniel,
  before the lesson's start, with Daniel agreeing (see the roadmap's Slice 7 row).
- 13 Dec 2026: A10, 1 weather: the screen done. The lesson's page reads `report_weather` and, when it is given,
  shows its label as an action tile after Move (the coach app's cloud), opening the app's own screen
  (`/my/lessons/:id/weather`, `StudentWeatherScreen`, reading `weatherScreenProvider`); a weekly request's page
  never has it. The screen shows the server's title, the lesson's time, the coach, `about` and `who` in the band,
  the intro lines, during the lesson the `choices` as a one-choice list (`HcRadioList`, nothing picked at first,
  the button greyed until one is), and the server's button with `back_label` in the move screen's footer.
  Reporting goes through the lesson's own `change('weather')`, so `{stopped_at}` (or `{}` before the start) is
  sent once, and the lesson's page shows the server's notice and its new lines. `invalid_time` and other
  failures show under the times, which are read again, scrolled to at once with reduce motion; `not_reportable`
  on opening or on reporting shows the server's sentence with the way back and reads the lesson again; "not
  found" goes back to Lessons; loading, a failed state with "Try again" and signed out as the other screens.
  Widget tests: the tile only when given, both screens, the POST bodies, one request for a double tap, each
  refusal, loading, 404 and 401, Semantics of the times (picked or not) and the button, reduce motion and 200%
  text at phone size. Widget tests only; not tried on the test site yet. Choices are in the spec under "The
  app's weather report screen". Next: A10, 2, "My coach didn't show up", the server.
- 13 Dec 2026: A10, 1 weather: the screen tried on the test site 13 Dec in the published app as Lisa at phone
  width, before the lesson's start, with Daniel saying no (see the roadmap's Slice 7 row). A10, 1 is built and
  tried.
- 13 Dec 2026: A10, 2 "My coach didn't show up": the server done; next: its screen.
  `/api/v1/student/lessons/:id/no_show` is hicoach.app's no-show page (`Student::App::NoShowScreen`, on
  `Student::NoShowPage`, same words) with the top of the lesson's screen: "Daniel didn't show up?", the intro
  lines (until when Daniel can answer, the charge if he says the lesson went ahead, taking it back) and
  "Yes, report it". `POST` reports through `NoShows::Report`, `POST .../no_show/take_back` takes back through
  `NoShows::TakeBack`, both unchanged, and each answers hicoach.app's notice and the lesson's screen. The lesson's
  screen adds `report_no_show` ("My coach didn't show up", from 10 minutes into the lesson until it ends) and
  `take_back_no_show` ("Daniel is here now", "Daniel did come" after the end, while Daniel hasn't answered), each
  `label` and `api_path` or `null`; the lines after a report were already there. Refusals: `409 not_reportable`
  with the report's sentence (too early, ended, already reported, a weather report waiting, weather that stopped
  play; the check is `Student::NoShowPage.check_open!`), `409 not_waiting` to take back when none waits (none
  made, answered, taken back already); another family's lesson, a class made from the booking and a coach's
  login are `404`; no new code. The "My coach didn't show up" label is `Student::LessonPage::NO_SHOW_LABEL` for
  the app; hicoach.app's view keeps writing the words itself, as its test reads them unescaped. Sent twice, a
  report or a take-back changes nothing the second time (tested with Lisa's credit reserved: the credit, the
  card payments and who was told stay the same). Tested also: Daniel's coach API seeing the report, agreeing
  (Lisa's lesson cancelled, the reserved hour returned, nothing on the card) and saying no ("Daniel says the
  lesson went ahead, so it is charged in full."), and Tom reporting and taking back. Not tried on the test site
  yet. Choices are in the spec under "A student's no-show report in the app's API".
- 13 Dec 2026: A10, 2 "My coach didn't show up": the server tried on the test site 13 Dec through the app's API
  as Lisa and Daniel, with a take-back and Daniel agreeing (see the roadmap's Slice 7 row). A cancelled lesson
  still showing Daniel's earlier no to a weather report was found there and fixed.
- 13 Dec 2026: A10, 2 "My coach didn't show up": the screen done. The lesson's page reads `report_no_show` and
  `take_back_no_show`. `report_no_show`, when given, is an action tile after Report weather (the coach app's
  `person_off`), opening the app's own screen (`/my/lessons/:id/no_show`, `StudentNoShowScreen`, reading
  `noShowScreenProvider`); `take_back_no_show`, when given, is an outlined button under the lesson's lines that
  posts `no_show/take_back` through the lesson's own `change`, so the notice and the lesson as it now stands
  show at once; `not_waiting` is said there and the lesson read again. A weekly request's page never has
  either. The screen shares the weather screen's layout: `StudentReportPage` (band, intro lines, the footer
  with the server's button and `back_label`, the `not_reportable` sentence, loading and failed) and the
  `LessonReportScreen` model, which `WeatherScreen` now extends; the weather screen's behaviour and tests are
  unchanged. Reporting posts `{}` once through `change('no_show')`, and the lesson's page shows the server's
  notice, the waiting line and the take-back button. Other failures show above the button; `not_reportable` on
  opening or reporting shows the server's sentence with the way back and reads the lesson again; "not found"
  goes back to Lessons. Widget tests (`student_no_show_test.dart`, 22): the tile only when given, the screen's
  words, the POST body, back on the lesson with notice, line and take-back, a double tap for reporting and for
  taking back, both take-back labels with the notice and the tile back, `not_waiting`, `not_reportable` on
  opening and on sending, another failure, loading with "Try again", 404 for GET and POST, 401, Semantics, reduce
  motion and 200% text at 390x844 for the screen and the lesson. Widget tests only; not tried on the test site
  yet. Choices are in the spec under "The app's no-show screen". Next: A10, 3, Disagree with photos and PDFs,
  the server.
- 13 Dec 2026: A10, 2 "My coach didn't show up": the screen tried on the test site 13 Dec in the published app as
  Lisa at phone width, with a report and a take-back (see the roadmap's Slice 7 row). A10, 2 is built and tried.
- 13 Dec 2026: A10, 3 Report (Disagree) with photos and PDFs: the server done; next: its screen.
  `/api/v1/student/lessons/:id/disagreement` is hicoach.app's Report page and its page for adding files in one
  (`Student::App::DisagreementScreen`, on `Disagreements::Page`, same words) with the top of the lesson's screen:
  `disagree` (the form: "Report a problem with this lesson" or "Your side", the lines, "What happened?",
  `max_length`, the file rules) while the family can write, `disagreement` (title, line, each side's words with
  their files, each file with its `api_path`, HiCoach's decision last, and `add_files`) once anyone has written,
  shaped as the coach's lesson details has them, plus `files_api_path`, `button` ("Send", null when nothing more
  can be sent) and `back_label`. `POST` writes through `Disagreements::Write` unchanged and answers hicoach.app's
  notice and the lesson's screen; `POST .../files` gives an upload link, `PUT .../files` adds files after the
  words (notice "Added. Daniel is told."), `GET .../files/:file_id` gives a 5-minute link, all through
  `Disagreements::Files` unchanged, as the coach's endpoints do. The lesson's screen adds `disagreement` (title,
  line, messages), `report_disagreement` ("Report", or "Send your side" when Daniel wrote first) and
  `add_disagreement_files` ("Add photos or PDFs"), each `label` and `api_path` or `null`. The screen is refused
  with `409 cant_disagree` when nothing can be written and nobody has written. Sending checks first that the
  family can still write (`Disagreements::Page.check_writable!`), so a second send naming the same files is
  `cant_disagree`, not `media_missing`; the same files added twice are `media_missing`, as on the coach's
  endpoint; nothing is written, added or told twice. The words are read by `Disagreements::Page.text_sent` (NUL
  dropped, a non-string is no text), which hicoach.app's controller now calls too; "Send" and "Back to the
  lesson" moved into `Disagreements::Page` (`SEND_LABEL`, `BACK_LABEL`), which hicoach.app's two views use. No new
  error code. Tested (`disagreement_test.rb`, 21): the button's window and the cancelled cases, the screen before
  and after writing and when Daniel wrote first, writing with and without files, sent twice, files added after
  and twice, opening a file as Lisa, Tom, Daniel and staff and refused to a stranger, other families and other
  coaches, files not sent or of another lesson, each refusal, decided, no bucket, Tom writing, Daniel's coach API
  and the admin page showing Lisa's words and files, 404s and 401. Not tried on the test site yet. Choices are in
  the spec under "A student's report (disagreement) in the app's API".
- 13 Dec 2026: A10, 3 Report (Disagree) with photos and PDFs: the server tried on the test site 13 Dec through the
  app's API as Lisa and Daniel, with words only, as the test site has no file storage yet (see the roadmap's
  Slice 7 row).
- 13 Dec 2026: A10, 3 Report (Disagree) with photos and PDFs: the screen done. The lesson's page reads
  `disagreement`, `report_disagreement` and `add_disagreement_files`. While nothing is written,
  `report_disagreement` is an action tile after "My coach didn't show up" (the coach app's flag); once anyone has
  written, the lesson shows the coach's lesson's box (`DisagreementBox`, taken out of `DisagreementSection`, which
  the coach's lesson still uses unchanged) under the lesson's lines, with "Send your side" as a green button and
  "Add photos or PDFs" as an outlined one under it. All three open the app's own screen
  (`/my/lessons/:id/disagreement`, `StudentDisagreementScreen`, reading `disagreementScreenProvider`), laid out by
  `StudentReportPage` on the `DisagreementScreen` model (a `LessonReportScreen` whose button can be null). The
  coach's widgets are reused, not copied: `AddFilesField` takes the student's `files_api_path` and `SentFileLink`
  each file's `api_path` (both optional, so the coach's calls and tests are unchanged), and the message files
  carry `apiPath` when the API sends one. Files upload as they are picked; sending posts `{text, file_ids}` and
  adding later puts `{file_ids}`, both through the lesson's own `change` (which gained `put`), so the lesson shows
  the server's notice and what was written at once. Refusals: `disagree_text` under the field, the files' codes
  under the files, `cant_disagree` (on opening, sending, or a retry) and `cant_add_files` as the server's sentence
  with the way back and the lesson read again, anything else above "Send" with the words kept. `StudentReportPage`
  now builds all its content at once (a `SingleChildScrollView`), so the refusal under the field can be scrolled
  to with large text; it takes the closing code as a parameter (`not_reportable` stays the default). The lesson
  page's "Answer on hicoach.app for now." for a lesson opened from "Waiting for you" is gone, with its
  `fromWaiting` flag. Widget tests (`student_disagreement_test.dart`, 35): the examples, the tile only when given,
  Daniel first, written, decided, opening a file on the lesson and the screen, the screen before and after writing
  and decided, writing with and without a PDF (the upload link, the bucket without the sign-in token, then the
  POST body), a failed upload, Send waiting for an upload, adding files with a PUT, a double tap, `cant_disagree`
  on sending and opening, `disagree_text`, `file_type`, `file_count`, `media_missing`, `media_unavailable` on
  sending and on an upload link, loading with "Try again", 404 for GET and POST, 401, Semantics, reduce motion and
  200% text at 390x844 for the screen and the lesson. The coach's disagreement tests are unchanged and pass.
  Widget tests only; not tried on the test site yet. Choices are in the spec under "The app's Report screen".
- 13 Dec 2026: A10, 3 Report (Disagree) with photos and PDFs: the screen tried on the test site 13 Dec after the
  merge, in the published app as Lisa at phone width, with words only (see the roadmap's Slice 7 row). A10 is
  built and tried.
- 13 Dec 2026: piece 7 of slice 7, links that open the app and Android's install referrer, built; not tried on a
  phone yet. `appScreenFor` (`lib/app/web_links.dart`) maps a hicoach.app address to the app's screen, or null
  for the browser; the router's redirect opens it, keeps it through sign-in (and the side, for someone new) and
  opens it once; on the coach side it opens the coach's Home. `/home/history` opens Lessons on History
  (`StudentLessonsScreen(history:)`). An unmapped page opens in the browser on an iPhone (Safari's view inside the
  app, `PluginSharing.open`) and stays out of the app on Android. Android: an `autoVerify` filter for the paths
  the app shows, without `/l/` and `/chat/`; `coachFromInstall` (`lib/app/install_referrer.dart`, package
  `play_install_referrer`) reads Google Play's referrer once after a fresh install and opens the coach it names
  after sign-in, once. iOS: `applinks:hicoach.app` in `Runner.entitlements`. Tests: `web_links_test.dart` (every
  mapped path, unmapped and wrong shapes to the browser, signed out then in, once, a cold start, someone new, the
  coach side), `install_referrer_test.dart` (the coach named once, nothing named, read once and again only after
  a failure, never on an iPhone or in the browser). Choices are in the spec under "How the deep links were
  built". The hicoach.app side is in the slice 7 student-side plan.
- 16 Dec 2026: A7, joining a group class and its waiting list: the server. `POST /api/v1/student/group_classes/:id/join`
  and `/wait` call `GroupClasses::Join` and `GroupClasses::JoinWaitingList` (then `GivePlaces`) as hicoach.app's
  `/g/CODE` join and wait do, paying for each class; no service changed. A card to add, money owed and the bank's
  approval answer `card_needed`, `payment_owed` and `card_needs_approval` with `web_url`, hicoach.app's card page or the
  place's approval page, coming back to the class's page; every other refusal is the service's sentence.
  `ClassScreen` gains `join` and `wait`: the API path, who (Me, the login's children, a new child with a birth year),
  the page's lines (what is held and when; what the waiting list means), the button and `blocked`. Sent twice, both
  answer the same and hold and tell once; two joins in flight give one place and one hold
  (`group_class_join_locks_test.rb`). Tom adding Chloe pays with his own card, as hicoach.app has him do (tested on
  both). Tests: `group_class_join_test.rb` (12), the locks test, and Tom on `class_payment_pages_test.rb`. The app's
  screen for it is still to do.
- 16 Dec 2026: A7, joining a group class and its waiting list: the app's sheet. "Join the class", "Add to the class"
  and the waiting list's button open `_JoinSheet` (`student_class_screen.dart`) with the API's `join` or `wait`: who
  (Me, each child to tick, a new child's name and birth year), the lines and the button; sent once to `api_path` with a
  spinner (still with reduce motion); the page then shows the class as the answer reads, with its notice if any.
  `blocked` and the `card_needed` / `payment_owed` / `card_needs_approval` refusals give the sentence and a button to
  `web_url`; another 409 closes the sheet and reads the class again; a 422 or no connection stays in the sheet. Tests
  in `student_class_test.dart` (Joining group). Choices are in the spec under "The app's join sheet".
- 16 Dec 2026: A7, buying a package the coach sent, the server. `GET /api/v1/student/package_links/:code` is
  hicoach.app's /p/CODE page in its words (`Student::App::PackageLinkScreen` over `PackageLinks::Page`: rows with the
  price, terms, the "Renew automatically" box, what paying does, the button, `blocked`); `POST .../buy {auto_renew}`
  calls `Packages::Buy`, which now takes one try per link at a time itself (so hicoach.app's Pay is safe clicked
  twice too) and answers the buyer's second click with the package already bought. `card_needed`,
  `payment_owed` and `card_needs_approval` carry `web_url` (the card page, or the link with the bank's form open). A
  stranger, the coach and Tom get 404, as hicoach.app gives them nothing of the package. Tests:
  `package_link_buy_test.rb` (13) and `package_link_buy_locks_test.rb`. The app's screen (opening /p/CODE in the app,
  the Buy sheet) is still to do.
- 16 Dec 2026: A7, buying a package the coach sent, the screen. hicoach.app/p/CODE opens
  `StudentPackageLinkScreen` (`/my/package-links/:code`), kept through sign-in; `/p/` stays out of Android's App
  Links, as `/l/` does. The page shows the API's coach, rows, terms and Buy step (the box as the API ticks it,
  hint, payment line, card with "Change", the button), sends once with a spinner, and on success shows the notice
  and the bought page, Home and "Your packages" read again. `blocked` and the three card refusals give the sentence
  and hicoach.app's page; other refusals the sentence; 404 "This package link isn't found."; 401 to sign-in. Tests:
  `student_package_link_test.dart`, `web_links_test.dart`.
- 16 Dec 2026: A5's screens in the app, on the server merged in PR 426. "Your card" (`/my/account/card`, from
  Account's new first row) shows the API's words: what is owed with "Pay S$80 now" and "Approve it with your
  bank", the saved card or the line for none, and "Add a card" or "Use a different card", which opens Airwallex's
  own card screen (`airwallex_payment_flutter` 0.4.0, `card_form.dart`) with the server's session and sends the
  result back. "Approve your payment" (`/my/payments/lessons/:id`, `/class_places/:id`) opens the same card screen
  for the bank and goes back, read again, on `{done: true}`. A lesson's payment alert has the API's new `approve`
  button ("Approve the payment", "Fix the payment") in place of "Do this on hicoach.app for now.". The browser
  build never calls the package and shows `browser_line` linking to hicoach.app. Android's activity is now a
  `FlutterFragmentActivity`, as the package needs. Widget tests only (`student_card_test.dart`); not tried on a
  phone: the card trial is Joshua's, on the Codemagic test build.
- 17 Dec 2026: A5 is built in the app. Every button that fixed a card, a lesson owed or the bank's approval on
  hicoach.app now opens the app's own screen: `openFix` (`student_page.dart`) opens "Your card" or "Approve your
  payment" for the API's `web_url` when it is the card page or a lesson's or class place's approval page
  (`cardScreenFor`, `web_links.dart`), and reads the page again on the way back; anything else (a package's bank
  approval, a month of classes) still opens hicoach.app. A lesson's `approve` button and the booking's approval
  screen are left out for Tom when the hold is Lisa's: he sees the line only.
