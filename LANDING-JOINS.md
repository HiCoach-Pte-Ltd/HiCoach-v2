# The dry run: how each clash was settled

A try of the whole landing by session 16, 24 Dec 2026. Never merged, no pull request. Base: main a634727ec.
This page says what git doesn't settle by itself. The joined files on this branch are the answer to compare with.
"Theirs" is the pull request that goes in, "ours" is what is there already.

**Always the same:** `docs/decisions-to-check.md`: main's file whole. `backend/db/schema.rb`: the higher version number, both sets of columns.

## A. The finished ones, in this order: #1108 #1109 #1277 #1099 #1327 #1141 #1471 #1465 #1581
(#1180, #1142 and #1236 follow: their last joins came while this ran.)

| Goes in | Clashes with | File | Answer |
|---|---|---|---|
| #1141 | #1327 | `web/group_classes_controller.rb` | one comment that says both: no place in that week, or cancelled; not once the whole weekly class is cancelled |
| #1141 | #1327 | `group_class_pages_test.rb` | keep both tests; "keeps the other weeks." after #1327's two checks |
| #1141 | #1327 | `paying_test.rb` | #1327's five lines, then `assert_includes lost.intro, "... couldn't be held, so you don't have that place. You keep the other weeks."` |
| #1141 | #1327 | `docs/api/README.md`, `docs/requirements.md` | README: ours for the first line, theirs for the second. Requirements: ours, then theirs |

Checked: 3,293 related tests, 0 failures.

## B. Signing in and closing an account, in this order: #959 #1201 #1336 #1337 #964 #1624 #1554 #1596 #1530 #1595 #1571

| Goes in | Clashes with | File | Answer |
|---|---|---|---|
| #1337 | #1336 | `admin/shared/_account_switch.html.erb` | ours, with "Google or Apple sign-in" named in both lists of what was deleted |
| #964 | #1201 | `password_reset.rb` | `private_class_method :resettable?` only |
| #964 | #959 | `docs/requirements.md` | neither line stays: each takes the other's question off the list |
| #964 | #959 | `router.dart` | both routes |
| #1624 | #1336 | `_account_switch.html.erb` | the sign-out card first, then ours (`booked`, `will = booked.line`) |
| #1554 | #1337 | `close_account.rb` | ours, with `*AFTER` in place of "can't sign in again"; the staff sentence is theirs. The comment above `FORGOTTEN`: signing in with the email again starts a new account |
| #1554 | #1337 | 4 examples, 3 tests of closing | ours, the last sentence replaced by theirs (two) |
| #1554 | #964 | `access.rb` | `by_email` and ours |
| #1554 | #1201 | `password_reset.rb` | `Access.by_email(email)` with `resettable?(user)` |
| #1596 | #1554 | | merge `claude/q54-and-p49-together` 622456de8 (it holds both heads) |
| #1596 | #964, #1336 | `students/show.html.erb`, `routes.rb`, `_account_switch.html.erb` | keep both; the line `<% inactive = ... %>` goes |
| #1530 | #1596 | `retention.rb` | the line `staff_actions` is ours, the rest theirs |
| #1595 | #1337 | retention page, requirements | ours, with the calendar totals added |
| #1571 | #1554, #1596 | `application_mailer.rb` | ours (`to_shut_account?`) |
| #1571 | #1109 | `slow_helpers_test.rb` | both names |
| #1707 | | | takes the place of #959: the same and one commit more |
| #1554, #1596 | | | newest join: `claude/q54-and-p49-together` b9b72ac7c |
| #1571 | #1554 | `docs/requirements.md` point 14 | ours, with #1571's email in place of "No notice, email or push is sent" |

**What git doesn't show:**
1. **#1554 with #1336: somebody HiCoach switched off could start again.** #1336 closes such an account after 3 years, and #1554 lets a closed account's email start a new one. #1554's own words say no. `Access.found` also takes `User.where.not(switched_off_at: nil)`. Test in `sessions_test.rb`. Whichever goes in second carries it.
2. **#1571 with #1596: a security email is lost.** Both name the mailer's question differently. `ClosedMailer` must say `def to_shut_account? = false`; with #1571's own name the "You didn't ask for this?" email to the old address is never sent.
3. #1571 with #1554: `ClosedSignIn.tell` sends nothing when `Access.by_email` finds an account; its email says that they can start again. Test in `closed_sign_in_test.rb`.
4. Tests that meet another answer: #959's tick (`adult: true`) in #1554's and #1596's tests (`sessions_test.rb`, both `account_closure_test.rb` of the API, the web one, `closed_accounts_test.rb`, `old_accounts_test.rb`); `password_resets_test.rb` (the closed one gets #1571's email); `student/close_account_test.rb` (`last(4)`, and `AdultNeeded` in place of "closed").

Checked: 3,055 related tests, 0 failures. Left out: #1270.

## Later heads of A and B, and main

| Goes in | Clashes with | File | Answer |
|---|---|---|---|
| #1142, #1180 | #1099 | | take both before #1099: then `sync.rb` doesn't clash. `session_controller.dart`: both. `left_over_disputes_test.rb`: every test stays |
| #1108 4ee2468a9 | #1158 | `sync.rb` | the comment is ours ("goes back to the card (PlaceMoneyBack)") |
| #1099 02465bedb | #1158 | `other_parent_test.rb` | ours: the money goes back to Lisa's card |
| #1270 | #1554 | `access.rb` | `end_sign_ins!` is gone; `shut!` and `sign_out_everywhere!` stay |
| main cf3490dd3 | many | `Notification::KINDS`, `notice_names`, `people.rb` | both lists |
| main cf3490dd3 | #1158, #1066 | `coach/wallet.rb` | `taken_for` counts what was decided and what a promo code took; "a payment a student gets back" is the wording |
| main cf3490dd3 | #1158 | `disagreements/page.rb`, `payment_line.rb` | `bank_gave_it_back(cents, refunds)` for each payment; both constants load `left_over_payment` too |
| main 869a25110 | #1063 | `weather/student_report.rb` | `Family.member!(@user, @subject.reload)` inside the lock |

## C, D and E

C: #1568 #1575 #1585 #1559. D: #1544 #993 #1151 #1027 #1036 #1558 #1550 #1588 #1270 #1565 #1632 #1625.
E: #1066 #1063 #1041 #1045 #1216 #1053 #1540 #1391 #1583 #1560 #1527 #1130 #1590 #1623 #1662 #1693 #1065 #1067 #1139 #1528 #1700.

| Goes in | Clashes with | File | Answer |
|---|---|---|---|
| #1559, #1065, #1139, #1528 | each other | `emails.rb`, `emails/cancelled.rb` | every kind stays: `KINDS.concat(Moved::KINDS, Answered::KINDS)`, `COACH_KINDS`, `for_coach?`. In `worth_it?` the line `when *Answered::KINDS` comes before `else Moved.wanted?`. Both `message` lines |
| #1139 | #1528 | `web/emails/show.html.erb` | one sentence that names every kind |
| #1151 | #1624 | `Admin::Students`, account switch | `sign_out` and `name` both stay; ACTIONS and WORDS both |
| #1027 | #1624 | `_account_switch.html.erb` | `sign_out`, `may_switch_off?` and `approver_line` all stay |
| #1550 | #1554 | `email_changes` | `taken` asks `Identity::Access.found.where.not(id: user.id)` |
| #1700 | #1142 | | #1142 first |

## H

`git merge` of session 10's claude/try-five-money-drafts (af1fd79e8), then #1555 #1258 #1129 #1257 #1566 #1547.

| Goes in | Clashes with | File | Answer |
|---|---|---|---|
| the five | #1623 | `payments/chargeback.rb`, `packages/chargeback.rb` | ours' `settle_all` and `smaller` |
| #1258 | the five | `payments/chargeback.rb`, note | ours, with `settled` |
| #1129 | the five | `disputes_controller.rb`, `card_dispute.rb`, `index.html.erb` | both; the page shows `standing` and `to_record` |
| #1129 | #1158 | `coach/removed_payout.rb` | theirs, with `.reject { _1.nothing_bought? \|\| _1.card_payment&.paid_for_nothing? }` |
| #1129 | | `withdraw.rb` | `available_cents - @keep_cents`, and ours' `nothing_left` |
| #1257 | the five | `payments/chargeback.rb` | `settle_all`, then `CreditGivenBack.settle`, then `dispute.reload`; the note has `hour` before `twice` |
| #1566 | #1158 | `coach/wallet.rb`, `withdrawal.rb` | ours' `taken_for(entries, twice: false)`, with "a withdrawal that was paid twice" as the third part |
| #1566 | #1625 | `staff-handbook.md` | the paragraph on a payout sent twice is theirs: M212 is answered in it |
| #1547 | #1573, #1135 | `payments/chargeback.rb` | see "What git doesn't show", 9 |
| #1547 | #1573 | `disagreements_controller.rb`, `disagreement.rb`, `schema.rb` | both |

## G

#1159 #979 #1303 #1318 #1609 #1118 #1135 #1158 #1319.

| Goes in | Clashes with | File | Answer |
|---|---|---|---|
| #1118 | #979 | `class_no_show.dart` | `classNoShowSaid(kind, agree:)` with four answers; #979's words "each family is told" |
| #1135 | #1158 | `left_over_payment.rb`, `card_payment.rb`, `chargeback.rb`, `lesson_money.rb` | both; the migration 20261223221500 once; `refund_again` once |
| #1158 | #1180 | `place_money_back.rb` | theirs' `nothing_to_pay?(place, now)`, and #1180's guard `owed?(payment)` stays in `give_back` |
| #1319 | #1158 | `class_hold.rb` | "It goes back to whoever paid it (Sync, PlaceMoneyBack)" |

## I

`git merge` of session 12's claude/m158-joined (e208ad420: #1236 #1217 #1237), then #1126 #1115 #1553 #1488 #1579 #1572 #1536, #1356 last.

| Goes in | Clashes with | File | Answer |
|---|---|---|---|
| m158-joined | the five | `packages/chargeback.rb` | `kept = Kept.settle(...)` first, then ours, with `minutes + kept` in `tell_payer` |
| m158-joined, #1115 | #1257 | `credits/settle.rb`, `call` | `bought` through `Kept.purchase_id`, `given_for`, `lenders`; after the change `CreditGivenBack.follow`, then the `lenders` block |
| #1126 | #1217 | `credits/settle.rb` | `wanted_minutes(lesson, held: ...)` in `would_hold`; `reserve`: ours' `take_again`, then their `wanted` |
| #1126 | main | `renew_test.rb` | our words, their S$65.34 |
| #1115 | #1625 | `unpaid_charge.rb` | both callbacks |
| #1579 | #1547 | `coach/wallet.rb` | ours, with `earning.promo_code&.code` |
| #1572 | #1579 | `coach_earning.rb` | `promo_code` and `happened_at` |
| #1356 | #1126 | `packages/pay_owed.rb` | their `use(...)`; `PromoCodes::Uses.settle(lesson, now: now)` is its last line |
| #1356 | #1108, #1158 | `payments/sync.rb` | their part-payment block, then `LeftOverPayment::ONLY_HELD unless owed` |

## What git doesn't show, C to I

Git joins these without a word, and the result is wrong.
1. **#1135 with the five (money):** `earned_refunds` in place of `card_refunds` also in `decide.rb` (`settle_by_hand`) and `to_stand_in_for`. Without it the sum is S$10 out when a distance charge went back. Two tests in `disagreements/money_test.rb`.
2. **#1158 with #1180 (money):** `PlaceMoneyBack.give_back` must not send money back while its payer owes for that place (`owed?`).
3. **#1257 with the five (money):** a payment HiCoach refunded for a bank's enquiry leaves the hour given back in the student's hands: money and credit both. `takes_all?` also counts `refunded_cents`, and `record_refund` calls `CreditGivenBack.settle`. New words: "HiCoach refunded the S$80 you paid", and for the coach's waiver. Test in `credit_given_back_test.rb`.
4. **#1303 with #1559:** `StaffWork.unpaid_count` adds `GroupClasses::WasHeld.to_ask(...)`.
5. **#1559 with main:** two jobs run at minute 39. Disputes move to minute 33 (`recurring.yml`, two places).
6. **#1623 with the five:** `SendRefund#lesson` is `@refund.disagreement&.lesson || @refund.lesson`, else the notice can't name the lesson.
7. **#1550 with #1571:** `account_mailer` says `to_shut_account? = false`.
8. **#1547 with #1588:** `Admin::DataCopy::EARNED` needs "refund_made_up", else the page of the copy fails for that coach.
9. **#1547 with #1573 and #1135 (money):** what the coach gave back is counted once, in `Chargeback.coach_gave_back`: earned refunds unless HiCoach paid them, and what was given back by hand. What HiCoach made up is never more than that. Both `beyond_coach` and `left_to_take` use it.
10. **#1544 with main:** the Settings page is longer than `small_phone_test.dart` allows (14000 in place of 9000).
11. **#1356 with #1180 (money):** #1356 let money pay its part of a lesson although staff had settled it by hand meanwhile. #1180 says no: they may have sent it back. #1180's answer stands; #1356's test in `taken_early_test.rb` now says so, and that paying takes the whole S$160 once.
12. **#1115 with the five:** the rain credit of an unpaid lesson is taken back before staff decide, so `money_test.rb` starts from 0 min.
13. **#1118 with #979:** nobody pays for a class the coach missed, also when it is marked as played (`student_weather_test.rb`).
14. **The draft that refuses the same package again within 10 minutes, with main's #1647:** `renew_test.rb` buys the second one 11 minutes later.
15. **Database steps:** no two files in `db/migrate` may share a number. After every join: `ls backend/db/migrate | cut -d_ -f1 | sort | uniq -d` must print nothing.
16. Tests that meet another answer: `late_cancel_test` (`min_students` 1, for #1303), `other_parent_test`, `answered_test` (a moved lesson has an email of its own), `account_switches_test` (8 rows), `admin/disagreements_test` and `admin/group_classes_test` (#1158).

## J, and the last ones

#1292 #1197 #1198 #1199 #1584 #1539 #1429 #1430 #1529 #1592 #1334, then #1538 #1537. (#1198 after #1197, #1199 after both.)

| Goes in | Clashes with | File | Answer |
|---|---|---|---|
| #1197 | #1318 | `card_grace.rb`, `add_by(lesson, now)` | a moved card that was declined first (`declined`), then `waits_for_card?` with #1318's `longer` |
| #1197 | #1318 | `emails/urgent.rb` | one `why_card`: "declined", else `no_card`; `longer` keeps its own first line |
| #1197, #1584 | each other | `place_hold.rb`, `what_it_means` | `about_card?(error, payment)` |
| #1198 | #1197 | `card_grace.rb` | put `DAYS`, `ends_at` and `on?` back: #1197 asks them, and git takes them out without a word. The `select` in `remind_if_due` goes, `never_asked` too. `card_ended` stands beside `add_by`, not with `longer` |
| #1198 | #1197 | `card_grace_test.rb` | "after the 2 weeks a lesson not yet reminded gets none" goes, #1197's tests stay |
| #1199 | #1198, #1318 | `card_grace.rb`, `card_holds_job.rb`, `charge.rb` | 48 hours in all three; #1318's lines on lessons made longer stay |
| #1539 | main (#1686) | `import/v1/upcoming_lessons.rb` | main's count of lessons not started, then their line with `free?(row)` |
| #1429, #1529 | #1198 | `card_grace.rb`, `remind_if_due` | `told` reads both kinds; no `select`; `return if waits_for_morning?(asks, now)` |
| #1430 | #1625 | `payments/unpaid.rb` | ours, and their `tell_paid` with `private_class_method :tell_paid` |
| #1429, #1430, #1592 | each other | `Notification::KINDS`, `notice_names`, `words_test.rb` | every kind |
| #1529 | #1199 | `cutover.md` | one bullet: nobody is asked for a card before 8:00 am unless it is too late by then; about a day is left for a lesson early on the third day |
| #1334, #1538 | main | `joshua-steps.md`, `staff-handbook.md` | both; rows 29 and 31 are guesses |

**Main 01102896a in the finished tree** (whoever lands meets the same between his own drafts and main):

| File | Answer |
|---|---|
| `student/payment_line.rb`, `short_card` | main's "S$X going back" until it has arrived (#1680), also for the money of a package's credit (session 10's five) and with what HiCoach refunded for an enquiry. `CardPayment#refunded_cents` goes |
| `left_over_payment.rb` | both: `settle`, `bank_note` and main's `why_not_settle` (#1704); the page asks `why_not_settle` |
| `student_card_screen.dart` | `_save` keeps its own frame (#1292), with main's `leaveSaved` |
| #1568 with #1681: `coach/wallet.rb` | `standing` stays public (#1257's words), with #1681's body; the row's `line` keeps `twice`, its `paid_on` is #1681's |
| #1392: `web/home/account.html.erb` | "Payments" after the card, "Your name" (#1429) after the calendar |
| main #1705 with #1318 and #1320: `card_charges_job.rb` | `next unless charge.credit_first`, then `charge_or_refused(charge, lesson)` |


**After #1173, #1717, #1721, #1722 and #1723 on main, and session 10's five at a09f8058b:**

| What | Answer |
|---|---|
| #1571, #1596, #1550 after #1173 | `@hi = Copy.hi(...)` in their mailers, and `<%= @hi %>,` in their pages. No test goes red without it |
| `coach/student_holiday_review.rb` after #1173 | `waive`'s detail through `Copy.sentences`, a line that opens with `whose(...)` with `.upcase_first` |
| #1721 with `hicoach_paid_cents` | `Chargeback.bank_has` never counts more than the refund less what HiCoach paid; `CardRefund#list_again` clears `hicoach_paid_cents` where it clears the settling, and gives the new row the same `disagreement` |
| #1721 with the made-up money (`beyond_coach`) | `beyond_coach(paid, taken = ...)`, which `bank_has` asks with the disputes that count |
| #1721 with `CardPayment#earned_refunds` | a part of a distance charge's refund listed again isn't one of them |
| #1721 with `settle_all` | in `call`: settle, `CreditGivenBack.settle`, then `list_again`, then the notices |
| #1717 with #1158 | `ONLY_HELD` once (git keeps both); in `no_show_test.rb` the money goes back by itself: "returned", with a refund |
| #1709 with "1 h of your credit is used" and M159 | the line opens with "Daniel has to accept first." |
| the five with TakenEarly: `payments/chargeback.rb`, `send_refund.rb` | `covered_cents` and `by_hand!` ask `disputes_of(paid)`; else a refund the bank gave back through the credit's dispute is sent |
| the five: `packages/chargeback.rb` | `Kept.settle` first, then `never_sent_cents(purchase)` |
| #1742 with the two rows on #1721 | `gave = hicoach_paid?(paid) ? there.sum(&:amount_cents) : beyond_coach(paid, there)`, then less `used` and never more than the refund less what HiCoach paid |
| #1724 with the classes nobody pays for | `paid_line` leaves out a place still owed for, but not one of a class the coach missed |
| #1646 with the same | `owed_to_coach?` in, `missed_by_coach?` stays the class's; the line says "Not paid yet" and leaves out who counts when the coach missed it |
| #1734 with lessons made longer (#1318) | `needs_card_by`: `waits_for_card?(lesson) \|\| declined?(lesson)`; Home asks for no card, or one declined |
| #1165 with the class's money that goes back (#1158) | `place_lost.rb`: our one `data` for both, then `OtherParents.tell_of_class` |
| #1173 | lines that open with `payer_name` or `name` in `lower_price`, `late_cancel`, `book_confirmed`, the disagreements and the disputes: `.upcase_first` |
| #1566 with Q66's new account | `pay_on`, `bank_account_changed` and `standing` stay |
| #1672 with #1561, and #1721 with #1708 | two migrations had one number, which git doesn't show and Rails refuses: 20261224091500 and 20261224090500 are theirs now |
| #1319 with money that goes back by itself (#1158) | main's `ReleaseHold` closes the other parent's payment: no `set_aside?` in `class_hold.rb` |
| #1736 with refunds recorded for an enquiry | `LessonCardMoney.dispute_note` holds the longer list (`dispute_refunded`, `dispute_won_refunded`, ...), for lessons and classes both |
| #1745 with "who paid it?" (#1561) | `by_hand!` takes `seen:` and `hicoach_paid_cents:`; the form has both, the question is on each button |
| #1534 with the refunds of other drafts | `why_no_refund` stays the wide one: it already says "which is all of it" |
| #1159 with money that goes back by itself | the email says "You can join again" again; the class waits until `ClassHold.last_try` when the bank is out of reach |
| #1429 and #1318 with cards asked for however late (#1198) | main's lines about the 2 weeks (`on?(now)`) go; `add_by` says `longer` or `card_ended` |
| #1575 and #1585 with emails about answers (#1139) | `Cancelled::KINDS` takes `Moved::KINDS` and `Answered::KINDS` |
| #979 (landed) with #1118 and #1158 | page.rb keeps `weather_line`/`weather_button`; `missed_late_line` is main's; the app says "everyone in it is told" |
| #1320 (landed) with #1555 and #1135 | **git doubles 7 methods of chargeback.rb, and a block of `not_sent` in disagreements/page.rb, without a clash**: keep #1555's files whole. The spec keeps #1555's paragraph (M178) |
| #1135 at b818fdf1e with `hicoach_paid_cents` | as session 7 read it: `covered_cents` counts what was earned first, then the distance charge; `bank_has` the same; `list_again` makes a distance charge's refund smaller; `earned_refunds` goes by the id alone. Its tests pass `hicoach_paid_cents:` |
| `lesson_price_lowered` (main and the drafts) | **git puts it twice in `Notification::KINDS` without a clash**: once, at main's place |
| #1754's `place_at_the_bank` with the money going back by itself | main's helper and first test; the second test keeps the drafts' title (the money goes back once Sarah leaves) |
| #1757 | `cents`, `whose` and `free?` stand once |
| #1753 (landed) with the drafts' dialogs | `HcDialogTitle` is called `HcDialogWords` now, also for the text under it: a draft that adds a dialog must use the new name |
| #1135 (landed) with the drafts | as above; `covered_cents` also counts what is still "starting" (main's S$80 and S$10 case). **git doubles `refund_again` in left_over_payments_controller.rb without a clash** |
| #1237 (landed) with the drafts | main's `take_again` and `read_minutes_again` with the drafts' `CreditGivenBack.follow`. **git puts `kept_from_id` twice in schema.rb without a clash** (the schema then doesn't load) |
| #1139 (landed) with P49 | main's words, and the P49 line stays under them |
| #1592 (landed) with its older draft | **git keeps `LowerPrice` twice in lessons/edit_details.rb without a clash**: once, last, as on main (found by other_parents_test) |
| #1623 (landed) with its older draft | **git puts `after_update_commit { tell_coach_paid }` twice in unpaid_charge.rb without a clash**; `settle_all` is main's (withdrawals made smaller are said in the last notice) |
| #1547 (landed) with `by_hand_coach_cents` | `coach_gave_back` and `made_up` stay; make_up.rb asks `earned_refunds` as on main |
| #1158 (landed) with the drafts | main's newer copy; `short_card` is `short_charged` and `short_owed`, with the money for used credit; **git keeps `money_taken` and `missed_late_line` twice, and two tests of unpaid_lessons_test** |
| #1768 (landed) with the coach who has left | the draft's sentence ends "so you aren't paid that.", and coach_left_test says so too |
| #1561 (landed) with the drafts (M177 above all) | main's newer copy of `covered_cents`, `bank_has`, `by_hand_cents` (payment_line) and its tests; the draft's `take_off_wallet(lesson, …)`, `settle_by_hand` and part let go. **Git keeps twice, with no clash there: `coach_gave_back` (main's plain one came last and would undo M177's, so delete that one) and `made_up` in payments/chargeback.rb, `lesson` in send_refund.rb, `has_many :card_refunds` in disagreement.rb, the hidden `bought_cents` in admin/disagreements/index.html.erb** |
| #1727 (landed) with the draft's weather button | main's `missed_late_line` (the money is in `money_back_line` now) in place of the older one, which git leaves further down |
| #1573 (landed: a dispute HiCoach wins is HiCoach's to pay again, M234 not decided) with #1257, #1613 and the rest | in `Chargeback#call`: main's `hicoach_pays_by_hand`, then `settle_all`, then the draft's `CreditGivenBack.settle` and `dispute.reload`; main's money_test rows. **Git offers `bank_has`, `list_again`, `report_came_back` a second time inside the clash, and keeps the test "HiCoach made up S$40 of it" twice (main's, the longer one, stays)** |
| #1573 (landed) with claude/try-five-money-drafts' story "S$20 by hand that Daniel pays, S$40 refunded for the bank's enquiry" | once the dispute is won, S$40 is off the coach, not S$60 |
| #1777 (landed) with M232 (#1613) | M232's side of give_back.rb: no `(owing && already_used.positive?)`, and `paid_or_owed_cents` |
| #1134 (landed) with M172's older tests | "Sarah's own place isn't changed by this" is no longer so (her own money pays now): leave that test out |
| #937 (landed) with M232 (#1613) | `part_let_go?` and the panel's outcome line ask `let_go_cents` only of a lesson (`@lesson` can be a class place); send_refund.rb keeps main's `about`, the old `lesson` goes; `cover_note` says `this #{noun}` |
| #1158 with the drafts, once more | emails/urgent_class.rb: main's `lines << again if again && !taken`; the older line comes back without a clash |
| #1795 (landed) with the drafts | main's new lines in `why_no_refund`, with `name.upcase_first` where a name starts the sentence |
| #1827 (landed) with the bank account that waits | "Withdrawals go to your …" in place of "Paid to your …", also in changed_account_test |
| #1835 (landed) with the bank account that waits (Q81) | schema version: the later one, 2026_12_24_113000 |
