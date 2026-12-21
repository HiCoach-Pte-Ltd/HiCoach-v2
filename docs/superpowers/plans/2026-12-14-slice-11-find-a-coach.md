# Slice 11: find a coach

Plan of 14 Dec 2026. The rules are in the spec, `docs/requirements.md`: the features table ("Location-based
matching", "Verified badge", "Coach profile picture and showcase video", "Student web app", "Multiple sports",
"Cancellation policy and penalty points"), "Invited students" and "Kept from the current app" under it, "Promo
codes", "Fees and payments", "Who can find a class" under Group classes, the admin panel's coaches piece and "Data
migration". Where the spec is silent, this plan chose. Each choice is listed under "Gaps in the spec, and the choices
for them", marked "Recommended: Claude's choice, 14 Dec 2026", with the text the piece that builds it adds to the
spec. Joshua can change any of them. Promo codes change what students pay and what coaches get, so their open
questions are his alone and are listed apart, under "Money questions only Joshua can answer".

**Goal:** someone looking for a coach can find one on HiCoach without a link from that coach. A parent like Tom, who
wasn't invited by anyone, opens hicoach.app/explore (or "Find a coach" in the app), picks tennis, ticks
"Kid-Friendly", says he is in Tampines, and sees the coaches nearest to him with their price, their rating, the
verified badge and their tags. He opens one, watches the showcase video, reads the reviews and books. Lisa, who
came to HiCoach through Daniel's link, isn't shown other coaches, but finds "Find a coach" under Account when she
wants a second coach for Chloe, and can keep coaches she likes as favourites. Once Chloe's lessons have been taught,
Lisa can rate Daniel. Daniel gets students he didn't invite, sees what students wrote about him, and can make his
own promo codes. HiCoach staff verify coaches (built), hide a review that breaks the rules, put up a banner and
make HiCoach's own promo codes.

**How:** everything is decided on the server. One service says which coaches are listed and in what order, and both
hicoach.app's page and the app's screen show its answer. The coach's booking page stays the coach's profile: Find a
coach opens it, and it gains the video, the badge, the tags and the reviews. Promo codes come last, after Joshua has
answered the money questions.

## What the spec asks for in slice 11

From the roadmap's "Slice 11: find a coach" and the spec:

1. hicoach.app/explore, in the style of Mindbody's explore page: it opens on a selection of coaches, anyone can
   browse and search without signing in, the search box lists sports, and after a sport is picked the six coach
   tags narrow the results (Decided).
2. "Find a coach" in the app.
3. Matching students and coaches by where they are (Stated policy).
4. A coach with 5 or more penalty points is hidden from search until they have fewer (Decided, 9 Dec 2026).
5. The verified badge shown to students (Decided; staff give it, built in slice 13).
6. Reviews and ratings, favourite coaches, promotion banners and promo codes, kept from v1 and built in v2
   (Decided; Joshua, 12 Dec 2026: "I want you to build them for version two"). v1's are imported once v2 has a place
   for them (slice 15).
7. A student who joins through a coach's invitation is not shown other coaches, and can still reach "Find a coach"
   if they look for it (Decided, 4 Dec 2026).
8. The "Anyone" group classes are listed in Find a coach (Decided, 11 Dec 2026).
9. Promo codes: coaches make their own and bear the discount; HiCoach makes its own and bears those; one code per
   lesson; the fee rules under "Promo codes" (Decided, 5 and 6 Dec 2026). Coach promo codes are needed at launch
   ("What v2 has at launch", Decided 7 Dec 2026).
10. The admin panel's last piece, "Promo codes and banners; settings", is built with this slice (slice 13's plan,
    piece E).

## What is already built

- **The coach's booking page.** hicoach.app/daniel-reyes (`Web::BookingPagesController`,
  `Student::BookingPage`, `backend/app/views/web/booking_pages/`) shows the photo, "Book Daniel Reyes", the sports
  and rates, how fast the coach replies and Message, then the free times, the "Anyone" group classes
  (`GroupClasses::Listed`) and the booking form. Anyone can see it signed out. In the app the same page is
  `/my/coaches/:slug/book` (`Student::App::Booking`, `GET /api/v1/student/coaches/:slug/booking`,
  `mobile/lib/features/student_side/student_booking_screen.dart`). Opening it counts as a profile view
  (`booking_page_views`).
- **What a coach can be found by.** `coach_profiles.tags` holds the six tags, and the coach ticks them in the app's
  Settings (`Coach::Settings`, `settings_screen.dart`, `_Tags`). `coach_profiles.verified_at` and
  `CoachVerification` hold the badge, given and taken away in the admin panel (`Admin::Verification`).
  `CoachProfile#hidden_from_search?` says whether the coach has 5 or more penalty points, and the admin panel's
  coaches list has a "hidden" view. Sports are a shared list (`sports`, `coach_sports` with each sport's hourly
  rate). `CoachProfile#photo_link` and `#video_link` give the photo and the showcase video.
- **Where a coach is.** `coach_profiles.trips_start_place_id` points at a `places` row with Google's position,
  picked from Google's suggestions in Settings ("Where your trips start"). A start typed before place search has no
  position. Google allows a position to be kept for 30 days (spec, "What is kept"); `places.position_fetched_at`
  records when.
- **Who can book.** `Requests::Book.open?` (a sport with a rate, and weekly hours), `Identity::Access` (switched-off
  accounts), `BookingStop` (staff stopped a student booking).
- **The student app.** Home, Lessons, Messages and Account (`student_tabs.dart`, `student_home_screen.dart`). Home
  with no coach says "No lessons yet" (`Student::Home::NEW_TITLE`).
- **The admin panel.** Coaches, verifying, penalty points, students, chats with a Reported list and "dealt with"
  (`Admin::ChatReportsController`), payouts.
- **Notices.** The list of notices and pushes from slice 8 (`NoticeList`, `Push::Words`).
- **hicoach.app's website.** Every page links "Find a coach" to `/explore` (`website/public/*.html`). On the test
  backend `/explore` falls through to the booking page route and says the page isn't there; `explore` is already a
  reserved booking page name (`Coach::BookingPage::RESERVED`, `mobile/lib/app/web_links.dart`). The roadmap's "To
  fix" lists the dead link.
- **v1's shapes** (`docs/migration/v1-findings.md`, sections 3 and 8): a review is a rating of 1 to 5 and a comment,
  with photos, by a user about a coach, sometimes tied to a booking; a favourite is a user and a coach, and v1 adds
  one by itself when a coach is booked; promo codes and their uses exist as tables with no screen to make them;
  banners are images with nothing in the app to make them; the six tags are v1's categories. The first copy's
  counts: 5 reviews, 240 favourites, 2 banners, no promo codes.

