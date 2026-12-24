# Handover: the build loop, 17 to 24 Dec 2026

For Joshua, and for the next Claude Code session. Read `CLAUDE.md` first. This covers everything merged since the
hand-over of slice 7 (`2026-12-17-slice-7-handover.md`), and a few pieces merged the night before it that no hand-over
names. `2026-12-23-build-loop-handover.md` was written halfway. It keeps more about the walk through the night, and where
the two differ, this one is newer. Brought up to date on 24 Dec 2026 at 8:40 am, Singapore
time, with main at `3e6d1bc0d`.

## 1. Where things stand

- The app, hicoach.app's student pages, the admin panel and the move from the old app are built, apart from what waits on an
  answer of Joshua's (sections 5 and 6) and the gaps in section 8.
- About 980 pull requests were merged since that hand-over, nearly all of them from 21 Dec on. 169 of them came after 4:30 am on
  24 Dec: section 2, "Since 4:30 am on 24 Dec", has the ones to know.
- Twelve finished changes are held back for one yes from Joshua (section 6). About 90 more are drafts, each for a question of his.
- **Nobody uses v2 yet.** The live server doesn't exist. No try on a real phone is written down, and no real money has moved.
- What comes next is Joshua's: his answers, a test build on his phones, and Airwallex (section 7).

## 2. What was built

The numbers are pull requests. They name the ones to start reading from, not every fix. `git log` and the closed pull requests
on GitHub have the rest.

### For students and parents, in the app and on hicoach.app

| Piece | What it does | Pull requests |
| --- | --- | --- |
| Booking | Pick a day, then a time. The steps show, the button says "Book now", and a green tick ends it. If the coach can't take the time, other times near it are offered | #648, #659, #661, #570 |
| Packages | Bought from the coach's page as well as from a link the coach sent. One that renews by itself is paid once | #544, #556, #924, #938, #951 |
| Promo codes | A coach's own code works on a lesson and on a package. HiCoach's own works on a lesson, and HiCoach pays the coach the difference, at most S$80 each time | #535, #537, #540, #554, #908 |
| From the chat | A student books with their coach from the chat | #975 |
| Ways to pay on hicoach.app | Apple Pay, Google Pay, and PayNow for a package. Each has a switch: on for the test site, off elsewhere | #609, #619, #668, #669, #841 |
| The amount on the screen | "Book now" and "Pay" take only the amount the button showed. If the price has changed, nothing is taken and the new price shows | #940 |
| Credit in words | A lesson says "1 credit used, 9 left" or "1 credit refunded, 10 left" | #902 |
| Money the bank took early | It pays for its lesson, or becomes credit when the lesson is cancelled in time | #899 |
| Group classes | A class link opens the class inside the app, to join it and bring a friend. The waiting list joins you by itself, or tells you of a place. A student can report that the coach didn't come | #446, #578, #907 |
| Closing an account | In the app and on hicoach.app. Unused credit, lessons to come or money owed stop it, and the page says which | #559, #801 |
| Safety | Report a review or a coach's profile, and post a review without a name | #765, #569 |
| Screens that keep up | An open screen follows what the coach or the other parent did. In a browser it takes up to a minute. The app asks before typed words are lost | #896, #919, #1366, #1373 |
| Old app versions | "Update required", decided by the server, and a line from HiCoach on top of every screen when something isn't working | #538, #1219 |
| Two parents of one child | Who pays, who is told and who may act, also after one of them was removed | #574, #677, #930, #946, #980 |

### For coaches

| Piece | What it does | Pull requests |
| --- | --- | --- |
| Booked as confirmed | A coach books a lesson, or a weekly one, that needs no yes, paid with the student's credit | #449, #451 |
| Requests for the same time | One stack of cards. The answer is also on the lesson's page | #443, #585 |
| No signal | Home and Schedule open with the lessons as last loaded | #473, #713 |
| Promo codes | A coach makes and stops their own | #534, #536 |
| Packages at a discount | Priced as a percentage off the hourly rate | #465 |
| Money | An unpaid lesson shows on its card and in the wallet. A lesson counts in the month it was taught. A small class counts in expected earnings once it can't be cancelled for too few students | #571, #909, #900 |
| Stats | Past days stay as they were | #461 |
| Find a coach | "Verified Coach" needs an ID and a certificate. A coach can take themselves out | #558, #561 |
| Closing an account | Only with nothing outstanding | #547 |
| Calendars | No lesson twice, none left behind, and one Google account shared by two people works. Moving Apple Calendar to another iPhone asks first | #807, #995, #1028, #1182, #1239 |
| Looks | Joshua's design answers of 23 Dec: one kind of page top, the chips' colours, the computer width | #947, #948, #952, #953 |
| Google and Apple sign-in in the browser | Off until their ids are set | #1343 |

