# Handover: the build loop, 20 to 23 Dec 2026

For Joshua, and for the next Claude Code session. Read `CLAUDE.md` first. This covers what was built after the
hand-overs of slices 7, 8 and 9 (13 to 17 Dec). `docs/roadmap.md` has the state of every part today, and
`docs/roadmap-history.md` the older detail.

## 1. Where things stand

Nearly everything in the spec is built and tested. More than 400 pull requests were merged from 21 to 23 Dec. Nobody uses
v2 yet, the live server doesn't exist, and no try of the app on a real phone is recorded.

Joshua answered most open questions on 23 Dec. What he decided and isn't merged yet is in `docs/roadmap.md`, "Decided on
23 Dec 2026, being built now".

## 2. What was built since 20 Dec

| Area | What is new |
| --- | --- |
| The move from v1 | The import, piece by piece: coaches, students, packages and credit, weekly and single lessons, past lessons, chats, photos and videos, and the saved cards from Airwallex's list. A check that ends in go or no-go. Commands for the live server |
| Money | Promo codes, the coach's own and HiCoach's. A bank dispute of a package, a class place or a class's month, with a printable Evidence page. The fee changed in the admin panel. PayNow for packages, and Google Pay, on hicoach.app. A coach who is removed is paid 14 days later |
| Accounts | Students, parents and coaches close their own account. Accounts nobody signs in to for 3 years are closed. Apple's sign-in ends with the account, once Joshua makes the key. A password reset ends open chats |
| The student and parent app | Group classes, packages bought from the coach's page, codes, reports on reviews and profiles, and the "Update required" screen |
| The coach app | Stats that keep past days as they were, the app with no signal, the answer to a request on the lesson's page, other times offered when declining |
| Finding a coach | "Verified Coach" asks for an ID and a certificate. A coach can take themselves out. Search engines may list the page |
| Every screen | A second look at large text, screen readers, computer keyboards, slow or lost connections, pressing twice, and two people acting at the same moment |
| Admin and staff | The panel on a phone, HiCoach's own promo codes, the coaches who don't answer, and `docs/staff-handbook.md` |
| Joshua's answers of 23 Dec | Built so far: HiCoach bears what a student gets twice after a refund and a dispute (#894), a small class counts in expected earnings once it can't be cancelled (#900), moved credit pays for moved lessons (#904), no calendar reading for a switched-off account (#891), an email when a coach cancels and no notice reached the phone (#911), and a list of offensive words, off until Joshua approves the list (#893) |
| Holds | A server that stops halfway finds its hold again and doesn't place a second one (#890) |
| Getting ready | Drafts of the live server, the night, the announcement, the stores' forms and pictures, and moving the saved cards |

## 3. How it was checked

- The loop merges a pull request only with its tests in it and every check green. The backend suite was about 5,700 tests on 23 Dec.
- Stories that compare every figure: money that goes back, every sum on staff's pages, and five weeks of the timed jobs.
- Pairs of things at the same moment, such as a cancellation and a charge, each have a test.
- A real copy of v1 was imported on Google Cloud on 21 and 22 Dec, and every number passed. The whole night was walked on
  23 Dec with made-up data (`docs/deploy/cutover.md`).
- Many screens were looked at in a browser at phone width, with made-up people. The pull requests say which.

**The full check on the newest `main`:** 23 Dec 2026, on `58bba40e`. GitHub ran the server's
and the app's checks, and both passed. A second machine ran the 5,923 server tests on the same commit: none failed.

**The walk through the night** (#906, 23 Dec, on Claude's machine with made-up data the size of v1's): every v2 command from
start to end, a no-go, then two days of the timed jobs.

- It found one trap and fixed it. The old order let go of v1's holds and deleted its planned charges before the go or
  no-go. After a no-go the old app would have opened again and never charged for the card lessons already booked. Now both
  happen only after "Go".
- No job failed, every number passed, and nothing about money was a surprise.
- In two days 13 emails went to 6 people, out of 771 logins.
- v1, Google Cloud and Airwallex were not touched. Whether v1 opens again as described can't be tried from here.

## 4. What only tests cover

`docs/roadmap.md`, "Not tried for real yet", is the full list. The ones that matter most:

- Anything on a real phone: the card screen, a push, the alarm, Apple Calendar, links that open the app.
- Airwallex after the hold: a charge at a lesson's end, a refund, a payout, a dispute, and its messages to HiCoach.
- The saved cards. Airwallex's real list has never been seen, so its headings are a reading of their page.
- An email through Amazon SES, a real Google Calendar, and every command for the live server.

## 5. What waits on Joshua

- His answers: `docs/decisions-to-check.md`, "Start here", and the eight questions in `docs/deploy/live.md`.
- His steps, in order: the table at the top of `docs/deploy/joshua-steps.md`. The saved cards come first, because they
  wait about 4 weeks on others.

## 6. What the next person must know

- **Look before asking or building.** Joshua's answers are in `docs/decisions-to-check.md`, "Already answered by
  Joshua". Several sessions work at once, so look for an open pull request first.
- **`docs/requirements.md` keeps old decisions beside new ones.** The later date wins. Two of his decisions of 11 Dec
  disagree on a weekly lesson the coach books as confirmed, whether later weeks may go on the card. It says so there, with
  how it is built.
- **Money rules live in one place,** `backend/app/services/`. The app and the pages show the sentences they are given.
- **Test clocks.** Backend tests set the time with `travel_to`. Tests share a database, so run one at a time in a folder.
- **A sentence a person reads is often tested in two or three places** (backend, app, a story that runs through both).
  Search for it before changing it.
- **The live server's jobs stay off while v1's data is on it for a rehearsal.** They would charge cards and write to real
  people.
- **The repository is public** until Joshua makes it private. No names, keys or weaknesses of v1 go in it.
- **The old monthly class payments** still have their code and tables. They go when Joshua says so.
