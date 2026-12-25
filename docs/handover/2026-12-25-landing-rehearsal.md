# Landing the drafts that wait for Joshua, all at once

Tried on 25 Dec 2026 on the branch `claude/landing-rehearsal-12`: 40 drafts on `main` at `10367f6d3`, one commit each
("Rehearsal: #1613 ..."), and two commits with the lines some need only once they are in together. This branch is
never a pull request and never goes into `main` as it is. It is the answer sheet. It replaces `claude/landing-rehearsal-11`.

A draft lands only when Joshua has said yes to its question, and its head is the one below or was read again since.

Session 7 has read the new heads of #1613, #1596 and #1898 and calls them safe. #1665, #1729, #1693 and #1695 only took main in since they were read.
Sessions 12 and 13 have read #1938: safe. Session 12, which wrote neither, has also read the last commit of #1901 (the line for one lesson held now and one later) and of #1558 (the height of a button): safe. The rest of the two was read before.
In `main` since the last list, with Joshua's yes: M256 (#1914), M257 (#1916), M258 (#1918), Q87 (#1896), Q88 (#1894), M133 (#1895, #1908).
Two answers have a condition: Q20 (#1558) waits until his bookkeeper has seen the page, and P54 (#1550) for the proof he asked for and three open details.

## The steps

1. One draft at a time, in this order. Take main into it only when GitHub says it clashes.
2. At a clash, look at the draft's commit on this branch: `git show <commit>:<file>` has the file as it should be, as long as
   the drafts before it landed in this order. When main has moved since, solve it by hand with that beside you.
3. `docs/decisions-to-check.md` and `docs/roadmap.md` aren't in the commits here. Where a draft changes them, main's text wins.
4. `backend/db/schema.rb`: keep every table and column, and the highest version number at the top.
5. After #1558 put `e2bbc16ae` on a new branch from main (`git cherry-pick`), as one small pull request. Then #1891 and `8fdd3068f`,
   then #1735 and #1902. Land them the same evening: until then the faults under "Wrong together" are in main.
6. Check: `git diff origin/main <that branch>` shows only what came into main since, and those two documents.
7. Some of these can't be gone back from once somebody has used them: an older version reads their data wrongly. When all have landed, change
   `docs/deploy/bad-days.md` in one small pull request: "The oldest version that may be started again" is the last of the commits below that landed, with a line for each. Session 7 tried each
   one's data with an older version on 25 Dec:
   - before #1613, a student pays for the part of a lesson that staff had let go: "Pay now" takes S$80 where S$40 is owed;
   - before #1888 and #1892, an hour whose money went back to the card pays for the lesson once more if it is put on again;
   - before #1891, a refund that wasn't sent after all counts as sent: HiCoach bears what the bank takes, and the student reads that the money is going back;
   - before #1898, a refund for a bank's enquiry comes off the coach, although HiCoach still held that money;
   - before #1681, the wait after a coach's bank account changed is gone: the payout goes to the new account a Sunday early;
   - before #1695, a student who read "HiCoach gives the money back" is off staff's list for Stripe, so nobody sends it, and a lesson that is on again after a holiday is charged nothing. Copy staff's list first;
   - before #1877, a student who read "until 10 pm" can lose the lesson at the next run. Nothing is charged. Only while an approval is open after a stop of the cards;
   - before #1708, a dispute that ends meanwhile leaves HiCoach's fee wrong on the coach's yearly statement, also after coming forward again.

   One may go back past these (tried, but for the last two): #1785, #1703, #1725, #1853, #1890, #1893, #1889, #1596, and #1558, where money of that time can count in a later month on the Month page; #1735 and #1905 (read only).
   Today's rules are then back for as long as the older version runs. The other drafts weren't tried for this.
8. The page of #1558 (Q20) counts every kind of money that moves. Whatever moves money and comes after it needs a line there (`MoneyMove`).
   Known limit, left as it is (the lead, 25 Dec): a dispute that HiCoach first hears of once it is won is on neither month, and nothing says so. Wallets and the total are right.
   To do it later: the morning comparison (`CompareBooks`) names a line that the page hasn't counted. When #1558 is opened again for another reason, it gets a `shortcut:` comment.

| # | Draft | Question | Head | Commit here | Clash, and what is right |
|---|---|---|---|---|---|
| 1 | #1613 | M232 | `0105e52af` | `d221a3343` | None: main is joined in it |
| 2 | #1785 | M234 | `a4c5812e4` | `b19656eff` | None |
| 3 | #1695 | M235 | `2e6987a54` | `67f2dfaf4` | None |
| 4 | #1708 | M237 | `6ea414032` | `4b13eb7ad` | `income_statement.rb`: main's `includes` and `never_paid_cents(earning.subject)`, this draft's `times` and `PACKAGE_SOURCES`. Spec, the statement's details: main's text with this draft's two sentences about a package in it |
| 5 | #1725 | M239 | `fd7ea7321` | `854968c0b` | Spec, the line about HiCoach's staff and up to 10 people: main's (#1939), the lines beside it this draft's |
| 6 | #1853 | M239, second part | `56b3fcd61` | `97878523c` | `without_card.rb`, `money_watch_job_test.rb`, spec, handbook: this draft's side, it has all of #1725. Spec, the line about HiCoach's staff and up to 10 people: main's (#1939), the lines beside it this draft's |
| 7 | #1718 | Q85 | `3bb5d1e15` | `73294aec2` | Main since #1934: `docs/api/README.md`, `hicoach_closed`: "saves a card (unless something booked still waits for one) or makes an account, and with the cards stopped anything that pays" |
| 8 | #1681 | Q81 | `b674ae751` | `f2d5c6363` | `staff_work.rb`: `to_approve` before main's comment about the three numbers in the menu, and `payouts, unpaid = to_approve(now), unpaid_count`. `test/support/staff_totals.rb`: main's "Nothing to send" and this draft's `to_send - waiting` |
| 9 | #1596 | P49 | `7c3ada801` | `a3e4672eb` | None: main is joined in it, and the lines it needs with Q87 |
| 10 | #1565 | P53 | `0a457f525` | `0fb226fb5` | None |
| 11 | #1550 | P54 | `3a39ec808` | `6f630196b` | `application_mailer.rb`: the one check `to_shut_account?`. `emails.rb`, `routes.rb`: both. `password_reset.rb`, `social_login.rb`: one comment that names both, staff and a parent. Spec, the students under 18: main's bullets (Q87), without this draft's sentence about "Forgot password?" |
| 12 | #1624 | Q74 | `f0a5c7c62` | `c739506d2` | Handbook, a coach's lost phone: the text of #1681, with this draft's button name in it |
| 13 | #1571 | S107 | `ec9ff4327` | `b51469d72` | `application_mailer.rb`: as for #1550 |
| 14 | #1665 | Q78 | `f4c720e62` | `0f8ff7221` | Handbook, what only an approver may do: main's "or a left-over payment" and this draft's "close a day" |
| 15 | #1658 | Q79 | `cbeb89a3e` | `cd13692d5` | None |
| 16 | #1537 | Q58 | `e682f4f39` | `85f49dc93` | None |
| 17 | #1679 | D79 to D82 | `628cc3d24` | `f39248bd3` | Seven files, all with M235. The list is M235's (every lesson cancelled free), less what is marked. The menu counts until it is marked, not 14 days. The table has "Why" and the button. Handbook and spec: M235's text, with the mark in it. Handbook, what stays in the menu's number: main's sentence with "an enquiry you accepted once its refund is recorded", and two kinds, not three |
| 18 | #1729 | Q27, second part | `e7a03bf84` | `a98a45a75` | `emails.rb`, only its comment: both |
| 19 | #1662 | Q72 | `4becb4552` | `e1f9ee12e` | None |
| 20 | #1730 | Q83 | `333b8d722` | `c617b15a1` | None |
| 21 | #1538 | Q15 | `272c78216` | `55e38dcae` | None |
| 22 | #1693 | Q72, second part | `5a4538858` | `3d31db2ea` | Spec, one bullet about the lesson card: this draft's text, it only adds to the end |
| 23 | #1703 | M236 | `0fc19377d` | `d3051aad4` | None |
| 24 | #1877 | M247 | `74395400d` | `9f6ea7c19` | Spec, two bullets about "Hold and charge no card": the first as in this draft, the second as M239 has it |
| 25 | #1889 | M244, second part | `214cc88c3` | `01222f70c` | None |
| 26 | #1890 | M251 | `78ba91e07` | `e4d82a9e9` | Stands on #1853: `without_card.rb` and the spec's "A lesson whose payer has no card": this draft's text. `lesson_page.rb`: both, with `nothing_came?` and its line. Spec, the line about HiCoach's staff and up to 10 people: main's (#1939), the lines beside it this draft's |
| 27 | #1893 | M255 | `0e1a93893` | `d0e606e99` | `give_back.rb`, `page.rb`: see M232 and M255 below. `money_test.rb`: both lines about what the coach reads. Spec: M232's line, with this draft's sub-point |
| 28 | #1900 | D95 | `04f641249` | `e154d89a7` | None |
| 29 | #1901 | Wording 1 | `22b76cb31` | `f54d0e1bf` | None |
| 30 | #1899 | D89 | `52e96b853` | `ee5b01aba` | `docs/api/README.md`: both sentences, `promo_refusal` and `first_time` |
| 31 | #1905 | Q90 | `578fd1f70` | `8184de263` | `lesson.rb`: both scopes. Spec: this draft's bullet first |
| 32 | #1907 | Q82 | `807243cfb` | `612e537c3` | `application_mailer.rb`: as for #1550. `emails.rb`: both. Spec, point 14 of "A student or parent who leaves": two emails, one as the person closes it (Q82), one when somebody signs in to it (S107) |
| 33 | #1898 | M250 and M245 | `46fba56f1` | `74cf54890` | None: main is joined in it. Then step 7 |
| 34 | #1888 | M246 | `621fe96f2` | `402e74e19` | `credits/settle.rb`: M236's lines, asking `Packages::Kept.gone?`. `give_back.rb`: `bought` by credit batch, and `cover_cents`. `schema.rb` |
| 35 | #1892 | M246, second part | `55d34b7bf` | `eac0593c5` | Stands on #1888: its side |
| 36 | #1558 | Q20 | `190a2c199` | `6408019f1` | `schema.rb`. Handbook, what only an approver may do: main's four lines and this draft's |
| 37 | #1891 | M240 | `f4da4b645` | `1bac3b37e` | `charge_after_all.rb`: `Payments::StillHere.use` between the lesson booked again and `TakenEarly.cover`. `class_charge_after_all.rb`: `label` says both. `taken_early.rb`: main's `gone_cents`, which now does this draft's fresh reading of what is left over |
| 38 | #1735 | M241 | `e62d43e24` | `1febeec42` | `package_links/page.rb`: main's `renews_too_line(asking:)` with this draft's `renews_again` in it. `package_links_controller.rb`: this draft's two lines about the tick, and main's `@asking`, `@have` and `@latest`. `package_link_screen.rb`, `docs/api/README.md`: `auto_renew_starts_on?` beside main's additions |
| 39 | #1902 | Wording 2 | `7d734fae9` | `5998f9537` | `package_links/page.rb`: `\|\| in_place_line` at the end of `renews_too_line`, and `still_to_renew` in `already_have_line`. `renewal_paid_once_test.rb`: main's sentence "You bought this package at 8:45 am, ..." stands before this draft's |
| 40 | #1938 | Q93 | `fdaa0b480` | `c64ac84fa` | None |

These need the one before them: #1693 needs #1662. #1890 needs #1853. #1892 needs #1888. #1853 has all of #1725: with a yes to both
parts of M239, the shorter way is #1718 first, then #1853, says their author, and #1725 can be closed.
Once such a pair's first half is squashed into main, the second clashes with its own older lines: its side is right there.

No two migrations have the same number, and none has that of #1781. The database builds from nothing, and every migration has run.

## Wrong together, and what a no changes

Each has a test, in `test/services/landing_together_test.rb` unless another is named. Leave a test out with its lines.
Session 7 ran the versions without M232, M255, M236, M246, M240 and Q20 on claude/landing-rehearsal-9 (about 1,950 tests each, and random cases): each is right as below. The others were read, not run: run the tests of the files you touch.

| Pair | Fault | Where the lines are | When he says no to one |
|---|---|---|---|
| Q85 and M239, second part | A week the payer never agreed to, cancelled late in a stop, was charged to a card saved afterwards | `e2bbc16ae`: only two tests, #1853 repaired it itself | Nothing to change. Leave out the two tests without #1853 |
| M235 and D79 | Staff decide that a no-show lesson went ahead after all: with a mark, they must read how much was given back and that nobody pays. "Given back" pressed after that decision said nothing useful | `e2bbc16ae`: `charge_after_all.rb`, `lesson_money.rb`, `Lesson#old_app_given_back`, `old_app_refunds_controller.rb`, the Unpaid page's words, handbook, spec | No to D79: leave all of it out, there is no mark. No to M235: keep it, for the lesson whose coach didn't come; its text about a holiday goes, with the test about one |
| M235 and D79 | A test expected the menu to stop counting after 14 days | `e2bbc16ae`: `unpaid_lessons_test.rb` | No to D79: leave it out |
| P49 and P54 | A code typed before staff changed the email still moved the account. The account couldn't get its first email back. The old sign-in was told part of an email that staff had changed since | `e2bbc16ae`: `admin/email_changes.rb`, spec, a comment in `account_join.rb` | No to either: leave it out |
| P49 and Q87 | Repaired in #1596 itself: a parent's takeover ends an open joining, and the parent can use the email of the account that was joined | #1596, with `parent_takes_joined_account_test.rb` and its `_locks_test.rb` | No to P49: nothing to change |
| P54 and Q87 | None. When staff change the email first, and a parent takes the login over in that moment, the parent is refused and told, and staff's email stays. Their tests pass together. The parent first and staff second wasn't tried at once | Clashes only, in #1550's commit. One test in `landing_together_locks_test.rb`, in `e2bbc16ae` | No to P54: that test goes. It also needs P49: without it, leave it out |
| P54 and S107 | The address an open account was moved away from was told that it is closed | `e2bbc16ae`: `identity/closed_sign_in.rb` | No to either: leave it out. Without P54 it would fail, as there is no `EmailChange` |
| P49, P54, S107 and Q82 | Several names for the same check, so an email to a closed account's address could be stopped | `to_shut_account?` in `application_mailer.rb`; `false` in `account_mailer.rb`, `closed_mailer.rb` and `account_closed_mailer.rb` | With #1596 (P49): this name in each that is in. Without #1596: S107's and Q82's own `stop_for_a_shut_account` is the same in both and right; P54 then takes that name too |
| P49 and S107 | A test failed when it ran first | `e2bbc16ae`: `closed_sign_in_test.rb` | Keep it with S107 |
| P49, P54, D79 and Q20 | Main's Staff page names all that only approvers may do (#1937), and each of these four adds one more | `e2bbc16ae`: `admin/staff/index.html.erb`, `staff_test.rb`, handbook | Leave out the words of the one with the no, in all three |
| M232 and Q20 | HiCoach pays a coach S$76.12 in December for an S$80 lesson the student owes. In January staff let S$40 go. The bookkeeper's page then changed December, and its parts differed by S$38.56 | `e2bbc16ae`: `month_figures.rb`, a test in `money_test.rb` | No to either: leave both out. With M232 yes and Q20 no, keep the test's lines about the yearly statement |
| M240 and Q20 | A refund is turned down in December, and its S$80 pays the lesson in January. December then showed S$80 that HiCoach never bore | `8fdd3068f`: `month_figures.rb`, a test in `money_test.rb` | No to either: leave `8fdd3068f` out |
| M232 and M255 | Staff would read the coach's S$38.56 twice | In #1893's commit: `cover_for_coach` in `disagreements/page.rb` also asks `part_let_go?`, and `Amounts` has both `still_owed_cents` and `cover_cents` | No to M232: take #1893 as its author has it, and see that its `cover_note` keeps its own line `back = amounts(length)`, which a clash can drop. No to M255: nothing to change |
| M236 and M246 | A lesson that is on again would take credit that is going back as money | In #1888's commit: `Packages::Kept.gone?` in both places of `credits/settle.rb` | No to M236: take #1888 as its author has it. No to M246: nothing to change |
| M240 and M244, second part | One button has two things to say: the time played before the weather, and the money already taken | In #1891's commit: `label` in `disagreements/class_charge_after_all.rb` says both | No to either: the other's own label |

## Tests

On 25 Dec 2026, 05:30 to 09:05 UTC:

- The whole server suite on this pile: 9,301 tests, 0 failures.
- #1943 and #1944 (staff and students read first when a new time is too soon for the card) are safe, wait for Joshua's word and aren't in this pile. At `4c2cff35b` and `cb57575f1` neither clashes with it. With #1944, which has #1943 in it: 1,579 tests, 0 failures.
- For Q20: 3,577 of those tests, about money, are each followed by a check of the page (do its parts agree, is a line missing). None is different from the earlier piles.
- The whole app suite: 4,229 tests, 0 failures, and `flutter analyze` finds nothing. That was before #1934 to #1946, which change nothing in the app.
- The money simulation (`backend/test/slow/worlds`), every cent agrees: `usual 8851` and `landing 8854` before #1934 and #1935; `holidays 8853`, `failing_database 8852` and `8862`, and `landing_classes 8864` with them. On this pile, #1938 and main's #1942 and #1945 in it: `landing 8872` (583 lessons, 286 payments, S$70,235.41) and `landing_classes 8871` (657 lessons, 736 classes, 466 payments, S$71,942.24).
  The `landing` worlds are session 6's, made for these drafts: lessons with no card in a stop, disputes paid first from what HiCoach still held, hours that came back given back as money, money taken early sent back or used after all.
- Two of these worlds had a complaint in a first run. `holidays 8853`: a false alarm of the simulation's own check, corrected by session 6 (`13f5b64567`). `failing_database 8852`: the known limit of #1558 in step 8.
  Both ran again without one, but took another course, so neither case came up a second time.
- Session 6 ran `landing 26` for 35 days on claude/landing-rehearsal-9: 812 lessons, 365 payments, S$82,472.84, equal to the cent.
- 190 migrations ran on an empty database and gave the same tables as the schema file.
- Two sessions clicked through claude/landing-rehearsal-9 (`07348e47f`): students and parents, and staff and coaches. Nothing was broken by a draft or by two that meet.
- Not checked: a real phone, real Airwallex, a real mailbox.
