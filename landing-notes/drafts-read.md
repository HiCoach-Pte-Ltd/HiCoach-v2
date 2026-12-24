# Money drafts, read by lane 3 (as of 02:05 UTC, 24 Dec 2026)

A verdict counts only for the head it names. "Right" means: read line by line, merged with that evening's main on my
machine, and two cases of my own run on it. "Repaired" means the same, with a repair of mine in the head named.
What only shows with several of them in is in the second table.

| Draft | Question | Head | Verdict | What must hold when it goes in |
|---|---|---|---|---|
| #1197 | M122 | ebb7ec9cf | Repaired, main in. New: a moved card that Airwallex itself refuses counts as declined, as the question now recommends | First of #1197, #1198, #1199 |
| #1198 | M133 | 8e6d01893 | Right | After #1197. `DAYS` and `ends_at` in card_grace.rb stay, #1197 needs them |
| #1199 | M116 | b938012e2 | Repaired, main in, GitHub green | After #1198. Keep main's test "someone new here who took their card off" |
| #1429 | M170 | 0b4b9b634 | Repaired, main in, GitHub green | With #1198: see its description |
| #1115 | M145 | 2563f5edc | Right, words joined with main's, GitHub green | "for booked or new lessons with Daniel" in every line |
| #1130 | Q26 | d7bcc68db | Right, main in | PackageCreditsJob: its own `step("credit_ends_soon")` |
| #1134 | M141 | not ready: a new head is being tested | Rebuilt by lane 3. cb7151393 and b9f996a91 are both out of date | Lane 22 reads the new head first. #1099 first. With #1158 and #1356: table 2 |
| #1356 | M166 | not ready: a new head is being tested | Lane 3's own. The four faults found in 0f3004f44 are repaired in 4303289be, which clashes with main since #1636 | Lane 22 reads it first. With #1134: table 2 |
| #1442 | M167 | 9bb20b322 | Lane 3's own, main in, GitHub green. Not read by anybody else | With #1197: table 2 |
| #1320 | none (a rule already decided) | ae81559ac | Right there. Lane 15 found c1aa76d06 safe. Now at e8a534291: not read by me | With #1257: table 2. Main's #1541 clashes in page.rb and payment_line.rb: table 2 |
| #1319 | M172 | 6b5473458 | Right there. Now at 22f41fbe8: not read by me | Main differs in one comment of card_payment.rb |
| #1430 | M171 | f8194afdc | Right | Nothing |
| #1292 | M159 | fea5600d9 | Right | #1318 first |
| #1170 | M123 | 491560473 | Right, words only | A yes means building it |
| #1334 | none (phone wallets) | cc5a7381a | Right, server only | Stays off until its two settings are filled in, and never run on a real phone |
| #979 | M129 | b38f7feae | Right, on one condition | It goes in before real students join classes. Two of main's tests change: table 3 |
| #1118 | M130 | ebeebae98 | Right, with the coach's silence going to staff | #979 first or after: `weather_line` by hand (table 2) |
| #1258 | M124 | bcd0a6b7f | Repaired, main in | Nothing |
| #1303 | M163, M164 | ed12e7d51 | Right there. Now at 6e8006bf2: not read by me | With #979: `WasHeld.unknown?` also needs `!group_class.missed_by_coach?` |
| #1129 | M157 part 1 | 8bbf5c20d | Right | disputes_controller.rb: main's `in_pages` and the draft's `end_enquiry` |
| #1148 | Q29 | bafffa4c0 | Right at this head. Another head is coming from session 5 | Its list of addresses needs those of #1118 and main's two for passwords |

Read by others: #1158, #1135, #1318. With others: #1257, #1217, #1237, #937, #1270. #1126 (safe at 4b51ed82b)
and #1159 (right at 8f93d2320) were read before, and each has a newer head since.

## Right alone, wrong together

Tried on a local branch with main (a5ce8ea4c) and all of the above except #937, #1270 and #1170, plus #1099, #1108, #1109, #1141, #1142, #1180,
#1236, #1327 and #1471. The repair belongs to whichever goes in second. "Run" means a test failed before the repair and passed after it.

