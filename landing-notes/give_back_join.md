# #1613 (M231, M232; 6fb5d1a54), #1561 (M175; c5ac25947) and #1258 (M124; bcd0a6b7f) together: settled by session 10, 24 Dec 00:53 UTC

Tests for disagreements, payments, packages and staff: 1613+1561 835, 1613+1258 827, all three 847, 0 failures. Nothing pushed. #1573 with these three: not tried.

ONE TRAP GIT DOESN'T SHOW: with #1258, `card_cents` no longer takes `by_card:`, but #1613's line for unpaid lessons still passes it. Unrepaired, deciding such a lesson crashes.

## backend/app/services/disagreements/give_back.rb
1. (1561) Amounts has both: `Data.define(:card_cents, :owed_cents, :credit_minutes, :coach_cents, :by_hand_cents, :still_owed_cents, :bought)`; `def initialize(by_hand_cents: 0, still_owed_cents: 0, bought: [], **rest) = super`; keep `bought_cents`, and `bought.empty?` in `none?`.
2. (1258) choices: `' (all of it)' if _1 == all_minutes`, and keep `', the distance charge' if distance_only?(_1)`.
3. amounts, unpaid: keep #1613's four lines (off, left, covered, return). (1258) `off = already_used.zero? ? owing.amount_cents : card_cents(from_card, whole: true)`, without by_card. (1561) wrap the return: `return as_money(Amounts.new(... still_owed_cents: left))`.
4. amounts, last line: `as_money(Amounts.new(card_cents: cents, owed_cents: 0, credit_minutes: credit, coach_cents: @hicoach_pays ? 0 : cents, by_hand_cents: by_hand))`. Without #1561 no as_money; without #1258 plain `cents`.
5. (1561) say: its `*back.bought.map` line first, then #1613's "no longer owes ... and still owes" line in place of the short one.

## page.rb
6. (1561) let_go_for_coach: `off` from #1561 (with `- @disagreement.refunded_cents`), `owed` from #1613 (`part_let_go? ? ...`).
7. (1561+1258) given_back_for_coach, inside #1561's `money_back.map`: `goes, comes = sent_back?(refunds) ? %w[went came] : %w[goes comes]`, then #1258's `from = ...`, then `"#{goes} back to #{payer_name}'s #{to}#{from}"`.

schema.rb: the newest version number. requirements.md: keep #1613's sentence on what stays owed and all of #1561's M175 lines (read, not settled word by word).

## Sums joined
Lesson half package credit, S$50 owed with S$10 distance, coach left, rain credit used 0/15/30/45 min: to the card S$67.02 / 33.51 / 0 / 0, still owed S$0/0/0/20, coach right each time, also when HiCoach had paid first. Money back for bought credit and "part stays owed" never meet in one lesson. After the 48 hours, all credit used: S$10 to the card, HiCoach pays, coach S$0 off: new only when M124 and M231 are both in.

# All four with #1573 (session 10, 24 Dec 01:14 UTC): 1,961 tests, 0 failures. Order: #1573, #1561, #1258, #1613 last
SECOND TRAP GIT DOESN'T SHOW (#1561 + #1573): a coach who should pay S$20 given back by hand pays S$0, because `refunded_cents` also holds package money. One line in #1573 settles it (session 4 puts it in).
- controller and Decide.new: both `by_hand_paid_by:` and `bought_cents:`.
- decide.rb: keep refuse_old_page and settle_by_hand. In `call`: carry_out, settle_by_hand, then #1258's `Disagreements.tell_decided(@disagreement)`; `tell` goes.
- give_back.rb: take_off_wallet is #1573's class method with #1561's `purchase: nil` and its `lesson: (lesson unless purchase&.upfront?)`; #1561's two rows call it.
- page.rb, let_go_for_coach: `off` now with `package_purchase_id: nil` (replaces point 6 above).
- chargeback.rb, left_to_take: `refunded = hicoach_paid? ? 0 : card_refunds.sum`, then `earned - refunded - by_hand + others`.
- #1320 with #1573 (branch claude/m177-with-accepted-enquiry 5d6b8a4e3): right; #1320's newer head c1aa76d06 isn't in it. All five together: not tried.
