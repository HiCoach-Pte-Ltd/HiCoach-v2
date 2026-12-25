# Landing the drafts that wait for Joshua, all at once

Tried on 24 Dec 2026 on the branch `claude/landing-rehearsal-8`: 27 drafts on `main` at `5ae11bdc2`, one commit each
("Rehearsal: #1613 ..."), and the commit `2f8a42a4e` with the lines some need only once they are in together. This branch is
never a pull request and never goes into `main` as it is. It is the answer sheet.

A draft lands only when Joshua has said yes to its question, and its head is the one below or was read again since.

**Don't land #1781 (M242) from this list.** On 25 Dec 2026 Joshua chose another answer: the coach decides. #1781 is being
rewritten and goes into `main` by itself, but this pile still holds the old one (`e79ce57c4`). "All as recommended" doesn't cover it.
Once the new one is in `main`:

- Take `main` into #1729, #1693 and #1558 before they land: they change `lesson_links/confirm.rb`, `lesson_links/page.rb` and
  `payments/taken_early.rb` too. For those files, don't copy from the commits here: they have the old answer in them.
- No line of `2f8a42a4e` needs the old #1781. The month page (#1558) wasn't tried with the new one.

## The steps

1. One draft at a time, in this order. Take main into it only when GitHub says it clashes.
2. At a clash, look at the draft's commit on this branch: `git show <commit>:<file>` has the file as it should be, as long as
   the drafts before it landed in this order. When main has moved since, solve it by hand with that beside you.
3. After the last one, put `2f8a42a4e` on a new branch from main (`git cherry-pick`), as one small pull request. Land
   it the same evening: until then the faults under "Wrong together" are in main.
4. Check: `git diff origin/main <that branch>` shows only what came into main since.
5. #1558 (Q20) lands last. Its page counts every kind of money that moves, so whatever moves money and comes after it needs a line there (`MoneyMove`).
6. #1613 and #1708 clash with `main` since #1883 and #1885. Take their clashes from their commits here.

| # | Draft | Question | Head | Commit here | Clash, and what is right |
|---|---|---|---|---|---|
| 1 | #1613 | M232 | `ae2940348` | `050756a35` | `income_statement.rb`: `counted_when_covered(lesson) \|\| covered_cents(lesson) \|\| by_card(...)`, in this order. `let_go_cents` is asked only of a `Lesson`: a class place has none, and the statement would crash |
| 2 | #1785 | M234 | `a4c5812e4` | `b995bbbac` | None |
| 3 | #1695 | M235 | `429525789` | `6fd21dca0` | None |
| 4 | #1708 | M237 | `6ea414032` | `94dffaa29` | `income_statement.rb`: main's `includes` and `never_paid_cents(earning.subject)`, this draft's `times` and `PACKAGE_SOURCES`. Spec, the statement's details: main's text with this draft's two sentences about a package in it |
| 5 | #1735 | M241 | `e62d43e24` | `f988f1d50` | None |
| 6 | #1781: **not from here**, see above | M242 | `e79ce57c4` | `e8fba67e3` | None |
| 7 | #1725 | M239 | `fd7ea7321` | `dc6d54cbc` | None |
| 8 | #1853 | M239, second part | `56b3fcd61` | `0bf03e0f9` | `without_card.rb`, `money_watch_job_test.rb`, spec, handbook: this draft's side, it has all of #1725 |
| 9 | #1718 | Q85 | `3bb5d1e15` | `647199dae` | None |
| 10 | #1681 | Q81 | `b674ae751` | `04aead96f` | None |
| 11 | #1596 | P49 | `dac309ef9` | `c68b44a99` | None |
| 12 | #1565 | P53 | `0a457f525` | `6abbaecc3` | None |
| 13 | #1550 | P54 | `3a39ec808` | `4d9a1ec3b` | `application_mailer.rb`: the one check `to_shut_account?`. `emails.rb`, `routes.rb`: both |
| 14 | #1624 | Q74 | `f0a5c7c62` | `49ed88790` | Handbook, a coach's lost phone: the text of #1681, with this draft's button name in it |
| 15 | #1571 | S107 | `ec9ff4327` | `59027e434` | `application_mailer.rb`: as for #1550 |
| 16 | #1665 | Q78 | `9d2fff42f` | `0c91b5264` | None |
| 17 | #1658 | Q79 | `cbeb89a3e` | `d9c81ec5a` | None |
| 18 | #1537 | Q58 | `e682f4f39` | `6588ed4da` | None |
| 19 | #1679 | D79 to D82 | `628cc3d24` | `9cce54766` | Seven files, all with M235. The list is M235's (every lesson cancelled free), less what is marked. The menu counts until it is marked, not 14 days. The table has "Why" and the button. Handbook and spec: M235's text, with the mark in it |
| 20 | #1729 | Q27, second part | `bba5c52d9` | `0c3792ca5` | `emails.rb`, only its comment: both |
| 21 | #1662 | Q72 | `4becb4552` | `12594545b` | None |
| 22 | #1730 | Q83 | `333b8d722` | `ddc852a7d` | None |
| 23 | #1538 | Q15 | `272c78216` | `6dac209aa` | None |
| 24 | #1693 | Q72, second part | `fc2229524` | `83daa9f2f` | Spec, one bullet about the lesson card: this draft's text, it only adds to the end. Stands on #1662, so never before it |
| 25 | #1703 | M236 | `0fc19377d` | `9d5ab4406` | None |
| 26 | #1877 | M247 | `74395400d` | `41263cd65` | Spec, two bullets about "Hold and charge no card": the first as in this draft, the second as M239 has it |
| 27 | #1558 | Q20 | `065016676` | `896e14ae6` | None |