| Together | What goes wrong | Repair | Proof |
|---|---|---|---|
| #1134 (M141) and #1356 (M166) | Money taken early for a class place is never charged: the coach is paid nothing, and only the error report says so | charge.rb, `call`: `TakenEarly.for?(@lesson) && TakenEarly.too_little?(...)` | Repaired in #1356 |
| #1257 (M128) and #1320 | HiCoach refunds an accepted enquiry: the student has the S$80 and keeps the hour given back | credit_given_back.rb, `takes_all?`: also when `refunded_cents` is all of the payment. chargeback.rb, `record_refund`: `CreditGivenBack.settle` after `settle_all`. The lines are in #1320's description | Run |
| #979 (M129) and #1118 (M130) | Git joins group_classes/page.rb by itself into a file that doesn't load. Git names other files, not this one | `weather_line`: nil when `missed_by_coach?`, else the three lines of #1118 | Syntax check |
| #1134 (M141) and #1158 (M127) | The money goes back, but the student who leaves, or whose class is called off, isn't told | place_money_back.rb, `line`: count money kept for a place that has nothing to pay now | Run |
| #1258 (M124) and main's #1369 | Staff had refunded S$80 by hand: both people are told that S$80 goes back, and the refund then stops on staff's list. Nobody gets it twice | LateGiveBack asks Airwallex first, as Decide does | Repaired in #1258 |
| #1135 or #1158, and main's #1369 | A S$10 distance charge HiCoach sent back by itself hides S$10 of what staff refunded by hand, so S$10 too much can go back | refunded_by_hand.rb, `cents`: take off only what is left over with no `card_refund_id` | Repaired by lane 15 in both |
| #1429 (M170) and #1198 (M133) | A moved student whose card stops gets two urgent emails for one lesson within minutes | CardGrace doesn't ask on the day card_stopped was sent | Repaired in #1429 |
| #1134 (M141) and #1319 (M172) | Money taken from one parent, and the place is the other parent's by then: the other parent's card is never held | The next run gives that money to staff | Repaired in #1134 |
| #1320 and main's #1541 | Both say in their own words why a refund didn't go back | payment_line.rb and page.rb: main's words, with the part refunded at Airwallex taken off the sum | Run |
| #1148 and #1118 | A test fails: three new addresses and main's two for passwords aren't in its list | Add them to `STAYS` | Run |
| #1303 and #979 | Staff are asked whether a class was held that the coach has said they missed | See #1303 above | Read |
| #1197 (M122) and #1442 (M167) | Both change what happens at the deadline when Airwallex can't be reached | card_holds_job.rb: AskCoach only when the card wasn't declined before | Read |

Not a fault, but two answers for the same money: a class that costs S$50 when S$80 was taken. Taken before the class, the S$30 goes back by
itself (M141). Approved after it, the S$30 waits on staff's list (#1108). A question for Joshua.

## Table 3: tests that must change because two answers meet

Not faults. Each test says what was so before the other answer.

| Test | Changes when | To |
|---|---|---|
| admin/group_classes_test.rb, "a place nothing is charged for says why" (main) | #979 goes in | All three places say "Not charged: the coach didn't show up" |
| no_show_test.rb, "without their name twice" (main) | #979 goes in | Stays: keep main's `for_whom` in `settled_line` |
| card_grace_test.rb, "Airwallex can't be reached at the deadline" (#1197) | #1442 is in too | The lesson waits and the coach decides |
| class_taken_early_test.rb, two tests (#1134), and taken_early_test.rb, two about a place given up (main) | #1158 is in too | The money goes back by itself |
| place_money_back_test.rb, three tests, and its locks test (#1158) | #1134 is in too | The money is kept for the place until the next run |
| taken_early_test.rb, two with `owed_after_taken` (#1180) | #1134 is in too | Set up as money heard of before M141 |
| second_parent_hold_test.rb, the last (#1319) | #1134 is in too | "held" |
| student/payments_test.rb, "every page says so" (main) | #1158 is in too | "There is nothing to approve", and S$70 goes back |
| group_class_pages_test.rb, "a parent whose latest booking was a child's" (#1327) | main's #1480 | Goes away |

## The order with the fewest joins

With main in each, these 21 need no join between them: #1099, #1108, #1109, #1115, #1126, #1129, #1148, #1159, #1180, #1197, #1199, #1217,
#1236, #1258, #1292, #1303, #1319, #1327, #1334, #1429, #1471. Then 16 with a join by hand: #979, #1118, #1130, #1134, #1135, #1141, #1142,
#1158, #1198, #1237, #1257, #1318, #1320, #1356, #1430, #1442. These orders hold all the same: #1099 before #1134, #1318 before #1292,
#1197 before #1198 before #1199, #979 before real students join classes.

## The pile, second run (24 Dec 2026)

Main 5fa5832eb with 37 drafts on one local branch, never pushed. The heads are those of about 00:30 UTC.

| Part | Runs | Result |
|---|---|---|
| A | 1,795 | 3 failures and 1 error, below. No wrong sum |
| B | 3,167 | 0 failures |
| C | 2,308 | 1 error, in the pile's own copy of a payments test. Corrected, and that test then passed alone |
| World "usual", seed 7301 | 21 days, 261 lessons, 42 classes, 198 faults | 0 wrong, all closing sums equal |

The four of part A:

| Test | Why |
|---|---|
| card_grace_test.rb, "Airwallex can't be reached at the deadline" | A draft's rule for when Airwallex is out of reach: the lesson waits. The test must change with it |
| started_by_student_test.rb, "the bank can't be reached for Marcus" | The same |
| credits_gone_line_test.rb, "the bank couldn't be reached, or the coach didn't come" | Expired credit comes back when it isn't the student's doing. The test must change with it |
| slow_helpers_test.rb | DisputesJob (#1109) wasn't in the test's list in the pile. #1109's own branch names it there today. Not run at that head |

Left out or repaired since the pile was made: #1626 and #1636 are in main. #1547, #1573 and #1561 have new heads that weren't in it.
