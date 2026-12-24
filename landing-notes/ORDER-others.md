## Lane 6, 24 Dec: banks and payouts (tried with git only, no tests on the pairs)

| Pull request | Question | Needs | Conflicts, and how each is settled |
|---|---|---|---|
| #1534 | M221 | nothing; before or after #1320, both ways. Head e7716cf06, main of 24 Dec (d819ef97a) inside | `payments/chargeback.rb`: keep its `told` for a package, and the other branch for a lesson. With #1320 (e8a534291) `why_no_refund` clashes. The whole file, redone and tested at these heads (189 tests): `swarm/s6/joined/chargeback_1320_1534.rb`. `whole` there is what the card paid for a purchase (`paid_cents`), and `gave` stands in the place of both `taken.sum(&:amount_cents)`. `docs/staff-handbook.md` clashes too, between #1320 and main: keep both paragraphs |
| #1555 | M178 | **#1320 first** (its commits are inside, as e8a534291). Head 92b835fef; migration `20261224041500` | `payments/chargeback.rb`, `settle`: take its `due(...)`, not #1320's `[ taken, newly_refunded ].max`. With #1257, #1258 and #1135: as #1320's row says, and nothing more |
| #1566 | M212 | nothing; migration `20261224042500` | With #1129, `coach/withdraw.rb` and `disputes_controller.rb`: main's own lines, not this draft's |

