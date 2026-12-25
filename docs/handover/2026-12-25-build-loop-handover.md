# Handover: the build loop, 25 Dec 2026

For Joshua, and for the next Claude Code session. Read `CLAUDE.md` first. This covers the 71 pull requests merged after the
[hand-over of 24 Dec](2026-12-24-build-loop-handover.md) (#1850, 24 Dec, 10:53 pm). That one says what the whole of v2 does. Main is at `f25f6955db` (25 Dec, 3:04 pm).
Times are Singapore time.

## 1. Where things stand

As on 24 Dec: v2 is built, apart from what waits below, and **nobody uses it yet.** The live server isn't made, no try on a real phone is
recorded, and no real money has moved. What went in since is on the test site, and not in the test build that waits for Joshua's phones.

Every answer Joshua gave on 25 Dec that had finished work behind it is in. P54 and Q20 have his yes, and each still needs something from him.

## 2. What went in

**What Joshua decided on 25 Dec.** His words are in `docs/decisions-to-check.md`, "Already answered by Joshua".

| Number | What HiCoach does now | Pull requests |
| --- | --- | --- |
| M256 to M258 | HiCoach asks "Buy another?" before a package is bought again while some of it is left, when it was just bought or just renewed, and when the page is older than the last purchase. There is no waiting time any more | #1914, #1916, #1918, #1921, #1929 |
| M242 | A lesson link that somebody already paid for is moved: the coach decides whether anybody else pays the new place's distance charge | #1781 |
| M243 | A card replaced in the moment its package renews: the new card is asked once | #1887 |
| M142, side question | HiCoach's promo code stays used when the lesson comes back as credit | #1897 |
| M133 | Everybody without a card is reminded from 6 days before, for a lesson or a place in a class | #1895, #1908 |
| Q87 | A parent takes over a child's sign-in with an email of their own. Nothing of the child's opens it afterwards | #1896 |
| Q88 | One email when credit moved from the old app is about to end | #1894 |
| P57 | A child's other parent reads only what the payer's card was charged, and nothing about the payer's bank | #1903 |

**Faults repaired, and words that weren't true.** The numbers are where to start reading.

| Area | What changed | Pull requests |
| --- | --- | --- |
| Credit | An hour that comes back does so once. Credit booked with before a staff decision stays the student's. A lesson charged after all sets its credit aside at once | #1867, #1911, #1928 |
| Refunds and disputes | A refund that fails late is saved together with the bank's disputes, or not at all. The nightly comparison knows a refund made by hand | #1864, #1879 |
| Lesson links and the bank's screen | It never opens for a payment that was let go. Who is told "booked" keeps the hold. A link that closed meanwhile says so | #1865, #1855, #1873, #1920 |
| Prices | A coach can't lower the price when credit pays the lesson and the card only its distance charge | #1925 |
| The coach's yearly statement | It counts what a class cost, and what was owed for a lesson HiCoach covered. No money was wrong | #1883, #1885 |
| "Close HiCoach" | While it is closed, no page offers what it then refuses, and nobody reads that they were late because of it | #1868, #1870, #1876, #1856, #1934, #1935 |
| Staff | The numbers in the menu, the pages and the morning email agree on what waits. The Staff page names all that approvers do. The staff pages and Joshua's steps were compared with the app again | #1926, #1937, #1930 |
| After the bank took a payment back | Student and coach read where the credit went, and what HiCoach still settles | #1862, #1866, #1869 |
| On the phone | A double tap no longer answers a question unread. Errors under a box are read out on an iPhone. The promo code's box says why a code can't be used | #1860, #1912, #1906, #1927 |
| Underneath | After a lost database connection nothing more of the same change is saved. A second press after a lost answer reads as done. A chat's live connection ends with the sign-in | #1880, #1861, #1859 |

The rest are smaller words and tests: `git log 9dd9e029ee..f25f6955db`.

## 3. How it was checked

**Main, which is what is in:**

- **Whole suites.** On `26a5987998` GitHub ran all 8,946 server tests, and none failed. Only tests changed after it. The app's whole suite last ran on `208071ae76`, and nothing of
  the app has changed since.
- **Walked again on main:** PayNow to the end against the stand-in, another parent's invite, the cards stopped, the parent's take-over, and HiCoach closed. What it
  found is in #1927, #1934 and #1935.
- **Simulated weeks on main alone.** Eight worlds: 3,745 lessons booked, 1,845 payments and S$385,678.31 taken, all equal to the cent between HiCoach and
  the stand-in for Airwallex, and nobody paid twice (usual 45 to 47, 51 and 61, first month 52 and 53, classes 62; on `8aa9b9ad32`, `afff27cbf9` and `5610a5a483`).
- **Staff's rarer steps, walked on main** (`fb4f0a6178`): a refused payout, money left over, the evidence page, ending an enquiry, giving money back, changing a
  class, closing HiCoach and the copy of somebody's data. They gave two wrong wordings (#1937) and a question about privacy for Joshua (Q93).

**Main joined with the drafts that wait for an answer.** This shows that they fit together. The drafts themselves aren't in.

- **Whole suites.** 9,290 server tests on 39 drafts joined with `5610a5a483`, and 4,229 app tests just before it. None failed. The joined branch is `claude/landing-rehearsal-10`. It also has
  #1936, #1937 and one sentence more; for those only the 653 tests around them ran.
- **The database.** All 190 migrations ran on an empty one and gave the right tables.
- **Nine simulated worlds of 21 days,** on an earlier pile of 46 drafts joined with `1798b35918` (seeds 11 to 14 and 21 to 25): 5,754 lessons booked, 3,470 payments and S$705,531.80
  taken. What was held, taken, given back and paid out was equal to the cent, and nobody paid twice. They found two real faults: a lesson charged after all
  left its credit free for another booking (#1928, in), and an enquiry about a distance charge that nobody had earned (for #1898, a draft).
- **Six more worlds of 21 days on the 39 drafts:** 3,220 lessons booked, 1,627 payments and S$350,492.87 taken, all equal to the cent (usual 8851, landing 8854, holidays 8853,
  failing database 8852 and 8862, classes 8864). One rare gap is left as it is, in the draft of the month page (#1558): a dispute that HiCoach hears of only
  once it is won is in neither month. The wallets and the totals are right.
- **A walk through the student and parent side,** on an older pile (`07348e47f`) and against a stand-in for Airwallex: hicoach.app at 320, 390 and 1280 wide and with large text, and the app's
  browser build, some of its screens at 390 only. No error page and no dead button. It found that a lesson link said nothing after the bank's approval, and a line that ran off a small
  screen (both in #1920), and one sum missing in a draft (#1901, repaired there).
- **A walk through the staff panel and the coach's side,** on the same older pile, at 1280 and 390 wide, every page of the panel that a link leads to, in three made-up worlds. Nothing was
  broken by a draft, or by two of them meeting. Two faults were in main already: #1925 and #1926, both repaired.

**Also:**

- **Changes to how money moves** aren't merged by the session that wrote them: a second session reads them first.
- **What the simulated weeks can't meet:** the real Airwallex, phones, the screens themselves, real emails and pushes, and any fault nobody thought of putting in.
- **Going back a version.** #1148 was started on today's database and charged S$30 too much for a moved lesson link. #1781 gets it right, and is now
  the oldest version that may be started again (`docs/deploy/bad-days.md`).

## 4. What only tests cover, and what was not checked

Nothing in section 4 of the [hand-over of 24 Dec](2026-12-24-build-loop-handover.md#4-what-only-tests-cover-and-what-was-not-checked) has been tried since, so all of it still
stands. The full list is in `docs/roadmap.md`, "Not tried for real yet". What today adds to it:

- **A real phone:** the "Buy another?" question, the parent's take-over, the coach's switch for the distance charge, and errors read out by
  VoiceOver. They were seen in a browser or drawn in tests.
- **The real Airwallex:** whether it takes a second card on a payment whose first card was declined (M243). If it refuses, the student reads that the
  card was declined, as before. And which id it puts on a refund made by hand (#1879).
- **PayNow:** the question before a second package was tested with a stand-in only.
- **Real emails:** the parent's code and the note to the child's old address (Q87), moved credit that ends (Q88), the card reminder for a class (M133), and
  the new lines in the staff's morning email. None has reached a real inbox.
- **The iPhone app** still hasn't been built since build 28. No Swift, Kotlin or build setting changed today.

## 5. What waits on Joshua

- **His answers:** `docs/decisions-to-check.md`, "Start here", has every open question and which finished changes wait for one. What the opening waits
  for comes first.
- **His steps:** `docs/deploy/joshua-steps.md`, the table at its top. Rows 1 to 5 first, because other companies need days or weeks for them.
- **The test build:** build 28 is ready for his phones (row 12). It is from 24 Dec, 9:00 am, and has none of the above.

## 6. What later work must carry

All of section 6 of the [hand-over of 24 Dec](2026-12-24-build-loop-handover.md#6-what-later-work-must-carry) still holds. Added today:

- **Each finished change that waits for an answer is an open draft,** with the question in its title. Take main in and run its tests again before it goes in: several
  touch the same files as today's changes.
- **Nine of those drafts can't safely be undone by going back a version** once people have used them: #1613, #1681, #1695, #1708, #1877, #1888, #1891, #1892 and #1898. What each then does
  wrong is in `docs/decisions-to-check.md`, "Best answered before the opening". So they go in before the opening, or with a new "oldest version" in `docs/deploy/bad-days.md`.
- **One database change went in today** (#1781). The test site needs it before its server is started again; a release does that by itself.
- **`docs/data-retention.md` doesn't name the code sent to a parent's email** (Q87). Its words are Joshua's to approve.