## What is not built

- hicoach.app/explore and "Find a coach" in the app: no page, screen or endpoint lists coaches.
- Where a student is: nothing asks for it.
- The verified badge, the showcase video and the tags are never shown to students.
- Reviews, ratings, favourites, banners and promo codes: no table, rule, page or screen.
- The coach is never told they are hidden from search.
- The test site has one coach, Daniel, so a search there has nothing to compare.

## Pieces

Each piece is one pull request, reviewable in one sitting, on a new branch from `main`. The server goes first and
the screens that need it follow. The order is Recommended, for Joshua to change. "Daniel" is the sample coach and
"Lisa" the sample parent, as on the test site. Pieces 1 to 10 move no money. Pieces 11 to 14 are money pieces: each
is built by one model and reviewed by a different one, runs `blast-radius` before its pull request, and waits for
Joshua's answers to the money questions.

1. **Who is listed, and in what order (server).**
   - For Tom: the coaches he can find are the ones he can book. For Daniel: he is listed once he can be booked, and
     drops out while he has 5 points or his account is switched off.
   - `Explore::Search.call(sport:, tags:, area:, page:, now:)` returns the listed coaches as cards. A coach is
     listed when `Requests::Book.open?` holds, the account isn't switched off (`Identity::Access`) and
     `hidden_from_search?` is false. The filters: the sport (the coach has a rate for it), every tag ticked, and the
     area (gap choices 4 to 7). Paged 20 at a time.
   - `Explore::Areas`: the list of Singapore areas with one centre point each, kept in code. Distance is a straight
     line from the area's centre to the coach's trip start, rounded to the whole km. A coach without a position
     comes after those with one.
   - Each card: the name, the photo link, the sports with their hourly rates, the tags in `CoachProfile::TAGS`
     order, verified or not, and the distance when an area is picked. Ratings join in piece 5.
   - `Explore::Sports`: the sports in the search box, only those with at least one listed coach, most coaches first.
   - `ClearPlacePositionsJob` already clears a position after Google's 30 days. A daily job
     (`TripStartPositionsJob`, `config/recurring.yml`) reads the trip starts of listed coaches again through
     `Places.refresh` once they are cleared, so a listed coach keeps a distance and never one kept longer than Google
     allows. Until it is read again the coach counts as having no position.
   - The sample world gets four made-up coaches who can't sign in (`SampleWorld`, `db/seeds/sample_world.rb`):
     in different areas, one with Pickleball as well as Tennis, one verified, one with no position, one at 5 points.
     The staging deploy's sample step adds them when they are missing, as it links the sample places.
   - Tests: a coach without weekly hours, a switched-off coach and one at 5 points are left out, and the one at 5
     points comes back at 4; tags narrow with every tag ticked; the sport filter; the order with and without an area;
     a cleared position counts as none and the job reads it again; paging is stable inside a day; the sports list
     leaves out a sport whose only coach isn't listed.
   - Try on the test site: this piece has no page of its own, so it is tried in tests and through piece 2's page.
     After the deploy, check that the four sample coaches are there by opening their booking pages signed out.

2. **Find a coach on hicoach.app (server and web).**
   - For Tom: hicoach.app/explore opens on coaches, signed out. He picks a sport in the search box, ticks tags,
     picks his area, and opens a coach's booking page from a card.
   - `Web::ExploreController#show` at `/explore`, routed before the booking page's `:slug`;
     `app/views/web/explore/show.html.erb` with `_card.html.erb`. The search box lists `Explore::Sports` and filters
     the list as letters are typed, on the page, with no Google request. The filters live in the address
     (`/explore?sport=tennis&tags=kid_friendly&area=tampines`), so the back button and a shared link keep them.
     "Show more coaches" loads the next 20.
   - With nothing found: "No coaches match. Try fewer tags or another area." with a button that clears the tags.
   - A rate limit on the page for each address, as `Web::GroupClassesController` has, so the list can't be read in
     bulk.
   - The website's "Find a coach" links now land on a page; the roadmap's "To fix" line goes.
   - Design: `docs/brand.md` and the anti-slop rules; the PASS/FAIL report goes in the pull request.
   - Tests (integration): signed out, the page lists the sample coaches; the sport, tag and area filters through the
     address; a hidden coach isn't on it; "Show more coaches"; the empty state; the rate limit answers with the
     slow-down page.
   - Try on the test site, signed out and as Lisa, at phone and computer width: open `/explore`; pick Tennis, tick
     Kid-Friendly, pick Tampines; check the order and the distances against the sample coaches; open Daniel's card
     and land on his booking page; the coach at 5 points is missing.

3. **The coach on the booking page: video, badge and tags (server, web, then app).**
   - For Tom: the booking page he opens from a card tells him enough to choose. For Lisa in the app: the same on
     the booking screen.
   - `Student::BookingPage` and `Student::App::Booking` gain the video link, the badge line (gap choice 9) and the
     tag labels; `_coach.html.erb` shows them under the price lines, the video behind a play button so it doesn't
     load until asked. The app's booking screen shows the same from the API (`booking_models.dart`,
     `student_booking_screen.dart`); the video plays in the app's own player.
   - Tests: the fields are there and empty when the coach has none; a signed-out page shows them; the video link is
     a signed link that runs out.
   - Try on the test site as Lisa: Daniel's booking page on hicoach.app, and in the app's browser build on
     coach.hicoach.app (the student side). Give one sample coach the badge in tests; on the site Daniel shows it only
     if staff have given it.

4. **Reviews: writing one (server and web).**
   - For Lisa: once a lesson of hers or her children's with Daniel has been taught, she can rate him from the
     lesson's page and from Daniel's card on Home: stars and a few lines, which she can change or delete. For Daniel:
     he is told.
   - Migration `create_reviews`: coach, author (the login), stars 1 to 5, words up to 600 characters, and staff's
     hiding (who, when, why). One review per author and coach (a unique index).
   - `Reviews::Write` (make or change), `Reviews::Delete`, `Reviews::Allowed` (gap choice 11: a taught lesson or a
     group class the author paid for has ended). `Web::ReviewsController` at `/home/reviews/:slug`, with the form and
     the rule's refusal ("You can rate Daniel once a lesson with him has been taught.").
   - The notice `review_left` to the coach, in the list of notices and as a push, with words in `Push::Words`
     ("Lisa rated you 5 stars."). Turning it off joins the Notifications settings screen's other notices.
   - Tests: no review before a lesson is taught, nor after one that was cancelled; a parent can rate for a child's
     lesson; one review per coach, changed in place; a switched-off author can't write; deleting; the notice; words
     over 600 characters are refused; the same request twice keeps one review.
   - Try on the test site as Lisa: rate Daniel from one of Chloe's taught lessons; change it; read Daniel's notice
     through `GET /api/v1/notifications` as Daniel.

