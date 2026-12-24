# Landing the drafts that wait for Joshua, all at once

Tried on 24 Dec 2026 on the branch `claude/landing-rehearsal-7`: 26 drafts on `main` at `59517c06c`, one commit each
("Rehearsal: #1613 ..."), and the commit `bb83fcf18` with the lines some need only once they are in together. This branch is
never a pull request and never goes into `main` as it is. It is the answer sheet.

A draft lands only when Joshua has said yes to its question, and its head is the one below or was read again since.

## The steps

1. One draft at a time, in this order. Take main into it only when GitHub says it clashes.
2. At a clash, look at the draft's commit on this branch: `git show <commit>:<file>` has the file as it should be, as long as
   the drafts before it landed in this order. When main has moved since, solve it by hand with that beside you.
3. After the last one, put `bb83fcf18` on a new branch from main (`git cherry-pick`), as one small pull request. Land
   it the same evening: until then the faults under "Wrong together" are in main.
4. Check: `git diff origin/main <that branch>` shows only what came into main since.
5. Not in this pile: #1558 (Q20). Not before a new head is read safe: `68b0cd296` is new and not read yet, and none before it is safe. It lands after the pile.
6. #1883 (the coach's yearly statement) goes into `main` by itself. If it is in before #1613, that draft clashes on one line of `paid_for` in
   `backend/app/services/coach/income_statement.rb`. Joined, it starts `counted_when_covered(lesson) || by_card(lesson&.card_payments&.find { _1.status == "charged" }) || `
   and goes on as before.

| # | Draft | Question | Head | Commit here | Clash, and what is right |
|---|---|---|---|---|---|
| 1 | #1613 | M232 | `ae2940348` | `7867c7f92` | None |
| 2 | #1785 | M234 | `a4c5812e4` | `1ca1c938f` | None |
| 3 | #1695 | M235 | `429525789` | `984c1f833` | None |
| 4 | #1708 | M237 | `6ea414032` | `3cd97849d` | None |
| 5 | #1735 | M241 | `e62d43e24` | `b29e0b8df` | None |
| 6 | #1781 | M242 | `e79ce57c4` | `2ad389c85` | None |
| 7 | #1725 | M239 | `fd7ea7321` | `d5ef1fc6c` | None |
| 8 | #1853 | M239, second part | `56b3fcd61` | `1a216f258` | `without_card.rb`, `money_watch_job_test.rb`, spec, handbook: this draft's side, it has all of #1725 |
| 9 | #1718 | Q85 | `3bb5d1e15` | `276207e60` | None |
| 10 | #1681 | Q81 | `b674ae751` | `89552bb3e` | None |
| 11 | #1596 | P49 | `dac309ef9` | `9910cbb71` | None |
| 12 | #1565 | P53 | `0a457f525` | `baa9428f7` | None |
| 13 | #1550 | P54 | `3a39ec808` | `1bf86d656` | `application_mailer.rb`: the one check `to_shut_account?`. `emails.rb`, `routes.rb`: both |
| 14 | #1624 | Q74 | `f0a5c7c62` | `e23416ceb` | Handbook, a coach's lost phone: the text of #1681, with this draft's button name in it |
| 15 | #1571 | S107 | `ec9ff4327` | `fd3642ceb` | `application_mailer.rb`: as for #1550 |
| 16 | #1665 | Q78 | `9d2fff42f` | `c12258a14` | None |
| 17 | #1658 | Q79 | `cbeb89a3e` | `25e957415` | None |
| 18 | #1537 | Q58 | `e682f4f39` | `988dd3e44` | None |
| 19 | #1679 | D79 to D82 | `628cc3d24` | `82579e862` | Seven files, all with M235. The list is M235's (every lesson cancelled free), less what is marked. The menu counts until it is marked, not 14 days. The table has "Why" and the button. Handbook and spec: M235's text, with the mark in it |
| 20 | #1729 | Q27, second part | `bba5c52d9` | `b4f9903cd` | `emails.rb`, only its comment: both |
| 21 | #1662 | Q72 | `4becb4552` | `a644f0a6b` | None |
| 22 | #1730 | Q83 | `333b8d722` | `c32fe0fdd` | None |
| 23 | #1538 | Q15 | `272c78216` | `c7287c2a9` | None |
| 24 | #1693 | Q72, second part | `fc2229524` | `c8c85cc83` | Spec, one bullet about the lesson card: this draft's text, it only adds to the end. Stands on #1662, so never before it |
| 25 | #1703 | M236 | `0fc19377d` | `8ce1cab08` | None |
| 26 | #1877 | M247 | `74395400d` | `6890ed152` | Spec, two bullets about "Hold and charge no card": the first as in this draft, the second as M239 has it |

#1853 has all of #1725. With a yes to both parts of M239, the shorter way is #1718 first, then #1853: no clash, says their author, and #1725 can be closed. This pile was built with #1725, #1853, #1718.

No two migrations have the same number. All of them ran on an older main as well, in this order, and gave the same tables as the
schema file.

## Wrong together, and what a no changes

`bb83fcf18` has these lines. Each has a test in `test/services/landing_together_test.rb`; leave a test out with its lines.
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

- The whole server suite on this pile, with the fix for a lost database connection (#1880): 9,007 tests, 116,247 assertions, 0 failures. RuboCop: 1,924 files, nothing found.
- The whole app suite: 4,198 tests, 0 failures, and `flutter analyze` finds nothing. Then #1665 got a small repair of the word "Holiday" on a narrow phone; the 139 schedule tests ran again, 0 failures.
- The money simulation (`backend/test/slow/worlds`) on all 26: `holidays 8811`, `holidays 8814`, `usual 8812`, `usual 8813`, `classes 8815`, and
  `usual 8816` with `CARDS_STOPPED=1`. Every cent agrees. At first `usual 8813` and `classes 8815` each named one lesson: staff had said that the coach
  pays what was given back by hand (S$50, S$30), and HiCoach won the dispute afterwards. That is M234, not a fault; with M234's line in the check, now in #1785, both are clean.
  Eight lessons came on again with part of their credit (#1703). How often M247 (#1877) was met isn't counted. Before, on 23 drafts: `holidays 8801`,
  `usual 8802`, `first_month 8803`, `classes 8804`, all clean.
- `failing_database 8821` on this pile: the database broke off more than 3,000 times, and every cent agrees.
- `year_end 7301` on #1785 alone: the money agrees. Two coach statements didn't: a fault in `main` (#1883), and a gap in the check, mended there too.
- Earlier piles on older mains: 8,998, 8,948, 8,970, 8,973 and 8,982 server tests, 0 failures each.

Not checked: the versions with a no, two people pressing in the same moment across drafts, group classes in a stop, a real phone, a real mailbox and
a real refund in Stripe.