### For HiCoach's staff

| Piece | What it does | Pull requests |
| --- | --- | --- |
| The staff handbook | `docs/staff-handbook.md`: each job from what happened to what to press | #876, #1020, #1330 |
| Bank disputes | For a lesson, a class place or a package, with a page of evidence to print. For a month of a class staff are told, and settle it by hand. While the bank has a payment, no refund is sent for it | #468, #471, #546, #548, #877, #929 |
| Removing a coach | Students' unused package credit is paid back. The coach's last money goes out 14 days later | #452, #568 |
| Settings | HiCoach's fee, HiCoach's promo codes, the banners, and the oldest app version allowed | #551, #533, #467, #541 |
| Finding things | A person or a lesson from any page, and every payment of a student | #684, #968 |
| Who did what | The staff page says who changed what, for 1 year | #1015, #1174, #1287 |
| Being told | An email when somebody is reported. A job that fails, or Airwallex being down, is written so that the live server's alerts can email it. The coaches who don't answer are listed | #1280, #922, #567 |
| Money that stopped | An email when a payout, a refund or a charge is stuck, and when HiCoach's money differs from Airwallex's own list | #1285 |
| Answers to paste | `docs/support/answers.md`: the 30 questions people will most likely ask after launch | #1409 |
| Pressed twice | An action pressed twice is done once | #675, #1288 |
| Offensive words | A list blocks them in chats, reviews and profiles. Off until Joshua approves the list | #893 |

### For the move from the old app

| Piece | What it does | Pull requests |
| --- | --- | --- |
| The import | Coaches, students, credit, weekly and single lessons, past lessons, chats, photos and videos. Tried on 1,000 made-up accounts with untidy rows | #510 to #513, #515 to #517, #520, #869, #1368 |
| The saved cards | Reads Airwallex's list and gives each person their card. Moved credit pays for moved lessons | #858, #886, #904 |
| Go or no-go | One page of numbers, whose credit stayed behind, and an emptying that refuses when somebody or money is there | #529, #984, #1050, #846 |
| The night, written down | The steps, what to do when one goes wrong, going back, the first days and the first month | #906, #1023, #1094, #1124, #1251, #1387 |
| On the phone | The new app is safe on top of whatever the old one left | #1205 |
| The first morning | What a moved person reads, put right where it was wrong or silent | #469, #1178 |

### For the live server, the stores and safety

| Piece | What it does | Pull requests |
| --- | --- | --- |
| The live server | A draft of how it is made, watched and put back. It doesn't start with a setting missing | #844, #962, #983 |
| Bad days | Airwallex down, the jobs stopped, the database gone. A job that was cut off runs again, and one bad record doesn't stop the rest. A morning without email, sign-in or Google Calendar is tested, and what then happens is written down | #922, #941, #986, #1031, #1039, #1407 |
| Never twice | A hold, a charge, a refund and a payout keep their number, so a lost answer doesn't repeat them | #890, #943, #1164 |
| Releases | Rules that keep older phones working | #1056, #1117, #1224 |
| Privacy | Names, numbers and messages stay out of the logs. Old records are deleted every day, and each clean-up writes down what it deleted | #470, #560, #689, #1001, #1299 |
| Limits | On password tries, messages and uploads | #686, #888 |
| The stores | Icon and name, Apple's privacy file, the texts and pictures, the reviewers' sign-ins, and the way the builds are handed over | #718, #729, #787, #1070, #1250, #1378 |
| Crash reports, and ending Apple's sign-in with the account | Both off until Joshua sets them | #683, #767, #1209 |

### Since 4:30 am on 24 Dec

