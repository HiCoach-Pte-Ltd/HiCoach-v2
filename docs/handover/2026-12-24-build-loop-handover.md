# Handover: the build loop, 17 to 24 Dec 2026

For Joshua, and for the next Claude Code session. Read `CLAUDE.md` first. This covers everything merged since the
hand-over of slice 7 (`2026-12-17-slice-7-handover.md`), and a few pieces merged the night before it that no hand-over
names. `2026-12-23-build-loop-handover.md` was written halfway. It keeps more about the walk through the night, and where
the two differ, this one is newer. Brought up to date on 24 Dec 2026 at 4:35 am, Singapore time.

## 1. Where things stand

- The app, hicoach.app's student pages, the admin panel and the move from the old app are built, apart from what waits on an
  answer of Joshua's (sections 5 and 6) and the gaps in section 8.
- 811 pull requests were merged since that hand-over, nearly all of them from 21 Dec on.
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

How it works, in short:

- Money rules live only in `backend/app/services/`. The app and the pages show the sentences and amounts they are given.
- Parts that wait for a key or a yes are built with a switch that is off. `docs/deploy/live.md` lists the settings.
- Small choices that the spec left open are marked "Recommended: Claude's choice" in `docs/requirements.md` and listed in
  `docs/decisions-to-check.md`. Each stands until Joshua changes it.

## 3. How it was checked

- **Tests.** On `23cff0213` (24 Dec, 4:14 am) GitHub ran the server's 6,673 tests and the app's 3,384. None failed. Card payments, Google
  Calendar, email and push are stand-ins in all of them.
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

## 4. What only tests or stand-ins cover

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
- **The live server:** none of its commands has run on Google Cloud.

## 5. What waits on Joshua

- **His answers:** `docs/decisions-to-check.md`, "Start here". What holds something up comes first, and "all as recommended" is
  an answer.
- **His steps, with every click:** the table at the top of `docs/deploy/joshua-steps.md`.
- **#670,** the fixes on the live website. He decided on 23 Dec to publish them, and he merges it himself.
- **#830,** telling moved people about their card on their own screens. It waits for his word.

## 6. What is built and waits for an answer

51 pull requests are open as drafts, and 49 of them wait for an answer. Each is built the recommended way, and is merged or changed once
its question is answered. The numbers P, Q and M are those in `docs/decisions-to-check.md`.

**Before the stores or the first test build**

| Draft | The question it waits for |
| --- | --- |
| #1048 | P26: a sentence about the camera in the iPhone app |
| #959 | Q17: a tick for "I'm 18 or over" at sign-up |
| #1063 | Q18: the word filter reads class titles and booking notes too |
| #1337 | P1: what closing an account deletes, and what it says is kept |
| #1354 | #1354: the website's menu on a small phone that is zoomed in. Merging it puts it live |

**Money: classes**

| Draft | The question it waits for |
| --- | --- |
| #979 | M129: nobody pays for a class the coach missed |
| #1118 | M130: a student reports rain in a class |
| #1159 | M147: a friend left alone in a class |
| #1303 | M163 and M164: lessons and classes the jobs missed while they were off |

**Money the bank took early**

| Draft | The question it waits for |
| --- | --- |
| #1135 | M126: the distance charge goes back |
| #1158 | M127: a cancelled place in a class |
| #1134 | M141: a class place still ahead |

**Money: disputes, credit and codes**

| Draft | The question it waits for |
| --- | --- |
| #1129 | M157, part 1: a bank's enquiry that never ends |
| #1257 | M128: credit given back, then the bank takes the payment |
| #1170 | M123: a disputed month of a weekly class (the spec only) |
| #1319 | M172: the second parent's card held though the first one's money was taken |
| #1292 | M159: no card needed when credit covers the lesson |
| #1217 | M158, part 1: booked credit past its last day when HiCoach removes the coach |
| #1237 | M158, part 2: the same when the coach cancels |
| #1126 | M135 and M4: credit that arrives after booking with a code |
| #1115 | M145: credit for weather waits until the lesson is paid |
| #1258 | M124: staff give money back after 48 hours |
| #1356 | M166: what wasn't taken for a lesson made longer |
| #1334 | Q42: Google Pay and Apple Pay on "Your card" in the app |

**The move**

| Draft | The question it waits for |
| --- | --- |
| #964 | Q16: the old app's students under 18 |
| #1197 | M122: a moved card that is declined |
| #1198 | M133: every moved student with no card is asked for one |
| #1199 | M116: moved lessons in the first 48 hours |
| #1201 | Q37: a moved account without a password sets one with a code |
| #1130 | Q26: a notice 14 days before credit ends |
| #1173 | P34: "New student" for a moved person without a name |
| #1066 | Q24: what coaches wrote about themselves |
| #1148 | Q29: closing HiCoach for a short while |

**People's details and signing in**

| Draft | The question it waits for |
| --- | --- |
| #1270 | P37: staying signed in |
| #993 | P20: a parent added by one who was removed |
| #1165 | Q28 and P28: both parents are told |
| #1027 | P22: who may switch off someone who approves payouts |
| #1151 | P23: correcting a name |
| #1045 | P25: the court in a lesson link's message |
| #1216 | P30: a lesson link opened by another account |
| #1053 | P29: WhatsApp after a block |
| #1041 | P24: the terms sentence on the sign-in box |
| #1036 | P21: what staff search for stays out of web addresses |
| #1336 | P40: accounts staff switched off |
| #1392 | P48: a page with every payment, for parents |
| #1391 | P51: "Find a coach" on Home when the only coach never answered |

**Emails when no notice reached the phone**

| Draft | The question it waits for |
| --- | --- |
| #1065 | Q21: a cancelled lesson is back on |
| #1067 | Q22: a class closes by itself |
| #1139 | Q27: what became of a request |

The other two drafts wait for other pull requests and for a money review: #937 (a disagreement about a class place) and #1320 (a refund
made for a bank's enquiry). Two that aren't drafts wait for an answer as well: #1318 (M179, a lesson made longer than its credit) and
#1362 (the website's words about cancelling in time).

About 65 finished pull requests that need no answer are open too. Those that change what is charged, paid out or given back
say so in their title or first lines, and are read once more before they go in. Seven library updates (#772 to #778) wait for Q19.

## 7. From today to going live, in order

`docs/deploy/joshua-steps.md` is the only place that has the whole order, with the clicks. If it differs from this list, that
page is right.

1. **Answers.** First "yes to P26, then start the test build". Then Live 1 to 8, and Q1, Q9, Q23,
   P1, P38 and P39 for the stores.
2. **Airwallex.** See whether the real account is approved. Then ask Airwallex and Stripe to move the saved cards, at least 5
   weeks before the night. It is the longest wait. The four emails go out as well, and the first real payment waits for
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