5. **Reviews: shown, reported and hidden (server, web and admin panel).** Split in two pull requests (14 Dec
   2026): 5a, the server, hicoach.app's pages and the API (the rating, the cards, the booking page, the
   reviews page, the booking screen's data, the report, and the services `Reviews::Hide`, `Reviews::Show` and
   `Reviews::Leave`); 5b, the admin panel's screens, which call those services.
   - For Tom: a rating on each card and the reviews on the booking page. For Daniel: he can report a review he
     thinks breaks the rules. For staff: a "Reported reviews" list where they hide one with a reason, or leave it.
   - `Reviews::Rating` (the average of shown reviews to one decimal, and how many); the cards (`Explore::Search`)
     and the booking page get it. The booking page lists the newest 5 shown reviews with "Show all reviews".
   - The coach's report: `POST /api/v1/coach/reviews/:id/report` with an optional reason. A hidden review leaves the
     average and the page at once.
   - Admin panel: `Admin::ReviewsController` with the reported list (oldest first) and every review of a coach on
     the coach's page; hiding and showing again, each with who, when and why kept. Only staff see that a review was
     hidden.
   - Tests: the average leaves out hidden reviews and those of switched-off authors; the cards and page; a coach
     can report only reviews about them (another coach's is `404`); staff hide and show again; a report sent twice.
     Admin pages are tried in tests and with a server script on a development machine, because the panel signs in
     with Google only.
   - Try on the test site: after piece 4's review, Daniel's card on `/explore` shows "5.0 (1 review)" and his
     booking page shows Lisa's review; Daniel reports it through the API and gets `200`.

6. **Reviews in the app (app).** Split in two pull requests (14 Dec 2026): 6a, Lisa's side (the rate screen, the
   links on the lesson and Home, the booking screen's rating and reviews, the all-reviews screen, and the student
   API under `/api/v1/student/coaches/:slug/review` and `/reviews`); 6b, Daniel's side (his Reviews screen with
   Report, and the new-review switch on Notifications).
   - For Lisa: "Rate Daniel" on a taught lesson's screen and on Daniel's card on Home, opening a short screen with
     the stars and the words. For Daniel: "Reviews" in "Your profile and settings", listing what students wrote with
     a Report button on each.
   - Server: `GET /api/v1/coach/reviews`; `GET/PUT/DELETE /api/v1/student/coaches/:slug/review` through piece 4's
     services; the booking screen's reviews from piece 5 already in `Student::App::Booking`.
   - Tests: widget tests for both screens, the refusal shown in the server's words, Semantics labels on the stars
     (each star is a button named "4 stars"), text scaling.
   - Try on the test site in the app's browser build: as Lisa, rate and change; as Daniel, open Reviews and report.

7. **Favourites (server and web).**
   - For Lisa: a heart on each card and on a booking page keeps a coach in "Your favourites", at the top of
     hicoach.app/explore. For Tom signed out: the heart asks him to sign in and comes back to the page.
   - Migration `create_favourites` (login and coach, unique). `Favourites` service; `POST` and `DELETE
     /:slug/favourite` on hicoach.app; `PUT` and `DELETE /api/v1/student/coaches/:slug/favourite` for the app.
   - Tests: the same request twice; a favourite coach later hidden for points stays in the favourites (gap choice
     12); a switched-off coach leaves them; a signed-out heart goes to sign-in and back.
   - Try on the test site as Lisa: favourite Daniel and one sample coach on `/explore`, reload, unfavourite.

8. **Find a coach in the app (server, then app).**
   - For Tom in the app with no coach: Home says "No lessons yet" with a "Find a coach" button. For Lisa: a "Find a
     coach" row in Account. Both open the same screen: the search box with sports, the tags, the area, favourites at
     the top, the cards, and a card opens the app's booking screen.
   - `GET /api/v1/student/explore` (`Api::V1::Student::ExploreController`) answers with `Explore::Search`, the
     sports, the areas, the favourites and the group classes of piece 9 once it is in. `Student::Home` says whether
     to show the button (gap choice 3). A link to hicoach.app/explore opens this screen when the app is installed
     (`web_links.dart`). The app keeps the last area picked on the phone.
   - Files: `mobile/lib/features/student_side/find_coach_screen.dart`, `find_coach_models.dart`, a route
     `/my/find`, the Home and Account changes.
   - Tests: the endpoint for a signed-in student; Home's button only for someone with no coach; widget tests for the
     screen (filters, empty state, paging, a card opening the booking screen), Semantics, 44 to 48px tap targets,
     text scaling.
   - Try on the test site in the app's browser build as Lisa: Account, Find a coach; filters; open a sample coach;
     the heart. Home's button for someone with no coach is tried in tests only: the test site has no such login that
     a session can sign in as.

9. **Group classes in Find a coach (server, web and app).**
   - For Tom: "Group classes" on Find a coach lists the "Anyone" classes of listed coaches, for the sport picked,
     nearest first when an area is picked, soonest first otherwise.
   - `Explore::Classes` reuses `GroupClasses::Listed`'s rules (hiding, full classes, "Your place is booked") across
     coaches; each row: the class, the coach, its time and place, places left and the price line, opening the class
     page. On hicoach.app the section sits under the coaches; in the app it is the second half of the switch
     "Coaches" and "Group classes" (gap choice 10).
   - Tests: a class hidden from the login isn't listed; a hidden coach's classes aren't listed; a full class says so;
     past and "Only people with the link" classes are left out.
   - Try on the test site as Lisa: give one of Daniel's classes "Anyone" in the coach app as Daniel, then find it on
     `/explore` and in the app.

10. **Banners, and what the coach is told (admin panel, server, web and app).**
    - For staff: a Banners page to put up an image with its words for screen readers, an optional link to a
      hicoach.app page, and the first and last day. For Tom: the live banner at the top of Find a coach. For Daniel:
      a line in "Your profile and settings" while he is hidden for points, and one under "Where your trips start"
      saying how Find a coach uses it (gap choices 13 and 16).
    - Migration `create_banners`; `Admin::BannersController` uploading through `MediaStore`; `Explore::Banner`
      (the live one with the latest first day). `Coach::Settings` gains the two lines; `settings_screen.dart` shows
      them.
    - Tests: only a banner inside its days shows; a link off hicoach.app is refused; the image's words are
      required; the hidden line appears at 5 points and goes at 4.
    - Try on the test site: a banner made with a server script on a development machine is not open to a session, so
      the banner is tried in tests; Daniel's line under "Where your trips start" is tried in the app's browser build.

