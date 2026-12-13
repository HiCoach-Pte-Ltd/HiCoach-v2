# Slice 7: the student side

Plan of 8 Dec 2026. Joshua answered the questions the same day; the answers are in the spec,
`docs/requirements.md`, under "Student side, 8 Dec 2026". Other parts of the spec that bear on it:
"Booking a lesson", "Recurring lessons", "Rescheduling", "Cancellations", "Weather", "Reports and
contests", the parent accounts paragraph under "Roles and features", and "Payment links".

No design has a student screen. The pages are built in the style of the lesson link page
(`app/assets/stylesheets/web.css`, `docs/brand.md`).

## What already exists

- Students have web pages at `hicoach.app` (Rails pages, `app/controllers/web`), signed in with a
  session cookie through Google, Apple or a password: the lesson link page (`/l/CODE`), the group
  class page (`/g/CODE`), the card page (`/account/card`), the chat page (`/chat/<coach>`) and the
  coach's booking page (`/<coach>`), which today says "Ask Daniel for a lesson link."
- The rules a student's actions need are mostly built for the coach side and take "who acts" as an
  input or can be given one: `Cancellations::Rules`, `Reschedules`, `Requests` (a student's booking
  request and series request already exist as records the coach answers), `Suggestions::OtherTimes`,
  `Coach::FreeSlots`, `Weather::Report`, `StudentHoliday`, `GuardianLink`.
- There are no credits yet (slice 5) and charging is being built (slice 4). Each piece says what it
  shows until then.
- The phone app has no student screens; `mobile/lib/features/booking` and `parents` are empty.

## Pieces (each its own pull request, web pages first)

1. **Home and lesson list.** `hicoach.app/home`: the next lesson, "Waiting for you", "Waiting for
   your coach", the upcoming lessons of the next 4 weeks (lessons and group classes), a card for each
   coach. A lesson's own page, `/home/lessons/<id>`. A link to the home at the top of every student
   page. "home" is kept from coaches' booking page names.
2. **Cancelling and rescheduling.** On a lesson's page: Cancel (free before the coach's window,
   charged inside it, said before the student confirms; this lesson or the whole series), Reschedule
   (one or several times, this lesson or all later), and answering the coach's reschedule request or
   series change. The coach is told.
3. **Booking from the booking page.** The coach's open times on `/<coach>` from `Coach::FreeSlots`;
   picking one or more slots (two next to each other make one longer lesson), several lessons in one
   go, "Repeat every week", the place and a note; the request page that says the coach hasn't
   confirmed yet; the card check once payments are on.
4. **Parents and children.** "For me" or a child when booking; adding a child (name and birth year);
   "Add another parent" and its one-use link that lasts 7 days; the coach sees the child's age.
5. **Holidays and skipped weeks.** The student sets the dates they are away (every coach); a coach's
   holiday for one student; picking another time for a skipped week.
   Split into 5a to 5d on 9 Dec 2026: 5a, the student sets a holiday (`StudentHolidays::Plan` and
   `Set`, `/account/holidays` with a review page); 5b, removing or changing one (weekly lessons more
   than 24 hours away come back if the time is still free); 5c, picking another time for a skipped
   week (a request the coach accepts, from the free times of the next 4 weeks); 5d, the coach sets a
   holiday for one student, in the coach's app. On 9 Dec 2026 5d was split again: 5d, the rules
   (`StudentHolidays::Plan`, `Set` and `Change` for one coach), the coach's API, and Change and Remove
   on the student's Holidays page; 5e, the coach app's screens.
6. **Weather, no-show and contests.** "Report weather" from 1.5 hours before the lesson until it
   ends, and the coach's approval in the coach app; "My coach didn't show up" and the coach's
   confirmation; the "Disagree" button for the 48-hour contest window, recorded in a dispute log;
   past lessons on the home.
7. **Links that open the app**, and Android's install referrer. Needs the app's student screens.

After the web pieces: the same journeys as student screens in the Flutter app, on a JSON API under
`/api/v1/student` that calls the same services. Their plan is
`docs/superpowers/plans/2026-12-11-student-app.md` (11 Dec 2026).

## Piece 1 in detail

- `Student::Home` (service): for a user, the lessons they pay for (`lessons.payer_id`) and the group
  class places they pay for. It gives the next lesson; what waits for them (open lesson links for
  their login, with the link's address; a coach's waiting reschedule request on one of their
  lessons); what waits for the coach (their requests with status `waiting_for_coach`, their own
  waiting reschedule requests); upcoming confirmed lessons and class places from now to 4 weeks
  ahead, by day; and their coaches. Every sentence is written in the service, as `LessonLinks::Page`
  does.