Most of these repair something that was untrue, lost or done twice. Few of them are new.

| Area | What changed | Pull requests |
| --- | --- | --- |
| Pressed twice, or the answer lost | A coach, student or parent who presses again sees what the first press did. A package pressed again through another link is charged once | #1176, #1460, #1479, #1543, #1390 |
| An older screen or phone | It no longer undoes a newer change: class rates, calendars, a coach's words and notes, a password, the staff panel | #1450, #1501, #1517, #1552, #1563 |
| Money the bank took early | A lesson that costs less by then takes only what is owed. A place further away takes only the rest from the card. A lesson link that such money pays for asks for no card. "Charge it after all" takes the whole lesson when its other credit is used elsewhere | #1510, #1374, #1415, #1511, #1221 |
| Money going back | HiCoach asks Airwallex what already went back before it gives money back. A refund that was made isn't called failed, one that failed is told, and staff can send an old PayNow payment back another way | #1369, #1243, #1452, #1469, #1541, #1562 |
| One failure at a time | A class, place, package or paid month that fails doesn't stop the ones after it. Payouts and refunds stop at the first try while Airwallex is down. Two job places always stay free for money | #1305, #1531, #1474, #1476, #1484 |
| Telling the bank's approval right | A student is told again when the amount or the time to approve has changed. A payment that wasn't approved in time says so | #1502, #1440, #1420 |
| No signal | A student's Home opens as last read, and picked times stay | #1444, #1514 |
| An update of the app | It never takes away what somebody was doing, and an old app says that it is old | #1449 |
| Large text and small phones | The student pages at 200% text, the coach app on a small phone, and sheets that scroll | #1472, #1112, #1494, #1522 |
| Staff | Long lists come a page at a time. They see what became of a student's credit, which lessons an Airwallex failure cancelled, and what the last runs of the money jobs couldn't do | #1295, #1496, #1570, #1484 |
| People from the old app | They are told where their credit is and that they need a card, and what to do when they can't sign in | #1363, #1532, #1515 |
| Sign-in | It works when many people share one connection, and staff hear when very many passwords are tried from one | #1485, #1516, #1525 |
| Speed | The coach's Home, Stats and income statement, and staff's page of a person, ask the database far less | #1577, #1582, #1593 |
| The live server | One script makes it, checks it and takes it away. `bash live.sh ready` says the evening before whether anything is missing | #1145, #1487, #1495 |
| The night | Timed at 1, 3 and 10 times today's size. Every step was stopped halfway. It was walked again with only the pages in hand, and they were corrected | #1468, #1477, #1578, #1489 |
| Staff's first days | A day at the desk, step by step | #1439, #1491 |
| Joshua's steps | One table, in the order to do them | #1478, #1482 |

#830 went in with #1532 before Joshua had answered. That was a mistake. No amount changed, and it comes out cleanly:
`docs/decisions-to-check.md`, "Built before you answered".

How it works, in short:

- Money rules live only in `backend/app/services/`. The app and the pages show the sentences and amounts they are given.
- Parts that wait for a key or a yes are built with a switch that is off. `docs/deploy/live.md` lists the settings.
- Small choices that the spec left open are marked "Recommended: Claude's choice" in `docs/requirements.md` and listed in
  `docs/decisions-to-check.md`. Each stands until Joshua changes it.

## 3. How it was checked

- **Tests.** On `11c1e6040` (24 Dec, about 8 am) the server's 7,172 tests and the app's 3,635 ran on Claude's machine. None failed. On
  `5a2ba48ab`, a little newer, GitHub's checks passed for both. Card payments, Google Calendar, email and push are stand-ins in all of them.
- **The candidate for the test build: `11c1e6040`.** It is the newest commit on which both whole suites passed and a whole made-up day was
  walked in a browser, 390 pixels wide, with nothing wrong. It has everything merged up to #1548, with #1268, #1374, #1469 and #1510. It
  doesn't have #1415, #1484, #1511, #1543, #1562 and #1563. #1048 (P26, the
  camera sentence) goes on top once Joshua says yes. If main has moved on, do the same checks on the newer commit before building from it.
