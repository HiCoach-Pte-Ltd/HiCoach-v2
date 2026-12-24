# Handover: the build loop, 24 Dec 2026

For Joshua, and for the next Claude Code session. Read `CLAUDE.md` first. This covers what was merged since the hand-over of
slice 7 (17 Dec): about 1,300 pull requests, nearly all from 20 Dec on, 237 of them since Joshua's "Put them all in" (24 Dec,
12:04 pm). Main is at `f771c95fde` (24 Dec, 10:52 pm). Times are Singapore time.
A longer text of that morning: `git show b8d9a0025:docs/handover/2026-12-24-build-loop-handover.md`.

## 1. Where things stand

The app, hicoach.app's student pages, the admin panel and the move from the old app are built, apart from what waits below.
**Nobody uses v2 yet.** The live server isn't made, no try on a real phone is recorded, and no real money has moved.

Every money change that Joshua had said yes to is in. Most drafts still open wait for an answer of his, and their titles say which.
`docs/decisions-to-check.md`, "Start here", has the 79 open questions, and which answers are in. The page where he taps his answers
has 96: also the 14 texts to approve, the email test and two smaller points.

## 2. What was built

The numbers are where to start reading, not every fix.

| Area | What it does now | Pull requests |
| --- | --- | --- |
| Booking and paying | Only the amount shown is taken. Packages, promo codes, and Apple Pay, Google Pay and PayNow on hicoach.app. A page with every payment | #648, #940, #544, #609, #668, #669, #1392 |
| Group classes | The waiting list, rain, a coach who didn't come, a disagreement about one place, a report up to 48 hours later | #446, #578, #1118, #907, #937, #1818 |
| Families and age | Who pays, is told and may act for a child. The "18 or over" tick. A parent takes over a moved login of somebody under 18 | #574, #1165, #1707, #964 |
| Coaches | Booking as confirmed, their own codes, one lesson's price, a weekly class, what a card lesson brought and HiCoach's fee, closing an account. A weekly lesson comes back when its holidays go | #449, #534, #1592, #1672, #1823, #547, #1829 |
| Staff | The handbook, evidence for disputes, refunds after 48 hours, deciding while the bank only asks, removing a coach, emails about waiting work | #876, #548, #1258, #1832, #452, #1559 |
| "Close HiCoach" | One switch stops everything new, for the night or after a serious fault. What is booked goes on. Staff can also stop sign-in, or all card holds and charges | #1148 |
| When money goes wrong | A lost answer, Airwallex down, a dispute HiCoach wasn't told about. What a class took too early or too much goes back by itself. What a bank takes comes first from money HiCoach still holds | #890, #1442, #1277, #1158, #1657, #1546 |
| On the phone | iPads, very large text, no signal, the next person on the same phone | #1774, #1790, #1808, #1836 |
| The move | The import, the saved cards, go or no-go, each coach's statement of the old app's earnings, and the night step by step | #510, #858, #529, #1817, #906 |
| Live server and stores | One script makes, checks and removes the server. Store texts, clean-ups, a nightly test run a year ahead | #1145, #1070, #560, #1737 |

Money rules live only in `backend/app/services/`. What waits for a key or a yes is switched off (`docs/deploy/live.md`).

## 3. How it was checked

- **Whole suites.** On `d1dfa05ef3` (9:13 pm) 8,719 server tests and 4,188 app tests ran, and none failed. Of the app and the server only #1846
  changed after it, with 2,679 related tests, and GitHub's whole server suite on main afterwards.