11. **Promo codes: the records, and HiCoach's codes in the admin panel (server and admin panel). Money piece.**
    - For staff: a Promo codes page to make, stop and read HiCoach's codes, and later each code's uses and what it
      cost HiCoach. Nothing changes a price yet.
    - Migration `create_promo_codes` and `create_promo_code_uses`, with the fields Joshua's answers settle (the
      discount, what it applies to, the limits by coach, sport, lesson dates and times, the use limits, the days).
      `PromoCodes::Find` (a typed code to a usable code for this coach, sport, lesson and payer, or a refusal in
      words). `Admin::PromoCodesController`.
    - Tests: making and stopping; a code typed in any case; a coach-limited code refuses another coach; the use
      limits; the days.

12. **Promo codes: the coach's own codes (server, then app). Money piece.**
    - For Daniel: "Promo codes" in "Your profile and settings": make a code for lessons, packages or both, see its
      uses, stop it. Under the discount, the server's line says what a 1-hour lesson then brings him, as the price
      advice does.
    - `GET/POST /api/v1/coach/promo_codes`, `DELETE .../:id`; `Coach::PromoCodes`; the screen in
      `mobile/lib/features/settings/`.
    - Tests: a coach sees and stops only their own codes; a coach's code can't share a HiCoach code's word; the line's
      figures come from `Fees`.

13. **Promo codes: a code on a lesson booked on the booking page (server and web). Money piece.**
    - For Tom: a "Promo code" row on the booking form shows the price after the discount before he asks. For Daniel:
      the request and the lesson say a code was used, and his earnings follow the rule for whose code it was.
    - `Requests::Book` keeps the code on the lesson; the hold (`Payments::PlaceHold`), the charge
      (`Payments::Charge`), `Lessons::Payment`, the coach's earning (`coach_earnings`) and HiCoach's cost follow
      Joshua's answers; every figure comes from `Fees` and a new `PromoCodes::Price`. Cancelling, weather, refunds as
      credits, no-shows and chargebacks follow his answers too.
    - Tests: each worked example Joshua answers with becomes a test, in integer cents, including the 100% code, a
      HiCoach code ("S$10 lesson, HiCoach 50%: the student pays S$5, the coach receives S$8.64") and the minimum
      charge.

14. **Promo codes: lesson links, packages and the app (server, web, then app). Money piece.**
    - For Lisa: the code row on a lesson link, a package link and buying a package, on hicoach.app and in the app's
      booking and link screens, as far as Joshua's answers allow codes there.
    - `LessonLinks::Confirm`, `Packages::Buy` and the package fee on the price after the discount, and each credit's
      worth for "Paid per lesson" packages; the app screens show the server's lines.
    - Tests: the package worked examples, the credit's worth with a code, a code refused on what it doesn't cover.

Pieces 11 to 14 are only outlined: their fields and rules depend on the money questions below. Once Joshua has
answered, each gets its full list of files, tests and a try on the test site in Airwallex's test system, written into
this plan before it is built.

## Rules for every piece

- Every change comes with tests. A test never reaches Google, Airwallex or Firebase: it uses the existing stand-ins
  (`Places` and `Payments::Fake`, `Push::Fake`, `MediaStore::Fake`).
- The server decides. Who is listed, the order, the distances, the average rating, whether a review may be written,
  every price and every word on every screen come from the server. hicoach.app's views and the app show them; the
  app works out no rule, price or distance of its own.
- A listed coach is one a student could book now. Anything that stops booking (no rate, no weekly hours, switched
  off) or the 5 penalty points takes the coach out of Find a coach, and the same check runs for the cards, the
  group classes and the sports list.
- Never show where a coach's trips start. Students see a rounded distance from their area, never a place, a postal
  code or a position. A review shows the author's first name and the first letter of the last name, never more.
- An endpoint that records, changes or removes something can be sent twice by a phone with a bad connection, and is
  tested with the same request twice. Endpoints answer only for the signed-in login; another login's review or
  favourite is `404 not_found`.
- A new column that could hold an email, a phone number, a token or an id at an outside service goes into the
  contact scrub's `RULES` or `LEFT` (`backend/CLAUDE.md`); `contact_columns_test.rb` fails until it does.
- Nothing in this slice runs while the v1 import does (`Import::V1::Quiet`). Importing v1's reviews, favourites and
  banners is slice 15's, once these tables exist.
- Money pieces (11 to 14): integer cents; every figure from `Fees` and `PromoCodes::Price`; built by one model and
  reviewed by another; `blast-radius` before the pull request; tried in Airwallex's test system before merging. No
  money piece is built before Joshua's answers are written into the spec.
- Screens follow `docs/brand.md` and the anti-slop rules (`.claude/skills/antislop`): its tokens, Ink on Emerald 500
  for the main button, 44 to 48px tap targets, Semantics labels, text scaling and the reduce-motion setting. A
  booked hour is a "lesson". The PASS/FAIL report goes in the pull request.
- `docs/api/README.md` gets each new endpoint and field in the same pull request.
- Each piece writes the spec text of its choices into `docs/requirements.md`, under a new section "Find a coach, 14
  Dec 2026", lists them under "Decisions made for Joshua" in the roadmap, changes the roadmap's slice 11 line, and
  adds a Progress note here.
- On the test site, sign in as daniel@example.sg and lisa.moh@example.sg through `POST /api/v1/sessions` from a
  session on the "HiCoach Testing" cloud environment; the default environment can't reach the test site. The admin
  panel signs in with Google only, so its pages are tried in tests and with server scripts on a development machine.
  What wasn't tried is written "not run", never as tried (`CLAUDE.md`, "Design work").

## What can be tried where

