# Landing the drafts that wait for Joshua, all at once

Tried on 24 Dec 2026 on the branch `claude/landing-rehearsal-5`: 26 drafts on `main` at `32a584c9f`, one commit each
("Rehearsal: #1613 ..."), and the commit `def7e1466` with the lines some need only once they are in together. This branch is
never a pull request and never goes into `main` as it is. It is the answer sheet.

A draft lands only when Joshua has said yes to its question, and its head is the one below or was read again since.

## The steps

1. One draft at a time, in this order. Take main into it only when GitHub says it clashes.
2. At a clash, look at the draft's commit on this branch: `git show <commit>:<file>` has the file as it should be, as long as
   the drafts before it landed in this order. When main has moved since, solve it by hand with that beside you.
3. After the last one, put `def7e1466` on a new branch from main (`git cherry-pick`), as one small pull request. Land
   it the same evening: until then the faults under "Wrong together" are in main.
4. Check: `git diff origin/main <that branch>` shows only what came into main since.
5. Not in this pile: #1558 (Q20). It clashes with main and comes after.

| # | Draft | Question | Head | Commit here | Clash, and what is right |
|---|---|---|---|---|---|
| 1 | #1613 | M232 | `ae2940348` | `102dbb906` | None |
| 2 | #1785 | M234 | `2c3e36194` | `49715ade8` | None |
| 3 | #1695 | M235 | `429525789` | `5fb0fbaa0` | None |
| 4 | #1708 | M237 | `6ea414032` | `69b241ab4` | None |
| 5 | #1735 | M241 | `e62d43e24` | `10a049add` | None |
| 6 | #1781 | M242 | `e79ce57c4` | `1b3af8b92` | None |
| 7 | #1725 | M239 | `fd7ea7321` | `1967db28b` | None |
| 8 | #1853 | M239, second part | `56b3fcd61` | `3d40a7960` | `without_card.rb`, `money_watch_job_test.rb`, spec, handbook: this draft's side, it has all of #1725 |
| 9 | #1718 | Q85 | `3bb5d1e15` | `469ace4b4` | None |
| 10 | #1681 | Q81 | `b674ae751` | `41a0d4246` | None |
| 11 | #1596 | P49 | `0bcc8f0c7` | `6e689c9ac` | None |
| 12 | #1565 | P53 | `29d04d174` | `5e7d6dd81` | None |
| 13 | #1550 | P54 | `3a39ec808` | `d08562596` | `application_mailer.rb`: the one check `to_shut_account?`. `emails.rb`, `routes.rb`: both |
| 14 | #1624 | Q74 | `f0a5c7c62` | `5fe65cbd0` | Handbook, a coach's lost phone: the text of #1681, with this draft's button name in it |
| 15 | #1571 | S107 | `ec9ff4327` | `bb753d1d7` | `application_mailer.rb`: as for #1550 |
| 16 | #1665 | Q78 | `242d03324` | `55d92bc97` | None |
| 17 | #1658 | Q79 | `cbeb89a3e` | `134c33928` | None |
| 18 | #1537 | Q58 | `e682f4f39` | `9975cdab7` | None |
| 19 | #1679 | D79 to D82 | `628cc3d24` | `f5b09080e` | Seven files, all with M235. The list is M235's (every lesson cancelled free), less what is marked. The menu counts until it is marked, not 14 days. The table has "Why" and the button. Handbook and spec: M235's text, with the mark in it |
| 20 | #1729 | Q27, second part | `bba5c52d9` | `2b33d92e0` | `emails.rb`, only its comment: both |
| 21 | #1662 | Q72 | `4becb4552` | `3d0bc02aa` | None |
| 22 | #1730 | Q83 | `333b8d722` | `c09b7404c` | None |
| 23 | #1538 | Q15 | `272c78216` | `5ccd1931a` | None |
| 24 | #1693 | Q72, second part | `fc2229524` | `4649c7842` | Spec, one bullet about the lesson card: this draft's text, it only adds to the end. Stands on #1662, so never before it |
| 25 | #1703 | M236 | `0fc19377d` | `d7b22abfb` | None |
| 26 | #1877 | M247 | `74395400d` | `fd566d1c8` | Spec, two bullets about "Hold and charge no card": the first as in this draft, the second as M239 has it |

#1853 has all of #1725. With a yes to both parts of M239, the shorter way is #1718 first, then #1853: no clash, says their author, and #1725 can be closed. This pile was built with #1725, #1853, #1718.

No two migrations have the same number. All of them ran on an older main as well, in this order, and gave the same tables as the
schema file.

## Wrong together, and what a no changes

`def7e1466` has these lines. Each has a test in `test/services/landing_together_test.rb`; leave a test out with its lines.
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
  took in main (the same code to the letter); the 3,406 related tests ran again, 0 failures. Then #1596 got one sentence in the admin panel; its related tests ran again, 0 failures. RuboCop: 1,924 files, nothing found.
- The whole app suite: 4,198 tests, 0 failures, and `flutter analyze` finds nothing.
- The money simulation (`backend/test/slow/worlds`), on 23 of the drafts, before #1693, #1703 and #1877: `holidays 8801`, `usual 8802`,
  `first_month 8803`, `classes 8804`. Every cent agrees, nothing wrong.
- Earlier piles on older mains: 8,948, 8,970, 8,973 and 8,982 server tests, 0 failures each.

Not checked: the versions with a no, two people pressing in the same moment across drafts, group classes in a stop, a real phone, a real mailbox and
a real refund in Stripe.
