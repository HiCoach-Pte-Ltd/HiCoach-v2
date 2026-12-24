# The landing list

Made 01:08 UTC, 24 Dec 2026, on main `551c12314`, by lane 16. Made by `land/pairs.py`, `land/checks.py`, `land/gen.py`: run them again when main has moved.

**NOTHING here is merged before Joshua has said yes.**


## How to read it

- "Read safe" holds for that head only. Taking main in makes a new head, and money is then read again.
- "Clashes" were tried with git on every pair, today's heads. Left out: `docs/`, `schema.rb`. Every draft joins those by hand: take main's `decisions-to-check.md` whole, keep the newest number in `schema.rb`. How to settle each clash is in `ORDER-WHEN-YES.md`.
- "Needs a reader": nobody is named in the notes for it. It may have been read without a note.
- An owner marked "who lands it" isn't named in the notes.
- A clash with no code conflict can still be wrong. The known ones are in `ORDER-WHEN-YES.md`, "Pairs that go wrong together", and in `give_back_join.md`.
- The dry run joined these for real: `LANDING-JOINS.md` on the branch `claude/try-the-landing` says how each clash was settled, group by group, and what git joins without a word though it is wrong.

## Who can land at the same time

**A plan that works with the clashes below** (as many people as there are lines):

- **First, at the same time:** A (one person) · B, #1571 last · C, after or before #1596 of B, not in the same minutes · D, #1036 last · E, with #1590, #1165 and #1623 last · H (one person).
- **When A and H are done:** G (one person) · I (one person) · J (one person; #1318 after #1303 of G, #1356 after G is done and after #1126 of I) · the ones kept for last.
- **At the very end:** F (#1148), and the drafts "not covered" once he answers them.

Main moves with every merge, so a head that is "ready" now can need main again an hour later.

Inside a group: one after another, by one person. Two groups are independent when no pair of theirs clashes in code:

- **A** is independent of C, H.
- **B** is independent of E, F, G, H, I, J.
- **C** is independent of A, D, E, F, H, I, J.
- **D** is independent of C, E, F, H, I, J.
- **E** is independent of B, C, D, F.
- **F** is independent of B, C, D, E, G, H, I, J.
- **G** is independent of B, F, I.
- **H** is independent of A, B, C, D, F, J.
- **I** is independent of B, C, D, F, G.
- **J** is independent of B, C, D, F, H.

| Two groups | Clash between them |
|---|---|
| A and B | #1109 with #1571: slow_helpers_test.rb |
| A and D | #1036 with #1142: lessons_controller.rb |
| A and E | #1099 with #1165: place_lost.rb; #1141 with #1590: group_class_screen.dart |
| A and F | #1141 with #1148: paying_test.rb |
| A and G | #979 with #1141: details.rb; #979 with #1327: page.rb; #1099 with #1134: left_over_payment.rb, urgent_class.rb, place_lost.rb and more; #1099 with #1158: urgent_class.rb; #1099 with #1159: urgent_class.rb, place_lost.rb; #1099 with #1546: left_over_payment.rb, urgent_class.rb, place_lost.rb and more; #1108 with #1134: sync.rb; #1108 with #1158: left_over_payment.rb, sync.rb; #1108 with #1546: sync.rb; #1109 with #1134: chargeback.rb; #1109 with #1546: chargeback.rb; #1118 with #1141: details.rb, show.html.erb; #1118 with #1142: class_no_show.dart; #1134 with #1180: sync.rb; #1134 with #1277: chargeback.rb; #1141 with #1303: details.rb; #1142 with #1303: show.html.erb; #1158 with #1180: unpaid_lessons_controller.rb, left_over_payment.rb, release_hold.rb and more; #1180 with #1546: unpaid_lessons_controller.rb, sync.rb; #1277 with #1546: chargeback.rb |
| A and I | #1236 with #1237: people.rb, gone_line_test.rb |
| A and J | #1442 with #1471: class_payments_job.rb |
| B and C | #1559 with #1596: emails.rb; #1568 with #1596: emails.rb; #1575 with #1596: emails.rb; #1585 with #1596: emails.rb |
| B and D | #1151 with #1624: account_switches_controller.rb, account_switch.rb |
| C and G | #1303 with #1559: admin.html.erb |
| D and G | #1546 with #1558: card_dispute.rb |
| E and G | #1134 with #1165: place_lost.rb; #1165 with #1546: place_lost.rb; #1173 with #1609: student_holiday_change_review.rb, student_holiday_review.rb |
| E and H | #1320 with #1623: chargeback.rb; #1534 with #1623: chargeback.rb; #1555 with #1623: chargeback.rb; #1561 with #1623: chargeback.rb, send_refund.rb; #1573 with #1623: chargeback.rb |
| E and I | #1115 with #1623: unpaid_charge.rb; #1237 with #1623: chargeback.rb |
| E and J | #1130 with #1429: words_test.rb; #1130 with #1430: words_test.rb; #1130 with #1592: words_test.rb; #1173 with #1442: lesson_detail_lines.rb; #1429 with #1623: words_test.rb; #1430 with #1623: words_test.rb; #1592 with #1623: notification.rb, notification_test.rb, words_test.rb |
| G and H | #979 with #1561: payment_line.rb; #1129 with #1546: card_dispute.rb, chargeback.rb; #1134 with #1547: disagreements_controller.rb; #1135 with #1258: chargeback.rb; #1135 with #1320: page.rb, chargeback.rb; #1135 with #1547: disagreements_controller.rb, chargeback.rb; #1135 with #1555: chargeback.rb; #1135 with #1561: disagreements_controller.rb, card_refund.rb, page.rb and more; #1135 with #1573: chargeback.rb; #1158 with #1547: disagreements_controller.rb; #1158 with #1561: card_refund.rb; #1320 with #1546: disputes_controller.rb, card_dispute.rb, chargeback.rb; #1546 with #1547: disagreements_controller.rb, chargeback.rb; #1546 with #1555: disputes_controller.rb, card_dispute.rb, chargeback.rb |
| G and J | #1134 with #1356: sync.rb; #1158 with #1356: sync.rb; #1303 with #1318: card_charges_job.rb; #1356 with #1546: sync.rb |
| H and I | #1115 with #1257: settle.rb, set.rb; #1237 with #1257: settle.rb; #1237 with #1561: chargeback.rb; #1547 with #1579: wallet.rb; #1561 with #1579: wallet.rb |
| I and J | #1126 with #1356: pay_owed.rb |

## A. The finished ones (not drafts)

A1 (money): #1108, #1180, #1109, #1277, #1099, in that order. A2 (class pages): #1327, #1141, #1142. A3: #1236, #1471, #1465, #1581.

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #1108 | none: finished | c94dfd731, abca | here: #1180; elsewhere: #1158 (G) #1134 (G) #1546 (G) | who lands it | **ready** |
| #1180 | none: finished | 47ec090ce, abca | main: unpaid_lessons_test.rb; here: #1108; elsewhere: #1158 (G) #1134 (G) #1546 (G) | session 16 | **needs main taken in** |
| #1109 | none: finished | 7c4c3d617, lane 21, 518 tests | here: #1277; elsewhere: #1571 (B) #1134 (G) #1546 (G) | who lands it | **ready** |
| #1277 | none: finished | not yet: session 10 reads | main: recurring.yml; here: #1109; elsewhere: #1134 (G) #1546 (G) | session 16 | **needs main taken in**, then read |
| #1099 | none: finished | 6031d4187, abca | elsewhere: #1165 (E) #1159 (G) #1158 (G) #1134 (G) #1546 (G) | session 6 | **ready** |
| #1327 | none: finished | not yet: session 11 reads | here: #1141; elsewhere: #979 (G) | who lands it | **being read** |
| #1141 | none: finished | not yet: session 11 reads | here: #1327; elsewhere: #1590 (E) #1148 (F) #979 (G) #1118 (G) #1303 (G) | session 9 | **being read** |
| #1142 | none: finished | not yet: session 11 reads | elsewhere: #1036 (D) #1118 (G) #1303 (G) | session 9 | **being read** |
| #1236 | none: finished | not yet: session 5 reads | main: lessons.rb, lesson_page.rb; elsewhere: #1237 (I) | who lands it | **needs main taken in**, then read |
| #1471 | none: finished | not yet: session 5 reads | elsewhere: #1442 (J) | who lands it | **being read** |
| #1465 | none: finished | not yet: session 5 reads | none | who lands it | **being read** |
| #1581 | none: finished | not yet: session 5 reads | none | who lands it | **being read** |

## B. No money: signing in and closing an account

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #959 | Q17 | not yet: session 17 reads | main: _sign_in.html.erb, router.dart | session 8 | **needs main taken in**, then read |
| #964 | Q16 | not yet: session 17 reads | main: base_controller.rb, base_controller.rb, security_event.rb, password_reset.rb and 4 more; here: #1270 #1554 #1596 | session 8 | **needs main taken in**, then read. Checks red: Format, analyze and test, Tests |
| #1270 | P37 | not yet: session 17 reads | here: #964 | who lands it | **being read** |
| #1624 | Q74 **not covered** | nobody named in the notes | elsewhere: #1151 (D) | session 1 | **needs a reader**. Checks still running |
| #1201 | Q37 | not yet: session 17 reads | main: password_reset.rb | session 8 | **needs main taken in**, then read |
| #1571 | S107 **not covered** | nobody named in the notes | here: #1554 #1596; elsewhere: #1109 (A) | who lands it | **needs a reader** |
| #1554 | Q54 | 7f1725e6c, session 7; now 5bc930e07 (1 commit of its own since: read those) | here: #964 #1571 #1596 | session 12 | **needs its new head read** |
| #1596 | P49 | nobody named in the notes | here: #964 #1571 #1554 #1336 #1530; elsewhere: #1568 (C) #1575 (C) #1585 (C) #1559 (C) | session 12 | **being repaired**: session 12 (the money part is right) |
| #1336 | P40 | not yet: session 17 reads | here: #1596 #1337 | session 8 | **being read**. Checks red: Tests |
| #1337 | P1 | not yet: session 17 reads | main: close_account.rb, close_account_test.rb, close_account_test.rb, close_account_test.rb; here: #1336 | session 8 | **needs main taken in**, then read |
| #1530 | Q49 | 5ade0610c, session 7 | here: #1596 | who lands it | **ready** |
| #1595 | Q60 | nobody named in the notes | none | who lands it | **being repaired**: its owner, not named in the notes |

## C. No money: emails

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #1065 | Q21 | not yet: session 3 reads | main: cancelled.rb, show.html.erb | session 17 | **needs main taken in**, then read. No checks have run on this head |
| #1067 | Q22 | not yet: session 3 reads | main: show.html.erb, cancelled_test.rb; here: #1139 #1575 #1585 | session 17 | **needs main taken in**, then read. Checks red: Code style, Security scans, Tests |
| #1139 | Q27 | not yet: session 3 reads | main: emails.rb, show.html.erb; here: #1067 #1575 #1585 | session 17 | **needs main taken in**, then read. Checks red: Code style, Security scans, Tests |
| #1568 | Q66 | not yet: session 14 reads | here: #1575 #1585 #1559; elsewhere: #1596 (B) | lane 27 | **being read** |
| #1575 | Q65 | edbf450af, session 14 | here: #1067 #1139 #1568 #1585 #1559; elsewhere: #1596 (B) | session 12 | **ready** |
| #1585 | Q67 | not yet: session 14 reads | here: #1067 #1139 #1568 #1575 #1559; elsewhere: #1596 (B) | lane 27 | **being read** |
| #1559 | Q40 | 7bef34b86, session 14 | here: #1568 #1575 #1585; elsewhere: #1596 (B) #1303 (G) | who lands it | **read safe, but a check is red**. Checks red: Tests |
| #1528 | Q51 | not yet: session 3 reads | none | session 17 | **being read** |

## D. No money: names, people pages and staff

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #1151 | P23 | not yet: session 8 reads | main: account.html.erb; here: #1550; elsewhere: #1624 (B) | session 2 | **needs main taken in**, then read |
| #1027 | P22 | not yet: session 8 reads | main: account_switches.rb | session 2 | **needs main taken in**, then read. No checks have run on this head |
| #1036 | P21 | not yet: session 8 reads | main: base_controller.rb, index.html.erb, show.html.erb, index.html.erb and 1 more; elsewhere: #1142 (A) | session 2 | **needs main taken in**, then read. No checks have run on this head |
| #993 | P20 | not yet: session 8 reads | none | session 2 | **being read**. No checks have run on this head |
| #1544 | P45 | e1fb78cfa, session 14 | none | who lands it | **ready** |
| #1588 | P31 | nobody named in the notes | here: #1550 #1565 | who lands it | **being repaired**: its owner, not named in the notes |
| #1550 | P54 **not covered** | nobody named in the notes | here: #1151 #1588 #1565 | session 15 | **being repaired**: session 15 |
| #1565 | P53 **not covered** | nobody named in the notes | here: #1588 #1550 | session 15 | **repair pushed, not read yet**: session 15; session 14 reads. Checks still running |
| #1558 | Q20 **not covered** | nobody named in the notes | main: admin.html.erb; elsewhere: #1546 (G) | session 13 | **being repaired**: session 13; then main taken in |
| #1538 | Q15 **not covered** | a224727cc, the coordinator | none | who lands it | **ready, but not covered** |

## E. No money: links, words and notices

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #1063 | Q18 | not yet: session 2 reads | here: #1066 | session 3 | **being read**. No checks have run on this head |
| #1066 | Q24 | not yet: session 2 reads | here: #1063 | session 3 | **being read** |
| #1041 | P24 | not yet: session 2 reads | none | session 3 | **being read**. No checks have run on this head |
| #1045 | P25 | not yet: session 2 reads | main: lesson_links_test.rb | session 3 | **needs main taken in**, then read. Checks red: Code style, Security scans, Tests |
| #1216 | P30 | nobody named in the notes | main: lesson_link_pages_test.rb | lane 23 | **needs main taken in**, then read |
| #1053 | P29 | not yet: session 2 reads | none | session 3 | **being read**. Checks red: Code style, Security scans, Tests |
| #1540 | P47 | a99aa24b0, session 14 | none | who lands it | **ready** |
| #1391 | P51 | not yet: session 2 reads | none | who lands it | **being read** |
| #1173 | P34 | not yet: session 2 reads | elsewhere: #1609 (G) #1442 (J) | session 3 | **being read** |
| #1392 | P48 | not yet: session 2 reads | none | session 3 | **being read** |
| #1590 | D15, D17, D19 | a8fa95d2c, session 14 | elsewhere: #1141 (A) | who lands it | **ready** |
| #1583 | Q14 | nobody named in the notes | none | session 12 | **repair pushed, not read yet**: session 12; session 14 reads |
| #1527 | Q59 | not yet: session 2 reads | here: #1130 #1623 | session 3 | **being read** |
| #1130 | Q26 | d7bcc68db, lane 3 | here: #1527 #1623; elsewhere: #1429 (J) #1430 (J) #1592 (J) | lane 3 | **ready** |
| #1165 | Q28, P28 | not yet: session 2 reads | main: notification.rb, change_lesson.rb, close.rb, join.rb and 7 more; elsewhere: #1099 (A) #1134 (G) #1546 (G) | session 3 | **needs main taken in**, then read. Checks red: Code style, Security scans, Tests |
| #1623 | Q68 | nobody named in the notes | main: unpaid.rb, hold.rb; here: #1527 #1130; elsewhere: #1320 (H) #1555 (H) #1561 (H) #1573 (H) #1534 (H) #1237 (I) #1115 (I) #1429 (J) #1430 (J) #1592 (J) | lane 27 | **needs main taken in**, then read. No checks have run on this head |
| #1537 | Q58 **not covered** | 07bcd7390, session 7 | none | who lands it | **ready, but not covered** |
| #1560 | M181 | c737fb1eb, session 7 | none | session 11 | **ready**. Checks still running |

## F. No money: HiCoach closed for a while

Last of the drafts without money, because its test wants every address decided.

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #1148 | Q29 | bafffa4c0, lane 3 | main: base_controller.rb, card_charges_job.rb, card_holds_job.rb, class_payments_job.rb and 3 more; elsewhere: #1141 (A) | session 5 | **needs main taken in** |

## G. Money: classes and money taken early

One person, one after another.

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #1159 | M147 | 8eeec4d88, lane 21 | here: #1134 #1546; elsewhere: #1099 (A) | session 9 | **ready** |
| #979 | M129 | b38f7feae, lane 3 | main: no_show_words.rb, settle.rb, report.rb, no_show_test.rb; here: #1118 #1303; elsewhere: #1327 (A) #1141 (A) #1561 (H) | lane 15 | **needs main taken in**. Checks red: Tests |
| #1118 | M130 | ebeebae98, lane 3 | main: admin.html.erb; here: #979 #1303; elsewhere: #1141 (A) #1142 (A) | lane 15 | **needs main taken in** |
| #1303 | M163, M164 | ed12e7d51, lane 3 | main: settle.rb, index.html.erb; here: #979 #1118; elsewhere: #1141 (A) #1142 (A) #1559 (C) #1318 (J) | session 12 | **needs main taken in** |
| #1135 | M126 | bae72941, abca; now 725af0458 (2 commits of its own since: read those) | main: left_over_payments_controller.rb, left_over_payment.rb, taken_early.rb, index.html.erb and 1 more; here: #1134 #1546; elsewhere: #1320 (H) #1555 (H) #1258 (H) #1561 (H) #1573 (H) #1547 (H) | lane 15 | **needs main taken in**. No checks have run on this head |
| #1158 | M127 | 7954fdb3, abca; now bf015447d (1 commit of its own since: read those) | main: left_over_payments_controller.rb, index.html.erb, unpaid_lessons_test.rb; here: #1134 #1546; elsewhere: #1108 (A) #1180 (A) #1099 (A) #1561 (H) #1547 (H) #1356 (J) | lane 15 | **needs main taken in**. No checks have run on this head |
| #1134 | M141 | nobody named in the notes | main: index.html.erb; here: #1159 #1135 #1158 #1546; elsewhere: #1108 (A) #1180 (A) #1109 (A) #1277 (A) #1099 (A) #1165 (E) #1547 (H) #1356 (J) | lane 3 | **being repaired**: lane 3; then main taken in |
| #1546 | M148 | not yet: abca (repaired at 2459bfcbc) | main: charge.rb, index.html.erb; here: #1159 #1135 #1158 #1134; elsewhere: #1108 (A) #1180 (A) #1109 (A) #1277 (A) #1099 (A) #1558 (D) #1165 (E) #1129 (H) #1320 (H) #1555 (H) #1547 (H) #1356 (J) | session 13 | **needs main taken in**, then read |
| #1319 | M172 | 6b5473458, lane 3; now 22f41fbe8 (only main taken in since: read the joins) | none | who lands it | **needs its new head read** |
| #1609 | M225 | nobody named in the notes | elsewhere: #1173 (E) | session 9 | **repair pushed, not read yet**: session 9; lane 22 reads. Checks still running |
| #1625 | Q52 | nobody named in the notes | none | who lands it | **needs a reader**. Checks still running |

## H. Money: disputes, refunds and disagreements

One person, one after another.

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #1129 | M157 part 1 | 8bbf5c20d, lane 3 | main: disputes_controller.rb, withdraw.rb, removed_payout_test.rb; here: #1320 #1555; elsewhere: #1546 (G) | who lands it | **needs main taken in** |
| #1257 | M128 | e8b43a132, named in the notes | here: #1320 #1555 #1258; elsewhere: #1237 (I) #1115 (I) | lane 15 | **ready** |
| #1320 | none: a rule already decided | c1aa76d06, a66 | here: #1129 #1257 #1555 #1258 #1561; elsewhere: #1623 (E) #1135 (G) #1546 (G) | lane 6 | **ready** |
| #1555 | M178 | nobody named in the notes | main: page.rb, compare_books.rb, payment_line.rb; here: #1129 #1257 #1320 #1258; elsewhere: #1623 (E) #1135 (G) #1546 (G) | lane 6 | **being repaired**: lane 6; then main taken in. No checks have run on this head |
| #1258 | M124 | bcd0a6b7f, lane 3 | here: #1257 #1320 #1555 #1613 #1561 #1573 #1547; elsewhere: #1135 (G) | lane 15 | **ready**. No checks have run on this head |
| #1613 | M231, M232 **not covered** | 6fb5d1a54, session 10 | here: #1258 #1561 | session 12 | **ready; M231 is covered, M232 is not** |
| #1561 | M175 | nobody named in the notes | here: #1320 #1258 #1613 #1573 #1547; elsewhere: #1623 (E) #979 (G) #1135 (G) #1158 (G) #1237 (I) #1579 (I) | who lands it | **repair pushed, not read yet**: session 4 or 10 reads. Checks still running |
| #1573 | M177 | 26fd987a8, session 10 | here: #1258 #1561 #1547; elsewhere: #1623 (E) #1135 (G) | who lands it | **ready** |
| #1547 | M140 | nobody named in the notes | here: #1258 #1561 #1573; elsewhere: #1135 (G) #1158 (G) #1134 (G) #1546 (G) #1579 (I) | session 13 | **repair pushed, not read yet**: session 13; abca reads |
| #1534 | M221 | nobody named in the notes | main: pay_back.rb; elsewhere: #1623 (E) | lane 6 | **repair pushed, not read yet**: lane 6; a66 reads; main taken in too. No checks have run on this head |
| #1566 | M212 | ef9d73aeb, a66 | none | lane 6 | **ready** |

## I. Money: credit and codes

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #1217 | M158 part 1 | 2188806b, abca; now 93022d3d2 (1 commit of its own since: read those) | main: coach_removals.rb, pay_back.rb | session 12 | **needs main taken in** |
| #1237 | M158 part 2 | b975edd3, abca; now 7e1a48c2d (1 commit of its own since: read those) | main: lessons.rb, lesson_page.rb; here: #1126 #1115; elsewhere: #1236 (A) #1623 (E) #1257 (H) #1561 (H) | session 12 | **needs main taken in** |
| #1126 | M135, M4 | 4b51ed82b, a reader named in the notes; now f54fdaa75 (1 commit of its own since: read those) | here: #1237; elsewhere: #1356 (J) | lane 16 | **needs its new head read** |
| #1115 | M145 | 2563f5edc, lane 3 | here: #1237; elsewhere: #1623 (E) #1257 (H) | lane 3 | **ready** |
| #1553 | M219 | aeb2b1a54, session 7 | none | who lands it | **ready** |
| #1488 | M168 | not yet: session 10 reads | main: page.rb, package_link_buy_test.rb, renew_test.rb, student_package_link_test.dart | session 12 | **needs main taken in**, then read |
| #1579 | M142 | ef312f197, session 7 | here: #1572; elsewhere: #1561 (H) #1547 (H) | who lands it | **ready** |
| #1572 | M173 | cd64d6216, session 10 | here: #1579 | who lands it | **ready** |
| #1536 | M153 | 9a5abeb63, session 7 | none | session 13 | **ready** |

## J. Money: moved students and cards

#1318 stands here because it clashes with four of these.

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #1318 | M179 | 7ba03bb5, abca; now 5a444f724 (only main taken in since: read the joins) | main: card_holds_job.rb, lesson_page.rb; here: #1197 #1198 #1199 #1429 #1529; elsewhere: #1303 (G) | session 12 | **needs main taken in** |
| #1292 | M159 | fea5600d9, lane 3 | main: booking_page.rb | session 12 | **needs main taken in**. Checks red: Tests |
| #1197 | M122 | ebb7ec9cf, lane 3 and a66 | main: place_hold.rb; here: #1318 #1198 #1429 #1529 #1442 | lane 3 | **needs main taken in** |
| #1198 | M133 | 8e6d01893, lane 3 | here: #1318 #1197 #1199 #1429 #1529 | lane 3 | **read safe, but a check is red**. Checks red: Tests |
| #1199 | M116 | b938012e2, lane 3 | here: #1318 #1198 | lane 3 | **ready** |
| #1584 | M214 | 715db2fc1, session 10 and one more | none | who lands it | **ready** |
| #1539 | M216 | 65e3f9ef9, session 14 | none | session 12 | **ready** |
| #1429 | M170 | 0b4b9b634, lane 3 | here: #1318 #1197 #1198 #1430 #1529 #1592; elsewhere: #1130 (E) #1623 (E) | lane 3 | **ready** |
| #1430 | M171 | f8194afdc, lane 3 | here: #1429 #1592; elsewhere: #1130 (E) #1623 (E) | who lands it | **read safe, but a check is red**. Checks red: Tests |
| #1529 | Q13 | 18f87bc5f, session 7 | here: #1318 #1197 #1198 #1429 | who lands it | **ready** |
| #1442 | M155 (same as M167) | nobody named in the notes | main: words.rb; here: #1197; elsewhere: #1471 (A) #1173 (E) | lane 3 | **being repaired**: lane 3; then main taken in |
| #1356 | M166 | nobody named in the notes | main: taken_early.rb; elsewhere: #1158 (G) #1134 (G) #1546 (G) #1126 (I) | lane 3 | **being repaired**: lane 3 (four faults); then main taken in |
| #1592 | M169 | nobody named in the notes | here: #1429 #1430; elsewhere: #1130 (E) #1623 (E) | session 11 | **being repaired**: session 11 |
| #1334 | none: phone wallets, off | cc5a7381a, lane 3 | none | session 7 | **ready, but not covered** |

## W. Website: goes live the moment it is merged

Nobody merges these. Joshua says so by name, one at a time.

| # | Question | Read safe | Clashes in code | Who brings main in | State |
|---|---|---|---|---|---|
| #1354 | website: menu button | nobody named in the notes | none | who lands it | **needs a reader** |
| #1362 | website: a student who cancels in time | nobody named in the notes | none | who lands it | **needs a reader** |

## Orders that must be kept

- #1108, #1180. #1109, #1277. #1099 before #1134 and #1546.
- #979 before #1118. #1135 before #1158. #1134 before #1546.
- #1320 before #1555. #1573 with #1320: only with commit 88480a1c1 of `claude/m177-with-accepted-enquiry`, or the same S$40 comes off the coach twice.
- #1318 before #1292. #1217, then #1237, which comes after #1236.
- #1197, #1198, #1199. Put `DAYS` and `ends_at` back in `card_grace.rb`: git takes them out without a word.
- #1065, #1067, #1139.
- #1624 and #1270 change the same method of `Identity::Access`: the second uses the first one's.
- #1554 with #1596: session 12 keeps a tested diff for whichever goes second.
- #1613, #1561, #1258: `give_back_join.md`. With #1258 in, `card_cents` takes no `by_card:` any more, and #1613 still passes it.
- #1537 (Q58): its own yes, and a sentence on the privacy page in the same hour.
- **Before each merge, and after each join:** `ls backend/db/migrate | cut -d_ -f1 | sort | uniq -d` must print nothing. Two database steps with one number: whichever goes second takes a new one (#1625 has 20261224094500 since f967dabab; #1546 keeps 20261224090000). #1546 and #1558 both add `taken_at` to disputes: the second one leaves its migration out.
- #1141 before #1590.

## Not covered by "all as recommended"

Q33, Q3, M146, Live 4, Live 5, P38, Q20, Q15, Q45, P53, P54, P41, Q58, S107, Q71. And what joined the page after he was shown the list: M232, #1245, Q72, Q73, Q74.
Of these, a draft exists for Q20 (#1558), Q15 (#1538), P53 (#1565), P54 (#1550), Q58 (#1537), S107 (#1571), M232 (inside #1613, with M231) and Q74 (#1624). They wait, whatever their state says.

## Open, finished or half finished, and in no group

- #1606: after #1180, main taken in (session 16).
- #937: amounts right at ec8f1c1c9 (session 5), which pushes its join with main. It clashes with #1099, #1108, #1109, #1180, #1277 and #1141, and #1567 goes before it. No question on the page waits for it.
- #1567, #1621 (stands on #1109), #1622, #1626: ordinary work of other lanes, with their own readers. #1567 with #1099: whoever goes second keeps #1099's amount for the payer.
- #1170 (M123): needs no answer any more. Close it.
- #1048 (P26) was merged at 00:53 UTC, not by lane 16.