| Where | What it can show |
| --- | --- |
| The test site, hicoach.app's pages at the test backend's address | Pieces 2, 3, 4, 5, 7 and 9 signed out and as Lisa: `/explore`, the filters, the sample coaches, a booking page, writing and reading a review, favourites |
| The test site, through the API | Pieces 4 to 9: reviews, a coach's report, favourites, `GET /api/v1/student/explore`, Daniel's notice |
| The app's browser build on coach.hicoach.app | Pieces 3, 6, 8, 9 and 10's coach lines, as Lisa (the student side) and as Daniel |
| Tests and server scripts on a development machine | The admin panel parts of pieces 5, 10 and 11; Home's button for a login with no coach; the daily position job |
| Airwallex's test system | Pieces 13 and 14, once built |
| A real phone (the Codemagic test build, Joshua's) | The review push, the video in the app's player, a hicoach.app/explore link opening the app |

## Costs

The area list and the distances cost nothing: they are worked out on the server with no Google request. The daily
job reads a trip start's position again once it is cleared after 30 days, one place look-up a coach a month: about 60 a month for
v1's 58 coaches, inside Google's free 10,000. The showcase video is already stored; students playing it from the
private bucket add Cloud Storage download charges of about US$0.12 a GB, so 1,000 plays of a 50 MB video is about
US$6. Banners are a few images. No new paid service is needed. What HiCoach's own promo codes cost is the discounts
HiCoach pays, which Joshua sets.

## Gaps in the spec, and the choices for them

Each choice follows the nearest decided rule and is the simplest for Daniel and Lisa. Each is "Recommended: Claude's
choice, 14 Dec 2026". The quoted text is what the piece named adds to `docs/requirements.md` under "Find a coach, 14
Dec 2026". None of them moves money.

1. **Who is listed** (piece 1). "A coach is in Find a coach once they can be booked: they have a sport with an
   hourly rate and weekly hours. A coach with 5 or more penalty points, or whose account is switched off, is left out.
   There is no other check: coaches are not reviewed before they can be booked, and the verified badge is separate.
   A coach can't take themselves out of Find a coach."
2. **Where Find a coach is in the app** (piece 8). "The app keeps its four tabs. Find a coach is a row in Account
   for everyone, and a button on Home for someone who has no coach yet: 'No lessons yet. Find a coach, or open your
   coach's link.'"
3. **Who counts as invited** (piece 8). "Someone with a coach is treated as invited: a lesson, a request, a lesson
   or package link, a class place, credit or a chat with any coach. They are not shown other coaches: Home lists
   only their own coaches and shows no banner, and Find a coach is under Account. Someone with no coach sees the
   button on Home. hicoach.app/explore is open to everyone, as it is a page they go to themselves."
4. **Where the student is** (pieces 1, 2 and 8). "Find a coach asks for an area, not an address: a list of
   Singapore's towns and estates (Ang Mo Kio, Bedok, Bishan and the rest), with 'Anywhere in Singapore' first. Nothing
   asks for the phone's location, and nothing typed goes to Google. The area stays in the page's address on
   hicoach.app and on the phone in the app." (Place search is for signed-in people only, Recommended 8 Dec 2026, and
   explore is signed out.)
5. **Distance** (piece 1). "Coaches are measured from where their trips start, in a straight line from the centre
   of the area, and the card says 'About 4 km from Tampines'. Under 1 km reads 'Under 1 km from Tampines'. A coach
   whose trip start has no position is listed after the others, with no distance. Students never see where a
   coach's trips start."
6. **The order** (piece 1). "With an area picked, the nearest coaches come first. Without one, verified coaches
   come first, then the others, each group in an order that changes once a day and is the same for everyone that
   day. Ratings don't set the order."
7. **The search box and the tags** (pieces 1 and 2). "The search box lists the sports that have at least one coach
   in Find a coach, the one with most coaches first, and narrows as letters are typed. The tags show once a sport is
   picked; ticking several shows coaches who have all of them. Twenty coaches show at a time, then 'Show more
   coaches'."
8. **A coach's card** (piece 1). "The photo, the name, the verified badge, the rating, the sport and hourly rate
   ('Tennis, S$80 an hour'; for a coach with more sports and no sport picked, the first two and 'and 1 more'), the
   tags, the distance, and the heart. The card opens the coach's booking page."
9. **The badge, and what the booking page adds** (piece 3). "The badge reads 'Verified'. Tapping or hovering it
   says 'HiCoach has checked this coach.' The booking page adds the showcase video behind a play button, the badge,
   the tags and the reviews. The coach's written bio from v1 isn't shown: v2 has no place for a coach to change it."
   (The words of the badge's line are also on Joshua's list below, as a public claim.)
10. **Group classes** (piece 9). "Find a coach has 'Coaches' and 'Group classes'. The classes are the 'Anyone' classes
    of coaches in Find a coach, for the sport picked, nearest first with an area and soonest first without, each
    with its coach, time, place, places left and price line, as on the coach's booking page."
11. **Reviews** (pieces 4 to 6). "The person who pays (Lisa, for her lessons and her children's) can rate a coach
    once a lesson or a group class with that coach has been taught, from that lesson's page or the coach's card on
    Home. One review for each coach: 1 to 5 stars, and words up to 600 characters if they want. They can change it
    or delete it at any time; the review shows the date it was last changed. It shows at once, with the author's
    first name and the first letter of the last name ('Lisa M.'). No photos. Nobody is asked by push or email to
    write one. The coach can't reply; the coach can report a review, and HiCoach staff hide it with a reason or
    leave it. Staff can hide any review. A hidden review and the reviews of a switched-off account don't show and
    don't count in the rating. The rating is the average of the reviews that show, to one decimal, with how many:
    '4.8 (12 reviews)'; with none, the card says 'No reviews yet'. The coach gets a notice and a push: 'Lisa rated you
    5 stars.'"
12. **Favourites** (pieces 7 and 8). "A heart on a coach's card and booking page. Favourites show first in Find a
    coach, under 'Your favourites', for the signed-in person only, also a coach later hidden for penalty points, who
    they can still book. A switched-off coach leaves them. Booking a coach doesn't make them a favourite, since Home
    already lists the student's coaches. The coach isn't told."
13. **Banners** (piece 10). "HiCoach staff put up a banner in the admin panel: an image, its words for screen
    readers, an optional link to a page on hicoach.app, and its first and last day. One banner shows at a time, the
    live one with the latest first day, at the top of Find a coach on hicoach.app and in the app, and nowhere else."
14. **Search engines** (piece 2). "hicoach.app/explore is kept out of search engines, as every hicoach.app page is
    today." (Whether to open it to search engines is on Joshua's list.)
15. **Reading the list in bulk** (piece 2). "Find a coach answers a limited number of requests a minute from one
    address, and says 'Too many requests. Wait a minute and try again.' past it, as hicoach.app's other pages do."
16. **What the coach is told** (piece 10). "While a coach has 5 or more penalty points, 'Your profile and
    settings' says: 'You're hidden from Find a coach until you have fewer than 5 penalty points. Your students can
    still book you.' Under 'Where your trips start': 'Find a coach shows students how far this is from their area.
    They never see the place.'"
