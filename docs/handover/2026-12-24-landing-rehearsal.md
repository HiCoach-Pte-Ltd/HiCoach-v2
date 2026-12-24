# Landing the drafts that wait for Joshua, all at once

Tried on 24 Dec 2026 on the branch `claude/landing-rehearsal-6`: 26 drafts on `main` at `6237dd642`, one commit each
("Rehearsal: #1613 ..."), and the commit `dbf6abed2` with the lines some need only once they are in together. This branch is
never a pull request and never goes into `main` as it is. It is the answer sheet.

A draft lands only when Joshua has said yes to its question, and its head is the one below or was read again since.

## The steps

1. One draft at a time, in this order. Take main into it only when GitHub says it clashes.
2. At a clash, look at the draft's commit on this branch: `git show <commit>:<file>` has the file as it should be, as long as
   the drafts before it landed in this order. When main has moved since, solve it by hand with that beside you.
3. After the last one, put `dbf6abed2` on a new branch from main (`git cherry-pick`), as one small pull request. Land
   it the same evening: until then the faults under "Wrong together" are in main.
4. Check: `git diff origin/main <that branch>` shows only what came into main since.
5. Not in this pile: #1558 (Q20). Not before a new head is read safe: none up to `f062284b5` is. It lands after the pile.
6. The money simulation's check of who pays a refund made by hand has the rule as it is without M234. #1785 gets the one line for it once
   #1878 is in main: in `backend/test/slow/worlds/oracle.rb`, `coach_pays_by_hand?` is only
   `@facts[:by_hand][about.id]&.dig(:pays) == "coach"`. Without it the simulation names lessons that are right.

| # | Draft | Question | Head | Commit here | Clash, and what is right |
|---|---|---|---|---|---|
| 1 | #1613 | M232 | `ae2940348` | `d7415fed4` | None |
| 2 | #1785 | M234 | `2c3e36194` | `3895ed373` | None |
| 3 | #1695 | M235 | `429525789` | `e9becb006` | None |
| 4 | #1708 | M237 | `6ea414032` | `db4625368` | None |
| 5 | #1735 | M241 | `e62d43e24` | `e60cbcadc` | None |
| 6 | #1781 | M242 | `e79ce57c4` | `723fbee75` | None |
| 7 | #1725 | M239 | `fd7ea7321` | `e7e7f07b4` | None |
| 8 | #1853 | M239, second part | `56b3fcd61` | `5de180821` | `without_card.rb`, `money_watch_job_test.rb`, spec, handbook: this draft's side, it has all of #1725 |
| 9 | #1718 | Q85 | `3bb5d1e15` | `19f7cb44d` | None |
| 10 | #1681 | Q81 | `b674ae751` | `a513005b0` | None |
| 11 | #1596 | P49 | `0bcc8f0c7` | `f284bcc6b` | None |
| 12 | #1565 | P53 | `0a457f525` | `cb442c412` | None |
| 13 | #1550 | P54 | `3a39ec808` | `79f24c1cd` | `application_mailer.rb`: the one check `to_shut_account?`. `emails.rb`, `routes.rb`: both |
| 14 | #1624 | Q74 | `f0a5c7c62` | `0d55a109b` | Handbook, a coach's lost phone: the text of #1681, with this draft's button name in it |
| 15 | #1571 | S107 | `ec9ff4327` | `620ae1f58` | `application_mailer.rb`: as for #1550 |
| 16 | #1665 | Q78 | `9d2fff42f` | `ca2e113df` | None |
| 17 | #1658 | Q79 | `cbeb89a3e` | `5172607af` | None |
| 18 | #1537 | Q58 | `e682f4f39` | `c501ace0e` | None |
| 19 | #1679 | D79 to D82 | `628cc3d24` | `c7345aaa4` | Seven files, all with M235. The list is M235's (every lesson cancelled free), less what is marked. The menu counts until it is marked, not 14 days. The table has "Why" and the button. Handbook and spec: M235's text, with the mark in it |
| 20 | #1729 | Q27, second part | `bba5c52d9` | `7bf58045d` | `emails.rb`, only its comment: both |
| 21 | #1662 | Q72 | `4becb4552` | `5fca66adf` | None |
| 22 | #1730 | Q83 | `333b8d722` | `b302b7182` | None |
| 23 | #1538 | Q15 | `272c78216` | `42fcb3d0d` | None |
| 24 | #1693 | Q72, second part | `fc2229524` | `edb2b0a3e` | Spec, one bullet about the lesson card: this draft's text, it only adds to the end. Stands on #1662, so never before it |
| 25 | #1703 | M236 | `0fc19377d` | `0eb1fdedf` | None |
| 26 | #1877 | M247 | `74395400d` | `0073b4712` | Spec, two bullets about "Hold and charge no card": the first as in this draft, the second as M239 has it |

#1853 has all of #1725. With a yes to both parts of M239, the shorter way is #1718 first, then #1853: no clash, says their author, and #1725 can be closed. This pile was built with #1725, #1853, #1718.

No two migrations have the same number. All of them ran on an older main as well, in this order, and gave the same tables as the
schema file.

## Wrong together, and what a no changes

`dbf6abed2` has these lines. Each has a test in `test/services/landing_together_test.rb`; leave a test out with its lines.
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

## Tests

On 24 Dec 2026, UTC evening:

- The whole server suite: 8,998 tests, 116,189 assertions, 0 failures. After it #1695 got new words for several lessons cancelled at once, and #1877
  took in main (the same code to the letter); the 3,406 related tests ran again, 0 failures. Then #1596 got one sentence in the admin panel; its related tests ran again, 0 failures. Main's #1879 and one sentence of #1565 in the spec came last: 2,172 related tests, 0 failures. RuboCop: 1,924 files, nothing found.
- The whole app suite: 4,198 tests, 0 failures, and `flutter analyze` finds nothing. Then #1665 got a small repair of the word "Holiday" on a narrow phone; the 139 schedule tests ran again, 0 failures.
- The money simulation (`backend/test/slow/worlds`) on all 26: `holidays 8811`, `holidays 8814`, `usual 8812`, `usual 8813`, `classes 8815`, and
  `usual 8816` with `CARDS_STOPPED=1`. Every cent agrees. At first `usual 8813` and `classes 8815` each named one lesson: staff had said that the coach
  pays what was given back by hand (S$50, S$30), and HiCoach won the dispute afterwards. That is M234, not a fault; with the line of step 6 both are clean.
  Eight lessons came on again with part of their credit (#1703). How often M247 (#1877) was met isn't counted. Before, on 23 drafts: `holidays 8801`,
  `usual 8802`, `first_month 8803`, `classes 8804`, all clean.
- Earlier piles on older mains: 8,948, 8,970, 8,973 and 8,982 server tests, 0 failures each.

Not checked: the versions with a no, two people pressing in the same moment across drafts, group classes in a stop, a real phone, a real mailbox and
a real refund in Stripe.