**Before using the files in `swarm/s6/joined/`** (lane 6, 24 Dec, after #1627 changed `payments/chargeback.rb` on main): they hold main's new lines (`for_nothing_note`) now. Only `chargeback_1320_1534.rb` was tested with them. The other four were tested before those lines came, and only read by Ruby since: run the tests named below again after the join. The two `held_money_join` diffs were made before #1627 too. For #1320 with #1573, #1561, #1258 and #1613 the branch claude/try-five-money-drafts is newer and tested: go by that. **#1546 needs main once more:** at 89f651b9c it clashes with main in `disputes_controller.rb`, `unpaid_lessons_controller.rb`, `emails/urgent_class.rb`, `unpaid_lessons/index.html.erb` and `chargeback.rb`. In `note`, `for_nothing_note` comes first and `held_note` after it.

**#1320, #1555 (M178) and #1546 (M148) together** (lane 6, 24 Dec, 00:45 UTC; #1320 as c1aa76d06, #1555 on top of it as c18e2a9a6, #1546 at c048fd25f). #1555 always comes after #1320, so there are three orders. All three were tried and end in the same code:

| Order | What clashes at the second step | At the third |
|---|---|---|
| #1320, #1555, #1546 | nothing | `disputes_controller.rb`, `card_dispute.rb`, `charge.rb`, `chargeback.rb`, `schema.rb` |
| #1320, #1546, #1555 | the same five | `chargeback.rb`, `schema.rb` |
| #1546, #1320, #1555 | the same five | `chargeback.rb`, `schema.rb` |

- **`payments/chargeback.rb`: a plain join is wrong.** A refund made for the bank's enquiry comes off the coach though HiCoach still holds that money (S$30 of S$80 held: the coach has S$46.12 in place of S$76.12). Take the whole file: `swarm/s6/joined/chargeback_1320_1546.rb` while #1555 isn't in, and `swarm/s6/joined/chargeback_1320_1555_1546.rb` once all three are. If main changed the file since, the same as a diff on the plain join: `swarm/s6/held_money_join.diff` and `held_money_join_with_1555.diff`.
- **`payments/charge.rb`: git keeps a line that breaks.** #1546 at c048fd25f calls `LeftOverPayment.why(@lesson, cents)` in `leave`, and main's needs `why(payment, @lesson, cents)`. #1134's newest head has it right already, so it is gone once #1546 takes that head in. Keep `leave(payment, left)` in `keep`.
- `card_dispute.rb`: both comments. `schema.rb`: both sets of columns, and the higher version. `disputes_controller.rb`: #1320's line, with `:left_over_payment` after `:card_refunds`.
- **Tests:** whichever goes in second carries `swarm/s6/held_money_pays_enquiry_refund_test.rb` (4 cases) to `backend/test/services/payments/`. The last of the three replaces it with `swarm/s6/held_money_with_m178_test.rb` (13 cases), under the same name.

**#1320 with #1573 (M177)** (lane 6, 24 Dec, 01:20 UTC; c1aa76d06 with 26fd987a8). #1573's newer head 5a79aa517 changes one other line, in `decide.rb`: the clashes are the same, and the files below still fit. The tests weren't run again on that head. Joined without the repair, the same S$40 made by hand comes off the coach twice.

- **Between the two only `docs/requirements.md` clashes:** keep #1320's lines, and #1573's version of the line "Money somebody gave back in Airwallex's web app".
- **The repair is session 4's commit 88480a1c1,** also saved as `swarm/s6/m177_refunds_join.diff`. It goes onto today's versions without a clash. Take only that commit: their branch `claude/m177-with-accepted-enquiry` holds #1320's old head and clashes in three files. Tested here on the join: 91 tests.
- **With #1555 as well** `chargeback.rb` and `schema.rb` clash. Take #1555's `settle`, which tells nobody by itself, so #1573's `tell: false` goes. The caller must then take back open withdrawals itself (`recover`), which git doesn't show. The whole file is ready: `swarm/s6/joined/chargeback_1320_1573_1555.rb`, and the stories with one for all three in `swarm/s6/joined/money_goes_back_1320_1573_1555_test.rb`. Tested: 100 tests. Schema: both sets of columns, and version 2026_12_24_061500.
- #1546 on top of #1573 clashes in the same files as with #1320, and in `disagreements/index.html.erb`. All four together: not tried.

**#1320 with main:** pushed as e8a534291: c1aa76d06, which a66 read safe, with main of 24 Dec and one condition for money that paid for nothing (#1627). **#1555** stands on c1aa76d06 as c18e2a9a6 and joins e8a534291 without a clash; a66 reads it again. Its one migration now has two columns.

**#1534 with main:** done in e7716cf06. **#1566 with main:** `docs/api/README.md` only, main's `package_paid_back` line and #1566's `payout_paid` line.

## Lane 27, 22:40 UTC: #1471 (told once that the bank wants an approval) and #1502
#1502 (told again when the lesson moves or gets dearer) doesn't wait for Joshua and goes first. #1471 goes second. Tried on 23 Dec: they join without a conflict in `card_holds_job.rb` and the tests of both pass. Nothing to do by hand: `tell_new_terms` copies the last notice's data, so it keeps #1471's `payment_id`.
- 00:05 UTC: #1573 and #1320 not together without session 4's repair. #1547 and #1546 both change Chargeback.beyond_coach: keep both parts. #1561 gets a new migration number (clash with #1554). Lane 3's pile: 6,450 tests on 37 drafts together, no sum disagrees except the S$30 (M148). After #1511 #1415 #1562 #1567 no money change goes to main before the yes.
- Heads (lane 3): #1134 cb7151393, #1356 0f3004f44, #1197 ebb7ec9cf, #1130 d7bcc68db, #1429 0b4b9b634, #1258 bcd0a6b7f, #1118 ebeebae98 right. #1572 cd64d6216 right.

## Lane 3, 24 Dec: the money drafts with the fewest joins

Checked by lane 16 at 00:03 UTC against main `e798f80b1`, with git only: pairs of drafts, no tests. Documents and `schema.rb` are left out.

1. **No join by hand between them:** #1099, #1108, #1109, #1115, #1126, #1129, #1148, #1159, #1180, #1197, #1217, #1236, #1258, #1303, #1319, #1327, #1334, #1429, #1471.
   Lane 3 counts #1199 and #1292 here too, but they wait for one of step 2: **#1199 after #1198, #1292 after #1318.**
   Lane 16 did find three joins in this step:
   - #1099 with #1159: `emails/urgent_class.rb` and `group_classes/place_lost.rb`. The second one keeps both: #1099's money that was taken all the same, and #1159's class that is cancelled for everyone.
   - #1197 with #1429: `payments/card_grace.rb`, the line `asks = asks.select`. #1197 keeps a declined card in it and #1429 leaves out a lesson that was told of by `card_stopped`. **Settled by lane 3, 45 tests of both run, 0 failures:** #1429's version with one word of #1197 added: `asks = asks.select { |lesson, ask| ask[:pay_now] || ask[:declined] || asked.include?(lesson.id) || on?(now) }`. `urgent?` keeps #1197's `&.created_at&.after?`. Once #1198 is in as well, this line and `asked` go.
   - #1108 with #1180: `taken_early_test.rb` only. #1180 stands on #1108, so #1108 goes first and #1180's file stays.
2. **Then one join each:** #979, #1118, #1130, #1134 (after #1099), #1135, #1141, #1142, #1158, #1198, #1237, #1257, #1318, #1320, #1356, #1430, #1442.

**Main has to be taken in once more, because code clashes:** #979, #1126, #1129, #1135, #1141, #1142, #1148, #1159, #1217, #1236, #1237, #1303, #1318, #1319, #1320. (#1180 was on lane 3's list and is clean at 47ec090ce. #1236 and #1237 weren't on it: `lesson_page.rb`.)
Taking main in makes a new head, and a money draft's new head is read again.

**Tests that must change because two answers meet:** table 3 in `drafts-read.md`. They aren't faults: each says what was so before the other answer.

## Lines written straight into the order file

- 23:57 UTC (lane 28): #1108 c94dfd73108347cfe08c615b3ab1d1b15ae6cb57, then #1180 47ec090ce87797f3607352f2b4cc608528cdb11d (stands on it), #1109 7c4c3d6170c91cc40e18961f8d806ab979d72be6: fit main at e798f80b1; abca/lane 21 read the joins. #1099 new head 6031d4187 (session 6), join to be read by a66 or abca.
- 23:59 UTC (abca): joins READ and RIGHT: #1108 c94dfd73108347cfe08c615b3ab1d1b15ae6cb57, #1180 47ec090ce87797f3607352f2b4cc608528cdb11d, #1099 6031d418728c36778c1baacfddae2f13e5d9bd09. Only Joshua's yes and green checks are missing. #1109 7c4c3d61 looks right (abca, by reading), lane 21 reads too.
- 00:20 UTC (session 9): #1141 55041799020d565cb99fde4b82f779a8d3b45e46 (a second press on "Join automatically" crashed on the web: fixed). #1142 2f68350b0 has a red count of database reads, new head follows. #1159 follows. #1581 (tests, and three checks that did nothing removed) also waits for Joshua's yes: session 9's own reading of its two refusals.
- #1567 (words when a place is lost) with #1099, #937, #1134: whoever goes in second keeps #1099's amount for the payer when it is known; the new sentence stays for the coach and for money nobody knows about yet. Session 5 reads #1567 and #937 (00:27 UTC). Lane 7 (a58f0c54020c292bd) starts M227 once #937 is called right.
- #1109 read RIGHT at 7c4c3d6170c91cc40e18961f8d806ab979d72be6 (lane 21, 00:30 UTC; 518 dispute and money tests).
- #1601: tests only, merged on its own (told Joshua 00:39 UTC that it is out of the one yes).
- #1584 (M214) RIGHT at 715db2fc1009aad48f712e74778bb51fbba03c97 (session 10).
- #1159 (M147) new head 8eeec4d8861d474c93f5fd2ed61b69d5d915c246, read by lane 21.
- #1536 (M153) safe at 9a5abeb631dd66b7628318fc4de20ecbfeac1be0 (session 7, 00:32 UTC).
- #1579 (M142) safe at ef312f197b45cbb230d1fe111496ffc32c45054e (session 7), plus his answer about the code.
- M219 #1553 repaired at aeb2b1a54 (session 7 re-reads); #1126 f54fdaa75, #1130 d7bcc68db, #1319 22f41fbe8 joined with main 00:34 UTC.
- #1596 (P49) money safe b295e9edc; #1584 safe 715db2fc1 (two readers); #1560 one fault, session 11.

## Trial of the eleven (session 16, 00:35 UTC, local, never pushed), on main 5418f9897
Order tried: #1108 c94dfd731, #1180 47ec090ce, #1109 7c4c3d617, #1099 6031d4187, #1327 c2d59f7fd, #1236 9cafe604f, #1471 031ca5ab6, #1465 8c071b2d4, #1141 550417990, #1142 2f68350b0, #1581 b05ea4b49. Walk: all amounts right. Suites still running.
Clashes (words only): 
1. #1236 with #1564, student/lesson_page.rb: not_charged(cancellation) = [ ("Nothing is charged." unless cancellation.in_old_app?), *credit_after(cancellation) ].compact.join(" ").presence, then #1236's credit_after and credit_gone.
2. #1141 with #1327: comment in web/group_classes_controller.rb over other_week_line; group_class_pages_test.rb keep both tests; paying_test.rb keep #1327's five lines, then #1141's assert ("couldn't be held, so you don't have that place. You keep the other weeks."); requirements.md #1327's four bullets then #1141's two; docs/api/README.md joins word by word.
3. #1236 with #1556, push/words/lessons.rb: main's version plus, after the "cancelled too." line: (credit_gone(cancelled_together - [ @lesson ]) if later.positive?), ; gone_line_test.rb's match then ends "... doesn't come back: #{GONE} The weekly lessons have stopped\.\z".
After #1180 is in: take main into #1606 (session 16; Unpaid page after the bank gave back all S$80) and merge it. Then words: after "Pay S$50 now" she reads "S$80 paid" and nothing about the S$30 with HiCoach (follow-up on #1180).
- #1118, #937: the old app counts a class weather report or disagreement in the coach badge but cannot list it; #1142 small wording for old app (session 8, by reading). Harmless while no old v2 app is out; matters only after the first store release.
- THE ONE YES covers (told to Joshua 23:33 UTC, #1581 added 00:20): money #1108, #1180, #1109 WITH #1277 (its second half: a dispute never heard of; "found within the hour"), #1099; class pages #1141, #1142, #1327; notices #1236, #1471; live release draft #1465; tests #1581. #1277 goes in right after #1109 and needs main once (keep #1109's stop and random order).
- #1573 (M177) and #1320: before BOTH are in they must know each other's refunds (`by_hand_refund_ids` and `recorded_refund_ids`), or the same S$40 comes off the coach twice. The column exists, nothing uses it yet (session 10, 00:43 UTC). #1573 right at 26fd987a8.
- #1553 (M219) right at aeb2b1a5465a565d04976c55e3eea22e265e4ab6 (session 7).
- #1613 (M231, M232) clashes with #1258 and #1561 in give_back.rb; not run joined.
- #1257 (M128) safe at e8b43a132119f924da5122cc573aa61bc39c83cd; clashes with main only in docs/api/README.md and docs/decisions-to-check.md.
- #1320 safe at c1aa76d06 (a66, 00:46 UTC); #1566 (M212) safe at ef9d73aeb; #1197 right at ebb7ec9cf. NOT ready: #1134 (M141), #1356 (M166, four faults), #1442 (M155), #1555 (M178), #1534 (M221: one open point).
- #937: amounts right at ec8f1c1c9 (session 5, 00:46 UTC); session 5 pushes its join with main. sync.rb: #937 wins, with main's OWED_LESS for lessons. #1567 before #937.
- #1277 after #1109 (session 16, 00:52 UTC): keep #1109's stop at the first silence and its random order for known AND new disputes; Airwallex's list is still read after a stop (else one unanswered dispute hides new ones). Test added; session 7 has the exact diff. requirements.md: "Unpaid lessons" is "Unpaid" since #1607, keep both changes. Join of all twelve pull requests: tree 7b6913aa1 on main 886190d43, both suites running.
- #1613 (M231/M232), #1561 (M175), #1258 (M124) meet in give_back.rb and page.rb: settled text in `swarm/s16/give_back_join.md`. A TRAP git does not show: with #1258 `card_cents` no longer takes `by_card:`, but #1613 still passes it (deciding such a lesson crashes). #1573 with these three: not tried.
- #1590 (D15 D17 D19) clashes with #1141 (and old #1071, #1069) in group_class_screen.dart: #1141 first.

## Lane 27, 24 Dec 01:00 UTC: Q66, Q67 and Q68 (joins read with git only, no tests on the pairs)

| Pull request | Question | Needs | Joins |
|---|---|---|---|
| #1568 d1edc4570aefc8e53ef9d75ddbd92ef5a98a5b2f | Q66, email when the bank account is replaced | nothing | none with main |
| #1585 0df89f128b704052fc48e851256f54c654384c58 | Q67, email when no notice reached a phone | nothing | none with main. With #1065 (Q21), #1067 (Q22), #1139 (Q27, also `emails.rb`): `emails/cancelled.rb`, `emails/show.html.erb`, spec: keep all of them. Those three clash with main already |
| #1623 1920caef53bda0b526914a4f927d2bf9f6451093 | Q68, money news in the app, one commit for each piece | nothing | none with main. #1320 and #1555 `payments/chargeback.rb`: keep their `over:` and `refunded:`, add `withdrawals: smaller.presence`, with `.compact`. #1573 same file: keep `smaller = self.class.recover(coach, @now) if taken`, then its `return unless tell`. #1534 `packages/chargeback.rb`: its `taking.include?(dispute)` with `move_wallet(dispute, purchase, now, smaller)` |
- #1624 (Q74) and #1270 (P37) change the same method of Identity::Access: the second one uses the first one's.
- Session 12 (00:58 UTC), all green, none clashes with main, none touches decisions-to-check.md: #1539 (M216), #1583 (Q14), #1575 (Q65), #1613 (M231/M232) go in in that order without a conflict. #1554 (Q54), #1596 (P49), #1613: only schema.rb's version line. #1554 with #1596: an account joined into another must not "start again" by the old Google sign-in; session 12 keeps a tested diff for whichever goes second. All six joined: 7,329 tests, 1 explained failure. Session 12 lands them itself once told.
- #1627 with #1180: one line in unpaid_lessons_controller.rb; and money under an open dispute must not pay the S$50 (session 6 writes the diff).
- #1573 with #1320: repair on branch claude/m177-with-accepted-enquiry, commit 88480a1c1.
- #1621 stands on #1109; #1277 may touch the same job file: look there when joining.
- #1442 and #1159 change the same loop and place_lost.rb: the second needs a careful join (lane 21).
- #1626 in main: #1180 needs `Unpaid.settle` and `Approval#start` to use the released payment's money again (lane 22's fix, session 16 puts it in), and #1099's `taken_for` doesn't see released payments.
- #1546 with #1558: one `taken_at` column and callback (#1558's), abca does it.

# The five disagreement and dispute drafts together (session 10, 24 Dec 01:35 UTC)
#1573 5a79aa517, #1561 d293240ab, #1258 bcd0a6b7f, #1613 6fb5d1a54, #1320 c1aa76d06 + 88480a1c1. SETTLED RESULT: branch claude/try-five-money-drafts, 9666e692f (no pull request, never merged as it is; compare with it). 7,416 tests, 0 failures.
What git doesn't show when #1320 joins:
1. With main (#1627): `CardDispute#refund_to_record?` needs `&& !card_payment.paid_for_nothing?`. Belongs in #1320 (test in left_over_disputes_test.rb on the branch).
2. With #1573: session 4's commit 88480a1c1, or one refund comes off the coach twice.
3. With #1561: page.rb `not_sent` must skip refunds of a package (`filter_map(&:card_payment)`), or the page fails.

**#1585 with #1648:** settled in 0df89f128b704052fc48e851256f54c654384c58 (main taken in).

## #1356 (M166) once #1649 is in main (lane 22, 24 Dec 02:00 UTC)
#1356 at 4303289be is right with main alone. With #1649: S$80 disputed before HiCoach heard of it, then won, pays the first hour but also stays on staff's list. In `Sync#record_taken`, in place of #1356's `if owed && TakenEarly.for?...` block:

```ruby
part = owed && TakenEarly.for?(subject) && owed.with_lock do
  next if intent.amount_cents >= owed.amount_cents || owed.covered? || not_paid_because(owed, subject, intent)

  @payment.left_over_payment&.destroy!
  TakenEarly.record(@payment, intent.amount_cents, now: @now)
  true
end
return true if part
```
The conflict in charge.rb keeps `early_pays(payment)`. Test: disputed before heard, won, one hour of two paid: S$76.12 once, nothing on staff's list.

## The five dispute drafts, newest join (session 10, 24 Dec 02:03 UTC): claude/try-five-money-drafts e40ba6599 (with #1660, main d819ef97a; 7,495 tests, 0 failures)
One draft at a time, keep main's newer lines too. In brackets: files that clash.
1. #1573 [admin disagreements_controller, decide.rb, schema.rb]: `sent:` beside `by_hand_paid_by:`; cap by `card_refunds`.
2. #1561 [the same, give_back.rb, packages/chargeback.rb, payment_line.rb, disagreements/index, requirements]: `bought_cents`; `cover_note`; refunds with `disagreement_id` or "starting" left out of `refunded_note`; `paid_twice_note` and `not_sent_note` both stay.
3. #1258 [decide.rb, give_back.rb, page.rb, payments/chargeback.rb, decisions-to-check]: `as_money` with `@hicoach_pays ? 0 : cents`; `late_note`; a waiting refund HiCoach pays doesn't count as the coach's.
4. #1613 [give_back.rb, page.rb, schema.rb, requirements]: `let_go_cents`; in `cover_note`, what HiCoach paid and what comes off are two sums.
5. #1320 (e8a534291) [page.rb, payments/chargeback.rb, payment_line.rb, requirements, handbook]: 88480a1c1 (`settle_again`, `said_who_pays`); `sent += dispute.refunded_cents`; `not_sent` skips package refunds.
schema.rb: always the highest version. Lines that name a method of a later draft wait for that draft. After the last one `git diff` against the branch shows only what main got since. The states in between weren't tested.

## Tests that must change because two answers meet (lane 3, second run of the pile, 24 Dec 2026)
No sum is wrong. Whoever goes in SECOND of the two carries the changed test. Each new version was run on the pile and passes.

| Test | Drafts | Change |
|---|---|---|
| `services/payments/card_grace_test.rb`, "Airwallex can't be reached at the deadline: who had a card declined is told to check it, who added a new one isn't" (#1197) | #1197 (M122) and #1442 (M155) | New name: "... who added a new one waits, and the coach decides". Its last line goes. In its place: `run_at(other.starts_at - 12.hours)`, the lesson is still "confirmed", she has no `lesson_hold_failed` for it, and her `lesson_hold_lost` says "HiCoach can't reach the bank to hold S$80" |
| `services/group_classes/started_by_student_test.rb`, "the bank can't be reached for Marcus: it is tried until the deadline, ..." (#1159) | #1159 (M147) and #1442 (M155) | New name: "it is tried until 12 hours before, ...". Open at the deadline and at 12 hours and 5 minutes before; cancelled ("starter_card") at `made.starts_at - 12.hours`. The words stay |
| `services/credits/gone_line_test.rb`, "the bank couldn't be reached, or the coach didn't come: the page says it too" (#1236) | #1236 and #1237 (M158) | In place of "Your 1 h of credit for the lesson doesn't come back: it expired on 8 Dec.", for both: "Your 1 h of credit for the lesson comes back, to book with until 9 Jan 2027." |
| `jobs/slow_helpers_test.rb`, `NO_LIMIT` | #1109 and #1115 (M145) | #1109 names `DisputesJob`. #1115 now names `WeatherCreditJob` too (22fca8cf2; it was red with main before). Whoever goes in second keeps both names |
Branch now 1f1da9348 (main a634727ec, #1613 at 1f25b7d77, right). Two lines more for step 4 (#1613): in `choices` of give_back.rb `minutes == all_minutes` in place of `minutes == length`; in admin/lessons/_give_back.html.erb (from #1258) `label.upcase_first`. If #1258 goes in after #1613, both lines go to #1258's step.

## Heads of lane 3 (24 Dec 2026, 02:55 UTC)
- #1134 (M141): 90cd5353d687ee23360ae97ed9cdda9b701281fa. **Stands on #1099** (holds it at 5d8005041), so #1099 goes in first. Being read by lane 22; session 9's #1657 takes this head in. It changes main's rule for a place taken again: given up in time, it is paid for anew and the first money is staff's; given up late, the first money pays. Lisa whose S$60 is taken while she is still joining, run at this head three ways (she finishes on the page; Airwallex's message comes first; she had the place before and gave it up): the place is hers, S$60 once, coach S$56.84, nothing on staff's list.
- #1356 (M166): b9e0e4bde78c4ebb318a93a41b6e47f3dcc2325f. Only main taken in since 4303289be. The block above goes in once #1649 is in main. With #1134 too: `charge.rb` keeps `TakenEarly.for?(@lesson) && TakenEarly.too_little?(...)`.
- #1115 (M145): 22fca8cf238761fcfb091f690e7a7d853ecfeb8e. Main in, `WeatherCreditJob` named in `slow_helpers_test.rb`.