17. **Profile views** (piece 2). "Opening a coach's booking page from Find a coach counts as a profile view, as any
    opening does. Being shown on a card doesn't."
18. **A link to explore** (piece 8). "A link to hicoach.app/explore opens Find a coach in the app when the app is
    installed."

A technical choice (Claude's, 14 Dec 2026), not a product rule: Find a coach reads the coach's existing trip start
and adds no new place to the coach's settings, and the daily job keeps its position within Google's 30 days.

## Money questions only Joshua can answer

**Answered, Joshua, 21 Dec 2026.** All 18 are decided, in the order asked: `docs/requirements.md`, "Promo codes".
Pieces 11 to 14 can start. One reading to confirm with him: answer 9 (the student pays the minimum) is taken to
mean a price a code brings under S$1.04 but not to S$0, since a 100% code still charges nothing (5 Dec). The
questions stay below as they were asked.

HiCoach's fee and its prices are Joshua's. The spec settles who bears a discount, the fee on a coach code (on the
price after the discount), the fee and the coach's share on a HiCoach code (on the full price), 100% codes, one code
per lesson, and what a coach's code can cover. It doesn't settle these. Pieces 11 to 14 wait for his answers. The
examples use a S$80 hourly rate.

1. **The discount.** A percentage only (v1 stored a rate), or also an amount off ("S$10 off")?
2. **What it takes off.** The lesson's price only, or the distance surcharge too? A S$80 lesson with a S$30 surcharge
   and a 50% code: S$55 or S$70?
3. **Credit.** Can a code be used on a lesson that credit pays for? Credit is hours, so a code changes nothing there.
   When credit pays half an hour of a 1-hour lesson, does the code take its share off the card part only?
4. **Weekly lessons.** Does a code on a weekly lesson discount the first lesson only, every lesson while the code
   lasts, or a set number of weeks?
5. **Group classes.** Can a code be used on a class place, whose price is only known when the class starts? Is the
   hold the most it could cost after the discount?
6. **Links and packages.** Can a code be used on a lesson link, where the coach already set the price for that
   student? Can a HiCoach code be used on a package (the spec lists a HiCoach code's limits by coach, sport and
   lesson dates and times only)?
7. **A HiCoach code on a package.** Is the package fee worked out on the full price, as for a lesson? For a "Paid
   per lesson" package, is each credit then worth the full price less that fee, divided by the hours, with HiCoach
   paying its part as each credit is used, or at once?
8. **A HiCoach code for 100%.** "Nothing to pay" says no payment goes through Airwallex and no fee is taken. The
   HiCoach code rule says the coach receives the full price less the fee on the full price. Is that right for 100%:
   a S$80 lesson brings Daniel S$76.12, all paid by HiCoach?
9. **The minimum charge.** A 95% code on a S$20 lesson leaves S$1, which the minimum charge raises to S$1.04. Is the
   student charged S$1.04, is the lesson free, or is such a code refused?
10. **Late cancellation.** A late-cancelled lesson with a code: is the charge the price after the discount? With a
    HiCoach code, does Daniel still receive the full price less the fee, as for a taught lesson?
11. **Credit given back.** Weather, a coach no-show and a coach's refund give back credit in hours, worth the full
    price. With a 50% code a student paid S$40 and gets back an hour worth S$80. Is that right, or does a lesson
    paid with a code give back money, or less time?
12. **Chargebacks.** "The coach pays" a chargeback. With a HiCoach code, Daniel received S$76.12 from a S$40 charge.
    Does he pay back S$40, his S$76.12, or does HiCoach carry its own part?
13. **Use limits.** How many times can a code be used: in total, by one login, by one family (two parents linked to
    the same child are two logins)? Does a code have an end date, a start date, or a limit to new students only? Can a coach
    limit their own code to some students?
14. **When a use counts.** Is a code used up when a request is sent, when the coach accepts, or when the lesson is
    charged? Does a declined request, one that lapses or a lesson cancelled free give the use back?
15. **Changes after booking.** When the lesson's length, place or time changes (a reschedule, staff's change), does
    the code apply to the new price? A code that ends between booking and the lesson's end: does it still apply?
16. **Where it shows.** The student's lesson page and History ("S$40, S$40 off with SUMMER"?), the coach's lesson
    card, Earnings and the income statement (the full price with HiCoach's part shown, or only what reached the
    wallet?), the payouts list and HiCoach's own report of what its codes cost.
17. **HiCoach's money.** HiCoach's part of a HiCoach code comes out of HiCoach's own money in its Airwallex
    account. Is it paid into the coach's wallet with the lesson's charge, like the rest of the earning, so the Sunday
    payout includes it?
18. **A package with its own discount.** A package already priced lower by the coach: can a code take more off?

## Decided points that look wrong or clash

For Joshua; nothing here is changed by this plan.

- **"Group Lessons" is a tag, and group classes are now bookable.** A coach who ticks "Group Lessons" may have no
  class anyone can join, and a coach with "Anyone" classes who didn't tick it isn't found by the tag. Recommended:
  the "Group Lessons" tag also finds coaches with an "Anyone" class to come. Until he says so, the tag is only what
  the coach ticked.
- **"Trial Class" promises something v2 has no rule for.** There is no trial price or trial lesson in v2; the tag is
  only the coach's word. A student who books expecting a cheaper first lesson pays the coach's rate. Either it stays
  a word, a coach makes a promo code for it once those are built, or the tag goes.
- **The fee on a promo code.** "The fee is worked out on the price after the discount" (5 Dec 2026) is written for
  every code, and "When HiCoach bears a code, the coach still receives the full price minus HiCoach's fee worked out
  on the full price" (6 Dec 2026) says otherwise for HiCoach codes. Read together, the first is for coaches' codes.
  The spec should say so. Money questions 8 and 9 follow from the same lines.
- **Photos on reviews.** The spec carries over "files such as photos and chat media" (Decided), and decision 20 then
  took chat photos out. v1's reviews have photos. This plan's reviews have none (gap choice 11), so v1's review
  photos would not move. Is that right?
- **The roadmap's slice 6 line** says "the six coach tags, with slice 11" are left. Coaches already tick them in
  Settings; only showing them to students is left, and this slice does it. The line changes with piece 3.
- **hicoach.app/explore on the live site.** The website links every page to hicoach.app/explore, but hicoach.app is
  the static website on Firebase Hosting and the explore page is a Rails page on Cloud Run. Nothing in the spec says
  how hicoach.app sends `/explore`, `/home` and the booking pages to Rails. That belongs to the cutover's plan; until
  then the website's links stay dead on the live site.
