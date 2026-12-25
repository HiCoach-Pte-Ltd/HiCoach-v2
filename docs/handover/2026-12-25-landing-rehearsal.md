# Landing the drafts that wait for Joshua, all at once

Tried on 25 Dec 2026 on the branch `claude/landing-rehearsal-9`: 46 drafts on `main` at `1798b3591`, one commit each
("Rehearsal: #1613 ..."), and three commits with the lines some need only once they are in together. This branch is
never a pull request and never goes into `main` as it is. It is the answer sheet. It replaces `claude/landing-rehearsal-8`.

A draft lands only when Joshua has said yes to its question, and its head is the one below or was read again since.

On 25 Dec, 04:00 UTC, a reader was still looking at the app and web side of #1916 (M257) and #1918 (M258), the last two rows. The server side of #1916 was called safe.
Already in `main`: M242 (#1781), M243 (#1887) and P57 (#1903).

## The steps

1. One draft at a time, in this order. Take main into it only when GitHub says it clashes.
2. At a clash, look at the draft's commit on this branch: `git show <commit>:<file>` has the file as it should be, as long as
   the drafts before it landed in this order. When main has moved since, solve it by hand with that beside you.
3. `docs/decisions-to-check.md` and `docs/roadmap.md` aren't in the commits here. Where a draft changes them, main's text wins.
4. `backend/db/schema.rb`: keep every table and column, and the highest version number at the top.
5. After #1558 put `60df19a9c` on a new branch from main (`git cherry-pick`), as one small pull request. Then #1891 and `7d64b64ce`,
   then #1896 and `8cfe7fa00`, then #1916 and #1918. Land them the same evening: until then the faults under "Wrong together" are in main.
6. Check: `git diff origin/main <that branch>` shows only what came into main since, and those two documents.
7. The page of #1558 (Q20) counts every kind of money that moves. Whatever moves money and comes after it needs a line there (`MoneyMove`).

| # | Draft | Question | Head | Commit here | Clash, and what is right |
|---|---|---|---|---|---|
| 1 | #1613 | M232 | `ae2940348` | `ee4d8303e` | `income_statement.rb`: `counted_when_covered(lesson) \|\| covered_cents(lesson) \|\| by_card(...)`, in this order. `let_go_cents` is asked only of a `Lesson`: a class place has none, and the statement would crash |
| 2 | #1785 | M234 | `a4c5812e4` | `7d34006ca` | None |
| 3 | #1695 | M235 | `2e6987a54` | `a39e1da29` | None |
| 4 | #1708 | M237 | `6ea414032` | `9b9e024cf` | `income_statement.rb`: main's `includes` and `never_paid_cents(earning.subject)`, this draft's `times` and `PACKAGE_SOURCES`. Spec, the statement's details: main's text with this draft's two sentences about a package in it |
| 5 | #1735 | M241 | `e62d43e24` | `d3f4b057c` | None |
| 6 | #1725 | M239 | `fd7ea7321` | `b2c6a7184` | None |
| 7 | #1853 | M239, second part | `56b3fcd61` | `f70150224` | `without_card.rb`, `money_watch_job_test.rb`, spec, handbook: this draft's side, it has all of #1725 |
| 8 | #1718 | Q85 | `3bb5d1e15` | `188c336cc` | None |
| 9 | #1681 | Q81 | `b674ae751` | `373fa0367` | None |
| 10 | #1596 | P49 | `dac309ef9` | `ba00166e1` | None |
| 11 | #1565 | P53 | `0a457f525` | `86b6668b4` | None |
| 12 | #1550 | P54 | `3a39ec808` | `832c9afd2` | `application_mailer.rb`: the one check `to_shut_account?`. `emails.rb`, `routes.rb`: both |
| 13 | #1624 | Q74 | `f0a5c7c62` | `7a7307d87` | Handbook, a coach's lost phone: the text of #1681, with this draft's button name in it |
| 14 | #1571 | S107 | `ec9ff4327` | `853cf4f74` | `application_mailer.rb`: as for #1550 |
| 15 | #1665 | Q78 | `f4c720e62` | `c4983e8d5` | None |
| 16 | #1658 | Q79 | `cbeb89a3e` | `609f2ea67` | None |
| 17 | #1537 | Q58 | `e682f4f39` | `7ce09bd26` | None |
| 18 | #1679 | D79 to D82 | `628cc3d24` | `d6fc633e8` | Seven files, all with M235. The list is M235's (every lesson cancelled free), less what is marked. The menu counts until it is marked, not 14 days. The table has "Why" and the button. Handbook and spec: M235's text, with the mark in it |
| 19 | #1729 | Q27, second part | `e7a03bf84` | `73bb3164a` | `emails.rb`, only its comment: both |
| 20 | #1662 | Q72 | `4becb4552` | `8563a39e6` | None |
| 21 | #1730 | Q83 | `333b8d722` | `1a65f1ec9` | None |
| 22 | #1538 | Q15 | `272c78216` | `ec96d9ebd` | None |
| 23 | #1693 | Q72, second part | `5a4538858` | `76a4abdd0` | Spec, one bullet about the lesson card: this draft's text, it only adds to the end |
| 24 | #1703 | M236 | `0fc19377d` | `113ac8998` | None |
| 25 | #1877 | M247 | `74395400d` | `334f10237` | Spec, two bullets about "Hold and charge no card": the first as in this draft, the second as M239 has it |
| 26 | #1889 | M244, second part | `214cc88c3` | `d5cf197f2` | None |
| 27 | #1890 | M251 | `78ba91e07` | `646169b5a` | Stands on #1853: `without_card.rb` and the spec's "A lesson whose payer has no card": this draft's text. `lesson_page.rb`: both, with `nothing_came?` and its line |
| 28 | #1894 | Q88 | `2a040ec5d` | `9102a2536` | None |
| 29 | #1893 | M255 | `0e1a93893` | `6c00ba737` | `give_back.rb`, `page.rb`: see M232 and M255 below. Spec: M232's line, with this draft's sub-point |
| 30 | #1900 | D95 | `04f641249` | `b3f9c1883` | None |
| 31 | #1901 | Wording 1 | `470f6497f` | `c1e536d7f` | None |
| 32 | #1899 | D89 | `52e96b853` | `4d418af85` | `docs/api/README.md`: both sentences, `promo_refusal` and `first_time` |
| 33 | #1895 | M133, second part | `c18b5479a` | `d7d697a99` | None |
| 34 | #1908 | M133, for a class | `6d5887019` | `777d6434c` | None beyond #1895's own lines |
| 35 | #1902 | Wording 2 | `7d734fae9` | `e794d5d2a` | `package_links/page.rb`: M241's `renews_again`, with `\|\| in_place_line` at the end |
| 36 | #1905 | Q90 | `578fd1f70` | `873f92291` | `lesson.rb`: both scopes. Spec: this draft's bullet first |
| 37 | #1907 | Q82 | `807243cfb` | `b6a56b147` | `application_mailer.rb`: as for #1550. `emails.rb`: both. Spec, point 14 of "A student or parent who leaves": two emails, one as the person closes it (Q82), one when somebody signs in to it (S107) |
| 38 | #1898 | M250 and M245 | `f29d8e4db` | `dca9caff7` | `schema.rb` only |
| 39 | #1914 | M256 | `e155a8d04` | `e2eddc3e4` | None |
| 40 | #1888 | M246 | `621fe96f2` | `87b8ec0d1` | `credits/settle.rb`: M236's lines, asking `Packages::Kept.gone?`. `give_back.rb`: `bought` by credit batch, and `cover_cents`. `schema.rb` |
| 41 | #1892 | M246, second part | `55d34b7bf` | `c22644626` | Stands on #1888: its side |
| 42 | #1558 | Q20 | `d3235af9e` | `cb175b6cb` | `schema.rb` only |
| 43 | #1891 | M240 | `f4da4b645` | `5b79e1831` | `charge_after_all.rb`: `Payments::StillHere.use` between the lesson booked again and `TakenEarly.cover`. `class_charge_after_all.rb`: `label` says both |
| 44 | #1896 | Q87 | `a83dc74c5` | `98ea27240` | `email_codes.rb`: both. `password_reset.rb`, `social_login.rb`: comments, both. Spec: this draft's bullets, in place of P54's sentence about "Forgot password?" |
| 45 | #1916 | M257 | `3ad9e4c7e` | `b5a120e4b` | Its first commit is #1914's. `package_links/page.rb`, `renews_too_line`: this draft's list, with M241's `renews_again` in it and Wording 2's `\|\| in_place_line` after it. `package_links_controller.rb`, `package_link_screen.rb`, `docs/api/README.md`: M241's `auto_renew_starts_on?`, and this draft's additions |
| 46 | #1918 | M258 | `d93f08b35` | `061d3f53b` | `package_links_controller.rb`: M241's two lines, and this draft's `ask_another?` |

These need the one before them: #1693 needs #1662. #1890 needs #1853. #1908 needs #1895. #1892 needs #1888. #1916 needs #1914, and #1918 needs #1916. #1853 has all of #1725: with a yes to both
parts of M239, the shorter way is #1718 first, then #1853, says their author, and #1725 can be closed.
Once such a pair's first half is squashed into main, the second clashes with its own older lines: its side is right there.

No two migrations have the same number, and none has that of #1781. The database builds from nothing, and every migration has run.

## Wrong together, and what a no changes

Each has a test, in `test/services/landing_together_test.rb` unless another is named. Leave a test out with its lines.
The versions with a no were read, not run: run the tests of the files you touch.

| Pair | Fault | Where the lines are | When he says no to one |
|---|---|---|---|
| Q85 and M239, second part | A week the payer never agreed to, cancelled late in a stop, was charged to a card saved afterwards | `60df19a9c`: only two tests, #1853 repaired it itself | Nothing to change. Leave out the two tests without #1853 |
| M235 and D79 | Staff decide that a no-show lesson went ahead after all: with a mark, they must read how much was given back and that nobody pays. "Given back" pressed after that decision said nothing useful | `60df19a9c`: `charge_after_all.rb`, `lesson_money.rb`, `Lesson#old_app_given_back`, `old_app_refunds_controller.rb`, the Unpaid page's words, handbook, spec | No to D79: leave all of it out, there is no mark. No to M235: keep it, for the lesson whose coach didn't come; its text about a holiday goes, with the test about one |
| M235 and D79 | A test expected the menu to stop counting after 14 days | `60df19a9c`: `unpaid_lessons_test.rb` | No to D79: leave it out |
| P49 and P54 | A code typed before staff changed the email still moved the account. The account couldn't get its first email back. The old sign-in was told part of an email that staff had changed since | `60df19a9c`: `AccountJoin.email_changed` and `into`, `admin/email_changes.rb`, spec | No to P49: leave all of it out, there is no `AccountJoin`. No to P54: leave out `admin/email_changes.rb`; the rest stays only if Q87 is in |
| P49 and Q87 | The same when a parent takes a login over with their own email: a takeover ends an open joining, and a finished one no longer tells the old sign-in how the account opens | `8cfe7fa00`: one line in `identity/parent_takes_over.rb`, spec, `landing_together_locks_test.rb` for two people at once | No to either: leave `8cfe7fa00` out, but for the test of the next row |
| P54 and Q87 | None. When staff change the email first, and a parent takes the login over in that moment, the parent is refused and told, and staff's email stays. Their tests pass together. The parent first and staff second wasn't tried at once | Clashes only, in #1896's commit. One test in `landing_together_locks_test.rb` | No to P54: #1896 no longer clashes with it, and that test goes |
| P54 and S107 | The address an open account was moved away from was told that it is closed | `60df19a9c`: `identity/closed_sign_in.rb` | No to either: leave it out. Without P54 it would fail, as there is no `EmailChange` |
| P49, P54, S107 and Q82 | Several names for the same check, so an email to a closed account's address could be stopped | `to_shut_account?` in `application_mailer.rb`; `false` in `account_mailer.rb`, `closed_mailer.rb` and `account_closed_mailer.rb` | With #1596 (P49): this name in each that is in. Without #1596: S107's and Q82's own `stop_for_a_shut_account` is the same in both and right; P54 then takes that name too |
| P49 and S107 | A test failed when it ran first | `60df19a9c`: `closed_sign_in_test.rb` | Keep it with S107 |
| M232 and Q20 | HiCoach pays a coach S$76.12 in December for an S$80 lesson the student owes. In January staff let S$40 go. The bookkeeper's page then changed December, and its parts differed by S$38.56 | `60df19a9c`: `month_figures.rb`, a test in `money_test.rb` | No to either: leave both out. With M232 yes and Q20 no, keep the test's lines about the yearly statement |
| M240 and Q20 | A refund is turned down in December, and its S$80 pays the lesson in January. December then showed S$80 that HiCoach never bore | `7d64b64ce`: `month_figures.rb`, a test in `money_test.rb` | No to either: leave `7d64b64ce` out |
| M232 and M255 | Staff would read the coach's S$38.56 twice | In #1893's commit: `cover_for_coach` in `disagreements/page.rb` also asks `part_let_go?`, and `Amounts` has both `still_owed_cents` and `cover_cents` | No to M232: take #1893 as its author has it. No to M255: nothing to change |
| M236 and M246 | A lesson that is on again would take credit that is going back as money | In #1888's commit: `Packages::Kept.gone?` in both places of `credits/settle.rb` | No to M236: take #1888 as its author has it. No to M246: nothing to change |
| M240 and M244, second part | One button has two things to say: the time played before the weather, and the money already taken | In #1891's commit: `label` in `disagreements/class_charge_after_all.rb` says both | No to either: the other's own label |

## Tests

On 25 Dec 2026, 02:40 to 04:20 UTC:

- The whole server suite on this pile: 9,262 tests, 0 failures, before #1918 was added. With it: the 1,608 server tests that buy or name a package, and the app's student tests, 0 failures. RuboCop on every Ruby file the pile changes: nothing found.
- For Q20: 3,564 of those tests, about money, are each followed by a check of the page (do its parts agree, is a line missing). None is different
  from the earlier piles, and no new one is odd. 13 count a missing line, for a payment that the test writes by hand.
  The second person's price when the coach chooses (M242, #1781) has its own test there now, and adds up.
- The whole app suite: 4,228 tests, 0 failures, and `flutter analyze` finds nothing.
- The money simulation (`backend/test/slow/worlds`) on the pile without #1916 and #1918, and without the last commits of #1896: `usual 8841`, `holidays 8843` and
  `failing_database 8842`. Every cent agrees. In these three nobody met a lesson taught with no card (M239), a dispute paid first from what HiCoach still held (M250), or M246's hour given back by a
  decision; whether M240 was met isn't counted. Those are shown by their tests only.
- 190 migrations ran on an empty database and gave the same tables as the schema file.
- Earlier piles on older mains: 9,049, 9,007, 8,998, 8,948, 8,970, 8,973 and 8,982 server tests, 0 failures each.

Not checked: the versions with a no, two people pressing in the same moment across drafts other than Q87 with P49 and P54, group classes in a stop, a real phone,
a real mailbox, a real refund, and a click through the pages of the whole pile.
