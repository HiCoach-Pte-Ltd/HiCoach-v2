# The drafts without money, joined one after another (lane 9)

Local branch `rehearsal/s9-no-money` in `.claude/worktrees/swarm-9`, never pushed. Each join is one commit
"rehearse #N ...". `git show --remerge-diff <commit>` shows what was settled by hand. "What no conflict showed" is in
the commits with that name (parts 1 to 6).
The base was main c8d7ca90d (with #1374), then main d85d2b9be, then main 5418f9897, then the newest one named under
"Runs" (3e6d1bc0d, with #1415).
Left out: website #1354 and #1362, #670, #830, #1334 and #1505, the money drafts, and those that wait for the one yes.
`docs/decisions-to-check.md` and `docs/roadmap.md`: main's own text was kept each time. `schema.rb`: the newest
version line and every table. Neither is counted as "by hand". Other `docs/` files that a merge by lines or words
settled by itself are "docs only".

## Each one, in the order they went in

| # | Head | How | Files that clashed, and how they were joined |
|---|---|---|---|
| 1048 | 139574ec2 | clean | |
| 959 | ad224673d | by hand | `web/shared/_sign_in.html.erb`: main's error line with `break_addresses`, then the draft's tick. `router.dart`: both imports |
| 1063 | 1d8ec51fe | by hand | `api/README.md`: main's rows, plus the draft's sentence about words |
| 964 | 7d8a37679 | by hand | 11 files. `api/v1/base_controller.rb` and `sessions_test.rb`: both keys. `web/base_controller.rb`: main's `ask_first`, `parent_needed` first. `security_event.rb`: both ways. `password_reset.rb`: main's `check_new!`, the draft's `check!` goes, and `parent_takes_over.rb` calls `check_new!`. `routes.rb`, `router.dart`, `fake_api.dart`: both. `session_controller.dart`: `saveName` and `takeOverAsParent` |
| 1201 | 0e717392b | by hand | `password_reset.rb`: `private_class_method :resettable?` alone (`tell` and `cut_live` are called by main and #964) |
| 1130 | d7bcc68db | by hand | `push/words/money.rb`: the draft's method before main's comment, and main's comment |
| 1173 | 52a1fcc93 | by hand | `password_reset.rb`: `resettable?` and `name: user.name` |
| 1066 | 48dcc0a1b | by hand | `blocked_words_test.rb`: both |
| 1148 | bafffa4c0 | by hand | `web/base_controller.rb`: main's visitor and `refuse_while_closed`. `v1_import.rake`: keep the pause over `Emptying.empty!`. `cutover.md` in 4 places. `staff-handbook.md`: both rows |
| 1270 | 280ee3c6f | by hand | `identity/access.rb`: both wrote `end_sign_ins!`, keep the draft's with `**also`. `api/v1/base_controller.rb`: the draft's `why_ended` and texts (its new head knows main's "Change password"), plus #1148's and #964's lines. `session_controller.dart`: comment |
| 993 | 0eb964fb2 | docs only | |
| 1165 | d3130facc | by hand | 11 files. The lists of kinds: main's plus `child_lesson_changed`. `edit_details.rb`: main's `by_hicoach:`; `tell_other_parents` returns when it is set. `change_lesson.rb`: main's data and the draft's people. `close.rb`, `join.rb`, `holidays/set.rb`, `holidays/change.rb`, `cancel_by_student.rb`, `switched_off.rb`: main's lines, then the draft's `OtherParents` call |
| 1027 | 51673e7a2 | by hand | `account_switches.rb`: `approver_line` first, then main's lines with `field: :reason` |
| 1151 | 7dec7f6f6 | by hand | `web/home/account.html.erb`: "Your name", WhatsApp, "Change password" |
| 1045 | 3bf609616 | by hand | `lesson_links_test.rb`: both |
| 1216 | e1266c776 | by hand | `lesson_link_pages_test.rb`: both |
| 1053 | 2fa859b0f | docs only | |
| 1041 | 39c9098df | clean | |
| 1036 | 4da054e98 | by hand | `admin/coaches` and `admin/students`, index and show: the draft's addresses in main's `open_tab(...)` and `cut_short(...)`. `admin/base_controller.rb`: `list_as_left` goes, main's `out_of_reach` stays |
| 1065 | c7bfbbaee | by hand | `emails/cancelled.rb`: dates back on and main's `classes`. `web/emails/show.html.erb`: one sentence |
| 1067 | e1f9209c6 | by hand | The same two files. `cancelled_test.rb`: main's part about a week stays in the first test, "too few" goes to the draft's |
| 1139 | 1d428b269 | by hand | The same two files, and `emails.rb` |
| 1391 | ea36970c8 | clean | |
| 1337 | e99baf2df | by hand | `close_account.rb`: main's `deleted_line` names the WhatsApp number and the Google or Apple sign-in only when the login has one. Three `close_account_test.rb` follow |
| 1336 | 5cb077020 | by hand | `_account_switch.html.erb`: "Google or Apple sign-in" from #1337 in the draft's two sentences |
| 1392 | 09b9c5d66 | by hand | `web/home/account.html.erb`: "Payments" after the card, "Your name" from #1151 |
| 1537 | 07bcd7390 | clean | |
| 1527 | 8c644a093 | by hand | `notification.rb` and its test: `calendar_quiet` and #1130's `credit_ends_soon` |
| 1528 | 68a9f10f7 | clean | |
| 1530 | 5ade0610c | clean | |
| 1529 | 18f87bc5f | clean | (it clashes with the money drafts in `card_grace.rb`, not here) |
| 1540 | a99aa24b0 | clean | |
| 1538 | a224727cc | clean | |
| 1544 | 12e564f13 | docs only | |
| 1550 | 9e15e0e0f | by hand | `admin/coaches/show` and `admin/students/show`: the email card after #1151's name card |
| 1554 | abc539275 | by hand | `close_account.rb`, three `close_account_test.rb` and four examples: #1337's line about what is deleted, then the draft's two lines. `password_reset.rb`: `Access.by_email` with #1201's `resettable?` and #1173's name |
| 1559 | adc7d4824 | by hand | `emails.rb`: comment. Session 3 may still change this draft |
| 1565 | 68cfbb053 | by hand | `routes.rb`: both. `children.rb`: the draft's (its new head has main's lock). `children_page.rb`: main's `editable` and the draft's `kept_line` |
| 1568 | d1edc4570 | by hand | `emails.rb`: comment |
| 1558 | b5bb667cc | by hand | `layouts/admin.html.erb`: "Close HiCoach", then "Month". `staff-handbook.md`: both rows |
| 1571 | b9ea8d632 | by hand | `application_mailer.rb`: a method that can be left out, with #1554's rule inside. `password_reset.rb`: comment |
| 1575 | edbf450af | by hand | `emails.rb`, `emails/cancelled.rb`: `KINDS`, `COACH_KINDS` and `CLASS_REASONS` all together |
| 1585 | 8ca8bee3a | by hand | `emails.rb`, `emails/cancelled.rb` (`Answered::KINDS` and `Moved::KINDS`, each asked about its own kinds), `web/emails/show.html.erb` |
| 1588 | cce59d9cf | clean | |
| 1590 | a23c6c3f7 | by hand | `apple_calendar_widgets.dart`: the draft's red outline button, with the text in the middle |
| 1595 | 190cbe123 | docs only | `data-retention.md`: one list with #1337's |
| 1596 | b295e9edc | by hand | `application_mailer.rb`: #1571's method asks the draft's `to_shut_account?`. `retention.rb`: the draft's `AccountJoin` and #1530's page visits. `_account_switch.html.erb`, `routes.rb`: both |

## They join, and break each other (each is repaired on the branch, "what no conflict showed")

| Pair | What breaks | Repair; whichever goes in second carries it |
|---|---|---|
| #1554 (Q54) and #1571 (S107) | Somebody who closed and started again types one wrong password and is emailed "Your HiCoach account is closed" | `closed_sign_in.rb`: return when `Access.by_email(email)` finds an open account; else the account closed last |
| #1554 and #1596 (P49) | `Admin::OldAccounts.start!` can find the closed account instead of the open one with that email. And "makes no third account" is no longer so: the old Google sign-in starts a new account after the tick | `Access.by_email` in `old_accounts.rb`; the test expects `AdultNeeded` with #959. The sentence is for the owner |
| #1554 and #1550 (P54) | Staff can't move an account to an email that only a closed account has | `email_changes.rb`: ask only the accounts that aren't closed |
| #1554 and #1337 (P1) | Test "still told it is closed", and the place of a line in another test (`close_account_test.rb`) | New words and expectation in the first, `last(4)` in the second |
| #959 (Q17) and #1554, #1550, #1596 | 8 tests make a new account by Google without the tick, and get "adult_needed" | `adult: true` in `sessions_test`, `closed_accounts_test`, `account_closure_test` (web, coach, student), `email_changes_test`, `old_accounts_test` |
| #1173 (P34) and #1550, #1568, #1571, #1596 | Four new emails greet by `@name`; somebody without a name is greeted "Hi the student," | `@hi = Copy.hi(name)` in `account_mailer`, `bank_account_mailer`, `closed_mailer`, `old_account_mailer`, and `<%= @hi %>,` in their views |
| #1148 (Q29) and main, #964, #1151, #1270, #1596 | `paused_test.rb` wants every address decided | `STAYS`: `api/v1/me` parent, `api/v1/passwords` create, `api/v1/sessions` destroy_all, `web/accounts` parent, `web/old_accounts` create and finish, `web/passwords` update, `web/sign_outs` create |
| #964 (Q16), #1201 (Q37) and main | `PasswordReset.tell` made private: "Change password" then crashes, in the app and on hicoach.app | Only `:resettable?` is private: `cut_live` is called by `ParentTakesOver` (#964) |
| #1151 (P23) and main | The Name card says "tell them in WhatsApp" also about somebody without a number | `tell_them(user)` in `_name.html.erb`; `account_switches_test.rb` counts 6 |
| #1585 (Q67) and #1065, #1067, #1139 | One sentence on "Reminder emails are off" says them all, and #1585's test reads the old one | the sentence and `email_pages_test.rb` |
| #1337 (P1) and main | Main names only what the login has; the draft names everything | `deleted_line(spoken, to_be_paid)` |

| #1036 (P21) and main's #1570 | `out_of_reach_test.rb` reads the list's address on "← Lessons", and #1036 takes it out of the address | The test follows the link instead. **Repaired in #1036 since** |
| #1139 (Q27) and main | `urgent_after_push_test.rb` takes "booking_accepted" as a kind that isn't emailed, and #1139 emails it | Another kind. **Repaired in #1139 since** |
| #1270 (P37) and main's #1112 | Settings is longer than the page `small_phone_test.dart` allows (9,079 of 9,000), so the last button is cut | `_tall = Size(320, 10000)` |
| #1270 (P37) and #964 (Q16), each with main | Two app tests: a red filled button that main no longer has, and an old sentence for an answer the app can't read | **Repaired in both since** |

**Looked up again at 02:44 UTC on 24 Dec:** 34 of the 46 open drafts have a newer head than the one joined here, and #1048 is in main. Repaired
by their owners since: #1550 with #1554, #1151 with main, #1036, #1139. What is still open is in `swarm/s16/ORDER-others.md`.

## Answers that don't fit, for a person to decide (nothing changed)

- **#1336 (P40) with #1554 (Q54).** An account staff switched off is closed after 3 years, and a closed account's
  email may start again. So somebody HiCoach removed can sign up again after 3 years, with the same email. Run on the
  branch: before, "This account has been switched off"; after 3 years, a new account.
- **#1571 (S107) and main.** Main now says on "Enter the code": "Closed your account? No code is sent, because it can't
  be opened again.", and the spec says that a closed account "is sent nothing either". #1571 sends it an email, and
  #1554 lets the person start again. Both sentences need a look when these two get a yes.
- **#1571's email and #1554.** The email says that nobody can sign in to the closed account. It doesn't say that they can start
  a new one.
- **#1585 (Q67) with #1165 (Q28).** When staff move a lesson of a child, the other parent gets the notice too, and so
  now the email (run on the branch: the email went to the other parent). #1165 says that other parents are never emailed.
- **#1063 (Q18) and main.** The word filter doesn't read the "Court or meeting point", which the other side reads.

## Checked, and fine

- No migration number twice among these. #1554 and the money draft #1561 have the same one (known: #1561 changes).
- `recurring.yml`: `staff_work` (8:39 am) and `tell_quiet_iphones` (10:23 am) have a minute of their own.
- #1559, #1527 and main's "Timed work" don't touch each other.

## Runs

All on the 47 drafts with main 3e6d1bc0d (which has #1374 and #1415), on 24 Dec. Main has moved more than 60 commits since, and those are not in.

- **The whole server suite**, once, 00:39 to 02:36 UTC, on 354e59554: 7,508 tests, 44 of them red.
  - 11 are `page_scripts_test.rb`: this machine's Chrome and its driver don't fit each other. The browser tests are **not checked** here.
  - 26 passed when their files ran again without it. A browser test that can't start leaves the forgery check on
    (`test/support/browser_test.rb`, the end of a test), so tests after it were refused with 422.
  - 7 came from the join: `parent_takes_over_test` (5), `out_of_reach_test`, `urgent_after_push_test`. Repaired, and
    their files are green. The whole suite did not run a second time.
- **The whole app suite**, once, 02:22 to 03:31 UTC: 3,696 green, 3 red.
  - `small_phone_test` (#1270, above). Repaired, green.
  - `student_account_test`, "Sign out on all phones" (#1270 with main's red outline buttons): repaired in #1270's newer head.
  - `unreadable_answer_test` (#964 with main's one sentence): repaired in #964's newer head.
- `flutter analyze` at the end: no issues.
- The branch's last commits are "what no conflict showed", parts 1 to 6.

## How main's own changes were joined (three times)

- d85d2b9be: `admin/base_controller.rb`, the list of helpers, and the admin layout: both sides.
- 5418f9897: `api/v1/base_controller.rb`, `children.rb`, `children_page.rb`, `v1_import.rake`, README, spec, handbook: both sides.
- 3e6d1bc0d: `card_charges_job.rb`, `card_holds_job.rb`, `class_payments_job.rb`: `include PausesCards` (#1148), then main's
  `include KeepsFailures`. Admin layout and `nav_test.rb`: "Close HiCoach", "Month", "Timed work" and "Staff" all stay.
- With main ac9ebc81d (02:43 UTC) the branch would clash in 13 files again. Not joined.