- **`docs/data-retention.md`** has a row for "promo code use" but none for reviews, favourites or banners. The
  policy is approved, so it is not edited here. Recommended rows: reviews and favourites until the account closes or
  the review is deleted; banners until staff remove them.

## Waiting on Joshua

**Answered, Joshua, 21 Dec 2026** (`docs/requirements.md`, "Decisions of 21 Dec 2026 (Joshua)"). 2: "Verified"
needs an ID and a coaching certificate checked, otherwise "ID checked". 3: any student can review anonymously,
hidden from everyone but staff, and the terms and the privacy policy must say so. 4: /explore and the booking
pages are opened to search engines. 5: the settings page holds the fee, changed by some staff only, for bookings
after the change, each change logged; which staff is still open. 6: "Group Lessons" also finds coaches with an
open class; "Trial Class" is dropped until promo codes exist, then returns as a coach's code for a cheaper first
lesson (to confirm); reviews have no photos and v1's don't move. 7: a "Show me in Find a coach" switch in
Settings, on by default. None of these is built yet. The list stays below as it was asked.

None of the first ten pieces waits on him. They are built with the choices above, and he can change any of them.

1. **The money questions** above, in one sitting. Pieces 11 to 14 can't start before.
2. **The badge's words**, a public claim about each coach: "Verified", with "HiCoach has checked this coach."
   Does that match what staff check (an ID, a coaching certificate, a call)?
3. **Reviews in the terms and the privacy policy.** What a review may say and that HiCoach may hide one, in the
   terms; that a review shows on the open web with the author's first name and last initial, in the privacy policy.
   For him and the lawyer, with the policy's other changes.
4. **Search engines.** Should hicoach.app/explore and the coaches' booking pages be open to Google's search, to bring
   students in? Today every hicoach.app page asks search engines to stay out. Opening them is a choice about what
   reaches the public.
5. **The admin panel's "settings".** Slice 13's last piece says "promo codes, banners and settings". The fee is fixed
   in the spec, and v1's settings (the fee, the payout schedule, the terms) are decided elsewhere in v2. What should
   staff be able to change? Until he says, this plan builds no settings page.
6. **The two clashes about tags** ("Group Lessons", "Trial Class") and **v1's review photos**.
7. **A coach who doesn't want to be found.** Gap choice 1 lists every bookable coach. Some coaches may want only the
   students they invite. Should a coach be able to leave Find a coach?

## Not in this plan

- Importing v1's 5 reviews, 240 favourites and 2 banners: slice 15's import, once these tables exist.
- A coach replying to a review.
- Sorting or filtering by price, rating or a free time, and showing a coach's next free time on the card: the free
  times take a full read of each coach's week.
- A map of coaches. The spec has none, and Google's map would add a cost.
- The phone's location, a postal code or an address for the student's area.
- How hicoach.app reaches the Rails pages on the live site: the cutover's plan.
- The admin panel's settings page, until Joshua says what it holds.

## Progress