- `Student::LessonPage` (service): one lesson's rows (when, length, place, court, for, price), the
  coach's note, its status line, for the payer only.
- `Web::HomeController#show` and `Web::HomeLessonsController#show`; signed out, the sign-in card;
  anyone else's lesson is "not found".
- Routes `get "home"` and `get "home/lessons/:id"`; "home" added to `Coach::BookingPage::RESERVED`.
- The layout's top bar links "Your lessons" to `/home` for a signed-in person.
- Tests: `test/services/student/home_test.rb`, `test/integration/web/home_pages_test.rb`.

Not in piece 1: credits on the coach card (slice 5), any button that changes a lesson (piece 2),
past lessons (piece 6).

## Piece 2 in detail

Joshua's answers of 9 Dec 2026 are in the spec ("Student side", "Cancelling and rescheduling on the
student's pages"). Piece 2 is four pull requests:

- 2a, cancelling: `Lessons::CancelByStudent` (this lesson, or this and all later lessons, which
  ends the series; decided by `Cancellations::Rules`, kind `student`), `Student::CancelPage` (every
  sentence of the cancel page), `GET` and `POST /home/lessons/:id/cancel`. The coach gets
  `lesson_cancelled_by_student`; a student who ends a series gets `series_cancelled_by_student`.
  The card is charged or its hold released by the jobs that already do so for a coach's
  cancellation.
- 2b, answering the coach's request: accept (picking one of several times) or decline, with
  `Reschedules::Answer`, for one lesson and for a series change.
- 2c, asking to move one lesson: the student's picker over the coach's free times, several times,
  the coach's limit and "no reschedules", and "Take back request".
- 2d, asking to move a weekly lesson until a date or for good.

## Piece 3 in detail

Joshua's answers of 9 Dec 2026 are in the spec ("Student side", "Booking from the coach's booking
page"). Two pull requests:

- 3a, booking: `Requests::Book` (one or more 1-hour times; times next to each other make one
  lesson; each becomes a lesson waiting for the coach, or with "Repeat every week" a series request),
  `Student::BookingPage` (every sentence of `hicoach.app/<coach>`), `POST /<coach>/book`. The coach
  gets `booking_requested` or `series_requested` and answers on the Requests tab with the services
  that already exist (`Requests::AcceptBooking`, `Requests::AcceptSeries`).
- 3b: holding the card at booking for a lesson less than 6 days away (today `CardHoldsJob` lets go
  of a hold on a lesson still waiting for the coach after 15 minutes, so it holds once the coach
  accepts), and the student taking back a booking the coach hasn't answered.

## Piece 4 in detail

Joshua's answers of 9 Dec 2026 are in the spec ("Student side", "Parents and children"). Three pull
requests:

- 4a, children: `learners.birth_year`; `Children` (the login's children, the years offered, add,
  change, remove when unused, find or add by name); `Student::ChildrenPage` and
  `Web::ChildrenController` (`/account/children`); "A new child" on the booking page
  (`Requests::Book`); the birth year on a lesson link for a child (`LessonLinks::Confirm`) and for a
  new child joining a group class (`GroupClasses::Join`).
- 4b, the coach sees the age: "9 this year" beside a child's name in the coach's app (the lesson
  card, a request, the student picker), from the API.
- 4c, the second parent's link: "Add another parent" makes a link that works once and for 7 days
  (`ParentInvite`, `ParentLinks`, `Student::ParentLinkPage`, `Web::ParentLinksController`,
  `/parent/:code`); the parent who opens it signs in and is linked. Up to 4 parents; the parent who
  sent the link can remove the one who joined through it.
- 4d, what the second parent sees and does: a parent sees every lesson of their children and can
  cancel or move any of them; the parent who booked pays, and is told.

## Progress

