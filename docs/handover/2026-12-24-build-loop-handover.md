# Handover: the build loop, 24 Dec 2026

For Joshua, and for the next Claude Code session. Read `CLAUDE.md` first. This covers what was merged since the hand-over of
slice 7 (17 Dec): 1,236 pull requests, nearly all from 20 Dec on. Written at 4:05 pm on 24 Dec, Singapore time, with main at `c24cfa779`.
This morning's longer text is in Git: `git show b8d9a0025:docs/handover/2026-12-24-build-loop-handover.md`.

## 1. Where things stand

The app, hicoach.app's student pages, the admin panel and the move from the old app are built, apart from what waits below.
**Nobody uses v2 yet.** The live server isn't made, no try on a real phone is recorded, and no real money has moved.

Joshua's "Put them all in" (24 Dec, 12:04 pm) settled most questions. `docs/decisions-to-check.md`, "Start here", says which answers
are in, which are on the way and what is still his. Answered money changes that are still open: #1134, #1158, #1257, #1546, #1561 and #1573.
Answered, but still drafts: #1148, #1613 (one of its two questions) and #1657.

## 2. What was built

The numbers are where to start reading, not every fix.

| Area | What it does now | Pull requests |
| --- | --- | --- |
| Booking and paying | Day, time, "Book now", and only the amount shown is taken. Packages from the coach's page, promo codes, and Apple Pay, Google Pay and PayNow on hicoach.app | #648, #940, #544, #554, #609, #668, #669 |
| Group classes | Joining in the app, the waiting list, a coach who didn't come, rain, and a class that ended cheaper | #446, #578, #907, #1118, #1108 |
| Families and age | Who pays, is told and may act for a child. The "18 or over" tick. A parent takes over a moved login of somebody under 18 | #574, #1165, #1707, #964 |
| Coaches | Booking as confirmed, their own codes, changing one lesson's price or a weekly class, closing an account | #449, #534, #1592, #1672, #547 |
| Staff | The handbook, disputes with evidence, refunds after 48 hours, removing a coach, the fee, emails about waiting work | #876, #548, #1258, #452, #551, #1559 |
| When money goes wrong | A lost answer, money taken early, Airwallex down, a dispute HiCoach wasn't told about | #890, #899, #1180, #1442, #1277 |
| The move | The import, the saved cards, go or no-go, and the night step by step | #510, #858, #529, #906 |
| Live server and stores | One script makes, checks and removes the server. Store texts, clean-ups, a nightly test run a year ahead | #1145, #1070, #560, #1737 |

Money rules live only in `backend/app/services/`. What waits for a key or a yes is switched off (`docs/deploy/live.md`).

## 3. How it was checked

- **Whole suites.** On `146e21b1e` (3:41 pm) GitHub ran 8,211 server tests and 3,997 app tests. None failed. Main has moved since.
- **Simulated weeks.** Made-up people press at random for 1 to 3 weeks, and HiCoach's books are compared with those of a stand-in for
  Airwallex. The last seven runs (#1761) taught 1,156 lessons and matched to the cent, on main of 2:19 pm. Later money changes aren't in them.
- **Wrong-person requests.** Every address is tried signed out or from the wrong side, and those that name a record with another person's
  id (#845, #1068, #1289).
- **Build 28, the test build, against the new server.** Its own 1,256 API tests against main of 10:50 am: three differences, all wording. Its
  code read all 7,415 answers of this afternoon's server (#1762). Not on a phone.
- **Design audits.** The student app, the admin panel and hicoach.app (`docs/reviews/`, 20 and 21 Dec), then both sides of the app on
  small phones with text up to 310% (#1663, #1753). Twelve choices of taste wait in #1685.
- **The move.** The import ran on a real copy on 21 and 22 Dec, and every number passed. The whole night was walked with made-up data only.

## 4. What only tests cover

The full list is in `docs/roadmap.md`, "Not tried for real yet".

- **A real phone:** everything, above all the card screen, the bank's approval, pushes, the lock-screen alarm, Apple Calendar, links that
  open the app, and screen readers. Build 28 did compile for both phones.
- **Airwallex:** its test system saved a card, held money, and took Apple Pay, Google Pay and PayNow. Not tried there: the charge at a
  lesson's end, a refund, a payout, a dispute, and its messages. The real account: nothing.
- **Other companies:** a real Google Calendar, a push through Firebase, an email through Amazon, and a moved person's Google or Apple sign-in.
- **The old app's real data:** only the import has met it. The saved cards, photos and videos haven't.
- **The live server:** its script ran only against a stand-in for Google Cloud.

## 5. What waits on Joshua, in order

`docs/deploy/joshua-steps.md` has every click. These are the rows of the table at its top, which wins if it differs.

1. **Rows 1 to 5, today, because others need days or weeks.** Is Airwallex's real account approved? Then ask for the saved cards to move, at
   least 5 weeks before the night. The emails to Airwallex, Amazon's email limit, Google's check of the name, Android registration.
2. **Row 6, answers.** First Q3, Q33, Live 4, Live 5, P38, P41, Q75 and Q76. He also reads the final words of every legal and privacy text.
3. **Rows 7 to 11, small set-up,** with the website's repairs (#670, which he merges).
4. **Row 12, build 28 on his phones,** first over the old app. It is from 9:00 am and lacks what was merged since.
5. **Rows 13 and 14:** crash reports, and Apple's key for closed accounts.
6. **Row 15, the live server,** jobs off. Costs start here. The code is made private on the way (`docs/deploy/live.md`, step 3).
7. **Row 16, the night rehearsed.** Then **rows 17 and 18:** hicoach.app moves, the jobs go on, one real card and one real payout.
8. **Rows 19 to 22:** photos, the app to both stores with the release held, the card lists.
9. **Rows 23 to 26:** everyone told a week ahead, the old app's open items settled, then the night. Rows 27 to 30 follow it.

## 6. What later work must carry

- **When the last money change is in:** the whole suites on that commit, the simulated weeks with two new seeds each
  (`backend/test/slow/worlds/README.md`), and the comparison with build 28 again.
- **The stores need a newer build.** About 6 of Codemagic's free minutes are left until 1 January, and a build takes about 20. After the first
  store release, take out what the server allows only for build 28 (`docs/deploy/releases.md`).
- **#1756 is open.** Without it `docs/deploy/bad-days.md` names too old a version as safe to go back to, and `cutover.md` doesn't say that a
  copy imported before #964 must be imported again.
- **Drafts or not built:** a disagreement about a class place (#937), Apple Pay and Google Pay in the app (#1334), Firebase Analytics, the
  archive after 2 years, and making old records anonymous after 7. The old monthly class payments still have their code.
- **`docs/roadmap.md` is of 23 Dec.** Its "Known gaps" still list moved logins under 18 and refunds after 48 hours, which are built.
- **The live server's jobs stay off** while the old app's data is on it for a rehearsal. They would charge cards and write to real people.
- **The repository is public** until Joshua makes it private: no names, keys or details of the old app.