- 14 Dec 2026: piece 1 built (`Explore::Search`, `Explore::Areas` with 34 areas, `Explore::Sports`, `Explore::Listed`, `TripStartPositionsJob` at 03:59 every day, and the four sample coaches added by `staging:sample_week`), in review. Gap choices 1 and 4 to 7 are in `docs/requirements.md`, "Find a coach, 14 Dec 2026", and in the roadmap's "Decisions made for Joshua".
- 14 Dec 2026: piece 2 built (`Web::ExploreController` at `/explore`, its views, two Stimulus controllers loaded without Turbo, each card's `sport_lines` in `Explore::Search`), in review. Its choices are in `docs/requirements.md`, "Find a coach, 14 Dec 2026"; the website's "Find a coach" links are left as they are.
- 14 Dec 2026: piece 3a built (the server and hicoach.app: `Student::BookingPage#badge`, `#tag_labels` and `#video_url`, the same in `coach` of the app's booking screen, and `_coach.html.erb` with `_coach_script.html.erb`), in review. Gap choice 9 and the badge's line are in `docs/requirements.md`, "Find a coach, 14 Dec 2026"; 3b, the app's booking screen, is next.
- 14 Dec 2026: piece 3b built (the app's booking screen: `BookingScreen` reads `coach.video_url`, `video_label`, `badge` and `tags`, `CoachBadgeButton` and `CoachTagChips` in `booking_coach.dart`, the player in `coach_video_screen.dart`), in review. Its choices, the failed video's words among them, are in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- 14 Dec 2026: piece 4 built (`Review`, `Reviews::Allowed`, `Reviews::Write`, `Reviews::Delete`, the notice `review_left` with its switch `review_notices`, `Web::ReviewsController` at `/home/reviews/:slug` with `Student::ReviewPage`, and the links on a taught lesson's page and the Home coach card), in review. Its choices are in `docs/requirements.md`, "Find a coach, 14 Dec 2026"; the app's switch for the notice waits on piece 6.
- 14 Dec 2026: piece 5a built (`Reviews::Rating` and `Reviews::Shown`, the rating on the cards and the booking page, the newest 5 reviews there and every one at `/:slug/reviews`, `rating`, `reviews` and `all_reviews_count` in the app's booking screen, `POST /api/v1/coach/reviews/:id/report` with `review_reports`, and `Reviews::Hide`, `Reviews::Show` and `Reviews::Leave` with `review_moderations`), in review. Its choices are in `docs/requirements.md`, "Find a coach, 14 Dec 2026"; 5b, the admin panel's screens, is next.
- 14 Dec 2026: piece 5b built (`Admin::ReviewsController` with "Reported" and "Dealt with" at `/admin/reviews`, "Reviews" with the open reports' count in the admin bar, and the "Reviews" card on the coach's admin page, all through `Reviews::Hide`, `Reviews::Show` and `Reviews::Leave`; no migration), in review. Its choices are in `docs/requirements.md`, "Find a coach, 14 Dec 2026"; piece 6, reviews in the app, is next.
- 14 Dec 2026: piece 6a built (`Api::V1::Student::ReviewsController` at `/api/v1/student/coaches/:slug/review` and `/reviews` with `Student::App::ReviewScreen`, `review` on the app's lesson and Home coaches, `reviews_heading` and `all_reviews_label` in the booking screen; in the app `student_review_screen.dart` with the rate and all-reviews screens, the links on the lesson and Home, and the rating and newest 5 on the booking screen; no migration), in review. Its choices are in `docs/requirements.md`, "Find a coach, 14 Dec 2026"; piece 6b, Daniel's Reviews screen and the switch, is next.
- 14 Dec 2026: piece 6b built (`GET /api/v1/coach/reviews` with `Coach::ReviewsScreen`, `report` in the report's answer, `rating_line` in the coach's settings, and the `review_left` notice opening `/settings/reviews`; in the app `reviews_screen.dart` with the Report sheet, the Reviews row in Settings and the "New reviews" switch on Notifications; no migration), in review. Its choices are in `docs/requirements.md`, "Find a coach, 14 Dec 2026"; piece 7, favourites, is next.
- 14 Dec 2026: piece 7 built (`favourites` with `Favourite`, `Favourites::Add`, `Favourites::Remove` and `Favourites::For`, `Web::FavouritesController` at `/:slug/favourite` with the heart on the cards and the booking page and "Your favourites" on `/explore`, `Api::V1::Student::FavouritesController` at `/api/v1/student/coaches/:slug/favourite`, and `favourite` with `heart_label` in the booking screen's coach), in review. Its choices are in `docs/requirements.md`, "Find a coach, 14 Dec 2026"; piece 8, Find a coach in the app, is next.
- 16 Dec 2026: piece 8 built (`Student::HasCoach` with `find_coach` on Home, `Explore::Words` shared with hicoach.app's page, `Student::App::FindCoach` at `GET /api/v1/student/explore`, `heart` in the booking screen's coach; the app's `FindCoachScreen` at `/my/find` from Home, Account and hicoach.app/explore links, and `FavouriteHeart` on its cards and the booking screen), in review. Its choices are in `docs/requirements.md`, "Find a coach, 14 Dec 2026"; piece 9, group classes in Find a coach, is next.
- 20 Dec 2026: piece 9 built (`Explore::Classes`, with `GroupClasses::Listed.classes` shared with the booking page and `Explore::Areas.distance_line` shared with the cards; "Group classes" under the coaches on hicoach.app/explore; `classes_heading`, `classes` and `classes_empty` in `GET /api/v1/student/explore`; the app's "Coaches" and "Group classes" switch; `TripStartPositionsJob` reads listed classes' places again too; no migration). Its choices are in `docs/requirements.md`, "Find a coach, 14 Dec 2026"; piece 10, banners, is next.
- 20 Dec 2026: piece 10 split in two. Its second half built: what the coach is told (`find_coach` with `hidden_line` and `trips_start_line` in `Coach::Settings`, the line under the name in the app's "Your profile and settings" and the one under "Where your trips start"; no migration). Banners, its first half, are next.
- 20 Dec 2026: piece 10's first half built: banners (`create_banners`, `Banner`, `Banners` for staff with the image written through the backend by `MediaStore#write`, `Admin::BannersController` at `/admin/banners`, `Explore::Banner` choosing the live one with the latest first day; at the top of `/explore`, as `banner` in `GET /api/v1/student/explore`, and in the app's `FindCoachScreen`). The image's type is read from its first bytes (JPEG or PNG, up to 5 MB); the link is stored as a path on hicoach.app, so the test site links to itself. Tried by tests only: the admin panel's sign-in is Google only, and the bucket is not open to a session. What the coach is told, the second half, is in its own pull request.
- 22 Dec 2026: piece 11 built (`create_promo_codes` with `promo_codes` and `promo_code_uses`, `PromoCode`, `PromoCodeUse`, `PromoCodes.create_hicoach!` and `stop!`, `PromoCodes::Find`, `Admin::PromoCodesController` at `/admin/promo_codes` with "Promo codes" in the admin bar; only the staff who approve payouts make and stop a code). Nothing reads a code when booking yet. Its choices are in `docs/requirements.md`, "Promo codes". The admin bar's links are 14px so the bar keeps one line at 1280 with the new link. A coach's code's "new students only" column and its check come with piece 12; a use's link to what was booked comes with piece 13.
- 22 Dec 2026: piece 12 split in two, the server then the app. Its server part built (`add_new_students_only_to_promo_codes`, `PromoCodes::Price` for what a code takes off, `Coach::PromoCodes` with the screen, the preview line from `Fees`, making and stopping, `Api::V1::Coach::PromoCodesController` at `/api/v1/coach/promo_codes` with `preview`; `PromoCodes::Find` refuses a new-students-only code to someone on the coach's Students list). Its choices are in `docs/requirements.md`, "Promo codes". The screen in the app is its second part.
- 22 Dec 2026: piece 13 split in two. Its first part built, a coach's own code on a lesson booked from their page (`add_promo_codes_to_lessons` with `lessons.promo_code_id`, `recurring_series.promo_code_id` and what a use was for; `PromoCodes::Uses` counts a use and gives it back; `Requests::Book` takes `promo_code` and says `promo_line`; `Lessons::Payment` takes the code off the card's part of the lesson price, never the distance charge; `Series::Extend` carries a weekly lesson's code to the weeks its rule covers; the booking page's "Promo code" row; `promo_code` and `promo_line` in the app's booking API, which the app's field uses in piece 14). `PromoCodes::Find` is asked with `own_only`, so HiCoach's codes aren't taken yet. The second part: HiCoach's codes on a booking, HiCoach's part of the price into the coach's wallet, the coach's "HiCoach paid" line and the admin panel's cost of each code. Not tried in Airwallex's test system: that needs a deploy.
- 22 Dec 2026: piece 12's screen in the coach app built (#536: `promo_codes.dart`, `promo_codes_screen.dart`, `promo_code_form_screen.dart`, the "Promo codes" row in Settings). Piece 13's second part built, HiCoach's own code on a lesson: `PromoCodes::Find` finds HiCoach's codes on a booking again; `Lessons::Payment#hicoach_pays_cents` is what the code took off the coach's earning; `PromoCodes::HicoachPays` records it as a `promo_code` earning when the lesson ends or a late cancellation is charged, once for each lesson (`add_promo_code_earnings`, a unique index); `RecurringSeries#promo_code_for` asks each week against the code's lesson days and times; the coach's lines, wallet row, weeks ahead and lesson worth read the full price; `/admin/promo_codes` shows "Paid to coaches". Checked by tests and the full `bin/ci`. Not tried on the test site or in Airwallex's test system, which the plan asks for before go-live: the test site deploys `main` only. Piece 14's app part built 22 Dec: `promo` on the student booking screen's answer and the "Promo code" row of the app's details step. Left for piece 14: packages. A code with a custom time needed nothing: its details step is the booking page's, and it has its own test since 22 Dec.