- 8 Dec 2026: questions answered; the spec section, the roadmap and this plan written. Piece 1 begun.
- 9 Dec 2026: piece 1 merged (pull request 90). Piece 2's questions answered; 2a (cancelling) begun.
- 9 Dec 2026: 2a (cancelling) is pull request 102. 2b (answering the coach's request) built on top of it: `Student::RequestCard`, `Web::LessonRequestsController`.
- 9 Dec 2026: 2a merged (pull request 102). 2b (pull request 104) was merged into 2a's branch, not main, so it is carried into 2c's pull request. 2c built: `Reschedules::Ask`, `Reschedules::TakeBack`, `Student::MovePage`, `Student::OwnRequestCard`, `Web::LessonMovesController`. Left: 2d.
- 9 Dec 2026: 2b and 2c merged (pull request 108). 2d built: `Reschedules::Ask` takes scope and until_on, `Student::MovePage` asks the three choices, `Student::ChangeLines`. Piece 2 is complete with it; piece 3 (booking from the booking page) is next.
- 9 Dec 2026: 2d is pull request 114 (open). Piece 3's questions answered; 3a (booking) begun.
- 9 Dec 2026: 2d and 3a merged (pull requests 114 and 119). 3b built: `Requests::Book` holds the card for a lesson within 6 days (`Payments::PlaceHold`), `CardHoldsJob` keeps a waiting booking's hold, `Payments::Approval` knows a booking, `Requests::TakeBack`, `Student::WeeklyRequestPage`. Piece 3 is complete with it; piece 4 (parents and children) is next.
- 9 Dec 2026: 3b merged (pull request 121). Piece 4's questions answered; 4a (children and the birth year) begun.
- 9 Dec 2026: 4a merged (pull request 131). 4b built: `learner_age` on the coach's lesson card, the student picker and a class's students (`Copy.learner_age`); the coach's app shows it on a request, a lesson's screen, the picker and a class. Left: 4c (a second parent).
- 9 Dec 2026: 4b merged (pull request 135). Joshua answered 4c's two questions (the inviter removes; up to 4 parents). 4c split in two: 4c built, the "Add another parent" link (`ParentInvite`, `ParentLinks`, `guardian_links.invited_by_id`, notification kinds `parent_joined` and `parent_removed`). Left: 4d, the second parent sees and changes the child's lessons.
- 9 Dec 2026: 4c is pull request 140. 4d built on top of it: `Family` decides whose lessons a login sees and changes (it pays, or it is a parent of the child), used by the home, the lesson page, cancelling, moving, answering, taking back and a class place; the parent who pays is told by `lesson_changed_by_parent`. Next: piece 5.
- 9 Dec 2026: 4d is pull request 142. Joshua answered piece 5's four questions (a holiday gives up class places; a removed holiday's weekly lessons come back if free; the coach accepts a time picked for a skipped week; times from the next 4 weeks). 5a built on top of 4d: the student sets a holiday (`StudentHolidays`, `Student::HolidaysPage`, `Student::HolidayReview`, `Web::HolidaysController`, cancellation kind `student_holiday`, notification `student_holiday_set`). Next: 5b.
- 9 Dec 2026: 5a is pull request 144. 5b built on top of it: removing a holiday or changing its dates (`StudentHolidays::Change`, `Student::HolidayChangeReview`, "Change dates" and "Remove holiday" on the Holidays page, notifications `student_holiday_removed` and `student_holiday_changed`). Weekly lessons, and a member's weeks of a weekly class, come back when more than 24 hours away and still free; one-off lessons and one-off class places stay given up. The class-place rule was Claude's choice (spec, "Details of removing or changing a student holiday"); Joshua confirmed it on 11 Dec 2026. Next: 5c.
- 9 Dec 2026: 5b is pull request 149; 142, 144 and 149 are merged. Joshua answered 5c's three questions (every skipped week counts, also the student's own holiday; until 4 weeks after the week; a coach who takes no reschedules still gets these). 5c built from main: another time for a skipped week is a booking that can offer several times (`SkippedWeeks`, `SkippedWeeks::Ask`, `Student::SkippedWeekPage`, `BookingTime`, lessons' `make_up_series_id` and `make_up_usual_starts_at`); the coach picks one on the Requests tab (`Requests::AcceptBooking` with `starts_at`; the coach app shows the times and "Instead of…" line). Next: 5d.
- 9 Dec 2026: 5c merged (pull request 155). Joshua answered 5d's questions (both ways in; the coach, the student and either parent change or remove it; both parents are told; a "Waive the late charges" switch that waives as the Waive button does). 5d split into 5d (rules and coach API) and 5e (the coach app's screens). 5d built: `StudentHolidays::Plan`, `Set` and `Change` take the coach a holiday is for, `Coach::StudentHolidayReview`, `/api/v1/coach/student_holidays`, and the Holidays page's Change and Remove for a coach's holiday. Next: 5e.
- 9 Dec 2026: 5d is pull request 165. 5e built on top of it: the coach app's "Who is away?" screen (Me, or a student), a student's holiday dates, review (with "Waive the late charges") and done screens, the holidays the coach set with Change dates and Remove holiday, and a lesson's "Holiday" button (`student_holiday` action, `learner` on the lesson details). Piece 5 is then complete; next is piece 6, after Joshua's go-ahead.
- 10 Dec 2026: 5e merged (pull request 169). Joshua answered piece 6's questions (a report before the start asks for a weather cancellation; the coach can answer until 1 hour after the lesson, then it is accepted; "My coach didn't show up" from 10 minutes in, settled for the student when the coach hasn't answered by the end; the coach gets Disagree too). Piece 6 split into 6a to 6e (spec, "Details of weather reports, no-shows and contests"). 6a built: the student reports weather (`StudentWeatherReport`, `Weather::StudentReport`, `Weather::AnswerStudentReport`, `Weather::AcceptUnanswered` in `LapseRequestsJob`, `Student::WeatherPage`, `Web::WeatherReportsController`), the coach's `POST …/weather_report/agree` and `/decline` and `student_weather` on the lesson details. Next: 6b, the coach app's screens for it.
- 10 Dec 2026: 6a merged (pull request 202). 6b built: a student's weather report in the coach's app (`weather_reports` on `GET /api/v1/coach/requests`, a list of its own so an older app still reads the rest; the card in the alarm, Requests and Home; `StudentWeatherSection` on the lesson's screen). Next: 6c, "My coach didn't show up".
- 10 Dec 2026: 6b merged (pull request 208). Joshua changed the no-show rule (the coach answers until the end of the day, not the lesson's end) and added taking a report back. 6c built: `NoShowReport`, `NoShows::Report`, `TakeBack`, `Answer` and `AcceptUnanswered` (in `LapseRequestsJob`; `CardChargesJob` waits for it), `/home/lessons/:id/no-show`, `no_show` on the lesson details and `no_show_reports` on the requests, and the coach app's card for both kinds of report (`StudentReportSection`). Next: 6d, Disagree and the dispute log.
- 11 Dec 2026: 6c merged (pull request 210). Joshua answered 6d's questions (the coach's pay waits while HiCoach decides; for the student, back to the card or the credit; for the coach, the card is charged after all; each side reads the other's words and can reply once). 6d part 1 built: `Disagreement`, `Disagreements::Write`, `Decide` and `Page`, `/home/lessons/:id/disagree`, `POST …/lessons/:id/disagreement`, the admin panel's Disagreements page with "Leave it as it is", the wallet's waiting pay, and the coach app's side (`DisagreementSection`, a card on Requests and Home). Next: 6d part 2, the decisions that move money.
- 11 Dec 2026: 6d part 1 merged (pull request 232). Joshua asked for files as evidence before part 2, and answered four questions (both sides and staff see them; photos and PDFs; more until HiCoach decides; kept 2 years). Built: `DisagreementFile`, `Disagreements::Files`, `ClearDisagreementFilesJob`, the picker on `/home/lessons/:id/disagree` and `/disagree/files`, `…/disagreement/files` on the coach's API, links in the admin panel, and the coach app's `AddFilesField` and `SentFileLink`. The test bucket needs the students' pages added once (docs/deploy/staging.md, step 5). Pull request 234.
- 11 Dec 2026: 6d part 2 built. Joshua answered three questions: the coach bears the card fee on a refund ("Daniel pays"), staff can give back all or part, and credit the coach had given back is taken back. Built: `Disagreements::GiveBack` and `ChargeAfterAll`, `Decide` with a choice, `CardRefund`, `Payments::SendRefund` and `CardRefundsJob`, and the decisions and failed refunds on the admin panel's Disagreements page. Pull request 236.
- 11 Dec 2026: 6e built. Joshua chose a page of its own over a list on the home, taught and cancelled lessons, and how each was paid. Built: `Student::History` and `Student::PaymentLine`, `GET /home/history`, and a Payment row on a past lesson's page. Pull request 238. That ends piece 6. Next: the student screens in the phone app, which piece 7 (links that open the app) needs.
- 11 Dec 2026: 6e merged (pull request 238). The student screens in the phone app have their own plan and progress log: `docs/superpowers/plans/2026-12-11-student-app.md`.
- 13 Dec 2026: piece 7 built, links that open the app and Android's install referrer; not tried on a phone yet. The app's side is in the student app plan. On hicoach.app: a coach's booking page and a lesson link page end with "The HiCoach app" (`web/shared/_app_offer`, `Student::AppOffer`), the App Store and Google Play buttons and the line for iPhones to tap the link again; the booking page's Google Play link carries `referrer=coach%3Ddaniel-reyes`; the coach's own page and link don't show it. Tested in `booking_pages_test.rb` and `lesson_link_pages_test.rb`. Choices are in the spec under "How the deep links were built".