- **Made-up worlds** (#1523). A made-up HiCoach lives for weeks while people press at random, and every payment, refund and payout is
  compared to the cent each evening. It runs by hand: `backend/test/slow/worlds/README.md`. It found seven faults on 23 Dec, all repaired.
- **The pages' own scripts** were pressed in a real Chrome, for paying, a new card, booking and Google's button (#1587). Airwallex and Google were stand-ins.
- **The rules, broken on purpose:** see "The requirements, rule by rule" below.
- **Whole stories.** Eight stories run through the coach app's API, hicoach.app and the admin panel. Others follow one family's
  money for six weeks (#1163) and compare staff's sums with the payments under them (#857).
- **Bad days.** A week of lessons with Airwallex down for up to 26 hours, answers lost, and the server stopped at each of its
  calls. Nobody was charged twice and no money was lost (`docs/deploy/bad-days.md`).
- **Releases.** Ten steps with money, each killed at every question it asks the database. The version before each of the
  last twelve database changes ran its own tests on the changed one. Four of those tests failed, none of them in a way that
  stops the older version (the same page).
- **The import on a real copy** of the old app's data, on Google Cloud, 21 and 22 Dec. Every number passed
  (`docs/deploy/cutover.md`).
- **The night,** the eight days after it (#1023) and the first month (#1094), on Claude's machine with made-up data.
- **The test site,** 23 Dec, as Daniel and Lisa: seven of the eight stories, as far as they go without staff, a finished
  lesson or a new card (`docs/roadmap-history.md`, "The eight stories").
- **The phone build.** Android's release app was built and opened on an emulator, as far as the email sign-in (#1193). The
  iPhone's build steps were only read. Codemagic built both apps on 18 and 19 Dec, and its last two builds turned red while handing them
  to the stores. That is
  mended (#1378), and only the next build can show it.

### The requirements, rule by rule

Lines 901 to 1700 of the requirements were read rule by rule: 692 rules. 319 conditions in the backend that carry the rules about money, credit,
holds, cancelling, reports and who sees what were then picked to be broken on purpose, one at a time, each with the test file
named for it. No rule was found missing from the app. 215 breaks were noticed by that file, 102 were not, and 2 breaks didn't load.
What became of those 104:

| What became of it | How many |
| --- | --- |
| New test, and it fails when the rule is broken again (#1421, #1432, #1436, #1443) | 29 |
| New test that passes, but the rule was not broken again to prove it (#1518) | 13 |
| Another test file noticed it when it was run | 6 |
| Another test covers it, going by reading only | 8 |
| The break changes nothing anyone can see, going by reading only | 12 |
| Left without a test: response-time figures (3) and old paid months of weekly classes (4) | 7 |
| Not known: no test was found or written, because the machine was needed for other work | 29 |

Separately, seven rules without a test for their exact words got one (#1385). All of this ran on the test suite only: no real phone,
browser or Airwallex.

**The 29 not known, and what came of them since.** The paths are under `backend/app/services/`. The line numbers are those of main on 23 Dec,
so look for the condition near the line.

Ten have a test now, which fails when the rule is broken (#1569, #1586):

- `no_shows/answer.rb:63`: who hears that a no-show in a paid month was accepted
- `student_holidays/change.rb:318`: a class place given up late stays given up when the holiday is removed
- `series/extend.rb:122`: later weeks keep the distance charge when no trip happens
- `group_classes/create.rb:36`: a class keeps the free-cancelling time it was made with
- `admin/student_payments.rb:63`: "Being taken", not "Held, not taken"
- `admin/change_lesson.rb:110`: staff change a place while Google can't measure trips
- `student_holidays/plan.rb:77`: a holiday leaves alone a booking somebody else pays for
- `student_holidays/set.rb:113`: each coach and each parent hears only of their own class
- `google_calendar/events.rb:94`: a place isn't named twice
- `requests/accept_booking.rb:28`: an offered time whose deadline has passed can't be picked

One became two questions for Joshua: `disagreements/give_back.rb:155`, what can still go back for a lesson whose credit has been used
(M231 and M232).

Eighteen have no new test. #1586 calls itself the last part of this list, but neither pull request says what was found for these. Take them as not
known, money first. The words are a reading of the line, and the break may have been one part of it:

- `series/extend.rb:120`: a weekly lesson's later weeks keep the series' free-cancelling time
- `prices/change.rb:42`: who keeps the old price, in the words after a rise
- `group_classes/rates.rb:66`: the price for each number of students, with the distance charge shared
- `admin/student_payments.rb:71`: a package's row shows what was charged, or what is due
- `student_holidays/change.rb:134`: whoever makes the change isn't told of it
- `student_holidays/plan.rb:81`: which class places a holiday covers
- `lesson_links/page.rb:34`: a claimed lesson link is for the person who claimed it
- `reviews/allowed.rb:38`: a missed class doesn't let somebody write a review
- `reviews/shown.rb:43`: a closed account's review says "A former student"
- `coach/students_overview.rb:64`: who pays for a child when a parent was removed
- `coach/badge.rb:11`: what "Verified Coach" says was checked
- `google_calendar/events.rb:74`: only confirmed lessons go to the calendar
- `no_shows/answer.rb:57`: a request to move the lesson ends with an accepted no-show
- `requests/decline_competing.rb:175`: the coach hears that a link's time was taken (this break never loaded)
- `coach/students_away.rb:116`: a student's holiday isn't listed inside the coach's own
- `identity/close_account.rb:154`: closing an account ends its sign-ins
- `chat/report.rb:11`: a report needs a reason, and not too long a one
- `weather.rb:46`: a no-show report is answered before rain is reported

## 4. What was never run anywhere

Tests or stand-ins cover these, and nothing else does.

`docs/roadmap.md`, "Not tried for real yet", is the full list. `docs/deploy/cutover.md`, "What nobody has tried yet", has the
move's 13 rows, each with who can try it and by when.

- **A real phone:** nothing. That includes the card screen, the bank's approval, a push, the alarm on the lock screen,
  Apple Calendar and links that open the app.
- **Airwallex:** its test system has saved a card, held money for a lesson and for a class, and taken Apple Pay, Google
  Pay and PayNow. Not tried there: the charge when a lesson ends, a package bought by card, a refund, a payout, a dispute, and
  its messages to HiCoach. The real account: nothing.
- **"Your card couldn't be checked right now"** came twice on the test site when Lisa joined a class for herself and Chloe. It
  worked minutes later. The reason isn't known.
- **The test site:** a lesson's end, a late cancellation, rain, a disagreement, buying a package and a withdrawal.
- **The saved cards:** nobody has seen Airwallex's real list, or knows whether it may charge those cards.
- **Other companies:** a real Google Calendar, an email through Amazon SES, and a moved person signing in with Google or Apple.
- **The live server:** none of its commands has run on Google Cloud. `live.sh` ran against a stand-in, and the draft of the release
  (`docs/deploy/live-workflow.yml`) never ran as a GitHub job.
- **The iPhone app since 19 Dec:** nothing merged after that day has been compiled for an iPhone. Android's was, on 23 Dec.
- **Speed on Google's machines:** every time in these pages was measured on Claude's machine.
- **A screen reader:** what VoiceOver and TalkBack say was read in tests, not heard.

## 5. What waits on Joshua

- **His answers:** `docs/decisions-to-check.md`, "Start here", and the page "HiCoach decisions explained" among his artifacts. In the
  version of 24 Dec, 8:30 am (#1600), 170 answers are needed and 27 of them hold something up. "All as recommended" settles 156.
- **One yes for the twelve finished changes** in section 6.
- **His steps, with every click:** the table at the top of `docs/deploy/joshua-steps.md`.
- **#670,** the fixes on the live website. He decided on 23 Dec to publish them, and he merges it himself.
- **#830.** Its words are on main already (section 2). The question is whether they stay.

## 6. What is finished or built, and waits

### Twelve that wait for one yes

They are finished, and none of them is a question on the list. The first eight change words, pages or tests. The last four are about
money. Go in this order, bring main into each one first, and merge it when its checks are green.

| Pull request | What it does | Order |
| --- | --- | --- |
| #1601 | One staff test that failed by chance | First, before #1142 |
| #1581 | Tests, and three checks that did nothing taken out | |
| #1471 | A student is told once, not three times, that the bank wants an approval | |
| #1236 | A cancelled lesson's notice says when its credit has expired | Before #1237 |
| #1141 | A class's page for students: plain words before, during and after | Then close #1069, #1077, #1080, #1081, #1082, #1083, #1085 and #1089, which are inside it |
| #1142 | Classes for coach and staff: finished ones in the lists | Then close #1026, #1057, #1071, #1072, #1078 and #1123, which are inside it |
| #1327 | A class's page when there is no place, or it stopped, or a card is needed | |
| #1099 | What a student reads when class money was taken early | Before #1134, and that before #1546 |
| #1108 | A class that ended cheaper: the student pays what it cost | Before #1180 |
| #1180 | Uses money the bank already took, and never asks for it twice | After #1108: it stands on it |
| #1109 | HiCoach asks about each dispute it knows, in case a message is lost | Before #1277 |
| #1277 | HiCoach finds a dispute it was never told about | After #1109: it stands on it |

Readers called these right at the heads `6031d4187` (#1099), `c94dfd731` (#1108), `47ec090ce` (#1180) and `7c4c3d617` (#1109). A new head of a money
change is read again. For #1277 no reading is written down.

### Drafts, "Waits for Joshua"

95 pull requests are open as drafts. Nearly all are named "Waits for Joshua" with their question, and `docs/decisions-to-check.md`, "Start here", says which are
finished and which are being repaired or checked. A list here would be old within the hour. Each is built the recommended way, and is merged
or changed once its question is answered. Four aren't on that list as a question: #937 (a disagreement about a class place), #1320 (a refund made for a bank's enquiry), #1170 (M123, not needed any
more: close it) and #1505 (browsers run only HiCoach's own scripts, for after the launch).

### When the answers come: the order that matters

On 23 Dec 41 of the drafts were joined in one branch, which was never pushed. The newer ones were tried with Git only. What matters from it:

1. **An answer decides.** Take only the drafts whose question was answered as built. A money draft also needs a reader's "right" for
   exactly the head it has then.
2. **The list of questions stops nearly every draft.** Take main's `docs/decisions-to-check.md` and `docs/roadmap.md` whole in each one, and
   change the rows and counts once, in one docs pull request at the end.
3. **`backend/db/schema.rb`:** keep the newest version line and every new column. #1561 (M175) needs a new migration number, because #1554 (Q54) has the same one.
4. **Which goes first:**
   - #1099, then #1134 (M141), then #1546 (M148).
   - #1197 (M122), then #1198 (M133), then #1199 (M116).
   - #1318 (M179) before #1292 (M159).
   - #1320 before #1555 (M178).
   - #979 (M129) before #1118 (M130). #937 clashes with both.
   - #1135 (M126) before #1158 (M127).
   - #1217 before #1237 (M158).
   - #1065, then #1067, then #1139 (Q21, Q22, Q27).
5. **Git shows no conflict for these, and the result is still wrong:**
   - #1198 takes `DAYS` and `ends_at` out of `card_grace.rb`, and #1197 needs both. Put them back.
   - With #979 in, `WasHeld.unknown?` of #1303 also needs `!group_class.missed_by_coach?`. Without it, a class the coach agreed they
     missed is asked about again.
   - #1320 and #1546 together take S$30 too much off the coach, when a refund is made for an enquiry while HiCoach still holds that money.
     Whichever goes second must say in `payments/chargeback.rb` that held money pays first, with a test of it.
   - #1534 (M221) changes `Chargeback.whole?` to take two arguments. Main's call in `packages/pay_back.rb` has one.
6. **#1537 (Q58) and #1571 (S107)** need a yes of their own, because the privacy page changes in the same hour.

### Other open pull requests

These were open at the time above and need no answer of Joshua's. Each goes in once its checks are green and, where money or its words are
concerned, a reader has called it right.

- **Read first, because of money or its words:** #1533 (going back to an earlier database without charging anyone twice), #1567 (a lost
  place no longer says that nothing was charged while that isn't known), #1597 (a staff page left open changes nothing it
  didn't show), #1603 and #1606.
- **Smaller:** #1370, #1591, #1598, #1599, #1602, #1605, #1607 and #1608. #1600 is the newest list of questions.

Seven library updates (#772 to #778) wait for Q19. #1465 changes the draft of the live release, so that the old jobs stop before the database changes.

**Branches named `claude/saved-1224-...`** hold unfinished work, saved when the helpers stopped for some minutes on 24 Dec at 8:12 am. They were not read
or tested as a whole. Parts are in main by now, so compare before using one.

## 7. From today to going live, in order

`docs/deploy/joshua-steps.md` is the only place that has the whole order, with the clicks. If it differs from this list, that
page is right.

1. **Answers.** First "yes to P26, then start the test build". Then Live 1 to 8 and Q39, and Q1, Q3, Q9, Q18, Q23,
   P1, P38 and P39 for the stores.
2. **Airwallex.** See whether the real account is approved. Then ask Airwallex and Stripe to move the saved cards, at least 5
   weeks before the night. It is the longest wait. The five emails go out as well, and the first real payment waits for
   Airwallex's written yes.
3. **The test build on real phones.** First over the old app, then the other tries. What they find is repaired before
   anything goes to a store.
4. **Google Calendar's key, the website's fixes (#670), and the six checks on Airwallex's test site.** In any order.
5. **Under 18.** The youngest age is 18 (decided 23 Dec), and nothing checks it yet. The tick at sign-up (Q17)
   has to be answered and built before the stores, and the old app's students under 18 (Q16) before the night.
6. **The code made private,** then **the live server made,** with its jobs off. Claude adds its deploy workflow then.
7. **Crash reports, Apple's key, and Apple told that HiCoach may write to its private addresses.**
8. **The night rehearsed** on the empty live server with a new copy, then the server emptied again.
9. **hicoach.app moves to it, the jobs go on,** and the reviewers' sign-ins and the watching are set up. One real card and one
   real payout are tried with a coach who helps.
10. **The app goes to both stores,** with the release held.
11. **The saved cards are put in and looked up, and the coaches' photos and videos copied.** The night can go ahead without
    either.
12. **The night is chosen,** and everyone is told a week ahead.
13. **The night,** 1 am to 5 am. There is a last look at the old app, a go or no-go, and a way back.
14. **After it:** the jobs' work looked at for two days, the first Sunday's payouts, Google's approval of the calendar
    connection, and a week later the rehearsal copy taken down.

## 8. What later work must carry

- **Not built:** Apple Pay and Google Pay in the app are only a draft (#1334). A disagreement about a group class place is an open pull
  request (#937). Firebase Analytics isn't built. `docs/roadmap.md`, "Known gaps, left as they are", has the rest.
- **The old monthly class payments** still have their code and tables. They go when Joshua says so.
- **The records kept for 7 years** have no job yet that makes a closed account's name and email anonymous after that, and
  the archive for records older than 2 years isn't made (`docs/data-retention.md`, "Where older records go").
- **The test coach app** needs an address of its own before the live one goes to coach.hicoach.app (#862), or the next merge
  puts the test app in front of real coaches.
- **After launch the server changes at once and phones days later.** `docs/deploy/releases.md` has the seven
  rules. Tests watch two of them, that the API only adds and that a migration only adds.
- **`--draft` in the Google Play step of `codemagic.yaml`** goes away once the new app has replaced the old one there.

## 9. Workspace gotchas

- **Don't install an older test build over today's HiCoach.** TestFlight may hold one from 18 Dec, made before the app was safe on top
  of the old one (`docs/deploy/joshua-steps.md`, section A).
- **Codemagic's free minutes** are enough for about one more build in December.
- **Look before asking or building.** Joshua's answers are under "Already answered by Joshua" in
  `docs/decisions-to-check.md`. Several sessions work at once, so list the open pull requests first.
- **`docs/requirements.md` keeps old decisions beside new ones.** The later date wins.
- **Some clones are shallow.** `git log` can stop at 21 Dec. GitHub's list of closed pull requests goes back further.
- **A sentence a person reads is often tested in two or three places.** Search for it before changing it.
- **A push to an open pull request starts all its checks again,** and a newer push cancels the older run.
- **Airwallex's card screen shows only in a phone build.** Widget tests use a fake of it.
- **The live server's jobs stay off while the old app's data is on it for a rehearsal.** They would charge cards and
  write to real people.
- **The repository is public** until Joshua makes it private. No names, keys or details of the old app go in it.