- **Simulated weeks.** Made-up people press at random for weeks, and HiCoach's books are compared with those of a stand-in for Airwallex.
  Last round, on `d1dfa05ef3`: 13 worlds, 7,052 lessons, 4,033 payments and S$1,066,618.12 taken, all equal to the cent (usual 9002, 9016;
  classes 9018, 9019; rain 9005, 9008, 9017; meeting 9004, 9007; first month 9009; jobs off 9011; failing database 9013, 9014). Three more
  worlds with the cards stopped for 12 hours were equal too. #1846 ran in two others, which never met the two faults it repairs. The earlier
  runs of 24 Dec matched to the cent (#1761, #1779, #1799, #1840).
- **Last walk through the screens,** on `d1dfa05ef3`: 94 checks, none wrong, no error on a page or in a job. "Close HiCoach" was pressed and opened
  again. Both data copies were upgraded to that commit without an error, the slowest step in 0.015 seconds.
- **Wrong-person requests.** Every address is tried signed out or from the wrong side, and those that name a record with another person's
  id (#845, #1068, #1289). On `49569c9a38` that was about 120,000 requests in 118 situations, and 152,000 in 120 with HiCoach closed. No fault.
- **Build 28, the test build, against the new server.** Its own 1,256 API tests against main of 10:50 am: three differences, all wording. Its
  code read all 7,415 answers of that afternoon's server (#1762), and updating from it keeps the sign-in (#1784). Not on a phone.
- **Design audits.** The student app, the admin panel and hicoach.app (`docs/reviews/`, 20 and 21 Dec), then small phones with text up to
  310%, iPads, and the screens the audits couldn't reach (#1663, #1753, #1773, #1774). Twelve choices of taste wait in #1685.
- **The move.** The import ran on a real copy on 21 and 22 Dec, and every number passed. The whole night was walked with made-up data only.

## 4. What only tests cover, and what was not checked

The full list is in `docs/roadmap.md`, "Not tried for real yet".

- **A real phone:** everything, above all the card screen, the bank's approval, pushes, the lock-screen alarm, Apple Calendar, links that
  open the app, and screen readers.
- **The iPhone app hasn't been built since build 28.** #1836 added a few lines of Swift that were never compiled (`AppDelegate.swift`; they sign
  hicoach.app's pages out with the app, from iOS 16 on). They were read line by line against Apple's documentation, and nothing was found.
  The Android app does build: a release version of 31.5 MB from `9ba423cb4`, for the test site only and signed with the build machine's debug
  key, so not one for the store. Joshua has it. Nobody has opened it on a phone.
- **Airwallex:** its test system saved a card, held money, and took Apple Pay, Google Pay and PayNow. Not tried there: the charge at a
  lesson's end, a refund, a payout, a dispute, and its messages. The real account: nothing.
- **Other companies:** a real Google Calendar, a push through Firebase, an email through Amazon, and a moved person's Google or Apple sign-in.
- **The old app's real data:** only the import has met it. The saved cards, photos and videos haven't.
- **The live server:** its script ran only against a stand-in for Google Cloud.

## 5. What waits on Joshua, in order

`docs/deploy/joshua-steps.md` has every click. These are the rows of the table at its top, which wins if it differs.

1. **Rows 1 to 5, today, because others need days or weeks.** Is Airwallex's real account approved? Then ask for the saved cards to move, at
   least 5 weeks before the night. The emails to Airwallex, Amazon's email limit, Google's check of the name, Android registration.
2. **Row 6, answers.** First the ones under "What the opening waits for" in `docs/decisions-to-check.md`. Q76 has a message to send now. He also
   reads the final words of every legal and privacy text.
3. **Rows 7 to 11, small set-up,** with the website's repairs (#670, which he merges).
4. **Row 12, build 28 on his phones,** first over the old app. It is from 9:00 am and lacks what was merged since.
5. **Rows 13 and 14:** crash reports, and Apple's key for closed accounts.
6. **Row 15, the live server,** jobs off. Costs start here. The code is made private on the way (`docs/deploy/live.md`, step 3).
7. **Row 16, the night rehearsed.** Then `docs/deploy/before-anybody-pays.md`, one page, before **rows 17 and 18:** hicoach.app moves, the
   jobs go on, one real card and one real payout.
8. **Rows 19 to 22:** photos, the app to both stores with the release held, the card lists.
9. **Rows 23 to 26:** everyone told a week ahead, the old app's open items settled, then the night. Rows 27 to 30 follow it.

## 6. What later work must carry

- **After every later money change:** the whole suites on that commit, each simulated world with two new seeds
  (`backend/test/slow/worlds/README.md`), and the comparison with build 28.
- **What is known and left** is in `docs/roadmap.md`, "Known gaps". Small things seen on 24 Dec are in `docs/decisions-to-check.md`.
- **The stores need a newer build.** About 6 of Codemagic's free minutes are left until 1 January, and a build takes about 20. After the first
  store release, take out what the server allows only for build 28 (`docs/deploy/releases.md`).
- **Not built, or a draft:** Apple Pay and Google Pay in the app (#1334), Firebase Analytics, the archive after 2 years, and making old records
  anonymous after 7. The old monthly class payments still have their code.
- **The live server's jobs stay off** while the old app's data is on it for a rehearsal. They would charge cards and write to real people.
- **The repository is public** until Joshua makes it private: no names, keys or details of the old app.
