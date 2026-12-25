# Handover: the build loop, 25 Dec 2026, night

For somebody who opens this repository for the first time, for Joshua, and for the next Claude Code session. Read `CLAUDE.md` first:
the rules everybody follows. It tells main as of 26 Dec, 1:50 am. Times are Singapore time. This replaces the page of 3:27 pm
(`git show b37095b6d8:docs/handover/2026-12-25-build-loop-handover.md`), which has more about how that afternoon was checked.

## 1. What this is, and where it stands

HiCoach is a marketplace for tennis lessons in Singapore. Students and parents find a coach, book lessons, buy packages and pay.
Coaches manage their lessons, students and payouts. An older app does this today. This repository is **v2**, a full rebuild that will replace it in one night.

- **v2 is built,** apart from what waits in section 4: the app for iPhone, Android and the browser, the student pages of hicoach.app, the staff panel, and
  the move of the old app's people and data.
- **Nobody uses it yet.** The live server isn't made, no try on a real phone is recorded, and no real money has moved.
- **It runs on a test site,** with made-up people. Every change on main goes there by itself. A test build for phones waits for Joshua (build 28, from 24 Dec, 9:00 am).

## 2. Where to find things

| You want to know | Read |
| --- | --- |
| What HiCoach must do, rule by rule | `docs/requirements.md` |
| How it looks and speaks | `docs/brand.md` |
| What is built, what is left, what nobody has tried | `docs/roadmap.md` |
| What Joshua decided, and what he is still asked | `docs/decisions-to-check.md`, "Start here" |
| What only Joshua can do, click by click | `docs/deploy/joshua-steps.md` |
| The live server, a release, a bad day, the night of the move | `docs/deploy/`: `live.md`, `releases.md`, `bad-days.md`, `cutover.md` |
| How staff work | `docs/staff-day.md`, `docs/staff-handbook.md`, `docs/support/answers.md` |
| What the whole of v2 does, area by area | [the hand-over of 24 Dec](2026-12-24-build-loop-handover.md), section 2 |
| How to start it on a computer | `SETUP.md`, then `backend/CLAUDE.md` and `mobile/CLAUDE.md` |

The rules about money live only in `backend/app/services/`. The app and the pages show what the server says and work out nothing themselves.

## 3. What went in since the hand-over of 24 Dec

197 pull requests since #1850. The numbers are where to start reading, not every one.

**What Joshua decided.** On 25 Dec, 5:08 pm, he wrote "Put them all in". Everything that was ready and waited for that yes is in.

| Area | What HiCoach does now | Pull requests |
| --- | --- | --- |
| Buying twice | It asks "Buy another?" before a package is bought again while some of it is left, or when it was just bought or renewed | #1914, #1916, #1918, #1921, #1929 |
| Cards | Everybody without a card is reminded 6 days before. A new card is asked when the old one was replaced as its package renews. There is more time to approve a payment after the cards were stopped | #1895, #1908, #1887, #1877 |
| Lessons without a payment | A lesson cancelled late, or called off for weather, while the cards were stopped is owed. Staff can let go of a part of what is owed | #1853, #1890, #1613 |
| Money that goes back | What was taken for a lesson cancelled free. An hour that came back once the coach has left. What a bank asks for comes first out of what HiCoach still holds | #1891, #1888, #1892, #1898 |
| The old app's money | What it took for a lesson that is cancelled free. The lessons it was never paid for are counted on the night | #1695, #1905 |
| Families | A parent takes over a child's sign-in, and may leave a child. The other parent reads only what was charged | #1896, #1565, #1903 |
| Signing in | Staff sign somebody out on every phone, or open an old account with a new email after a code. Closing an account is told by email | #1624, #1954, #1596, #1571, #1907 |
| Coaches | The first payout to a changed bank account waits a Sunday. Staff cancel a day for a coach who can't. How a coach gets checked | #1681, #1665, #1730 |
| Words | "Accept" on every lesson link. "S$80 is paid by card." above Book now. Rules for the staff | #1693, #1662, #1901, #1953, #1538 |

**Money faults found and repaired.** Each was read by a second session before it went in, and most are rare.

| What was wrong | Pull requests |
| --- | --- |
| An hour that came back could be used twice, or a lesson charged after all left its credit free | #1867, #1911, #1928 |
| A distance charge that went back still paid for the lesson charged after all | #1947 |
| Refunds that staff record or settle by hand for a bank's enquiry were counted from the wrong moment, or twice | #1949, #1952, #2010 |
| A card moved from the old app was saved 8 hours too late, so a late cancellation in the first hours could go uncharged | #2001 |
| The coach's yearly statement: what a class cost, and what was owed for a lesson HiCoach covered | #1883, #1885 |