#1853 has all of #1725. With a yes to both parts of M239, the shorter way is #1718 first, then #1853: no clash, says their author, and #1725 can be closed. This pile was built with #1725, #1853, #1718.

No two migrations have the same number. All of them ran on an older main as well, in this order, and gave the same tables as the
schema file.

## Wrong together, and what a no changes

`2f8a42a4e` has these lines. Each has a test in `test/services/landing_together_test.rb`; leave a test out with its lines.
The versions with a no below were read, not run: run the tests of the files you touch.

| Pair | Fault | In that commit | When he says no to one |
|---|---|---|---|
| Q85 and M239, second part | A week the payer never agreed to, cancelled late in a stop, was charged to a card saved afterwards | Only two tests: #1853 repaired it itself | Nothing to change. Leave out the two tests without #1853 |
| M235 and D79 | Staff decide that a no-show lesson went ahead after all: with a mark, they must read how much was given back and that nobody pays. "Given back" pressed after that decision said nothing useful. (A holiday taken away can't put such a lesson on again: #1695 does that itself) | `charge_after_all.rb`, `lesson_money.rb`, `Lesson#old_app_given_back`, `old_app_refunds_controller.rb`, the Unpaid page's words, handbook, spec | No to D79: leave all of it out, there is no mark. No to M235: keep it, for the lesson whose coach didn't come; its text about a holiday goes, with the test about one |
| M235 and D79 | A test expected the menu to stop counting after 14 days | `unpaid_lessons_test.rb` | No to D79: leave it out |
| P49 and P54 | A code typed before staff changed the email still moved the account; the account couldn't get its first email back | `admin/email_changes.rb` | No to either: leave both lines out. Without P49 they would fail, as there is no `AccountJoin` |
| P54 and S107 | The address an open account was moved away from was told that it is closed | `identity/closed_sign_in.rb` | No to either: leave it out. Without P54 it would fail, as there is no `EmailChange` |
| P49, P54 and S107 | Three names for the same check, so an email to a closed account's address could be stopped | `account_mailer.rb`, `closed_mailer.rb` | With only one of the three, its own name works. With two, one name in both and in `application_mailer.rb` |
| P49 and S107 | A test failed when it ran first | `closed_sign_in_test.rb` | Keep it with S107 |
| M232 and Q20 | HiCoach pays a coach S$76.12 in December for an S$80 lesson the student owes. In January staff let S$40 go. The bookkeeper's page then changed December, and its parts differed by S$38.56 | `month_figures.rb`, a test in `money_test.rb` | No to either: leave both out. With Q20 no, keep the test's lines about the yearly statement |

## Tests

On 24 Dec 2026, UTC evening:

- The whole server suite on this pile: 9,049 tests, 172,250 assertions, 0 failures. After it only one test got more lines; its file passes (114 tests). RuboCop: 1,933 files, nothing found.
- For Q20: 5,968 tests about money, each followed by a check of the page (do its parts agree, is a line missing), on `main` with only #1558 and on the
  pile. None gave another result on the pile. Of those only the pile has, one was M232 with Q20 (repaired) and four write money by hand in the test.
- The money simulation on this pile: `usual 8831` and `failing_database 8832`. Every cent agrees, the page has what Airwallex has, and January stayed as it was.
  HiCoach covered no lesson in either, so M232 with Q20 is shown by its test only.
- The whole app suite: 4,198 tests, 0 failures, and `flutter analyze` finds nothing. Then #1665 got a small repair of the word "Holiday" on a narrow phone; the 139 schedule tests ran again, 0 failures.
- The money simulation (`backend/test/slow/worlds`) on the 26 before #1558: `holidays 8811`, `holidays 8814`, `usual 8812`, `usual 8813`, `classes 8815`, and
  `usual 8816` with `CARDS_STOPPED=1`. Every cent agrees. At first `usual 8813` and `classes 8815` each named one lesson: staff had said that the coach
  pays what was given back by hand (S$50, S$30), and HiCoach won the dispute afterwards. That is M234, not a fault; with M234's line in the check, now in #1785, both are clean.
  Eight lessons came on again with part of their credit (#1703). How often M247 (#1877) was met isn't counted. Before, on 23 drafts: `holidays 8801`,
  `usual 8802`, `first_month 8803`, `classes 8804`, all clean.
- `failing_database 8821` on those 26: the database broke off more than 3,000 times, and every cent agrees.
- `year_end 7301` on #1785 alone: the money agrees. Two coach statements didn't: a fault in `main` (#1883), and a gap in the check, mended there too.
- Earlier piles on older mains: 9,007, 8,998, 8,948, 8,970, 8,973 and 8,982 server tests, 0 failures each.

Not checked: the versions with a no, two people pressing in the same moment across drafts, group classes in a stop, a real phone, a real mailbox and
a real refund in Stripe.