**Found by walking through it as somebody else.** Sessions played a new coach, a coach with 66 students, a parent on a small phone with large
text, somebody who can't see the screen, somebody abroad, and staff on their first days.

| What is better | Pull requests |
| --- | --- |
| Two people with one name can be told apart, and long names stay readable | #1976, #2008, #1959, #1978, #1986, #1999 |
| Set-up has one order, skipped steps stay skipped, and a photo is enough | #1971, #1979, #2021 |
| A lesson, class or package link opens the card form by itself | #2011, #2016 |
| Pay now on two screens at once says what happened. The card was always charged once | #2004, #2017 |
| A withdrawal says which bank account it goes to, and older ones can be seen | #2018, #1981 |
| One name for one thing: credits, weather, notifications, "weekly lesson", "withdrawal" | #2025, #1961, #1964 |
| Screen readers are told that a message went, a lesson was cancelled or a package was bought | #2020, #2031 |
| Motion rests with an iPhone's Reduce Motion | #2037 |
| "Today" is right although the phone's or computer's clock is wrong | #2035 |
| Limits against misuse, and Google's free number of distances is watched | #2024, #2029 |
| While HiCoach is closed, no page offers what it then refuses | #1868, #1870, #1934, #1935 |

For the store: the first version is 2.0.1 (#2015), and the review notes for Apple are true again (#1989).

## 4. Changes that are written and wait

Take the newest main in, run the tests again, then merge in this order. The order was checked against main tonight, because several touch the same files.
**None of those marked "Joshua" goes in before his own yes.** What each number in brackets asks is in `docs/decisions-to-check.md`.

| | Pull request | What it does | Waits for | Database change |
| --- | --- | --- | --- | --- |
| any time | #2033 | Codes and notices still go out while Airwallex gives no answer (money: how many runs of holds and charges go at once, no amount) | Joshua | No |
| 1 | #1963 | A very long word stays readable, and long names no longer widen hicoach.app's pages | Joshua | No |
| 2 | #1990 | A time keeps its "am" or "pm" on the same line. It includes #1963 | #1963 | No |
| 3 | #2028 | Payments says how much was for each child | Joshua (D69) | No |
| 4 | #2006 | Staff sent back too much for a class place: HiCoach makes it up to the coach (money) | Joshua (M265) | No |
| 5 | #1995 | The coach's weather rule is read before booking | Joshua (M264) | No |
| 6 | #2012 | Two short sentences before somebody books for the first time | Joshua (D115) | No |
| 7 | #1997 | A switch for packages that renew by themselves, off at the start (money) | Joshua (M263), and Airwallex's yes in writing before it is switched on | A new table |
| 8 | #2000 | Unused credit can be given up when an account closes (money) | Joshua (M60) | A new column |
| 9 | #1558 | A page with each month's figures for the bookkeeper (money, read only) | His bookkeeper (Q20). He said yes | A new table |
| 10 | #1550 | Staff change the email of somebody who lost their Google or Apple account | Three details from Joshua (P54). He said yes. It needs work first: see the clashes below | A new table |

**Where they clash with main or with each other,** as tried in this order on `2fe02e13d4`. All are small but #1550's:

- #1990: `student_booking_screen.dart` and `student_lesson_screen.dart`. Keep both sides: main's `HcTold` and `HcPageName` around it, #1990's `SgFormat.wholeTimes(...)` inside. Read it once more afterwards.
- #1995: `page_scripts_test.rb`. #2012: `booking_page.rb`. #1997 and #2000: `schema.rb`, both sides and the newer version number.
- #1558: `docs/staff-handbook.md`, and `layouts/admin.html.erb` after the others.
- #1550: six files.

**Going back a version once these are used** was read from the code and not tried. After #1997 an older version charges renewals again. After #2000 it
counts given-up credit as usable. After #1558 the figures get a gap. So put those three in before the opening, or name a new "oldest version" in
`docs/deploy/bad-days.md`.

Also open:

- **For Joshua alone:** #1685, twelve choices about looks. #670, the live website, which he merges himself. #830, a message for people from the old app: leave it alone.
- **Small ones of tonight, no question in them:** #2036 (contrast colours on a computer), #2038 (words for a new coach),
  #2039 ("Times are Singapore time." for somebody abroad), #2041 (the try in the sun) and #2043 (the staff panel's questions). Each goes in once its checks are green and nobody objects.
- **For after the opening:** #1505 (browsers run only HiCoach's own scripts) and #1334 (Google Pay and Apple Pay in the app, switched off).
- #1370 is design drawings and one heavier name. #775 and #777 are library updates.

## 5. How it was checked

- **Whole suites.** GitHub ran all 9,334 server tests on `703a488ee7`, and none failed. After it only #2037 changed anything but docs, and that is in the app alone.
- **Joined with the waiting changes.** 9,380 server tests and 4,456 app tests on `92a15a9146` with #1963, #1990, #2006, #1995, #2012, #1997, #2000 and #2028
  together. One failed because the test machine allowed too few database connections, and passed once it had enough.
- **Simulated weeks.** Made-up people book, pay, cancel and complain at random, and HiCoach's books are compared with those of a stand-in for Airwallex. The runs with
  the changes of 25 Dec were equal to the cent (#1956, #1957, #2034). One ran for 60 weeks, S$835,055.96 taken. It raised five alarms, all about
  refunds that staff had sent again: the check was wrong there and not HiCoach. They weren't all run again on tonight's main.
- **The old and the new server side by side,** as during a release: `docs/deploy/releases.md` says what it showed (#1966).
- **Lost answers and double presses.** Booking, buying, paying, joining a class, cancelling late, adding a card and withdrawing were tried with a lost answer, and most of them pressed in the
  app and on hicoach.app at the same moment. Each happened once. Airwallex was a stand-in.
- **Changes to how money moves** aren't merged by the session that wrote them. A second session reads them first.

## 6. What only the real thing can show

The full list is in `docs/roadmap.md`, "Not tried for real yet", with a page of tries to tick on two phones.

| Only this | can show |
| --- | --- |
| **A real phone** | Everything, above all the card form, the bank's approval, a push, the alarm on a locked phone, Apple Calendar, links that open the app, VoiceOver and TalkBack, and grey words in the sun (D118) |
| **A new iPhone build** | That the app still builds. None was made since build 28, and Swift code changed twice since: signing hicoach.app's pages out (#1836), and all-day events marked Busy (#1537). It was read, not compiled |
| **Airwallex's test system** | The charge at a lesson's end, a refund, a payout, a dispute, its messages to HiCoach, and a second card on a payment whose first card was declined (#1887). Saving a card, a hold and PayNow worked there |
| **Airwallex's real account** | Whether it is approved, its real fees, how fast it answers, and whether packages may renew by themselves (M263) |
| **Real email** | Every email. None has gone through Amazon to a real inbox |
| **Other companies** | A real Google Calendar, a push through Firebase, and a moved person's Google or Apple sign-in |
| **The old app's real data** | The saved cards, photos and videos. The rest passed every number on a real copy on 21 and 22 Dec |
| **Google Cloud** | The live server's script. It ran only against a stand-in |

## 7. What happens next, and who does it

1. **Joshua, rows 1 to 5** of the table in `docs/deploy/joshua-steps.md`. Other companies answer them, and the saved cards alone take about 4 weeks.
2. **Joshua, his answers:** first those under "What the opening waits for" in `docs/decisions-to-check.md`. Then the changes of section 4 go in.
3. **Joshua, build 28 on his phones** (row 12). It has none of what section 3 lists.
4. **Claude, a new build** for the stores after that. Codemagic had about 6 free minutes left until 1 January when it was last looked at (24 Dec), and a build takes about 20.
5. **Both, the live server** with its jobs off, the night rehearsed, one real card and one real payout, both stores, then the night (rows 15 to 26).

## 8. What later work must carry

- **After every later money change:** the whole suites on that commit, and each simulated world with two new seeds (`backend/test/slow/worlds/README.md`).
- **The oldest version that may be started again** is #2000 (`3d1bce099d`). Older ones charge or pay wrongly on today's database (`docs/deploy/bad-days.md`).
- **Ten database changes went in** since the hand-over of 24 Dec (#1850). A release does them by itself.
- **The live server's jobs stay off** while the old app's data is on it for a rehearsal. They would charge cards and write to real people.
- **The repository is public** until Joshua makes it private: no names, keys or details of the old app.
- **Texts that only Joshua approves:** the terms, the privacy policy, the website, `docs/data-retention.md` and his message before the move. `docs/data-retention.md`
  doesn't name the code sent to a parent's email yet (#1896).
- **What is known and left as it is:** `docs/roadmap.md`, "Known gaps". The rest of section 6 of the [hand-over of 24 Dec](2026-12-24-build-loop-handover.md#6-what-later-work-must-carry) still holds.
